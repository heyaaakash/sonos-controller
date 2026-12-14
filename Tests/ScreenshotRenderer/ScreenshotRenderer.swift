// Renders native SwiftUI screenshots using fictional sample room, audio, and track data.
import AppKit
import Foundation
import SwiftUI
import SonosKit

private enum PreviewError: Error {
    case renderFailed
}

@main
enum ScreenshotRenderer {
    @MainActor
    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        guard CommandLine.arguments.count >= 2 else {
            fputs("Usage: ScreenshotRenderer <output-dir>\n", stderr)
            exit(1)
        }
        let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let controller = makeSampleController()

        // 1. Menu Bar Popover (Dark & Light)
        try await render(
            view: MenuBarPopoverView(
                controller: controller,
                onOpenFullController: {},
                onQuit: {}
            ),
            size: CGSize(width: 356, height: 472),
            scheme: .dark,
            roundedBackdrop: true,
            outputURL: outputDir.appendingPathComponent("menubar-dark.png")
        )

        try await render(
            view: MenuBarPopoverView(
                controller: controller,
                onOpenFullController: {},
                onQuit: {}
            ),
            size: CGSize(width: 356, height: 472),
            scheme: .light,
            roundedBackdrop: true,
            outputURL: outputDir.appendingPathComponent("menubar-light.png")
        )

        // 2. Full Controller Views (Now Playing Dark & Light, Rooms, Mac Audio, Sound & EQ, Browse)
        let fullSize = CGSize(width: 980, height: 660)
        try await render(
            view: FullControllerView(controller: controller, initialSection: .nowPlaying)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)),
            size: fullSize,
            scheme: .dark,
            outputURL: outputDir.appendingPathComponent("full-nowplaying-dark.png")
        )

        try await render(
            view: FullControllerView(controller: controller, initialSection: .nowPlaying)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)),
            size: fullSize,
            scheme: .light,
            outputURL: outputDir.appendingPathComponent("full-nowplaying-light.png")
        )

        try await render(
            view: FullControllerView(controller: controller, initialSection: .rooms)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)),
            size: fullSize,
            scheme: .dark,
            outputURL: outputDir.appendingPathComponent("full-rooms-dark.png")
        )

        try await render(
            view: FullControllerView(controller: controller, initialSection: .macAudio)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)),
            size: fullSize,
            scheme: .dark,
            outputURL: outputDir.appendingPathComponent("full-macaudio-dark.png")
        )

        try await render(
            view: FullControllerView(controller: controller, initialSection: .eq)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)),
            size: fullSize,
            scheme: .dark,
            outputURL: outputDir.appendingPathComponent("full-eq-dark.png")
        )

        try await render(
            view: FullControllerView(controller: controller, initialSection: .browse)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)),
            size: fullSize,
            scheme: .dark,
            outputURL: outputDir.appendingPathComponent("full-browse-dark.png")
        )
    }

    @MainActor
    private static func makeSampleController() -> SonosController {
        let controller = SonosController(isolatedPreview: true)

        let livingRoom = SonosSpeaker(
            uuid: "RINCON_SAMPLE_LIVING",
            ip: "192.0.2.21",
            roomName: "Living Room",
            modelName: "Sonos Beam",
            modelNumber: "S31",
            displayName: "Beam (Gen 2)",
            softwareVersion: "81.1-58074",
            swGen: 2,
            isCoordinator: true,
            coordinatorUUID: "RINCON_SAMPLE_LIVING",
            groupID: "RINCON_SAMPLE_LIVING:1",
            hasSubBonded: true,
            hasSurroundsBonded: true,
            isSoundbar: true
        )
        let kitchen = SonosSpeaker(
            uuid: "RINCON_SAMPLE_KITCHEN",
            ip: "192.0.2.22",
            roomName: "Kitchen",
            modelName: "Sonos Era 100",
            modelNumber: "S39",
            displayName: "Era 100",
            softwareVersion: "81.1-58074",
            swGen: 2,
            isCoordinator: false,
            coordinatorUUID: "RINCON_SAMPLE_LIVING",
            groupID: "RINCON_SAMPLE_LIVING:1"
        )
        let study = SonosSpeaker(
            uuid: "RINCON_SAMPLE_STUDY",
            ip: "192.0.2.23",
            roomName: "Study",
            modelName: "Sonos Five",
            modelNumber: "S27",
            displayName: "Five",
            softwareVersion: "81.1-58074",
            swGen: 2,
            isCoordinator: true,
            coordinatorUUID: "RINCON_SAMPLE_STUDY",
            groupID: "RINCON_SAMPLE_STUDY:1",
            supportsLineIn: true
        )

        let mainGroup = SonosGroup(
            groupID: "RINCON_SAMPLE_LIVING:1",
            coordinatorUUID: livingRoom.uuid,
            members: [livingRoom, kitchen]
        )
        let studyGroup = SonosGroup(
            groupID: "RINCON_SAMPLE_STUDY:1",
            coordinatorUUID: study.uuid,
            members: [study]
        )

        controller.speakers = [livingRoom, kitchen, study]
        controller.groups = [mainGroup, studyGroup]
        controller.selectedGroupID = mainGroup.id
        controller.selectedSpeakerUUID = livingRoom.uuid

        var playback = GroupPlaybackState()
        playback.transportState = .playing
        playback.playMode = .normal
        playback.groupVolume = 38
        playback.queueCount = 4
        controller.groupStates[mainGroup.id] = playback

        var studyPlayback = GroupPlaybackState()
        studyPlayback.transportState = .pausedPlayback
        studyPlayback.groupVolume = 24
        controller.groupStates[studyGroup.id] = studyPlayback

        var livingAudio = SpeakerAudioState()
        livingAudio.volume = 42
        livingAudio.bass = 2
        livingAudio.treble = 1
        livingAudio.loudness = true
        livingAudio.nightMode = false
        livingAudio.dialogLevel = true
        livingAudio.subEnabled = true
        livingAudio.subGain = 3
        livingAudio.surroundEnabled = true
        livingAudio.surroundLevel = 2
        livingAudio.musicSurroundLevel = 4
        livingAudio.roomCalibrationEnabled = true
        controller.speakerAudioStates[livingRoom.uuid] = livingAudio

        var kitchenAudio = SpeakerAudioState()
        kitchenAudio.volume = 34
        controller.speakerAudioStates[kitchen.uuid] = kitchenAudio

        var studyAudio = SpeakerAudioState()
        studyAudio.volume = 24
        studyAudio.lineInLevel = 4
        controller.speakerAudioStates[study.uuid] = studyAudio

        controller.isStreamingMacAudio = true
        controller.streamTargetGroupID = mainGroup.id
        controller.streamBitDepth = .bit24
        controller.muteMacSpeakersWhileStreaming = true
        controller.audioLevel = 0.64
        controller.connectedStreamClients = 1
        controller.streamURLDisplay = "http://192.0.2.10:14080/stream.wav"
        controller.runningAudioApps = [
            RunningAudioApp(pid: 101, name: "Music", bundleIdentifier: "com.apple.Music"),
            RunningAudioApp(pid: 102, name: "Spotify", bundleIdentifier: "com.spotify.client"),
            RunningAudioApp(pid: 103, name: "Safari", bundleIdentifier: "com.apple.Safari"),
            RunningAudioApp(pid: 104, name: "Brave Browser", bundleIdentifier: "com.brave.Browser")
        ]

        controller.macNowPlaying = MacNowPlayingMetadata(
            title: "Midnight Resonance",
            artist: "Sundown Trio",
            album: "Harbor Sessions",
            sourceApp: "Music",
            durationSeconds: 248,
            elapsedSeconds: 94,
            artworkData: makeSampleArtwork(
                top: NSColor(calibratedRed: 0.10, green: 0.18, blue: 0.38, alpha: 1),
                bottom: NSColor(calibratedRed: 0.86, green: 0.44, blue: 0.32, alpha: 1)
            ),
            isPlaying: true
        )

        controller.savedScenes = [
            SonosScene(name: "Evening Jazz", icon: "sparkles", coordinatorUUID: livingRoom.uuid, memberUUIDs: [livingRoom.uuid, kitchen.uuid], speakerVolumes: [livingRoom.uuid: 38, kitchen.uuid: 30]),
            SonosScene(name: "Movie Night", icon: "film", coordinatorUUID: livingRoom.uuid, memberUUIDs: [livingRoom.uuid], speakerVolumes: [livingRoom.uuid: 45], nightMode: true, dialogLevel: true),
            SonosScene(name: "Morning News", icon: "sun.max", coordinatorUUID: kitchen.uuid, memberUUIDs: [kitchen.uuid], speakerVolumes: [kitchen.uuid: 28])
        ]

        controller.queueItems = [
            ContentItem(id: "Q:0/1", parentID: "Q:0", title: "Midnight Resonance", artist: "Sundown Trio", album: "Harbor Sessions", uri: "sample://1"),
            ContentItem(id: "Q:0/2", parentID: "Q:0", title: "Glass Coast", artist: "Mellow Coast", album: "Driftwood", uri: "sample://2"),
            ContentItem(id: "Q:0/3", parentID: "Q:0", title: "Rain on Cedar", artist: "Quiet Company", album: "Timberline", uri: "sample://3"),
            ContentItem(id: "Q:0/4", parentID: "Q:0", title: "Low Tide Echo", artist: "Open Skies", album: "Breakwater", uri: "sample://4")
        ]

        controller.browseItems = [
            ContentItem(id: "FV:2/1", parentID: "FV:2", title: "Evening Jazz Mix", artist: "Sonos Playlist", uri: "sample://fav1", isContainer: true),
            ContentItem(id: "FV:2/2", parentID: "FV:2", title: "Harbor Acoustic Radio", artist: "Internet Radio", uri: "x-rincon-mp3radio://example.invalid/stream"),
            ContentItem(id: "FV:2/3", parentID: "FV:2", title: "Late Night Focus", artist: "Saved Queue", uri: "sample://fav3", isContainer: true),
            ContentItem(id: "FV:2/4", parentID: "FV:2", title: "Ambient Vinyl Lounge", artist: "Internet Radio", uri: "x-rincon-mp3radio://example.invalid/ambient")
        ]

        controller.customRadioStations = [
            CustomRadioStation(name: "Ambient FM", url: "https://example.invalid/ambient.mp3"),
            CustomRadioStation(name: "Chillout Wave", url: "https://example.invalid/chill.aac")
        ]

        return controller
    }

    private static func makeSampleArtwork(top: NSColor, bottom: NSColor) -> Data {
        let size = NSSize(width: 512, height: 512)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 512,
            pixelsHigh: 512,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let rect = NSRect(origin: .zero, size: size)
        NSGradient(colors: [top, bottom])?.draw(in: rect, angle: -45)

        for idx in 0..<4 {
            let inset = CGFloat(56 + idx * 42)
            let oval = NSBezierPath(ovalIn: rect.insetBy(dx: inset, dy: inset))
            oval.lineWidth = 3
            NSColor.white.withAlphaComponent(0.18).setStroke()
            oval.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }

    @MainActor
    private static func render<V: View>(
        view: V,
        size: CGSize,
        scheme: ColorScheme,
        roundedBackdrop: Bool = false,
        outputURL: URL
    ) async throws {
        let styled = view
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, scheme)
            .environment(\.displayScale, 2)

        let host = NSHostingController(rootView: styled)
        host.sizingOptions = []

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)

        if roundedBackdrop {
            let vev = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
            vev.material = .popover
            vev.blendingMode = .withinWindow
            vev.state = .active
            vev.wantsLayer = true
            vev.layer?.cornerRadius = 16
            vev.layer?.masksToBounds = true
            vev.layer?.borderWidth = 0.75
            vev.layer?.borderColor = (scheme == .dark ? NSColor.white : NSColor.black).withAlphaComponent(0.14).cgColor
            vev.layer?.backgroundColor = (scheme == .dark
                ? NSColor(calibratedWhite: 0.14, alpha: 0.96)
                : NSColor(calibratedWhite: 0.96, alpha: 0.98)).cgColor

            host.view.frame = NSRect(origin: .zero, size: size)
            host.view.autoresizingMask = [.width, .height]
            vev.addSubview(host.view)
            window.contentView = vev
            vev.layoutSubtreeIfNeeded()
        } else {
            window.contentViewController = host
            host.view.frame = NSRect(origin: .zero, size: size)
            host.view.layoutSubtreeIfNeeded()
        }

        let targetView = window.contentView ?? host.view
        try await Task.sleep(for: .milliseconds(250))

        guard let bitmap = targetView.bitmapImageRepForCachingDisplay(in: targetView.bounds) else {
            throw PreviewError.renderFailed
        }
        targetView.cacheDisplay(in: targetView.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw PreviewError.renderFailed
        }
        try png.write(to: outputURL)
        print("Rendered \(outputURL.lastPathComponent): \(bitmap.pixelsWide) x \(bitmap.pixelsHigh)")
        window.close()
    }
}
