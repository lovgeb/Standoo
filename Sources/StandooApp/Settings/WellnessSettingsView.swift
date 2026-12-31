import StandooCore
import SwiftUI

struct WellnessSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var showingNewCustomSheet = false

    var body: some View {
        Form {
            Section("Built-In Reminders") {
                builtInRow(
                    title: WellnessReminderKind.blink.defaultTitle,
                    symbol: WellnessReminderKind.blink.defaultSymbolName,
                    config: $coordinator.settings.wellness.blink
                )
                builtInRow(
                    title: WellnessReminderKind.posture.defaultTitle,
                    symbol: WellnessReminderKind.posture.defaultSymbolName,
                    config: $coordinator.settings.wellness.posture
                )
                builtInRow(
                    title: WellnessReminderKind.standUp.defaultTitle,
                    symbol: WellnessReminderKind.standUp.defaultSymbolName,
                    config: $coordinator.settings.wellness.standUp
                )
            }

            Section("Behavior") {
                Toggle("Combine reminders due at the same time", isOn: $coordinator.settings.wellness.combineDueReminders)
                Toggle("Reset reminder timers after a screen break", isOn: $coordinator.settings.wellness.resetTimersAfterBreak)
                Toggle("Ripple screen edges when reminders appear", isOn: $coordinator.settings.wellness.rippleScreenOnReminder)
                Toggle("Auto-dismiss non-persistent wellness reminders", isOn: $coordinator.settings.wellness.autoDismissEnabled)
                if coordinator.settings.wellness.autoDismissEnabled {
                    Stepper("Auto-dismiss after \(coordinator.settings.wellness.displayDurationSeconds)s",
                            value: $coordinator.settings.wellness.displayDurationSeconds, in: 3...90, step: 3)
                }
            }

            Section("Custom Reminders (\(coordinator.settings.wellness.customReminders.count)/\(WellnessConfig.maxCustomReminders))") {
                ForEach($coordinator.settings.wellness.customReminders) { $item in
                    HStack(spacing: 10) {
                        Image(systemName: item.symbolName)
                            .foregroundStyle(DesignTokens.accentTeal)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayTitle)
                                .font(.body.weight(.medium))
                            Text("Every \(item.intervalMinutes)m · \(item.staysUntilCheckedOff ? "Stays until checked off" : "Auto-dismiss")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            coordinator.previewWellnessReminder(item)
                        } label: {
                            Image(systemName: "play.circle")
                        }
                        .buttonStyle(.borderless)
                        Toggle("", isOn: $item.isEnabled).labelsHidden()
                    }
                }
                .onDelete { offsets in
                    coordinator.settings.wellness.customReminders.remove(atOffsets: offsets)
                }

                Button {
                    showingNewCustomSheet = true
                } label: {
                    Label("Create New Reminder", systemImage: "plus")
                }
                .disabled(coordinator.settings.wellness.customReminders.count >= WellnessConfig.maxCustomReminders)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingNewCustomSheet) {
            CustomReminderSheet { created in
                coordinator.settings.wellness.customReminders.append(created)
                showingNewCustomSheet = false
            } onCancel: {
                showingNewCustomSheet = false
            }
        }
    }

    private func builtInRow(title: String, symbol: String, config: Binding<BuiltInWellnessConfig>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: symbol).font(.body.weight(.medium))
                Spacer()
                Toggle("", isOn: config.isEnabled).labelsHidden()
            }
            if config.wrappedValue.isEnabled {
                HStack(spacing: 12) {
                    Stepper("Every \(config.wrappedValue.intervalMinutes) min", value: config.intervalMinutes, in: 3...120)
                        .controlSize(.small)
                    Picker("Sound", selection: config.sound) {
                        ForEach(SoundChoice.allCases) { sound in
                            Text(sound.displayName).tag(sound)
                        }
                    }
                    .frame(maxWidth: 160)
                    .controlSize(.small)
                    Button("Preview") {
                        SoundEngine.shared.play(config.wrappedValue.sound, volume: coordinator.settings.soundVolume)
                    }
                    .controlSize(.small)
                }
                TextField("Reminder message", text: config.message)
                    .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct CustomReminderSheet: View {
    @State private var title = "Drink Water"
    @State private var message = "Take a sip of water to stay hydrated."
    @State private var symbolName = "drop.fill"
    @State private var intervalMinutes = 45
    @State private var size: ReminderSize = .medium
    @State private var position: ReminderPosition = .topCenter
    @State private var sound: SoundChoice = .waterDrop
    @State private var staysUntilCheckedOff = true

    let onSave: (CustomWellnessReminder) -> Void
    let onCancel: () -> Void

    private let symbols = ["drop.fill", "figure.flexibility", "lungs.fill", "cup.and.saucer.fill", "sun.max.fill", "heart.fill", "sparkles"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Custom Reminder").font(.headline)
            TextField("Title", text: $title)
            TextField("Message", text: $message)
            Stepper("Every \(intervalMinutes) minutes", value: $intervalMinutes, in: 5...240, step: 5)
            HStack {
                Picker("Size", selection: $size) {
                    ForEach(ReminderSize.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Position", selection: $position) {
                    ForEach(ReminderPosition.allCases) { Text($0.displayName).tag($0) }
                }
            }
            Picker("Sound", selection: $sound) {
                ForEach(SoundChoice.allCases) { Text($0.displayName).tag($0) }
            }
            HStack(spacing: 8) {
                Text("Icon:")
                ForEach(symbols, id: \.self) { sym in
                    Button {
                        symbolName = sym
                    } label: {
                        Image(systemName: sym)
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 6).fill(
                                    symbolName == sym
                                        ? DesignTokens.accentTeal.opacity(0.35)
                                        : Color.primary.opacity(0.06)
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            Toggle("Stay on screen until I tick it off (folds to top orb)", isOn: $staysUntilCheckedOff)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Create") {
                    onSave(CustomWellnessReminder(
                        title: title,
                        message: message,
                        symbolName: symbolName,
                        intervalMinutes: intervalMinutes,
                        size: size,
                        position: position,
                        sound: sound,
                        staysUntilCheckedOff: staysUntilCheckedOff,
                        isEnabled: true
                    ))
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.accentTeal)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
