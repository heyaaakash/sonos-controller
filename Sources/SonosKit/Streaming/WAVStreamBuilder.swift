import Foundation
import AVFoundation

public enum StreamBitDepth: Int, CaseIterable, Sendable, Identifiable {
    case bit16 = 16
    case bit24 = 24

    public var id: Int { rawValue }
    public var label: String { "\(rawValue)-bit 48 kHz WAV" }
    public var bytesPerSample: Int { rawValue / 8 }
}

public enum WAVStreamBuilder {
    /// Generates a 44-byte RIFF/WAVE header configured for unbounded live PCM streaming.
    public static func makeStreamingHeader(
        sampleRate: UInt32 = 48_000,
        channels: UInt16 = 2,
        bitsPerSample: UInt16 = 16
    ) -> Data {
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        // Use a large streaming size (< 2 GiB) accepted by Sonos UPnP HTTP clients.
        let dataSize: UInt32 = 0x7FFF_F000
        let riffSize: UInt32 = dataSize &+ 36

        var data = Data(capacity: 44)
        data.append(contentsOf: "RIFF".utf8)
        data.appendLittleEndian(riffSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.appendLittleEndian(UInt32(16)) // PCM fmt chunk size
        data.appendLittleEndian(UInt16(1))  // PCM audio format
        data.appendLittleEndian(channels)
        data.appendLittleEndian(sampleRate)
        data.appendLittleEndian(byteRate)
        data.appendLittleEndian(blockAlign)
        data.appendLittleEndian(bitsPerSample)
        data.append(contentsOf: "data".utf8)
        data.appendLittleEndian(dataSize)
        return data
    }

    /// Encodes an interleaved Float32 stereo buffer (`AVAudioPCMBuffer`) into packed PCM bytes (16-bit or 24-bit LE) and returns RMS level [0, 1].
    public static func encodePCM(
        from buffer: AVAudioPCMBuffer,
        bitDepth: StreamBitDepth
    ) -> (data: Data, rmsLevel: Float) {
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return (Data(), 0) }
        let channels = Int(buffer.format.channelCount)

        var sumSquares: Double = 0
        var out = Data(capacity: frameCount * 2 * bitDepth.bytesPerSample)

        if buffer.format.isInterleaved, let floatPtr = buffer.floatChannelData?[0] {
            let totalSamples = frameCount * channels
            for frame in 0..<frameCount {
                let leftIdx = frame * channels
                let rightIdx = channels > 1 ? leftIdx + 1 : leftIdx
                let left = leftIdx < totalSamples ? floatPtr[leftIdx] : 0
                let right = rightIdx < totalSamples ? floatPtr[rightIdx] : left
                sumSquares += Double(left * left + right * right) * 0.5
                appendSample(left, bitDepth: bitDepth, to: &out)
                appendSample(right, bitDepth: bitDepth, to: &out)
            }
        } else if let channelData = buffer.floatChannelData {
            let leftPtr = channelData[0]
            let rightPtr = channels > 1 ? channelData[1] : channelData[0]
            for frame in 0..<frameCount {
                let left = leftPtr[frame]
                let right = rightPtr[frame]
                sumSquares += Double(left * left + right * right) * 0.5
                appendSample(left, bitDepth: bitDepth, to: &out)
                appendSample(right, bitDepth: bitDepth, to: &out)
            }
        }

        let rms = Float(sqrt(sumSquares / Double(frameCount)))
        let normalizedLevel = min(1.0, max(0.0, rms * 2.2))
        return (out, normalizedLevel)
    }

    private static func appendSample(_ sample: Float, bitDepth: StreamBitDepth, to data: inout Data) {
        let clamped = min(1.0, max(-1.0, sample))
        switch bitDepth {
        case .bit16:
            let scaled = Int16((clamped * Float(Int16.max)).rounded())
            data.appendLittleEndian(scaled)
        case .bit24:
            let max24: Float = 8_388_607.0
            let scaled = Int32((clamped * max24).rounded())
            let unsigned = UInt32(bitPattern: scaled)
            data.append(UInt8(unsigned & 0xFF))
            data.append(UInt8((unsigned >> 8) & 0xFF))
            data.append(UInt8((unsigned >> 16) & 0xFF))
        }
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { bytes in
            append(bytes.bindMemory(to: UInt8.self))
        }
    }
}

/// Thread-safe broadcast hub distributing live PCM chunks and silence keepalive frames to HTTP listeners.
public final class AudioBroadcastHub: @unchecked Sendable {
    private let lock = NSLock()
    private var subscribers: [UUID: @Sendable (Data) -> Void] = [:]
    private var lastAudioTimestamp = Date.distantPast
    private var silenceTimer: DispatchSourceTimer?
    private var bitDepth: StreamBitDepth = .bit16
    private var currentLevel: Float = 0

    public init() {}

    public func setBitDepth(_ depth: StreamBitDepth) {
        lock.lock()
        bitDepth = depth
        lock.unlock()
    }

    public func currentBitDepth() -> StreamBitDepth {
        lock.lock()
        defer { lock.unlock() }
        return bitDepth
    }

    public func level() -> Float {
        lock.lock()
        defer { lock.unlock() }
        return currentLevel
    }

    public func subscribe(_ handler: @escaping @Sendable (Data) -> Void) -> UUID {
        let id = UUID()
        lock.lock()
        subscribers[id] = handler
        lock.unlock()
        ensureSilenceTimer()
        return id
    }

    public func unsubscribe(_ id: UUID) {
        lock.lock()
        subscribers.removeValue(forKey: id)
        let empty = subscribers.isEmpty
        lock.unlock()
        if empty {
            stopSilenceTimer()
        }
    }

    public func broadcast(pcmData: Data, level: Float) {
        guard !pcmData.isEmpty else { return }
        lock.lock()
        lastAudioTimestamp = Date()
        currentLevel = level
        let active = Array(subscribers.values)
        lock.unlock()

        for send in active {
            send(pcmData)
        }
    }

    public func stopAll() {
        stopSilenceTimer()
        lock.lock()
        subscribers.removeAll()
        currentLevel = 0
        lock.unlock()
    }

    private func ensureSilenceTimer() {
        lock.lock()
        defer { lock.unlock() }
        guard silenceTimer == nil else { return }

        // 20 ms silence keepalive prevents Sonos HTTP input timeout when Mac audio pauses.
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInitiated))
        timer.schedule(deadline: .now() + 0.04, repeating: 0.02)
        timer.setEventHandler { [weak self] in
            self?.emitSilenceIfIdle()
        }
        timer.resume()
        silenceTimer = timer
    }

    private func stopSilenceTimer() {
        lock.lock()
        let timer = silenceTimer
        silenceTimer = nil
        lock.unlock()
        timer?.cancel()
    }

    private func emitSilenceIfIdle() {
        lock.lock()
        let idle = Date().timeIntervalSince(lastAudioTimestamp) > 0.045
        let active = Array(subscribers.values)
        let depth = bitDepth
        if idle {
            currentLevel *= 0.7
        }
        lock.unlock()

        guard idle, !active.isEmpty else { return }
        // 20ms at 48kHz stereo = 960 frames * 2 channels * bytesPerSample
        let byteCount = 960 * 2 * depth.bytesPerSample
        let silence = Data(repeating: 0, count: byteCount)
        for send in active {
            send(silence)
        }
    }
}

