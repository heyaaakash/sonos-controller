import SwiftUI
import SonosKit

struct RoomsGroupingView: View {
    @Bindable var controller: SonosController
    @Binding var manualIP: String
    @State private var showSaveSceneSheet = false
    @State private var sceneName = ""
    @State private var sceneIcon = "sparkles"

    private let sceneIcons = ["sparkles", "film", "sun.max", "moon.stars", "party.popper", "music.note.house"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Rooms, Grouping & Scenes")
                        .font(.title2.bold())
                    Spacer()
                    if controller.visibleSpeakers.count > 1 {
                        Button("Group All") {
                            Task { await controller.groupAllWithSelected() }
                        }
                        Button("Ungroup All") {
                            Task { await controller.ungroupAll() }
                        }
                    }
                    Button {
                        Task { await controller.scanSubnet() }
                    } label: {
                        if controller.isScanningSubnet {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Scan Wi-Fi", systemImage: "network")
                        }
                    }
                }

                // Saved Scenes Bar
                AppleModuleCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Scenes & Volume Presets", systemImage: "sparkles")
                                .font(.headline)
                            Spacer()
                            Button("Save Current Room State") {
                                sceneName = ""
                                showSaveSceneSheet = true
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(controller.selectedGroup == nil)
                        }

                        if controller.savedScenes.isEmpty {
                            Text("Save your current room grouping, volumes, and soundbar Night/Speech settings as a 1-click preset.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(controller.savedScenes) { scene in
                                        HStack(spacing: 6) {
                                            Button {
                                                Task { await controller.applyScene(scene) }
                                            } label: {
                                                Label(scene.name, systemImage: scene.icon)
                                                    .font(.callout.weight(.medium))
                                            }
                                            .buttonStyle(.plain)

                                            Button {
                                                controller.deleteScene(scene)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.primary.opacity(0.08), in: Capsule(style: .continuous))
                                    }
                                }
                            }
                        }
                    }
                }

                HStack {
                    TextField("Connect speaker by IP (e.g. 192.168.1.42)", text: $manualIP)
                        .textFieldStyle(.roundedBorder)
                    Button("Add Speaker") {
                        Task { await controller.connectManualIP(manualIP) }
                    }
                }

                if controller.groups.isEmpty {
                    ContentUnavailableView(
                        "No Sonos Speakers Discovered",
                        systemImage: "hifispeaker.slash",
                        description: Text("Make sure your Mac and Sonos speaker share the same Wi-Fi network, grant Local Network access if prompted, or enter your speaker IP above.")
                    )
                    .padding(.top, 30)
                } else {
                    ForEach(controller.groups) { group in
                        groupCard(group)
                    }
                }
            }
            .padding(20)
        }
        .sheet(isPresented: $showSaveSceneSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Save Sonos Scene")
                    .font(.headline)
                TextField("Scene name (e.g. Movie Night, Morning)", text: $sceneName)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 10) {
                    Text("Icon:")
                        .font(.callout)
                    ForEach(sceneIcons, id: \.self) { icon in
                        Button {
                            sceneIcon = icon
                        } label: {
                            Image(systemName: icon)
                                .padding(6)
                                .background(sceneIcon == icon ? Color.accentColor.opacity(0.25) : Color.clear, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Button("Cancel") { showSaveSceneSheet = false }
                    Spacer()
                    Button("Save Scene") {
                        controller.saveCurrentScene(name: sceneName, icon: sceneIcon)
                        showSaveSceneSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(sceneName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 360)
        }
    }

    private func groupCard(_ group: SonosGroup) -> some View {
        let isSelected = controller.selectedGroup?.id == group.id
        let state = controller.groupStates[group.id] ?? GroupPlaybackState()
        let isMacLive = controller.isStreamingMacAudio && controller.streamTargetGroupID == group.id
        let statusTitle: String = {
            if isMacLive, let macTitle = controller.macNowPlaying?.title, !macTitle.isEmpty {
                return macTitle
            }
            return state.position.metadata.title.isEmpty ? "Idle" : state.position.metadata.title
        }()

        return AppleModuleCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(group.displayName)
                                .font(.headline)
                            if isSelected {
                                Text("ACTIVE")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.2), in: Capsule())
                            }
                            if isMacLive {
                                Text("MAC AUDIO LIVE")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.18), in: Capsule())
                            }
                        }

                        Text("\(state.transportState.rawValue) • \(statusTitle)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !isSelected {
                        Button("Select Room") {
                            controller.selectedGroupID = group.id
                            controller.selectedSpeakerUUID = group.coordinatorUUID
                            Task { await controller.refreshSelectedGroupDetails() }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }

                Divider()

                ForEach(group.visibleMembers) { member in
                    let st = controller.audioState(for: member)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(member.roomName)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                if member.isCoordinator && group.visibleMembers.count > 1 {
                                    Text("Coordinator")
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.08), in: Capsule())
                                        .foregroundStyle(.secondary)
                                        .fixedSize()
                                }
                            }
                            let badges = [
                                "\(member.displayName) • \(member.ip)",
                                member.hasSubBonded ? "+ Sub" : nil,
                                member.hasSurroundsBonded ? "+ Surrounds" : nil
                            ].compactMap { $0 }.joined(separator: " • ")
                            Text(badges)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(width: 245, alignment: .leading)

                        ControlCenterVolumeSlider(
                            value: st.volume,
                            isMuted: st.isMuted,
                            height: 20,
                            onMuteToggle: {
                                Task { await controller.setSpeakerMute(member, muted: !st.isMuted) }
                            },
                            onEditingChanged: { dragging in
                                controller.isAdjustingVolume = dragging
                            },
                            onChange: { v in
                                Task { await controller.setSpeakerVolume(member, volume: v) }
                            }
                        )

                        if member.supportsLineIn {
                            Button("Line-In") {
                                Task { await controller.switchToLineIn(member) }
                            }
                            .controlSize(.small)
                        }

                        if member.isSoundbar {
                            Button("TV") {
                                Task { await controller.switchToTV(member) }
                            }
                            .controlSize(.small)
                        }

                        if group.visibleMembers.count > 1 && !member.isCoordinator {
                            Button("Leave") {
                                Task { await controller.toggleMembership(speaker: member, inGroup: group) }
                            }
                            .controlSize(.small)
                        }
                    }
                }

                if controller.visibleSpeakers.count > group.visibleMembers.count {
                    HStack(spacing: 6) {
                        Text("Add to group:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(controller.visibleSpeakers.filter { spk in
                            !group.members.contains(where: { $0.uuid == spk.uuid })
                        }) { other in
                            Button("+ \(other.roomName)") {
                                Task { await controller.toggleMembership(speaker: other, inGroup: group) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.8) : Color.clear, lineWidth: 1.5)
        )
    }
}
