import SwiftUI
import SonosKit

struct SoundEQView: View {
    @Bindable var controller: SonosController
    @State private var rampTargetVolume: Int = 20

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Sound, EQ & Home Theater")
                        .font(.title2.bold())
                    Spacer()
                    if !controller.visibleSpeakers.isEmpty {
                        Picker("Speaker", selection: Binding(
                            get: { controller.selectedSpeaker?.uuid ?? "" },
                            set: { uuid in
                                controller.selectedSpeakerUUID = uuid
                                if let spk = controller.visibleSpeakers.first(where: { $0.uuid == uuid }) {
                                    Task { await controller.refreshSpeakerEQAndHardware(spk) }
                                }
                            }
                        )) {
                            ForEach(controller.visibleSpeakers) { spk in
                                Text(spk.roomName).tag(spk.uuid)
                            }
                        }
                        .frame(width: 220)
                    }
                }

                if let spk = controller.selectedSpeaker {
                    let st = controller.audioState(for: spk)

                    AppleModuleCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Equalizer & Balance (\(spk.roomName))")
                                .font(.headline)

                            SmoothSteppedSlider(title: "Bass", value: st.bass, range: -10...10) { val in
                                Task { await controller.setBass(spk, value: val) }
                            }
                            SmoothSteppedSlider(title: "Treble", value: st.treble, range: -10...10) { val in
                                Task { await controller.setTreble(spk, value: val) }
                            }
                            SmoothSteppedSlider(title: "Balance (L / R)", value: st.balance, range: -100...100) { val in
                                Task { await controller.setBalance(spk, balance: val) }
                            }

                            Toggle("Loudness Compensation", isOn: Binding(
                                get: { st.loudness },
                                set: { val in Task { await controller.setLoudness(spk, enabled: val) } }
                            ))

                            if let trueplay = st.roomCalibrationEnabled {
                                Toggle("Trueplay Tuning Enabled", isOn: Binding(
                                    get: { trueplay },
                                    set: { val in Task { await controller.setTrueplay(spk, enabled: val) } }
                                ))
                            }
                        }
                    }

                    AppleModuleCard(padding: 16) {
                        HStack(spacing: 12) {
                            Text("Smooth Fade to Volume")
                                .font(.headline)
                            Stepper("\(rampTargetVolume)%", value: $rampTargetVolume, in: 0...100, step: 5)
                                .fixedSize()
                            Spacer()
                            Button("Ramp Volume") {
                                Task { await controller.rampToVolume(spk, targetVolume: rampTargetVolume) }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }

                    if let lineLevel = st.lineInLevel {
                        AppleModuleCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Line-In Source Level")
                                    .font(.headline)
                                SmoothSteppedSlider(title: "Input Gain", value: lineLevel, range: 1...10) { val in
                                    Task { await controller.setLineInLevel(spk, level: val) }
                                }
                            }
                        }
                    }

                    if spk.isSoundbar {
                        AppleModuleCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Home Theater & TV Autoplay")
                                    .font(.headline)

                                Toggle("Night Sound (Dynamic Range Compression)", isOn: Binding(
                                    get: { st.nightMode },
                                    set: { v in Task { await controller.setEQ(spk, type: "NightMode", value: v ? 1 : 0) } }
                                ))
                                Toggle("Speech Enhancement (Dialog Clarity)", isOn: Binding(
                                    get: { st.dialogLevel },
                                    set: { v in Task { await controller.setEQ(spk, type: "DialogLevel", value: v ? 1 : 0) } }
                                ))
                                SmoothSteppedSlider(title: "TV Audio Delay", value: st.audioDelay, range: 0...5) { val in
                                    Task { await controller.setEQ(spk, type: "AudioDelay", value: val) }
                                }

                                Divider()
                                Toggle("TV Autoplay Enabled", isOn: Binding(
                                    get: { !st.autoplayRoomUUID.isEmpty },
                                    set: { enabled in
                                        let targetUUID = enabled ? spk.uuid : ""
                                        Task {
                                            await controller.setAutoplay(
                                                speaker: spk,
                                                roomUUID: targetUUID,
                                                volume: st.autoplayVolume,
                                                includeLinked: st.autoplayLinkedZones
                                            )
                                        }
                                    }
                                ))
                                if !st.autoplayRoomUUID.isEmpty {
                                    SmoothSteppedSlider(title: "TV Autoplay Volume", value: st.autoplayVolume, range: 0...100) { val in
                                        Task {
                                            await controller.setAutoplay(
                                                speaker: spk,
                                                roomUUID: spk.uuid,
                                                volume: val,
                                                includeLinked: st.autoplayLinkedZones
                                            )
                                        }
                                    }
                                    Toggle("Ungroup on TV Autoplay (Unlink Zones)", isOn: Binding(
                                        get: { !st.autoplayLinkedZones },
                                        set: { ungroup in
                                            Task {
                                                await controller.setAutoplay(
                                                    speaker: spk,
                                                    roomUUID: spk.uuid,
                                                    volume: st.autoplayVolume,
                                                    includeLinked: !ungroup
                                                )
                                            }
                                        }
                                    ))
                                }
                            }
                        }
                    }

                    if spk.hasSubBonded {
                        AppleModuleCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Subwoofer")
                                    .font(.headline)
                                Toggle("Subwoofer Enabled", isOn: Binding(
                                    get: { st.subEnabled },
                                    set: { v in Task { await controller.setEQ(spk, type: "SubEnabled", value: v ? 1 : 0) } }
                                ))
                                SmoothSteppedSlider(title: "Sub Gain", value: st.subGain, range: -15...15) { val in
                                    Task { await controller.setEQ(spk, type: "SubGain", value: val) }
                                }
                            }
                        }
                    }

                    if spk.hasSurroundsBonded {
                        AppleModuleCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Surround Speakers")
                                    .font(.headline)
                                Toggle("Surrounds Enabled", isOn: Binding(
                                    get: { st.surroundEnabled },
                                    set: { v in Task { await controller.setEQ(spk, type: "SurroundEnabled", value: v ? 1 : 0) } }
                                ))
                                SmoothSteppedSlider(title: "TV Surround Level", value: st.surroundLevel, range: -15...15) { val in
                                    Task { await controller.setEQ(spk, type: "SurroundLevel", value: val) }
                                }
                                SmoothSteppedSlider(title: "Music Surround Level", value: st.musicSurroundLevel, range: -15...15) { val in
                                    Task { await controller.setEQ(spk, type: "MusicSurroundLevel", value: val) }
                                }
                                Toggle("Music Playback: Full (off = Ambient)", isOn: Binding(
                                    get: { st.surroundModeFull },
                                    set: { v in Task { await controller.setEQ(spk, type: "SurroundMode", value: v ? 1 : 0) } }
                                ))
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("No Speaker Selected", systemImage: "slider.horizontal.3")
                }
            }
            .padding(20)
        }
        .onAppear {
            if let spk = controller.selectedSpeaker {
                Task { await controller.refreshSpeakerEQAndHardware(spk) }
            }
        }
    }
}
