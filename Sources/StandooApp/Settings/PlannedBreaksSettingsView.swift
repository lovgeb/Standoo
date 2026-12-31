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
                            .font(.system(size: 16))
                            .foregroundStyle(DesignTokens.accentTeal)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.body.weight(.medium))
                            Text("\(item.formattedTime) · \(TimeFormatting.formatDurationSummary(item.durationSeconds))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") {
                            editingItem = itemSnapshot
                            isPresentingEditor = true
                        }
                        .controlSize(.small)
                        Button(role: .destructive) {
                            coordinator.settings.plannedBreaks.removeAll { $0.id == itemID }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Delete Planned Break")
                        Toggle("", isOn: $item.isEnabled)
                            .labelsHidden()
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
    private let dayLabels: [(Int, String)] = [(2, "M"), (3, "T"), (4, "W"), (5, "T"), (6, "F"), (7, "S"), (1, "S")]

    init(initialItem: PlannedBreak, onSave: @escaping (PlannedBreak) -> Void, onCancel: @escaping () -> Void) {
        _draft = State(initialValue: initialItem)
        _original = State(initialValue: initialItem)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Planned Break")
                .font(.headline)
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
            HStack(spacing: 6) {
                Text("Days:").font(.subheadline)
                ForEach(dayLabels, id: \.0) { code, label in
                    let active = draft.weekdays.contains(code)
                    Button(label) {
                        if active { draft.weekdays.remove(code) } else { draft.weekdays.insert(code) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(active ? DesignTokens.accentTeal : .gray.opacity(0.4))
                    .controlSize(.small)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(icons, id: \.self) { sym in
                        Button {
                            draft.icon = sym
                        } label: {
                            Image(systemName: sym)
                                .frame(width: 30, height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 6).fill(
                                        draft.icon == sym
                                            ? DesignTokens.accentTeal.opacity(0.35)
                                            : Color.primary.opacity(0.06)
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            TextField("Break message (optional)", text: $draft.message)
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
                .tint(DesignTokens.accentTeal)
                .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
        .alert("Discard unsaved changes?", isPresented: $showDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive, action: onCancel)
        }
    }
}
