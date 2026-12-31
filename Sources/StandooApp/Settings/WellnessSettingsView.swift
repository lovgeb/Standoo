import StandooCore
import SwiftUI

private enum CustomReminderSheetMode: Identifiable {
    case create
    case edit(CustomWellnessReminder)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let item): return item.id.uuidString
        }
    }
}

struct WellnessSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var sheetMode: CustomReminderSheetMode?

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
                    let displayTitle = item.displayTitle
                    let itemID = item.id
                    let itemSnapshot = item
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
                            coordinator.previewWellnessReminder(itemSnapshot)
                        } label: {
                            Image(systemName: "play.circle")
                        }
                        .buttonStyle(.borderless)
                        ScopedRowActionButton("Edit", accessibilityLabel: "Edit \(displayTitle)") {
                            sheetMode = .edit(itemSnapshot)
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        ScopedRowActionButton(
                            "Delete",
                            accessibilityLabel: "Delete \(displayTitle)",
                            role: .destructive
                        ) {
                            coordinator.settings.wellness.customReminders.removeAll { $0.id == itemID }
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        HiddenLabelToggle("Enable \(displayTitle)", isOn: $item.isEnabled)
                    }
                    .contextMenu {
                        Button("Preview") {
                            coordinator.previewWellnessReminder(itemSnapshot)
                        }
                        Button("Edit") {
                            sheetMode = .edit(itemSnapshot)
                        }
                        Button("Delete", role: .destructive) {
                            coordinator.settings.wellness.customReminders.removeAll { $0.id == itemID }
                        }
                    }
                }
                .onDelete { offsets in
                    coordinator.settings.wellness.customReminders.remove(atOffsets: offsets)
                }

                Button {
                    sheetMode = .create
                } label: {
                    Label("Create New Reminder", systemImage: "plus")
                }
                .disabled(coordinator.settings.wellness.customReminders.count >= WellnessConfig.maxCustomReminders)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $sheetMode) { mode in
            let existing: CustomWellnessReminder? = {
                if case .edit(let item) = mode { return item }
                return nil
            }()
            CustomReminderSheet(existing: existing) { saved in
                if let idx = coordinator.settings.wellness.customReminders.firstIndex(where: { $0.id == saved.id }) {
                    coordinator.settings.wellness.customReminders[idx] = saved
                } else {
                    coordinator.settings.wellness.customReminders.append(saved)
                }
                sheetMode = nil
            } onCancel: {
                sheetMode = nil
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
                HStack(spacing: 12) {
                    Picker("Size", selection: config.size) {
                        ForEach(ReminderSize.allCases) { size in
                            Text(size.displayName).tag(size)
                        }
                    }
                    .controlSize(.small)
                    Picker("Position", selection: config.position) {
                        ForEach(ReminderPosition.allCases) { position in
                            Text(position.displayName).tag(position)
                        }
                    }
                    .controlSize(.small)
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
    private let existingID: UUID?
    private let preservedIsEnabled: Bool
    private let initialSnapshot: DraftSnapshot

    @State private var title: String
    @State private var message: String
    @State private var symbolName: String
    @State private var intervalMinutes: Int
    @State private var size: ReminderSize
    @State private var position: ReminderPosition
    @State private var sound: SoundChoice
    @State private var staysUntilCheckedOff: Bool
    @State private var showDiscardAlert = false

    let onSave: (CustomWellnessReminder) -> Void
    let onCancel: () -> Void

    private let symbols = ["drop.fill", "figure.flexibility", "lungs.fill", "cup.and.saucer.fill", "sun.max.fill", "heart.fill", "sparkles"]

    private struct DraftSnapshot: Equatable {
        let title: String
        let message: String
        let symbolName: String
        let intervalMinutes: Int
        let size: ReminderSize
        let position: ReminderPosition
        let sound: SoundChoice
        let staysUntilCheckedOff: Bool
    }

    init(
        existing: CustomWellnessReminder?,
        onSave: @escaping (CustomWellnessReminder) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.existingID = existing?.id
        self.preservedIsEnabled = existing?.isEnabled ?? true
        let initialTitle = existing?.title ?? "Drink Water"
        let initialMessage = existing?.message ?? "Take a sip of water to stay hydrated."
        let initialSymbol = existing?.symbolName ?? "drop.fill"
        let initialInterval = existing?.intervalMinutes ?? 45
        let initialSize = existing?.size ?? .medium
        let initialPosition = existing?.position ?? .topCenter
        let initialSound = existing?.sound ?? .waterDrop
        let initialStays = existing?.staysUntilCheckedOff ?? true

        _title = State(initialValue: initialTitle)
        _message = State(initialValue: initialMessage)
        _symbolName = State(initialValue: initialSymbol)
        _intervalMinutes = State(initialValue: initialInterval)
        _size = State(initialValue: initialSize)
        _position = State(initialValue: initialPosition)
        _sound = State(initialValue: initialSound)
        _staysUntilCheckedOff = State(initialValue: initialStays)

        self.initialSnapshot = DraftSnapshot(
            title: initialTitle,
            message: initialMessage,
            symbolName: initialSymbol,
            intervalMinutes: initialInterval,
            size: initialSize,
            position: initialPosition,
            sound: initialSound,
            staysUntilCheckedOff: initialStays
        )
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var currentSnapshot: DraftSnapshot {
        DraftSnapshot(
            title: title,
            message: message,
            symbolName: symbolName,
            intervalMinutes: intervalMinutes,
            size: size,
            position: position,
            sound: sound,
            staysUntilCheckedOff: staysUntilCheckedOff
        )
    }

    private var isEditing: Bool { existingID != nil }

    private var isTitleBlank: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(isEditing ? "Edit Custom Reminder" : "New Custom Reminder")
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
                    message: isTitleBlank ? "Enter a title for this reminder before saving." : nil
                )

                HStack {
                    Spacer()
                    Button("Cancel") {
                        if currentSnapshot != initialSnapshot {
                            showDiscardAlert = true
                        } else {
                            onCancel()
                        }
                    }
                    Button(isEditing ? "Save" : "Create") {
                        onSave(CustomWellnessReminder(
                            id: existingID ?? UUID(),
                            title: title,
                            message: message,
                            symbolName: symbolName,
                            intervalMinutes: intervalMinutes,
                            size: size,
                            position: position,
                            sound: sound,
                            staysUntilCheckedOff: staysUntilCheckedOff,
                            isEnabled: preservedIsEnabled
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
        .alert("Discard unsaved changes?", isPresented: $showDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive, action: onCancel)
        }
    }
}
