import Foundation
import MediaPlayer
import AppKit

public enum MediaTransportCommand: Sendable {
    case playPause
    case nextTrack
    case previousTrack
}

/// Publishes active Sonos playback to macOS Control Center / Now Playing and handles transport commands.
@MainActor
public final class NowPlayingBridge {
    private var handlersConfigured = false
    private var onCommand: ((MediaTransportCommand) -> Void)?

    public init() {}

    public func configure(onCommand: @escaping (MediaTransportCommand) -> Void) {
        self.onCommand = onCommand
        guard !handlersConfigured else { return }
        handlersConfigured = true

        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onCommand?(.playPause) }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onCommand?(.playPause) }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onCommand?(.playPause) }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onCommand?(.nextTrack) }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onCommand?(.previousTrack) }
            return .success
        }
    }

    public func update(
        roomName: String,
        playback: GroupPlaybackState,
        isStreamingMacAudio: Bool
    ) {
        // Never overwrite macOS Now Playing while streaming Mac audio,
        // otherwise our own app clobbers Spotify/Music/Browser metadata.
        if isStreamingMacAudio {
            clear()
            return
        }

        let title = playback.position.metadata.title.isEmpty ? "Sonos (\(roomName))" : playback.position.metadata.title
        let artist = playback.position.metadata.artist
        let album = playback.position.metadata.album

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: album,
            MPNowPlayingInfoPropertyPlaybackRate: playback.transportState == .playing ? 1.0 : 0.0
        ]

        if playback.position.durationSeconds > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = Double(playback.position.durationSeconds)
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(playback.position.elapsedSeconds)
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = playback.transportState == .playing ? .playing : .paused
    }

    public func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}
