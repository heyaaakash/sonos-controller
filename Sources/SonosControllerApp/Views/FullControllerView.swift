import SwiftUI
import AppKit
import SonosKit

enum SidebarSection: String, CaseIterable, Identifiable {
    case nowPlaying = "Now Playing"
    case queue = "Queue"
    case browse = "Browse & Files"
    case macAudio = "Mac Audio"
    case rooms = "Rooms & Scenes"
    case eq = "Sound & EQ"
    case alarms = "Alarms & Timer"
    case settings = "Device & Diagnostics"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .nowPlaying: return "play.square.stack"
        case .queue: return "list.number"
        case .browse: return "music.note.list"
        case .macAudio: return "dot.radiowaves.left.and.right"
        case .rooms: return "hifispeaker.2"
        case .eq: return "slider.horizontal.3"
        case .alarms: return "alarm"
        case .settings: return "gearshape.2"
        }
    }

    static var playbackSections: [SidebarSection] { [.nowPlaying, .queue, .browse, .macAudio] }
    static var systemSections: [SidebarSection] { [.rooms, .eq, .alarms, .settings] }
}

struct FullControllerView: View {
    @Bindable var controller: SonosController
    @State private var selection: SidebarSection
    @State private var manualIP = ""
    @State private var isSeeking = false
    @State private var seekValue: Double = 0
    @State private var keyMonitor: Any?

    init(controller: SonosController, initialSection: SidebarSection = .nowPlaying) {
        self.controller = controller
        self._selection = State(initialValue: initialSection)
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("SonosController")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 14)

                VStack(alignment: .leading, spacing: 2) {
                    Text("PLAYBACK")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)

                    ForEach(SidebarSection.playbackSections) { section in
                        sidebarButton(section)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("SYSTEM")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)

                    ForEach(SidebarSection.systemSections) { section in
                        sidebarButton(section)
                    }
                }

                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(width: 215)
            .frame(maxHeight: .infinity)
            .background(Color.primary.opacity(0.035))

            Divider()

            VStack(spacing: 0) {
                if let error = controller.lastError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(error).font(.callout)
                        Spacer()
                        Button("Dismiss") { controller.lastError = nil }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.orange.opacity(0.14))
                }

                Group {
                    switch selection {
                    case .nowPlaying:
                        NowPlayingHeroView(controller: controller)
                    case .queue:
                        QueueView(controller: controller)
                    case .browse:
                        BrowseView(controller: controller)
                    case .macAudio:
                        MacAudioStreamView(controller: controller)
                    case .rooms:
                        RoomsGroupingView(controller: controller, manualIP: $manualIP)
                    case .eq:
                        SoundEQView(controller: controller)
                    case .alarms:
                        AlarmsView(controller: controller)
                    case .settings:
                        DeviceDiagnosticsView(controller: controller, manualIP: $manualIP)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                bottomTransportBar
            }
        }
        .toolbar {
            ToolbarItemGroup {
                if !controller.groups.isEmpty {
                    Picker("Active Room", selection: Binding(
                        get: { controller.selectedGroupID ?? controller.groups.first?.id ?? "" },
                        set: { id in
                            controller.selectedGroupID = id
                            controller.selectedSpeakerUUID = controller.groups.first(where: { $0.id == id })?.coordinatorUUID
                            Task { await controller.refreshSelectedGroupDetails() }
                        }
                    )) {
                        ForEach(controller.groups) { group in
                            Text(group.displayName).tag(group.id)
                        }
                    }
                }

                Button {
                    Task { await controller.toggleMacAudioStream() }
                } label: {
                    Label(
                        controller.isStreamingMacAudio ? "Stop Mac Audio" : "Stream Mac Audio",
                        systemImage: controller.isStreamingMacAudio ? "stop.fill" : "dot.radiowaves.left.and.right"
                    )
                }
                .tint(controller.isStreamingMacAudio ? .red : .accentColor)

                Button {
                    Task { await controller.refreshDiscovery() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
        }
        .onAppear { installKeyboardShortcuts() }
        .onDisappear { removeKeyboardShortcuts() }
    }

    private func sidebarButton(_ section: SidebarSection) -> some View {
        let isSelected = (selection == section)
        return Button {
            selection = section
        } label: {
            HStack(spacing: 8) {
                Image(systemName: section.icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                    .frame(width: 18)
                Text(section.rawValue)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer()
                if section == .macAudio && controller.isStreamingMacAudio {
                    Circle()
                        .fill(isSelected ? Color.white : Color.green)
                        .frame(width: 7, height: 7)
                } else if section == .queue && !controller.queueItems.isEmpty {
                    Text("\(controller.queueItems.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                } else if section == .rooms && !controller.visibleSpeakers.isEmpty {
                    Text("\(controller.visibleSpeakers.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.clear)
            )
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Apple Music Style Bottom Bar

    private var bottomTransportBar: some View {
        let playback = controller.selectedPlayback
        let display = controller.activeDisplayMetadata

        return VStack(spacing: 6) {
            if display.durationSeconds > 0 {
                HStack(spacing: 8) {
                    Text(formatTime(isSeeking ? Int(seekValue) : display.elapsedSeconds))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)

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
                    .controlSize(.mini)
                    .disabled(display.isMacLive)

                    Text(formatTime(display.durationSeconds))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .leading)
                }
            }

            HStack(spacing: 14) {
                HStack(spacing: 10) {
                    SonosArtworkView(
                        macArtworkData: display.macArtworkData,
                        sonosArtURL: display.sonosArtURL,
                        isMacLive: display.isMacLive,
                        cornerRadius: 8,
                        placeholderIconSize: 16
                    )
                    .frame(width: 42, height: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(display.title.isEmpty ? "No Media Selected" : display.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(display.artist.isEmpty ? (controller.selectedGroup?.displayName ?? "Sonos") : display.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(width: 230, alignment: .leading)

                Spacer()

                HStack(spacing: 14) {
                    Button { Task { await controller.toggleShuffle() } } label: {
                        Image(systemName: "shuffle")
                            .foregroundStyle(playback.playMode.isShuffled ? Color.accentColor : Color.secondary)
                    }.buttonStyle(.borderless)

                    Button { Task { await controller.previousTrack() } } label: {
                        Image(systemName: "backward.fill")
                    }.buttonStyle(.borderless)

                    Button { Task { await controller.togglePlayPause() } } label: {
                        Image(systemName: playback.transportState == .playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.title)
                    }.buttonStyle(.borderless)

                    Button { Task { await controller.nextTrack() } } label: {
                        Image(systemName: "forward.fill")
                    }.buttonStyle(.borderless)

                    Button { Task { await controller.cycleRepeatMode() } } label: {
                        Image(systemName: playback.playMode.repeatMode == .one ? "repeat.1" : "repeat")
                            .foregroundStyle(playback.playMode.repeatMode == .off ? Color.secondary : Color.accentColor)
                    }.buttonStyle(.borderless)

                    Button { Task { await controller.setCrossfade(!playback.crossfade) } } label: {
                        Image(systemName: "waveform.path.ecg")
                            .foregroundStyle(playback.crossfade ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Crossfade")
                }

                Spacer()

                Menu {
                    Button("Sleep in 15 min") { Task { await controller.setSleepTimer(minutes: 15) } }
                    Button("Sleep in 30 min") { Task { await controller.setSleepTimer(minutes: 30) } }
                    Button("Sleep in 60 min") { Task { await controller.setSleepTimer(minutes: 60) } }
                    Divider()
                    Button("Turn Off Sleep Timer") { Task { await controller.setSleepTimer(minutes: nil) } }
                } label: {
                    Image(systemName: "moon.zzz")
                        .foregroundStyle(
                            playback.sleepTimerRemaining.isEmpty || playback.sleepTimerRemaining == "NOT_IMPLEMENTED"
                                ? Color.secondary
                                : Color.accentColor
                        )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Sleep Timer")

                ControlCenterVolumeSlider(
                    value: playback.groupVolume,
                    isMuted: playback.groupMuted,
                    height: 20,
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
                .frame(width: 195)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var miniArtPlaceholder: some View {
        ZStack {
            Color.primary.opacity(0.08)
            Image(systemName: "music.note")
                .foregroundStyle(.secondary)
        }
    }

    private func formatTime(_ totalSeconds: Int) -> String {
        let m = totalSeconds / 60
        let s = totalSeconds % 60
        return String(format: "%d:%02d", m, s)
    }

    // MARK: - Keyboard Shortcuts

    private func installKeyboardShortcuts() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Only handle shortcuts when our main window is active and user is not typing in a text field.
            guard NSApp.keyWindow?.title == "Sonos Controller",
                  !(NSApp.keyWindow?.firstResponder is NSTextView) else {
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            if event.keyCode == 49 && flags.isEmpty { // Space
                Task { await controller.togglePlayPause() }
                return nil
            }
            if flags == .command {
                switch event.keyCode {
                case 123: // Cmd+Left
                    Task { await controller.previousTrack() }
                    return nil
                case 124: // Cmd+Right
                    Task { await controller.nextTrack() }
                    return nil
                case 126: // Cmd+Up
                    let next = min(100, controller.selectedPlayback.groupVolume + 4)
                    Task { await controller.setGroupVolume(next, immediate: true) }
                    return nil
                case 125: // Cmd+Down
                    let next = max(0, controller.selectedPlayback.groupVolume - 4)
                    Task { await controller.setGroupVolume(next, immediate: true) }
                    return nil
                default:
                    if let chars = event.charactersIgnoringModifiers,
                       let idx = Int(chars), idx >= 1, idx <= SidebarSection.allCases.count {
                        selection = SidebarSection.allCases[idx - 1]
                        return nil
                    }
                }
            }
            return event
        }
    }

    private func removeKeyboardShortcuts() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}
