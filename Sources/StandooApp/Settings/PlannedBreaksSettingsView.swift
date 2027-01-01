import StandooCore
import SwiftUI

struct PlannedBreaksSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var editingItem: PlannedBreak?
    @State private var isPresentingEditor = false

    private struct WeekdayMeta {
        let code: Int
        let label: String
        let fullName: String
    }

    private let dayOrder: [WeekdayMeta] = [
        WeekdayMeta(code: 2, label: "M", fullName: "Monday"),
        WeekdayMeta(code: 3, label: "T", fullName: "Tuesday"),
        WeekdayMeta(code: 4, label: "W", fullName: "Wednesday"),
        WeekdayMeta(code: 5, label: "T", fullName: "Thursday"),
        WeekdayMeta(code: 6, label: "F", fullName: "Friday"),
        WeekdayMeta(code: 7, label: "S", fullName: "Saturday"),
        WeekdayMeta(code: 1, label: "S", fullName: "Sunday")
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
                        .scaledFont(size: 11, weight: .bold)
                        .decorativeAccessibilityHidden()
                    Text("Add Planned Break")
                        .scaledFont(size: 12.5, weight: .semibold, design: .rounded)
                }
                .foregroundStyle(Color(red: 0.027, green: 0.102, blue: 0.098))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(DesignTokens.softGradient)
                        .shadow(color: DesignTokens.accentMint.opacity(0.24), radius: 7, x: 0, y: 3)
                )
            }
            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
        } content: {
            SettingsSectionCard(
                "Scheduled Daily Anchors",
                footer: "Planned Breaks occur at fixed clock times. "
                    + "They wait politely during meetings, credit time away automatically, and suppress nearby interval breaks."
            ) {
                if coordinator.settings.plannedBreaks.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "calendar.badge.clock")
                            .scaledFont(size: 28, weight: .light)
                            .foregroundStyle(.secondary)
                            .decorativeAccessibilityHidden()
                        Text("No planned breaks yet")
                            .scaledFont(size: 13.5, weight: .semibold, design: .rounded)
                        Text("Add anchors like Lunch, an Afternoon Walk, or End of Day.")
                            .scaledFont(size: 12)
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
                        .scaledFont(size: 13.5, weight: .semibold, design: .rounded)
                        .foregroundStyle(item.isEnabled ? .primary : .secondary)
                    SettingsPillBadge(
                        text: item.formattedTime,
                        color: item.isEnabled ? DesignTokens.accentTeal : .secondary
                    )
                    Text(TimeFormatting.formatDurationSummary(item.durationSeconds))
                        .scaledFont(size: 11.5, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                }

                let activeDays = dayOrder.filter { item.weekdays.contains($0.code) }.map(\.fullName)
                let weekdaySummary = activeDays.isEmpty ? "No days scheduled" : activeDays.joined(separator: ", ")
                HStack(spacing: 4) {
                    ForEach(dayOrder, id: \.code) { day in
                        let active = item.weekdays.contains(day.code)
                        Text(day.label)
                            .scaledFont(size: 9.5, weight: .bold, design: .rounded)
                            .foregroundStyle(active ? (item.isEnabled ? DesignTokens.accentIndigo : .secondary) : .secondary.opacity(0.35))
                            .frame(minWidth: 18, minHeight: 18)
                            .background(
                                Circle()
                                    .fill(active ? DesignTokens.accentIndigo.opacity(item.isEnabled ? 0.16 : 0.08) : Color.clear)
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        active ? (item.isEnabled ? DesignTokens.accentIndigo.opacity(0.75) : Color.secondary.opacity(0.5)) : Color.clear,
                                        lineWidth: 1
                                    )
                            )
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Repeats on \(weekdaySummary)")
            }

            Spacer()

            ScopedRowActionButton("Edit", accessibilityLabel: "Edit \(item.name)") {
                editingItem = item
                isPresentingEditor = true
            }
            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
            .scaledFont(size: 12, weight: .semibold, design: .rounded)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
            .minimumHitTarget()

            AccessibleIconButton(
                accessibilityLabel: "Delete \(item.name)",
                help: "Delete \(item.name)",
                minHitTarget: 24
            ) {
                coordinator.settings.plannedBreaks.removeAll { $0.id == item.id }
            } label: {
                Image(systemName: "trash")
                    .scaledFont(size: 12)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            HiddenLabelToggle("Enable \(item.name)", isOn: binding.isEnabled)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(DesignTokens.accentTeal)
        }
        .padding(.vertical, 12)
        .contextMenu {
            Button("Edit") {
                editingItem = item
                isPresentingEditor = true
            }
            Button("Delete", role: .destructive) {
                coordinator.settings.plannedBreaks.removeAll { $0.id == item.id }
            }
        }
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
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    SettingsIconBadge(symbol: draft.icon, color: DesignTokens.accentIndigo, size: 32, isActive: true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Planned Break")
                            .scaledFont(size: 16, weight: .semibold, design: .rounded)
                            .accessibilityAddTraits(.isHeader)
                        Text("\(draft.formattedTime) · \(max(1, draft.durationSeconds / 60)) min")
                            .scaledFont(size: 11.5)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 12) {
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

                    AccessibleWeekdayPicker(selectedWeekdays: $draft.weekdays)
                    AccessibleIconPicker(title: "Icon", symbols: icons, selection: $draft.icon)

                    TextField("Break message (optional)", text: $draft.message)
                        .textFieldStyle(.roundedBorder)

                    InlineValidationMessage(message: validationError)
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
                    .tint(DesignTokens.ctaTeal)
                    .disabled(isNameBlank)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(22)
        }
        .frame(minWidth: 420, idealWidth: 460, maxHeight: 560)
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
                .scaledFont(size: 11, weight: .semibold, design: .rounded)
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Button {
                    value.wrappedValue = max(range.lowerBound, value.wrappedValue - step)
                } label: {
                    Image(systemName: "minus").scaledFont(size: 9.5, weight: .bold).frame(minWidth: 24, minHeight: 24)
                }
                .buttonStyle(.plain)
                .minimumHitTarget(minSize: 24)
                .accessibilityLabel("Decrease \(label)")
                Spacer()
                Text(format(value.wrappedValue))
                    .scaledFont(size: 12.5, weight: .semibold, design: .rounded)
                    .monospacedDigit()
                Spacer()
                Button {
                    value.wrappedValue = min(range.upperBound, value.wrappedValue + step)
                } label: {
                    Image(systemName: "plus").scaledFont(size: 9.5, weight: .bold).frame(minWidth: 24, minHeight: 24)
                }
                .buttonStyle(.plain)
                .minimumHitTarget(minSize: 24)
                .accessibilityLabel("Increase \(label)")
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
        }
        .frame(maxWidth: .infinity)
    }
}
