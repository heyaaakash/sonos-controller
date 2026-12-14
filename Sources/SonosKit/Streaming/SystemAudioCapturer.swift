import Foundation
import CoreAudio
import AudioToolbox
import AppKit
@preconcurrency import AVFoundation

/// Captures system-wide Mac audio natively using macOS CoreAudio Process Taps (`CATapDescription`).
public final class SystemAudioCapturer: @unchecked Sendable {
    private let hub: AudioBroadcastHub
    private let stateLock = NSLock()

    private var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var converter: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?
    private var targetFormat: AVAudioFormat?
    private var isRunning = false
    private var bitDepth: StreamBitDepth = .bit16

    public init(hub: AudioBroadcastHub) {
        self.hub = hub
    }

    deinit {
        stop()
    }

    public static func runningAudioCandidateApps() -> [RunningAudioApp] {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != selfPID }
            .compactMap { app in
                guard let name = app.localizedName, !name.isEmpty else { return nil }
                return RunningAudioApp(
                    pid: app.processIdentifier,
                    name: name,
                    bundleIdentifier: app.bundleIdentifier ?? ""
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func start(
        muteLocalSpeakers: Bool,
        bitDepth: StreamBitDepth,
        scope: AudioCaptureScope = .allSystemAudio
    ) throws {
        stop()

        stateLock.lock()
        self.bitDepth = bitDepth
        stateLock.unlock()
        hub.setBitDepth(bitDepth)

        let tapDesc: CATapDescription
        switch scope {
        case .allSystemAudio:
            // Exclude our own PID so we never tap any alert/UI sounds we play.
            var excludedProcesses: [AudioObjectID] = []
            if let selfObj = Self.translatePIDToAudioProcess(ProcessInfo.processInfo.processIdentifier) {
                excludedProcesses.append(selfObj)
            }
            tapDesc = CATapDescription(stereoGlobalTapButExcludeProcesses: excludedProcesses)
        case .selectedApps(let pids):
            let processObjects = pids.compactMap { Self.translatePIDToAudioProcess($0) }
            guard !processObjects.isEmpty else {
                throw SonosError.audioCaptureError("No active audio session found for the selected app(s). Start playing audio in the app first, or switch to All Mac Audio.")
            }
            tapDesc = CATapDescription(stereoMixdownOfProcesses: processObjects)
        }
        tapDesc.name = "SonosMacControllerSystemTap"
        tapDesc.isPrivate = true
        tapDesc.muteBehavior = muteLocalSpeakers ? .mutedWhenTapped : .unmuted

        var createdTap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &createdTap)
        guard tapStatus == noErr, createdTap != AudioObjectID(kAudioObjectUnknown) else {
            throw SonosError.audioCaptureError("AudioHardwareCreateProcessTap failed (OSStatus \(tapStatus)). Grant System Audio Recording permission in System Settings > Privacy & Security.")
        }

        guard let tapASBD = Self.getTapStreamFormat(tapID: createdTap),
              let srcFormat = AVAudioFormat(streamDescription: [tapASBD]) ?? Self.fallbackFloatFormat(sampleRate: tapASBD.mSampleRate, channels: tapASBD.mChannelsPerFrame),
              let dstFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: true) else {
            AudioHardwareDestroyProcessTap(createdTap)
            throw SonosError.audioCaptureError("Failed to inspect CoreAudio tap stream format.")
        }

        let defaultOutputUID = Self.getDefaultOutputDeviceUID()
        var aggProps: [String: Any] = [
            kAudioAggregateDeviceNameKey: "SonosSystemAudioAggregate",
            kAudioAggregateDeviceUIDKey: "com.sonoscontroller.aggregate.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapDesc.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ]
        ]
        if let uid = defaultOutputUID {
            aggProps[kAudioAggregateDeviceMainSubDeviceKey] = uid
            aggProps[kAudioAggregateDeviceClockDeviceKey] = uid
        }

        var createdAgg = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggProps as CFDictionary, &createdAgg)
        guard aggStatus == noErr, createdAgg != AudioObjectID(kAudioObjectUnknown) else {
            AudioHardwareDestroyProcessTap(createdTap)
            throw SonosError.audioCaptureError("AudioHardwareCreateAggregateDevice failed (OSStatus \(aggStatus)).")
        }

        let audioConverter = AVAudioConverter(from: srcFormat, to: dstFormat)
        let processingQueue = DispatchQueue(label: "sonos.audiotap.io", qos: .userInteractive)

        var newIOProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&newIOProcID, createdAgg, processingQueue) { [weak self] _, inInputData, _, _, _ in
            self?.handleAudioInput(inInputData)
        }
        guard ioStatus == noErr, let validProcID = newIOProcID else {
            AudioHardwareDestroyAggregateDevice(createdAgg)
            AudioHardwareDestroyProcessTap(createdTap)
            throw SonosError.audioCaptureError("AudioDeviceCreateIOProcIDWithBlock failed (OSStatus \(ioStatus)).")
        }

        let startStatus = AudioDeviceStart(createdAgg, validProcID)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(createdAgg, validProcID)
            AudioHardwareDestroyAggregateDevice(createdAgg)
            AudioHardwareDestroyProcessTap(createdTap)
            throw SonosError.audioCaptureError("AudioDeviceStart failed (OSStatus \(startStatus)).")
        }

        stateLock.lock()
        self.tapID = createdTap
        self.aggregateDeviceID = createdAgg
        self.ioProcID = validProcID
        self.sourceFormat = srcFormat
        self.targetFormat = dstFormat
        self.converter = audioConverter
        self.isRunning = true
        stateLock.unlock()
    }

    public func stop() {
        stateLock.lock()
        let agg = aggregateDeviceID
        let proc = ioProcID
        let tap = tapID
        aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
        ioProcID = nil
        tapID = AudioObjectID(kAudioObjectUnknown)
        converter = nil
        sourceFormat = nil
        targetFormat = nil
        isRunning = false
        stateLock.unlock()

        if agg != AudioObjectID(kAudioObjectUnknown) {
            if let proc {
                AudioDeviceStop(agg, proc)
                AudioDeviceDestroyIOProcID(agg, proc)
            }
            AudioHardwareDestroyAggregateDevice(agg)
        }
        if tap != AudioObjectID(kAudioObjectUnknown) {
            AudioHardwareDestroyProcessTap(tap)
        }
    }

    private func handleAudioInput(_ bufferListPtr: UnsafePointer<AudioBufferList>) {
        stateLock.lock()
        let active = isRunning
        let srcFmt = sourceFormat
        let dstFmt = targetFormat
        let conv = converter
        let depth = bitDepth
        stateLock.unlock()

        guard active, let srcFmt, let dstFmt else { return }

        let rawList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferListPtr))
        guard let firstBuffer = rawList.first, firstBuffer.mDataByteSize > 0 else { return }

        let bytesPerFrame = max(1, Int(srcFmt.streamDescription.pointee.mBytesPerFrame))
        let frameCount = AVAudioFrameCount(Int(firstBuffer.mDataByteSize) / bytesPerFrame)
        guard frameCount > 0, let inputPCM = AVAudioPCMBuffer(pcmFormat: srcFmt, frameCapacity: frameCount) else {
            return
        }
        inputPCM.frameLength = frameCount

        let dstMutableList = inputPCM.mutableAudioBufferList
        let dstBuffers = UnsafeMutableAudioBufferListPointer(dstMutableList)
        for idx in 0..<min(rawList.count, dstBuffers.count) {
            let srcBuf = rawList[idx]
            if let srcData = srcBuf.mData, let dstData = dstBuffers[idx].mData {
                let copyBytes = min(Int(srcBuf.mDataByteSize), Int(dstBuffers[idx].mDataByteSize))
                memcpy(dstData, srcData, copyBytes)
                dstBuffers[idx].mDataByteSize = UInt32(copyBytes)
            }
        }

        let outputBuffer: AVAudioPCMBuffer
        if srcFmt.sampleRate == dstFmt.sampleRate && srcFmt.channelCount == dstFmt.channelCount && srcFmt.commonFormat == .pcmFormatFloat32 {
            outputBuffer = inputPCM
        } else if let conv {
            let ratio = dstFmt.sampleRate / srcFmt.sampleRate
            let outCapacity = AVAudioFrameCount(ceil(Double(frameCount) * ratio)) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: dstFmt, frameCapacity: outCapacity) else { return }

            final class FeedBox: @unchecked Sendable {
                var fed = false
                let pcm: AVAudioPCMBuffer
                init(_ pcm: AVAudioPCMBuffer) { self.pcm = pcm }
            }
            let feedBox = FeedBox(inputPCM)
            var error: NSError?
            conv.convert(to: converted, error: &error) { _, outStatus in
                if feedBox.fed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                feedBox.fed = true
                outStatus.pointee = .haveData
                return feedBox.pcm
            }
            if error != nil || converted.frameLength == 0 { return }
            outputBuffer = converted
        } else {
            return
        }

        let encoded = WAVStreamBuilder.encodePCM(from: outputBuffer, bitDepth: depth)
        hub.broadcast(pcmData: encoded.data, level: encoded.rmsLevel)
    }

    private static func fallbackFloatFormat(sampleRate: Double, channels: UInt32) -> AVAudioFormat? {
        AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate > 0 ? sampleRate : 48_000,
            channels: max(1, channels),
            interleaved: false
        )
    }

    private static func translatePIDToAudioProcess(_ pid: pid_t) -> AudioObjectID? {
        var pidVal = pid
        var procObject = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            UInt32(MemoryLayout<pid_t>.size),
            &pidVal,
            &size,
            &procObject
        )
        guard status == noErr, procObject != AudioObjectID(kAudioObjectUnknown) else { return nil }
        return procObject
    }

    private static func getTapStreamFormat(tapID: AudioObjectID) -> AudioStreamBasicDescription? {
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &asbd)
        return status == noErr ? asbd : nil
    }

    private static func getDefaultOutputDeviceUID() -> String? {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != AudioObjectID(kAudioObjectUnknown) else {
            return nil
        }

        var uidRef: Unmanaged<CFString>?
        var uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var uidAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &uidAddress, 0, nil, &uidSize, &uidRef)
        guard status == noErr, let cfStr = uidRef?.takeRetainedValue() else { return nil }
        return cfStr as String
    }
}

