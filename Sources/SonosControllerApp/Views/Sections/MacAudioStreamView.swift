import SwiftUI
import SonosKit

struct MacAudioStreamView: View {
    @Bindable var controller: SonosController

    private var isSelectedAppMode: Bool {
        if case .selectedApps = controller.captureScope { return true }
        return false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Mac Audio → Sonos Wi-Fi Stream")
                    .font(.title2.bold())

                Text("Captures Mac audio natively via Core Audio Process Taps (no external drivers) and streams uncompressed PCM WAV directly to your Sonos speaker over Wi-Fi.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                AppleModuleCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Target Room: \(controller.selectedGroup?.displayName ?? "None selected")")
                                    .font(.headline)
                                Text(controller.isStreamingMacAudio
                                     ? "Stream URL: \(controller.streamURLDisplay) • \(controller.connectedStreamClients) speaker connected"
                                     : "Ready to stream uncompressed 48 kHz stereo PCM")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                Task { await controller.toggleMacAudioStream() }
                            } label: {
                                Label(
                                    controller.isStreamingMacAudio ? "Stop Streaming" : "Start Streaming",
                                    systemImage: controller.isStreamingMacAudio ? "stop.fill" : "play.fill"
                                )
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(controller.isStreamingMacAudio ? .red : .accentColor)
                            .disabled(controller.selectedGroup == nil)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Live Audio Signal")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            AudioLevelBar(level: controller.audioLevel)
                                .frame(height: 10)
                        }
                    }
                }

                AppleModuleCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Audio Capture Source")
                                .font(.headline)
                            Spacer()
                            Picker("", selection: Binding(
                                get: { isSelectedAppMode ? 1 : 0 },
                                set: { idx in
                                    Task {
                                        if idx == 0 {
                                            await controller.setCaptureScope(.allSystemAudio)
                                        } else {
                                            controller.refreshRunningAudioApps()
                                            if let first = controller.runningAudioApps.first {
                                                await controller.setCaptureScope(.selectedApps([first.pid]))
                                            }
                                        }
                                    }
                                }
                            )) {
                                Text("All Mac Audio").tag(0)
                                Text("Specific Apps").tag(1)
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 240)
                        }

                        if isSelectedAppMode {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Select apps to stream (calls/alerts from other apps stay on Mac):")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Refresh Apps") {
                                        controller.refreshRunningAudioApps()
                                    }
                                    .controlSize(.small)
                                }

                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 8) {
                                    ForEach(controller.runningAudioApps) { app in
                                        let isChecked: Bool = {
                                            if case .selectedApps(let set) = controller.captureScope {
                                                return set.contains(app.pid)
                                            }
                                            return false
                                        }()
                                        Button {
                                            Task { await controller.toggleAppInCaptureScope(app.pid) }
                                        } label: {
                                            HStack(spacing: 8) {
                                                Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                                                    .foregroundStyle(isChecked ? Color.accentColor : Color.secondary)
                                                Text(app.name)
                                                    .font(.callout)
                                                    .lineLimit(1)
                                                Spacer()
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(Color.primary.opacity(isChecked ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 8))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }

                AppleModuleCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Stream Options & App Behavior")
                            .font(.headline)

                        Picker("Audio Format", selection: Binding(
                            get: { controller.streamBitDepth },
                            set: { val in Task { await controller.setStreamBitDepth(val) } }
                        )) {
                            ForEach(StreamBitDepth.allCases) { depth in
                                Text(depth.label).tag(depth)
                            }
                        }
                        .pickerStyle(.segmented)

                        Toggle("Mute Mac built-in speakers while streaming to Sonos", isOn: Binding(
                            get: { controller.muteMacSpeakersWhileStreaming },
                            set: { val in Task { await controller.setMuteMacSpeakers(val) } }
                        ))

                        Toggle("Auto-reconnect stream watchdog if speaker drops connection", isOn: $controller.autoReconnectStream)

                        Toggle("Launch Sonos Controller at Mac login", isOn: Binding(
                            get: { controller.launchAtLogin },
                            set: { controller.setLaunchAtLogin($0) }
                        ))
                    }
                }
            }
            .padding(20)
        }
        .onAppear {
            controller.refreshRunningAudioApps()
        }
    }
}
