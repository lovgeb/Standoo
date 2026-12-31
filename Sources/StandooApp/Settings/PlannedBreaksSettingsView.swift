import StandooCore
import SwiftUI

struct PlannedBreaksSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var editingItem: PlannedBreak?
    @State private var isPresentingEditor = false

    private let dayOrder: [(code: Int, label: String)] = [
        (2, "M"), (3, "T"), (4, "W"), (5, "T"), (6, "F"), (7, "S"), (1, "S")
    ]

    var body: some View {
        SettingsPageContainer(tab: .plannedBreaks) {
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
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                    Text("Add Planned Break")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Color(red: 0.027, green: 0.102, blue: 0.098))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(DesignTokens.softGradient)
                        .shadow(color: DesignTokens.accentMint.opacity(0.32), radius: 8, x: 0, y: 3)
                )
            }
            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
        } content: {
            SettingsSectionCard(
                "Scheduled Daily Anchors",
                footer: "Planned Breaks occur at fixed clock times. They wait politely during meetings, credit time away automatically, and suppress nearby interval breaks."
            ) {
                if coordinator.settings.plannedBreaks.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("No planned breaks yet")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        Text("Add anchors like Lunch, an Afternoon Walk, or End of Day.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 26)
                } else {
                    ForEach(Array(coordinator.settings.plannedBreaks.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { SettingsRowDivider() }
                        plannedBreakRow(item: item, binding: $coordinator.settings.plannedBreaks[idx])
                    }
                }
            }
        }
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

    private func plannedBreakRow(item: PlannedBreak, binding: Binding<PlannedBreak>) -> some View {
        HStack(spacing: 14) {
            SettingsIconBadge(
                symbol: item.icon,
                color: item.isEnabled ? DesignTokens.accentIndigo : .secondary,
                size: 36,
                isActive: item.isEnabled
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(item.name)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(item.isEnabled ? .primary : .secondary)
                    SettingsPillBadge(
                        text: item.formattedTime,
                        color: item.isEnabled ? DesignTokens.accentTeal : .secondary
                    )
                    Text(TimeFormatting.formatDurationSummary(item.durationSeconds))
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 4) {
                    ForEach(dayOrder, id: \.code) { day in
                        let active = item.weekdays.contains(day.code)
                        Text(day.label)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(active ? (item.isEnabled ? DesignTokens.accentIndigo : .secondary) : .secondary.opacity(0.35))
                            .frame(width: 18, height: 18)
                            .background(
                                Circle()
                                    .fill(active ? DesignTokens.accentIndigo.opacity(item.isEnabled ? 0.16 : 0.08) : Color.clear)
                            )
                    }
                }
            }

            Spacer()

            Button("Edit") {
                editingItem = item
                isPresentingEditor = true
            }
            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))

            Button {
                coordinator.settings.plannedBreaks.removeAll { $0.id == item.id }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            Toggle("", isOn: binding.isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(DesignTokens.accentTeal)
        }
        .padding(.vertical, 12)
    }
}

private struct PlannedBreakEditorSheet: View {
    @State private var draft: PlannedBreak
    @State private var original: PlannedBreak
    @State private var showDiscardAlert = false
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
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
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                SettingsIconBadge(symbol: draft.icon, color: DesignTokens.accentIndigo, size: 32, isActive: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Planned Break")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                    Text("\(draft.formattedTime) · \(max(1, draft.durationSeconds / 60)) min")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 10) {
                TextField("Name (e.g. Lunch Break)", text: $draft.name)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 12) {
                    compactStepper(label: "Hour", value: $draft.hour, range: 0...23, step: 1) { String(format: "%02d", $0) }
                    compactStepper(label: "Min", value: $draft.minute, range: 0...59, step: 5) { String(format: "%02d", $0) }
                    compactStepper(
                        label: "Duration",
                        value: Binding(
                            get: { max(1, draft.durationSeconds / 60) },
                            set: { draft.durationSeconds = $0 * 60 }
                        ),
                        range: 1...120,
                        step: 5
                    ) { "\($0)m" }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Repeat Days")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach(dayLabels, id: \.0) { code, label in
                            let active = draft.weekdays.contains(code)
                            Button {
                                if active { draft.weekdays.remove(code) } else { draft.weekdays.insert(code) }
                            } label: {
                                Text(label)
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(active ? .white : .secondary)
                                    .frame(width: 34, height: 30)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(active ? DesignTokens.accentTeal : DesignTokens.subtleSurface(for: colorScheme))
                                    )
                            }
                            .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: a11y.isReduceMotionEnabled))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Icon")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 7) {
                        ForEach(icons, id: \.self) { sym in
                            let active = draft.icon == sym
                            Button {
                                draft.icon = sym
                            } label: {
                                Image(systemName: sym)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(active ? DesignTokens.accentIndigo : .secondary)
                                    .frame(width: 34, height: 34)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(active ? DesignTokens.accentIndigo.opacity(0.20) : DesignTokens.subtleSurface(for: colorScheme))
                                    )
                                    .selectableTile(isSelected: active, cornerRadius: 9, accentColor: DesignTokens.accentIndigo)
                            }
                            .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: a11y.isReduceMotionEnabled))
                        }
                    }
                }

                TextField("Break message (optional)", text: $draft.message)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    if draft != original {
                        showDiscardAlert = true
                    } else {
                        onCancel()
                    }
                }
                .keyboardShortcut(.cancelAction)

                Button("Save") {
                    onSave(draft)
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.accentTeal)
                .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460)
        .alert("Discard unsaved changes?", isPresented: $showDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive, action: onCancel)
        }
    }

    private func compactStepper(
        label: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int,
        format: @escaping (Int) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Button {
                    value.wrappedValue = max(range.lowerBound, value.wrappedValue - step)
                } label: {
                    Image(systemName: "minus").font(.system(size: 9.5, weight: .bold)).frame(width: 20, height: 22)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(format(value.wrappedValue))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Spacer()
                Button {
                    value.wrappedValue = min(range.upperBound, value.wrappedValue + step)
                } label: {
                    Image(systemName: "plus").font(.system(size: 9.5, weight: .bold)).frame(width: 20, height: 22)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
        }
        .frame(maxWidth: .infinity)
    }
}
