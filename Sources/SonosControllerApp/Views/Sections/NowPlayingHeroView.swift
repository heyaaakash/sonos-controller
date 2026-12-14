import SwiftUI
import SonosKit

struct NowPlayingHeroView: View {
    @Bindable var controller: SonosController
    @State private var isSeeking = false
    @State private var seekValue: Double = 0

    var body: some View {
        let playback = controller.selectedPlayback
        let display = controller.activeDisplayMetadata

        ZStack {
            // Subtle Apple Music-style ambient background
            LinearGradient(
                colors: [
                    display.isMacLive ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.04),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    if controller.groups.isEmpty {
                        ContentUnavailableView(
                            "No Active Sonos Room",
                            systemImage: "hifispeaker.slash",
                            description: Text("Select or discover a Sonos room in Rooms & Scenes to begin playback.")
                        )
                        .padding(.top, 60)
                    } else {
                        // Artwork Hero
                        SonosArtworkView(
                            macArtworkData: display.macArtworkData,
                            sonosArtURL: display.sonosArtURL,
                            isMacLive: display.isMacLive,
                            cornerRadius: 20,
                            placeholderIconSize: 70
                        )
                        .frame(width: 220, height: 220)
                        .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
                        .padding(.top, 18)

                        // Title & Metadata
                        VStack(spacing: 4) {
                            Text(display.title.isEmpty ? "Nothing Playing" : display.title)
                                .font(.title2.bold())
                                .lineLimit(2)
                                .multilineTextAlignment(.center)

                            if !display.artist.isEmpty {
                                Text(display.artist)
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                            }
                            if !display.album.isEmpty {
                                Text(display.album)
                                    .font(.callout)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.horizontal, 24)

                        if display.isMacLive {
                            AppleModuleCard(padding: 14) {
                                VStack(spacing: 10) {
                                    HStack {
                                        Label("Live Mac Audio Stream", systemImage: "dot.radiowaves.left.and.right")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.green)
                                        Spacer()
                                        Text("\(controller.streamBitDepth.label) • \(controller.connectedStreamClients) listener")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    AudioLevelBar(level: controller.audioLevel)
                                        .frame(height: 8)
                                }
                            }
                            .frame(maxWidth: 460)
                        }

                        if display.durationSeconds > 0 {
                            VStack(spacing: 6) {
                                Slider(
                                    value: Binding(
                                        get: { isSeeking ? seekValue : Double(display.elapsedSeconds) },
                                        set: { v in
                                            isSeeking = true
                                            seekValue = v
                                        }
                                    ),
                                    in: 0...Double(max(1, display.durationSeconds)),
                                    onEditingChanged: { editing in
                                        if !editing {
                                            let target = Int(seekValue)
                                            isSeeking = false
                                            if !display.isMacLive {
                                                Task { await controller.seek(toSeconds: target) }
                                            }
                                        }
                                    }
                                )
                                .disabled(display.isMacLive)

                                HStack {
                                    Text(formatTime(isSeeking ? Int(seekValue) : display.elapsedSeconds))
                                    Spacer()
                                    Text(formatTime(display.durationSeconds))
                                }
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: 460)
                        }

                        // Transport Controls
                        HStack(spacing: 28) {
                            Button { Task { await controller.toggleShuffle() } } label: {
                                Image(systemName: "shuffle")
                                    .font(.title3)
                                    .foregroundStyle(playback.playMode.isShuffled ? Color.accentColor : Color.secondary)
                            }
                            .buttonStyle(.plain)

                            Button { Task { await controller.previousTrack() } } label: {
                                Image(systemName: "backward.fill")
                                    .font(.title2)
                            }
                            .buttonStyle(.plain)

                            Button { Task { await controller.togglePlayPause() } } label: {
                                Image(systemName: playback.transportState == .playing ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 52))
                            }
                            .buttonStyle(.plain)

                            Button { Task { await controller.nextTrack() } } label: {
                                Image(systemName: "forward.fill")
                                    .font(.title2)
                            }
                            .buttonStyle(.plain)

                            Button { Task { await controller.cycleRepeatMode() } } label: {
                                Image(systemName: playback.playMode.repeatMode == .one ? "repeat.1" : "repeat")
                                    .font(.title3)
                                    .foregroundStyle(playback.playMode.repeatMode == .off ? Color.secondary : Color.accentColor)
                            }
                            .buttonStyle(.plain)
                        }

                        // Volume Module
                        AppleModuleCard {
                            ControlCenterVolumeSlider(
                                value: playback.groupVolume,
                                isMuted: playback.groupMuted,
                                height: 24,
                                onMuteToggle: {
                                    Task { await controller.setGroupMute(!playback.groupMuted) }
                                },
                                onEditingChanged: { dragging in
                                    controller.isAdjustingVolume = dragging
                                },
                                onChange: { v in
                                    Task { await controller.setGroupVolume(v) }
                                }
                            )
                        }
                        .frame(maxWidth: 460)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(24)
            }
        }
    }

    private var heroPlaceholder: some View {
        ZStack {
            Color.primary.opacity(0.08)
            Image(systemName: "music.note")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
        }
    }

    private func formatTime(_ totalSeconds: Int) -> String {
        let m = totalSeconds / 60
        let s = totalSeconds % 60
        return String(format: "%d:%02d", m, s)
    }
}

