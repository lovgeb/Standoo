import StandooCore
import SwiftUI

struct WellnessSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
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
                Stepper("Auto-dismiss after \(coordinator.settings.wellness.displayDurationSeconds)s",
                        value: $coordinator.settings.wellness.displayDurationSeconds, in: 3...20)
            }

            Section("Custom Reminders (\(coordinator.settings.wellness.customReminders.count)/\(WellnessConfig.maxCustomReminders))") {
                ForEach($coordinator.settings.wellness.customReminders) { $item in
                    let displayTitle = item.displayTitle
                    HStack(spacing: 10) {
                        Image(systemName: item.symbolName)
                            .foregroundStyle(DesignTokens.textTeal)
                            .frame(minWidth: 20)
                            .decorativeAccessibilityHidden()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayTitle)
                                .font(.body.weight(.medium))
                            Text("Every \(item.intervalMinutes)m · \(item.staysUntilCheckedOff ? "Stays until checked off" : "Auto-dismiss")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        AccessibleIconButton(
                            accessibilityLabel: "Preview \(displayTitle)",
                            help: "Preview \(displayTitle)",
                            minHitTarget: 24
                        ) {
                            coordinator.previewWellnessReminder(item)
                        } label: {
                            Image(systemName: "play.circle")
                        }
                        .buttonStyle(.borderless)
                        ScopedRowActionButton(
                            "Delete",
                            accessibilityLabel: "Delete \(displayTitle)",
                            role: .destructive
                        ) {
                            let targetID = item.id
                            coordinator.settings.wellness.customReminders.removeAll { $0.id == targetID }
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        HiddenLabelToggle("Enable \(displayTitle)", isOn: $item.isEnabled)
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
                HiddenLabelToggle("Enable \(title)", isOn: config.isEnabled)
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
                    .frame(minWidth: 120)
                    .controlSize(.small)
                    .accessibilityLabel("\(title) sound")
                    ScopedRowActionButton("Preview", accessibilityLabel: "Preview \(title) sound") {
                        SoundEngine.shared.play(config.wrappedValue.sound, volume: coordinator.settings.soundVolume)
                    }
                    .controlSize(.small)
                    .minimumHitTarget()
                }
                TextField("Reminder message", text: config.message)
                    .font(.caption)
                    .accessibilityLabel("\(title) message")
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

    private var isTitleBlank: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("New Custom Reminder")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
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
                AccessibleIconPicker(title: "Icon", symbols: symbols, selection: $symbolName)
                Toggle("Stay on screen until I tick it off (folds to top orb)", isOn: $staysUntilCheckedOff)

                InlineValidationMessage(
                    message: isTitleBlank ? "Enter a title for this reminder before creating." : nil
                )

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
                    .tint(DesignTokens.ctaTeal)
                    .disabled(isTitleBlank)
                }
            }
            .padding(20)
        }
        .frame(minWidth: 420, idealWidth: 460, maxHeight: 580)
    }
}
