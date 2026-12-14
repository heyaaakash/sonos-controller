import SwiftUI
import SonosKit

struct DeviceDiagnosticsView: View {
    @Bindable var controller: SonosController
    @Binding var manualIP: String
    @State private var editedRoomName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Device Settings & Network Diagnostics")
                    .font(.title2.bold())

                if let spk = controller.selectedSpeaker {
                    let st = controller.audioState(for: spk)
                    AppleModuleCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Hardware Settings (\(spk.roomName))")
                                .font(.headline)
                            HStack {
                                TextField("Room Name", text: $editedRoomName)
                                    .textFieldStyle(.roundedBorder)
                                    .onAppear { editedRoomName = spk.roomName }
                                    .onChange(of: spk.uuid) { editedRoomName = spk.roomName }
                                Button("Rename") {
                                    let trimmed = editedRoomName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !trimmed.isEmpty {
                                        Task { await controller.setRoomName(spk, name: trimmed) }
                                    }
                                }
                            }

                            Toggle("Status LED On", isOn: Binding(
                                get: { st.ledEnabled },
                                set: { v in Task { await controller.setLED(spk, enabled: v) } }
                            ))

                            Toggle("Lock Hardware Touch Controls", isOn: Binding(
                                get: { st.buttonsLocked },
                                set: { v in Task { await controller.setButtonLock(spk, locked: v) } }
                            ))

                            Divider()
                            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                                GridRow { Text("Model:").foregroundStyle(.secondary); Text("\(spk.displayName) (\(spk.modelNumber))") }
                                GridRow { Text("IP Address:").foregroundStyle(.secondary); Text("\(spk.ip):\(spk.port)") }
                                GridRow { Text("UUID:").foregroundStyle(.secondary); Text(spk.uuid).textSelection(.enabled) }
                                GridRow { Text("Software:").foregroundStyle(.secondary); Text("S\(spk.swGen) • \(spk.softwareVersion)") }
                            }
                            .font(.caption)
                        }
                    }
                }

                AppleModuleCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("macOS App & Shortcuts")
                            .font(.headline)
                        Toggle("Launch Sonos Controller at login", isOn: Binding(
                            get: { controller.launchAtLogin },
                            set: { controller.setLaunchAtLogin($0) }
                        ))
                        Text("Shortcuts (when Full Controller window is active): Space = Play/Pause, ⌘←/→ = Skip, ⌘↑/↓ = Volume, ⌘1–8 = Switch Tabs.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                AppleModuleCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Network & Discovery")
                            .font(.headline)
                        HStack {
                            TextField("Direct Speaker IP", text: $manualIP)
                                .textFieldStyle(.roundedBorder)
                            Button("Connect") {
                                Task { await controller.connectManualIP(manualIP) }
                            }
                            Button("Scan Subnet") {
                                Task { await controller.scanSubnet() }
                            }
                        }
                        let interfaces = NetworkInterfaces.activeIPv4Interfaces()
                        Text("Active IPv4 Interfaces: \(interfaces.map { "\($0.name): \($0.address)" }.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                AppleModuleCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Live UPnP / Stream Event Log (\(controller.diagnostics.count))")
                            .font(.headline)
                            .padding(.bottom, 4)
                        ForEach(controller.diagnostics.prefix(60)) { entry in
                            HStack(alignment: .top, spacing: 8) {
                                Text(entry.timestamp, style: .time)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text("[\(entry.category)]")
                                    .font(.caption2.bold())
                                    .frame(width: 68, alignment: .leading)
                                Text(entry.message)
                                    .font(.caption2.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}
