import SwiftUI
import SonosKit

struct MenuBarPopoverView: View {
    @Bindable var controller: SonosController
    let onOpenFullController: () -> Void
    let onQuit: () -> Void

    private enum Drawer: Equatable {
        case rooms
        case eq
        case sleep
    }

    @State private var activeDrawer: Drawer?
    @State private var manualIP = ""
    @State private var showPerSpeakerVolumes = false
    @State private var isSeeking = false
    @State private var seekValue: Double = 0

    var body: some View {
        VStack(spacing: 10) {
            headerBar

            if let err = controller.lastError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.caption)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        controller.lastError = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if controller.groups.isEmpty {
                emptyDiscoveryCard
            } else {
                macAudioStreamCard
                nowPlayingCard
                volumeCard
                controlDrawerStrip
                if let drawer = activeDrawer {
                    drawerContent(drawer)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

            Divider()
                .opacity(0.4)
                .padding(.top, 2)

            footerBar
        }
        .padding(14)
        .frame(width: 356)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            if !controller.groups.isEmpty {
                Menu {
                    ForEach(controller.groups) { group in
                        Button {
                            controller.selectedGroupID = group.id
                            controller.selectedSpeakerUUID = group.coordinatorUUID
                            Task { await controller.refreshSelectedGroupDetails() }
                        } label: {
                            HStack {
                                Text(group.displayName)
                                if group.id == controller.selectedGroup?.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "hifispeaker.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(controller.selectedGroup?.displayName ?? "Select Room")
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.08), in: Capsule(style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "hifispeaker.fill")
                        .foregroundStyle(Color.accentColor)
                    Text("Sonos Controller")
                        .font(.system(size: 13, weight: .semibold))
                }
            }

            Spacer()

            CircleIconButton(
                systemName: "arrow.clockwise",
                helpText: "Refresh Speakers"
            ) {
                Task { await controller.refreshDiscovery() }
            }
            .opacity(controller.isDiscovering ? 0.5 : 1.0)

            CircleIconButton(
                systemName: "macwindow",
                helpText: "Open Full Controller"
            ) {
                onOpenFullController()
            }
        }
    }

    // MARK: - Mac Audio Stream Module

    private var macAudioStreamCard: some View {
        AppleModuleCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(controller.isStreamingMacAudio ? Color.green.opacity(0.20) : Color.accentColor.opacity(0.16))
                            .frame(width: 34, height: 34)
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(controller.isStreamingMacAudio ? Color.green : Color.accentColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(controller.isStreamingMacAudio ? "Mac Audio Live" : "Play Mac Audio on Sonos")
                            .font(.system(size: 13, weight: .semibold))
                        Text(
                            controller.isStreamingMacAudio
                            ? "\(controller.streamBitDepth.label) • \(controller.connectedStreamClients) listener"
                            : "Stream all Mac sound over local Wi-Fi"
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        Task { await controller.toggleMacAudioStream() }
                    } label: {
                        Text(controller.isStreamingMacAudio ? "Stop" : "Stream")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(controller.isStreamingMacAudio ? Color.red : Color.accentColor)
                            )
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }

                if controller.isStreamingMacAudio {
                    AudioLevelBar(level: controller.audioLevel)
                        .frame(height: 5)
                }

                HStack(spacing: 10) {
                    Toggle("Mute Mac", isOn: Binding(
                        get: { controller.muteMacSpeakersWhileStreaming },
                        set: { val in Task { await controller.setMuteMacSpeakers(val) } }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))

                    Spacer()

                    Picker("", selection: Binding(
                        get: { controller.streamBitDepth },
                        set: { val in Task { await controller.setStreamBitDepth(val) } }
                    )) {
                        Text("16-bit").tag(StreamBitDepth.bit16)
                        Text("24-bit").tag(StreamBitDepth.bit24)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                    .frame(width: 112)
                }
            }
        }
    }

    // MARK: - Now Playing Module

    private var nowPlayingCard: some View {
        let playback = controller.selectedPlayback
        let display = controller.activeDisplayMetadata

        return AppleModuleCard {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    SonosArtworkView(
                        macArtworkData: display.macArtworkData,
                        sonosArtURL: display.sonosArtURL,
                        isMacLive: display.isMacLive,
                        cornerRadius: 10,
                        placeholderIconSize: 20
                    )
                    .frame(width: 54, height: 54)
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(display.title.isEmpty ? "Not Playing" : display.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                        if !display.artist.isEmpty {
                            Text(display.artist)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if !display.album.isEmpty {
                            Text(display.album)
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }

                if display.durationSeconds > 0 {
                    VStack(spacing: 3) {
                        Slider(
                            value: Binding(
                                get: { isSeeking ? seekValue : Double(display.elapsedSeconds) },
                                set: { val in
                                    isSeeking = true
                                    seekValue = val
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

                        HStack {
                            Text(formatTime(isSeeking ? Int(seekValue) : display.elapsedSeconds))
                            Spacer()
                            Text(formatTime(display.durationSeconds))
                        }
                        .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 18) {
                    transportButton("shuffle", active: playback.playMode.isShuffled, size: 13) {
                        Task { await controller.toggleShuffle() }
                    }
                    transportButton("backward.fill", size: 15) {
                        Task { await controller.previousTrack() }
                    }

                    Button {
                        Task { await controller.togglePlayPause() }
                    } label: {
                        Image(systemName: playback.transportState == .playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .background(Color.primary.opacity(0.11), in: Circle())
                    }
                    .buttonStyle(.plain)

                    transportButton("forward.fill", size: 15) {
                        Task { await controller.nextTrack() }
                    }
                    transportButton(
                        playback.playMode.repeatMode == .one ? "repeat.1" : "repeat",
                        active: playback.playMode.repeatMode != .off,
                        size: 13
                    ) {
                        Task { await controller.cycleRepeatMode() }
                    }
                    transportButton("waveform.path.ecg", active: playback.crossfade, size: 13, help: "Crossfade") {
                        Task { await controller.setCrossfade(!playback.crossfade) }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var macAudioArtwork: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.22, blue: 0.45), Color(red: 0.24, green: 0.48, blue: 0.88)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "hifispeaker.2.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))
        }
    }

    private var placeholderArt: some View {
        ZStack {
            Color.primary.opacity(0.08)
            Image(systemName: "music.note")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func transportButton(
        _ symbol: String,
        active: Bool = false,
        size: CGFloat = 14,
        help: String = "",
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(active ? Color.accentColor : Color.primary.opacity(0.85))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Volume Module

    private var volumeCard: some View {
        let playback = controller.selectedPlayback
        let members = controller.selectedGroup?.visibleMembers ?? []

        return AppleModuleCard {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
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
                        onChange: { newVal in
                            Task { await controller.setGroupVolume(newVal) }
                        }
                    )

                    if members.count > 1 {
                        CircleIconButton(
                            systemName: showPerSpeakerVolumes ? "chevron.up" : "chevron.down",
                            size: 24,
                            helpText: "Per-Speaker Volume"
                        ) {
                            withAnimation(.snappy(duration: 0.2)) {
                                showPerSpeakerVolumes.toggle()
                            }
                        }
                    }
                }

                if showPerSpeakerVolumes && members.count > 1 {
                    Divider().opacity(0.35)
                    ForEach(members) { member in
                        let st = controller.audioState(for: member)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(member.roomName)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            ControlCenterVolumeSlider(
                                value: st.volume,
                                isMuted: st.isMuted,
                                height: 18,
                                onMuteToggle: {
                                    Task { await controller.setSpeakerMute(member, muted: !st.isMuted) }
                                },
                                onEditingChanged: { dragging in
                                    controller.isAdjustingVolume = dragging
                                },
                                onChange: { newVal in
                                    Task { await controller.setSpeakerVolume(member, volume: newVal) }
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Drawers (Rooms, EQ, Sleep)

    private var controlDrawerStrip: some View {
        let sleepActive = !controller.selectedPlayback.sleepTimerRemaining.isEmpty
            && controller.selectedPlayback.sleepTimerRemaining != "NOT_IMPLEMENTED"

        return HStack(spacing: 8) {
            drawerPill(
                title: controller.visibleSpeakers.count > 1 ? "Rooms (\(controller.visibleSpeakers.count))" : "Rooms",
                icon: "hifispeaker.2",
                drawer: .rooms
            )
            drawerPill(
                title: "Sound & EQ",
                icon: "slider.horizontal.3",
                drawer: .eq
            )
            drawerPill(
                title: sleepActive ? controller.selectedPlayback.sleepTimerRemaining : "Sleep",
                icon: "moon.zzz",
                drawer: .sleep,
                highlighted: sleepActive
            )
        }
    }

    private func drawerPill(
        title: String,
        icon: String,
        drawer: Drawer,
        highlighted: Bool = false
    ) -> some View {
        let selected = activeDrawer == drawer
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                activeDrawer = selected ? nil : drawer
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Color.accentColor : (highlighted ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07)))
            )
            .foregroundStyle(selected ? .white : (highlighted ? Color.accentColor : Color.primary))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func drawerContent(_ drawer: Drawer) -> some View {
        AppleModuleCard(padding: 10) {
            switch drawer {
            case .rooms:
                if let activeGroup = controller.selectedGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Group Speakers with \(activeGroup.coordinator?.roomName ?? "Room")")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if controller.visibleSpeakers.count > 1 {
                                Button("All") { Task { await controller.groupAllWithSelected() } }
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                                Button("Split") { Task { await controller.ungroupAll() } }
                                    .buttonStyle(.borderless)
                                    .font(.caption)
                            }
                        }

                        ForEach(controller.visibleSpeakers) { spk in
                            let inGroup = activeGroup.members.contains(where: { $0.uuid == spk.uuid })
                            Button {
                                Task { await controller.toggleMembership(speaker: spk, inGroup: activeGroup) }
                            } label: {
                                HStack {
                                    Image(systemName: inGroup ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(inGroup ? Color.accentColor : Color.secondary)
                                    Text(spk.roomName)
                                        .font(.system(size: 12))
                                    Spacer()
                                    Text(spk.displayName)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

            case .eq:
                if let spk = controller.selectedSpeaker {
                    let st = controller.audioState(for: spk)
                    VStack(spacing: 8) {
                        SmoothSteppedSlider(title: "Bass", value: st.bass, range: -10...10) { val in
                            Task { await controller.setBass(spk, value: val) }
                        }
                        SmoothSteppedSlider(title: "Treble", value: st.treble, range: -10...10) { val in
                            Task { await controller.setTreble(spk, value: val) }
                        }
                        HStack(spacing: 12) {
                            Toggle("Loudness", isOn: Binding(
                                get: { st.loudness },
                                set: { v in Task { await controller.setLoudness(spk, enabled: v) } }
                            ))
                            .font(.caption)
                            if spk.isSoundbar {
                                Toggle("Night", isOn: Binding(
                                    get: { st.nightMode },
                                    set: { v in Task { await controller.setEQ(spk, type: "NightMode", value: v ? 1 : 0) } }
                                ))
                                .font(.caption)
                                Toggle("Speech", isOn: Binding(
                                    get: { st.dialogLevel },
                                    set: { v in Task { await controller.setEQ(spk, type: "DialogLevel", value: v ? 1 : 0) } }
                                ))
                                .font(.caption)
                            }
                            Spacer()
                        }
                    }
                    .onAppear {
                        Task { await controller.refreshSpeakerEQAndHardware(spk) }
                    }
                }

            case .sleep:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sleep Timer")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach([15, 30, 45, 60], id: \.self) { mins in
                            Button("\(mins)m") {
                                Task { await controller.setSleepTimer(minutes: mins) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Spacer()
                        Button("Off") {
                            Task { await controller.setSleepTimer(minutes: nil) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - Empty & Footer

    private var emptyDiscoveryCard: some View {
        AppleModuleCard {
            VStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                Text("No Sonos Speakers Found")
                    .font(.headline)
                Text("Ensure Mac and Sonos share the same Wi-Fi network, or connect directly by IP.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                HStack {
                    TextField("Speaker IP (e.g. 192.168.1.42)", text: $manualIP)
                        .textFieldStyle(.roundedBorder)
                    Button("Connect") {
                        Task { await controller.connectManualIP(manualIP) }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Button {
                    Task { await controller.scanSubnet() }
                } label: {
                    if controller.isScanningSubnet {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Scanning Wi-Fi...")
                        }
                    } else {
                        Label("Scan Local Wi-Fi Subnet", systemImage: "network")
                    }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var footerBar: some View {
        HStack {
            Button(action: onOpenFullController) {
                Label("Open Full Controller", systemImage: "macwindow")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary.opacity(0.85))

            Spacer()

            Button("Quit", action: onQuit)
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 2)
    }

    private func formatTime(_ totalSeconds: Int) -> String {
        let m = totalSeconds / 60
        let s = totalSeconds % 60
        return String(format: "%d:%02d", m, s)
    }
}
