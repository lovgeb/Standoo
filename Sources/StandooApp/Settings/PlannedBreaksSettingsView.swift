import StandooCore
import SwiftUI

struct PlannedBreaksSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var editingItem: PlannedBreak?
    @State private var isPresentingEditor = false

    var body: some View {
        Form {
            Section {
                Text(
                    "Planned Breaks occur at fixed clock times (such as lunch, an afternoon walk, or end-of-day). "
                        + "They wait politely during meetings, credit idle time away, and suppress nearby interval breaks."
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach($coordinator.settings.plannedBreaks) { $item in
                    let itemID = item.id
                    let itemSnapshot = item
                    HStack(spacing: 12) {
                        Image(systemName: item.icon)
                            .font(.body)
                            .foregroundStyle(DesignTokens.textTeal)
                            .frame(minWidth: 24)
                            .decorativeAccessibilityHidden()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.body.weight(.medium))
                            Text("\(item.formattedTime) · \(TimeFormatting.formatDurationSummary(item.durationSeconds))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        ScopedRowActionButton("Edit", accessibilityLabel: "Edit \(itemSnapshot.name)") {
                            editingItem = itemSnapshot
                            isPresentingEditor = true
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        ScopedRowActionButton(
                            "Delete",
                            accessibilityLabel: "Delete \(itemSnapshot.name)",
                            role: .destructive
                        ) {
                            coordinator.settings.plannedBreaks.removeAll { $0.id == itemID }
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        HiddenLabelToggle("Enable \(itemSnapshot.name)", isOn: $item.isEnabled)
                    }
                    .contextMenu {
                        Button("Edit") {
                            editingItem = itemSnapshot
                            isPresentingEditor = true
                        }
                        Button("Delete", role: .destructive) {
                            coordinator.settings.plannedBreaks.removeAll { $0.id == itemID }
                        }
                    }
                }
                .onDelete { offsets in
                    coordinator.settings.plannedBreaks.remove(atOffsets: offsets)
                }

                Button {
                    editingItem = PlannedBreak(
                        name: "Afternoon Stretch",
                        icon: "figure.walk",
                        hour: 15,
                        minute: 30,
                        durationSeconds: 300,
                        weekdays: [2, 3, 4, 5, 6],
                        isEnabled: true,
                        message: "Step away and stretch for 5 minutes."
                    )
                    isPresentingEditor = true
                } label: {
                    Label("Add Planned Break", systemImage: "plus")
                }
            } header: {
                Text("Scheduled Breaks")
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $isPresentingEditor) {
            if let draft = editingItem {
                PlannedBreakEditorSheet(initialItem: draft) { saved in
                    if let idx = coordinator.settings.plannedBreaks.firstIndex(where: { $0.id == saved.id }) {
                        coordinator.settings.plannedBreaks[idx] = saved
                    } else {
                        coordinator.settings.plannedBreaks.append(saved)
                    }
                    isPresentingEditor = false
                } onCancel: {
                    isPresentingEditor = false
                }
            }
        }
    }
}

private struct PlannedBreakEditorSheet: View {
    @State private var draft: PlannedBreak
    @State private var original: PlannedBreak
    @State private var showDiscardAlert = false
    let onSave: (PlannedBreak) -> Void
    let onCancel: () -> Void

    private let icons = [
        "fork.knife", "figure.walk", "figure.stand", "cup.and.saucer.fill",
        "sunset.fill", "sun.max.fill", "leaf.fill", "drop.fill", "moon.stars.fill"
    ]

    init(initialItem: PlannedBreak, onSave: @escaping (PlannedBreak) -> Void, onCancel: @escaping () -> Void) {
        _draft = State(initialValue: initialItem)
        _original = State(initialValue: initialItem)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var isNameBlank: Bool {
        draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var validationError: String? {
        isNameBlank ? "Enter a name for this planned break to save." : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Planned Break")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                TextField("Name", text: $draft.name)
                HStack {
                    Stepper("Hour: \(String(format: "%02d", draft.hour))", value: $draft.hour, in: 0...23)
                    Stepper("Min: \(String(format: "%02d", draft.minute))", value: $draft.minute, in: 0...59, step: 5)
                }
                Stepper("Duration: \(max(1, draft.durationSeconds / 60)) min",
                        value: Binding(
                            get: { max(1, draft.durationSeconds / 60) },
                            set: { draft.durationSeconds = $0 * 60 }
                        ), in: 1...120)

                AccessibleWeekdayPicker(selectedWeekdays: $draft.weekdays)
                AccessibleIconPicker(title: "Icon", symbols: icons, selection: $draft.icon)

                TextField("Break message (optional)", text: $draft.message)

                InlineValidationMessage(message: validationError)

                HStack {
                    Spacer()
                    Button("Cancel") {
                        if draft != original {
                            showDiscardAlert = true
                        } else {
                            onCancel()
                        }
                    }
                    Button("Save") {
                        onSave(draft)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.ctaTeal)
                    .disabled(isNameBlank)
                }
            }
            .padding(20)
        }
        .frame(minWidth: 420, idealWidth: 460, maxHeight: 560)
        .alert("Discard unsaved changes?", isPresented: $showDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive, action: onCancel)
        }
    }
}
