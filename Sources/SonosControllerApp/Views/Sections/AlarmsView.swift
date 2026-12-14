import SwiftUI
import SonosKit

struct AlarmsView: View {
    @Bindable var controller: SonosController
    @State private var editingAlarm: SonosAlarm?
    @State private var isCreatingNew = false
    @State private var customSleepMinutes = 45

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Sleep Timer & Alarms")
                        .font(.title2.bold())
                    Spacer()
                    Button {
                        let roomUUID = controller.selectedCoordinator?.uuid ?? controller.visibleSpeakers.first?.uuid ?? ""
                        editingAlarm = SonosAlarm(roomUUID: roomUUID)
                        isCreatingNew = true
                    } label: {
                        Label("New Alarm", systemImage: "plus")
                    }
                    .disabled(controller.visibleSpeakers.isEmpty)

                    Button("Refresh") {
                        Task { await controller.loadAlarms() }
                    }
                }

                AppleModuleCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Sleep Timer (\(controller.selectedGroup?.displayName ?? "No Room"))")
                            .font(.headline)
                        HStack(spacing: 10) {
                            ForEach([15, 30, 45, 60, 90], id: \.self) { mins in
                                Button("\(mins)m") {
                                    Task { await controller.setSleepTimer(minutes: mins) }
                                }
                                .buttonStyle(.bordered)
                            }
                            Stepper("\(customSleepMinutes)m", value: $customSleepMinutes, in: 5...240, step: 5)
                                .fixedSize()
                            Button("Set") {
                                Task { await controller.setSleepTimer(minutes: customSleepMinutes) }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            Spacer()
                            let remaining = controller.selectedPlayback.sleepTimerRemaining
                            if !remaining.isEmpty && remaining != "NOT_IMPLEMENTED" {
                                Text("Remaining: \(remaining)")
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(Color.accentColor)
                            }
                            Button("Turn Off") {
                                Task { await controller.setSleepTimer(minutes: nil) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                AppleModuleCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Sonos Alarms (\(controller.alarms.count))")
                            .font(.headline)

                        if controller.alarms.isEmpty {
                            Text("No alarms configured (or click Refresh).")
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            ForEach(controller.alarms) { alarm in
                                let roomName = controller.speakers.first(where: { $0.uuid == alarm.roomUUID })?.roomName ?? alarm.roomUUID
                                HStack {
                                    Toggle("", isOn: Binding(
                                        get: { alarm.enabled },
                                        set: { newVal in
                                            var updated = alarm
                                            updated.enabled = newVal
                                            Task { await controller.saveAlarm(updated, isNew: false) }
                                        }
                                    ))
                                    .labelsHidden()

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(String(alarm.startLocalTime.prefix(5)))
                                            .font(.headline.monospacedDigit())
                                        Text("\(roomName) • \(alarm.recurrence) • Vol \(alarm.volume)%")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Button("Edit") {
                                        editingAlarm = alarm
                                        isCreatingNew = false
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button {
                                        Task { await controller.deleteAlarm(alarm) }
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(.vertical, 4)
                                Divider()
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .onAppear {
            if controller.alarms.isEmpty && !controller.groups.isEmpty {
                Task { await controller.loadAlarms() }
            }
        }
        .sheet(item: $editingAlarm) { alarm in
            AlarmEditorSheet(
                alarm: alarm,
                speakers: controller.visibleSpeakers,
                isNew: isCreatingNew
            ) { saved in
                editingAlarm = nil
                Task { await controller.saveAlarm(saved, isNew: isCreatingNew) }
            } onCancel: {
                editingAlarm = nil
            }
        }
    }
}

private struct AlarmEditorSheet: View {
    @State var alarm: SonosAlarm
    let speakers: [SonosSpeaker]
    let isNew: Bool
    let onSave: (SonosAlarm) -> Void
    let onCancel: () -> Void

    private let recurrences = ["DAILY", "WEEKDAYS", "WEEKENDS", "ONCE"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Sonos Alarm" : "Edit Sonos Alarm")
                .font(.headline)

            TextField("Start Time (HH:MM:SS)", text: $alarm.startLocalTime)
                .textFieldStyle(.roundedBorder)

            TextField("Duration (HH:MM:SS)", text: $alarm.duration)
                .textFieldStyle(.roundedBorder)

            Picker("Room", selection: $alarm.roomUUID) {
                ForEach(speakers) { spk in
                    Text(spk.roomName).tag(spk.uuid)
                }
            }

            Picker("Recurrence", selection: $alarm.recurrence) {
                ForEach(recurrences, id: \.self) { rec in
                    Text(rec).tag(rec)
                }
            }

            HStack {
                Text("Volume (\(alarm.volume)%)")
                Slider(
                    value: Binding(get: { Double(alarm.volume) }, set: { alarm.volume = Int($0) }),
                    in: 0...100
                )
            }

            Toggle("Include Linked / Grouped Rooms", isOn: $alarm.includeLinkedZones)
            Toggle("Enabled", isOn: $alarm.enabled)

            HStack {
                Button("Cancel", action: onCancel)
                Spacer()
                Button("Save") { onSave(alarm) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}
