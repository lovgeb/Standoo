import AppKit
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
    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(SettingsUndoBuffer.self) private var undoBuffer: SettingsUndoBuffer?
    @FocusState private var isMessageFieldFocused: Bool

    @State private var selectedBuiltIn: BuiltInTab = .blink
    @State private var sheetMode: CustomReminderSheetMode?

    private enum BuiltInTab: String, CaseIterable, Identifiable {
        case blink
        case posture
        case standUp

        var id: String { rawValue }

        var title: String {
            switch self {
            case .blink: return "Blink"
            case .posture: return "Posture"
            case .standUp: return "Stand-Up"
            }
        }

        var subtitle: String {
            switch self {
            case .blink: return "Double-blink refresh"
            case .posture: return "Spine lift check"
            case .standUp: return "Horizon stretch cue"
            }
        }

        var symbol: String {
            switch self {
            case .blink: return "eye"
            case .posture: return "figure.seated.side"
            case .standUp: return "figure.stand"
            }
        }

        var accent: Color {
            switch self {
            case .blink: return DesignTokens.accentMagenta
            case .posture: return DesignTokens.accentTeal
            case .standUp: return DesignTokens.accentWarmAmber
            }
        }

        var kind: WellnessReminderKind {
            switch self {
            case .blink: return .blink
            case .posture: return .posture
            case .standUp: return .standUp
            }
        }
    }

    var body: some View {
        SettingsPageContainer(tab: .wellness) {
            // Live Interactive Wellness Studio (3 PreviewAnimationModifier cards)
            SettingsSectionCard(
                "Wellness Studio",
                footer: "Hover any card to preview its animation inline, or click Preview Live to see it on your screen."
            ) {
                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        studioCard(for: .blink, config: $coordinator.settings.wellness.blink)
                        studioCard(for: .posture, config: $coordinator.settings.wellness.posture)
                        studioCard(for: .standUp, config: $coordinator.settings.wellness.standUp)
                    }
                    .padding(.top, 8)

                    SettingsRowDivider()

                    // Inline editor for the selected built-in reminder
                    selectedBuiltInEditor
                        .padding(.bottom, 6)
                }
            }

            // Spatial Placement, Size & Wellness Volume
            SettingsSectionCard("Placement, Size & Volume") {
                VStack(spacing: 12) {
                    HStack(alignment: .top, spacing: 20) {
                        // Mini display position picker
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Screen Position · \(selectedBuiltIn.title)")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                            positionGridPicker(selection: selectedConfigBinding.position)
                        }
                        // Size scale selector (Small / Medium / Large)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Reminder Size · \(selectedBuiltIn.title)")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                ForEach(ReminderSize.allCases) { size in
                                    let active = selectedConfigBinding.wrappedValue.size == size
                                    Button {
                                        withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                                            selectedConfigBinding.wrappedValue.size = size
                                        }
                                    } label: {
                                        VStack(spacing: 3) {
                                            Text(sizePresetName(for: size))
                                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                            Text(sizePresetSubtitle(for: size))
                                                .font(.system(size: 10, design: .rounded))
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(
                                                    active
                                                        ? selectedBuiltIn.accent.opacity(colorScheme == .dark ? 0.16 : 0.10)
                                                        : DesignTokens.subtleSurface(for: colorScheme)
                                                )
                                        }
                                        .selectableTile(isSelected: active, cornerRadius: 10, accentColor: selectedBuiltIn.accent)
                                    }
                                    .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                                    .accessibilityLabel("\(sizePresetName(for: size)) reminder size")
                                    .accessibilityAddTraits(active ? .isSelected : [])
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 8)

                    SettingsRowDivider()

                    SettingsRow(
                        title: "Wellness Sound Volume",
                        subtitle: "Applies to all wellness reminder chimes without changing your break chime volume.",
                        icon: volumeIcon,
                        iconColor: DesignTokens.accentWarmAmber
                    ) {
                        HStack(spacing: 10) {
                            Slider(value: $coordinator.settings.wellness.soundVolume, in: 0.0...1.0, step: 0.0078125)
                                .frame(width: 190)
                                .tint(DesignTokens.accentTeal)
                                .accessibilityLabel("Wellness sound volume")
                                .accessibilityValue("\(Int(round(coordinator.settings.wellness.soundVolume * 100))) percent")
                            Text("\(Int(round(coordinator.settings.wellness.soundVolume * 100)))%")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .frame(width: 36, alignment: .trailing)
                        }
                    }
                }
            }

            // Behavior
            SettingsSectionCard("Orchestration & Behavior") {
                SettingsToggleRow(
                    title: "Combine reminders due at the same time",
                    subtitle: "Shows simultaneous reminders neatly side by side instead of overlapping.",
                    icon: "square.on.square",
                    iconColor: DesignTokens.accentIndigo,
                    isOn: $coordinator.settings.wellness.combineDueReminders
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Reset reminder timers after a screen break",
                    subtitle: "Gives you a fresh window immediately after returning from an eye or stand break.",
                    icon: "arrow.counterclockwise",
                    iconColor: DesignTokens.accentTeal,
                    isOn: $coordinator.settings.wellness.resetTimersAfterBreak
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Ripple screen edges when reminders appear",
                    subtitle: "Adds a soft color ripple around the edges of your display when a reminder appears.",
                    icon: "circle.dashed",
                    iconColor: DesignTokens.accentOrchid,
                    isOn: $coordinator.settings.wellness.rippleScreenOnReminder
                )
                SettingsRowDivider()
                SettingsStepperRow(
                    title: "Avoid reminders right before a break",
                    subtitle: "Skips wellness pop-ups when a screen break is about to start.",
                    value: $coordinator.settings.wellness.preBreakAvoidanceSeconds,
                    range: 0...30,
                    step: 2,
                    formatValue: { TimeFormatting.formatSeconds($0) }
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Auto-dismiss non-persistent wellness reminders",
                    subtitle: "When off, reminders linger gently until dismissed.",
                    icon: "timer",
                    iconColor: DesignTokens.accentMint,
                    isOn: $coordinator.settings.wellness.autoDismissEnabled
                )
                if coordinator.settings.wellness.autoDismissEnabled {
                    SettingsRowDivider()
                    SettingsStepperRow(
                        title: "Auto-dismiss duration",
                        value: $coordinator.settings.wellness.displayDurationSeconds,
                        range: 3...90,
                        step: 3,
                        formatValue: { TimeFormatting.formatSeconds($0) }
                    )
                }
            }

            // Custom Reminders Studio with 82pt LookAway preview strip
            SettingsSectionCard(
                "Custom Reminders (\(coordinator.settings.wellness.customReminders.count)/\(WellnessConfig.maxCustomReminders))",
                footer: "Create up to 5 personal cues. Reminders set to stay until checked off fold into a breathing orb near the top edge.",
                headerTrailing: {
                    SettingsPrimaryActionButton(title: "Create New", icon: "plus", size: .compact) {
                        sheetMode = .create
                    }
                    .disabled(coordinator.settings.wellness.customReminders.count >= WellnessConfig.maxCustomReminders)
                    .opacity(coordinator.settings.wellness.customReminders.count >= WellnessConfig.maxCustomReminders ? 0.45 : 1.0)
                },
                content: {
                    VStack(spacing: 0) {
                        if !coordinator.settings.wellness.customReminders.isEmpty {
                            customPreviewStrip
                                .padding(.vertical, 10)
                            SettingsRowDivider()
                        }

                        if coordinator.settings.wellness.customReminders.isEmpty {
                            SettingsEmptyStateCard(
                                icon: "sparkles",
                                iconColor: DesignTokens.accentOrchid,
                                title: "No custom reminders yet",
                                subtitle: "Add personal cues for hydration, breathing, wrist stretches, or tea checks.",
                                actionTitle: "Create Reminder",
                                actionIcon: "plus"
                            ) {
                                sheetMode = .create
                            }
                        } else {
                            ForEach(Array($coordinator.settings.wellness.customReminders.enumerated()), id: \.element.id) { idx, $item in
                                if idx > 0 { SettingsRowDivider() }
                                let displayTitle = item.displayTitle
                                let itemSnapshot = item
                                HStack(spacing: 12) {
                                    SettingsIconBadge(
                                        symbol: item.symbolName,
                                        color: item.isEnabled ? DesignTokens.accentTeal : .secondary,
                                        size: 32,
                                        isActive: item.isEnabled
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(displayTitle)
                                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                            if item.staysUntilCheckedOff {
                                                SettingsPillBadge(text: "Stays until checked", color: DesignTokens.accentOrchid)
                                            }
                                        }
                                        let subtitle =
                                            "Every \(TimeFormatting.formatMinutes(item.intervalMinutes))"
                                            + " · \(item.position.displayName) · \(item.sound.displayName)"
                                        Text(subtitle)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()

                                    AccessibleIconButton(
                                        accessibilityLabel: "Preview \(displayTitle)",
                                        help: "Preview \(displayTitle) on screen",
                                        minHitTarget: 24
                                    ) {
                                        coordinator.previewWellnessReminder(itemSnapshot)
                                    } label: {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(DesignTokens.accentTeal)
                                            .frame(width: 26, height: 24)
                                            .background {
                                                Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.14))
                                            }
                                    }
                                    .buttonStyle(.pressShrink(scale: 0.90, reduceMotion: motionPolicy.shouldReduceMotion))

                                    SettingsActionButton(
                                        title: "Edit",
                                        role: .neutral,
                                        size: .compact,
                                        accessibilityLabel: "Edit \(displayTitle)"
                                    ) {
                                        sheetMode = .edit(itemSnapshot)
                                    }

                                    AccessibleIconButton(
                                        accessibilityLabel: "Delete \(displayTitle)",
                                        help: "Delete \(displayTitle)",
                                        minHitTarget: 24
                                    ) {
                                        deleteCustomReminder(itemSnapshot, at: idx)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))

                                    HiddenLabelToggle("Enable \(displayTitle)", isOn: $item.isEnabled)
                                        .toggleStyle(.switch)
                                        .controlSize(.small)
                                        .tint(DesignTokens.accentTeal)
                                }
                                .padding(.vertical, 10)
                                .contextMenu {
                                    Button("Preview") { coordinator.previewWellnessReminder(itemSnapshot) }
                                    Button("Edit") { sheetMode = .edit(itemSnapshot) }
                                    Button("Delete", role: .destructive) {
                                        deleteCustomReminder(itemSnapshot, at: idx)
                                    }
                                }
                            }
                        }
                    }
                })
        }
        .onAppear {
            isMessageFieldFocused = false
        }
        .sheet(item: $sheetMode) { mode in
            let existing: CustomWellnessReminder? = {
                if case .edit(let item) = mode { return item }
                return nil
            }()
            let draft =
                existing
                ?? CustomWellnessReminder(
                    title: "Drink Water",
                    message: "Take a slow sip of water to stay hydrated.",
                    symbolName: "drop.fill",
                    intervalMinutes: 45,
                    size: .medium,
                    position: .topCenter,
                    sound: .waterDrop,
                    staysUntilCheckedOff: true,
                    isEnabled: true
                )
            CustomReminderEditorSheet(
                initial: draft,
                isNew: existing == nil,
                soundVolume: coordinator.settings.wellness.soundVolume,
                onTestLive: { item in
                    coordinator.previewWellnessReminder(item)
                },
                onSave: { saved in
                    if let idx = coordinator.settings.wellness.customReminders.firstIndex(where: { $0.id == saved.id }) {
                        coordinator.settings.wellness.customReminders[idx] = saved
                    } else {
                        coordinator.settings.wellness.customReminders.append(saved)
                    }
                    sheetMode = nil
                },
                onCancel: {
                    sheetMode = nil
                }
            )
        }
    }

    // MARK: - Studio Preview Cards

    private func studioCard(for tab: BuiltInTab, config: Binding<BuiltInWellnessConfig>) -> some View {
        WellnessStudioPreviewCard(
            title: tab.title,
            subtitle: tab.subtitle,
            intervalMinutes: config.wrappedValue.intervalMinutes,
            accent: tab.accent,
            isSelected: selectedBuiltIn == tab,
            isEnabled: config.isEnabled,
            onSelect: {
                withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                    selectedBuiltIn = tab
                    isMessageFieldFocused = false
                }
            },
            onPreview: {
                coordinator.previewBuiltInWellness(tab.kind)
            },
            stage: {
                switch tab {
                case .blink:
                    BlinkChoreographyView(
                        config: .preview(isPlaying: true, scale: 0.72, sound: .waterDrop)
                    )
                case .posture:
                    PostureChoreographyView(
                        config: .preview(isPlaying: true, scale: 0.56, sound: .gentlePulse)
                    )
                case .standUp:
                    StandUpChoreographyView(
                        config: .preview(isPlaying: true, scale: 0.52, sound: .softChime),
                        showsCheckOff: false
                    )
                }
            })
    }

    private var selectedBuiltInEditor: some View {
        let binding = selectedConfigBinding
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SettingsIconBadge(symbol: selectedBuiltIn.symbol, color: selectedBuiltIn.accent, size: 28, isActive: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(selectedBuiltIn.title) Reminder Settings")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    Text("Every \(TimeFormatting.formatMinutes(binding.wrappedValue.intervalMinutes)) · \(binding.wrappedValue.sound.displayName)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                SettingsActionButton(
                    title: "Preview Live",
                    icon: "play.fill",
                    role: .tinted(selectedBuiltIn.accent),
                    size: .compact
                ) {
                    coordinator.previewBuiltInWellness(selectedBuiltIn.kind)
                }
            }

            HStack(spacing: 12) {
                SettingsCompactStepper(
                    label: "\(selectedBuiltIn.title) interval",
                    prefix: "Every",
                    value: binding.intervalMinutes,
                    range: 3...120,
                    step: 1,
                    style: .inlineCapsule,
                    formatValue: { TimeFormatting.formatMinutes($0) }
                )

                // Styled neutral Menu pill matching the interval pill (replaces bright-blue stock Picker chrome)
                AccessibleMenuButton(
                    accessibilityLabel: "\(selectedBuiltIn.title) sound: \(binding.wrappedValue.sound.displayName)",
                    cornerRadius: 14
                ) {
                    ForEach(SoundChoice.allCases) { sound in
                        Button {
                            binding.wrappedValue.sound = sound
                        } label: {
                            if binding.wrappedValue.sound == sound {
                                Label(sound.displayName, systemImage: "checkmark")
                            } else {
                                Text(sound.displayName)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(binding.wrappedValue.sound.displayName)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background {
                        Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                    }
                    .overlay {
                        Capsule(style: .continuous).strokeBorder(DesignTokens.interactiveBorder, lineWidth: 1)
                    }
                }
                .fixedSize()

                AccessibleIconButton(
                    accessibilityLabel: "Preview \(selectedBuiltIn.title) sound",
                    help: "Preview sound",
                    minHitTarget: 24
                ) {
                    SoundEngine.shared.play(binding.wrappedValue.sound, volume: coordinator.settings.wellness.soundVolume)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 26)
                        .background {
                            Circle().fill(DesignTokens.subtleSurface(for: colorScheme))
                        }
                }
                .buttonStyle(.pressShrink(scale: 0.90, reduceMotion: motionPolicy.shouldReduceMotion))
                .disabled(binding.wrappedValue.sound == .none)

                Spacer()
            }

            TextField("Reminder message", text: binding.message)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($isMessageFieldFocused)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(DesignTokens.subtleSurface(for: colorScheme))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(DesignTokens.interactiveBorder, lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .accessibleFocusRing(isFocused: isMessageFieldFocused, cornerRadius: 9)
                .accessibilityLabel("\(selectedBuiltIn.title) message")
        }
    }

    // MARK: - 9-Grid Display Anchor Picker (mapped cleanly onto ReminderPosition)

    private struct AnchorCell {
        let row: Int
        let col: Int
        let position: ReminderPosition
    }

    private func positionGridPicker(selection: Binding<ReminderPosition>) -> some View {
        let cells: [AnchorCell] = [
            AnchorCell(row: 0, col: 0, position: .topLeft),
            AnchorCell(row: 0, col: 1, position: .topCenter),
            AnchorCell(row: 0, col: 2, position: .topRight),
            AnchorCell(row: 1, col: 0, position: .centerLeft),
            AnchorCell(row: 1, col: 1, position: .center),
            AnchorCell(row: 1, col: 2, position: .centerRight),
            AnchorCell(row: 2, col: 0, position: .bottomLeft),
            AnchorCell(row: 2, col: 1, position: .bottomCenter),
            AnchorCell(row: 2, col: 2, position: .bottomRight)
        ]

        return ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color(red: 0.12, green: 0.15, blue: 0.22), Color(red: 0.08, green: 0.10, blue: 0.16)]
                            : [Color(red: 0.84, green: 0.88, blue: 0.94), Color(red: 0.76, green: 0.81, blue: 0.90)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1)

            // Mini menu bar line
            VStack {
                Rectangle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(height: 5)
                Spacer()
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 8) {
                        ForEach(0..<3, id: \.self) { col in
                            let cell = cells[row * 3 + col]
                            let isExact = isExactAnchorCell(row: row, col: col, position: selection.wrappedValue)
                            Button {
                                withAnimation(
                                    motionPolicy.shouldReduceMotion
                                        ? nil
                                        : MotionTokens.settingsGridAndStep
                                ) {
                                    selection.wrappedValue = cell.position
                                }
                            } label: {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(
                                        isExact
                                            ? selectedBuiltIn.accent.opacity(0.88)
                                            : Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(isExact ? Color.white.opacity(0.65) : Color.clear, lineWidth: 1)
                                    }
                                    .shadow(color: isExact ? selectedBuiltIn.accent.opacity(0.45) : .clear, radius: 5, x: 0, y: 1)
                            }
                            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
                            .accessibilityLabel("Anchor \(cell.position.displayName)")
                            .accessibilityAddTraits(isExact ? .isSelected : [])
                            .help(cell.position.displayName)
                        }
                    }
                }
            }
            .padding(12)
            .padding(.top, 3)
        }
        .frame(width: 210, height: 118)
    }

    private func isExactAnchorCell(row: Int, col: Int, position: ReminderPosition) -> Bool {
        switch position {
        case .topLeft: return row == 0 && col == 0
        case .topCenter: return row == 0 && col == 1
        case .topRight: return row == 0 && col == 2
        case .centerLeft: return row == 1 && col == 0
        case .center: return row == 1 && col == 1
        case .centerRight: return row == 1 && col == 2
        case .bottomLeft: return row == 2 && col == 0
        case .bottomCenter: return row == 2 && col == 1
        case .bottomRight: return row == 2 && col == 2
        }
    }

    // MARK: - Adaptive Horizontal Custom Reminder Preview Strip

    private var customPreviewStrip: some View {
        let items = coordinator.settings.wellness.customReminders
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                ForEach(items) { item in
                    customPreviewPill(for: item)
                }
            }
            .padding(.horizontal, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(items) { item in
                        customPreviewPill(for: item)
                    }
                }
                .padding(.horizontal, 16)
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.05),
                        .init(color: .black, location: 0.95),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
        .frame(maxWidth: .infinity)
        .frame(height: 54)
        .animation(
            motionPolicy.shouldReduceMotion ? nil : MotionTokens.customLightBounce,
            value: items.count
        )
    }

    private func customPreviewPill(for item: CustomWellnessReminder) -> some View {
        let label = item.displayTitle
        return Button {
            sheetMode = .edit(item)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.accentMint)
                    .decorativeAccessibilityHidden()
                Text(label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                Capsule(style: .continuous).fill(Color.black.opacity(0.68))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [DesignTokens.accentOrchid.opacity(0.65), DesignTokens.accentWarmAmber.opacity(0.55)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: .black.opacity(0.28), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: motionPolicy.shouldReduceMotion))
        .accessibilityLabel("Edit \(label)")
    }

    private var selectedConfigBinding: Binding<BuiltInWellnessConfig> {
        switch selectedBuiltIn {
        case .blink: return $coordinator.settings.wellness.blink
        case .posture: return $coordinator.settings.wellness.posture
        case .standUp: return $coordinator.settings.wellness.standUp
        }
    }

    private func deleteCustomReminder(_ item: CustomWellnessReminder, at index: Int) {
        coordinator.settings.wellness.customReminders.removeAll { $0.id == item.id }
        undoBuffer?.register(message: "Deleted \"\(item.displayTitle)\"") {
            guard !coordinator.settings.wellness.customReminders.contains(where: { $0.id == item.id }) else { return }
            let insertionIndex = min(index, coordinator.settings.wellness.customReminders.count)
            coordinator.settings.wellness.customReminders.insert(item, at: insertionIndex)
        }
    }

    private var volumeIcon: String {
        let v = coordinator.settings.wellness.soundVolume
        if v <= 0.01 { return "speaker.slash.fill" }
        if v < 0.34 { return "speaker.wave.1.fill" }
        if v < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func sizePresetName(for size: ReminderSize) -> String {
        switch size {
        case .small: return "Compact"
        case .medium: return "Balanced"
        case .large: return "Large"
        }
    }

    private func sizePresetSubtitle(for size: ReminderSize) -> String {
        switch size {
        case .small: return "Subtle"
        case .medium: return "Default"
        case .large: return "Prominent"
        }
    }
}

// MARK: - PreviewAnimationModifier Studio Card

private struct WellnessStudioPreviewCard<Stage: View>: View {
    let title: String
    let subtitle: String
    let intervalMinutes: Int
    let accent: Color
    let isSelected: Bool
    @Binding var isEnabled: Bool
    let onSelect: () -> Void
    let onPreview: () -> Void
    @ViewBuilder let stage: () -> Stage

    @State private var isHovering = false
    @FocusState private var isCardFocused: Bool
    @FocusState private var isPreviewFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    private let motionPolicy = MotionPolicy.shared

    private var showsPreviewButton: Bool {
        isHovering || isCardFocused || isPreviewFocused
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottom) {
                Button(action: onSelect) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: colorScheme == .dark
                                        ? [Color(red: 0.06, green: 0.07, blue: 0.11), Color(red: 0.09, green: 0.10, blue: 0.15)]
                                        : [Color(red: 0.13, green: 0.15, blue: 0.21), Color(red: 0.18, green: 0.20, blue: 0.28)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )

                        RadialGradient(
                            colors: [accent.opacity(isHovering || isCardFocused ? 0.28 : 0.14), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: 88
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        stage()
                            .previewAnimationGate(
                                forPreview: true,
                                forcePlay: (isHovering || isCardFocused) && !motionPolicy.shouldReduceMotion
                            )
                            .allowsHitTesting(false)
                    }
                    .frame(height: 118)
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 12))
                .focused($isCardFocused)
                .accessibilityLabel("\(title) reminder, \(subtitle)")
                .accessibilityValue(isSelected ? "Selected" : "")
                .accessibilityAddTraits(isSelected ? .isSelected : [])

                // Hover & keyboard-focus "Preview" capsule (sibling button, not nested)
                Button(action: onPreview) {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .decorativeAccessibilityHidden()
                        Text("Preview")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background {
                        Capsule(style: .continuous).fill(Color.black.opacity(0.72))
                    }
                    .overlay {
                        Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.32), lineWidth: 0.75)
                    }
                }
                .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: motionPolicy.shouldReduceMotion))
                .focused($isPreviewFocused)
                .accessibilityLabel("Preview \(title) reminder on screen")
                .opacity(showsPreviewButton ? 1.0 : 0.0)
                .animation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsCardHover, value: showsPreviewButton)
                .padding(.bottom, 8)
            }
            .frame(height: 118)
            .onHover { hovering in
                isHovering = hovering
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    Text("\(TimeFormatting.formatMinutes(intervalMinutes)) · \(subtitle)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                HiddenLabelToggle("Enable \(title) reminder", isOn: $isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(accent)
            }
            .padding(.horizontal, 2)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(isSelected ? accent.opacity(colorScheme == .dark ? 0.12 : 0.07) : DesignTokens.subtleSurface(for: colorScheme))
        }
        .selectableTile(isSelected: isSelected, cornerRadius: 15, accentColor: accent)
    }
}

// MARK: - LookAway 260pt Real-Time Custom Reminder Editor Sheet

private struct CustomReminderEditorSheet: View {
    @State private var draft: CustomWellnessReminder
    private let initialSnapshot: CustomWellnessReminder
    @State private var showDiscardAlert = false
    @State private var replayToken = 0
    @State private var isRevealed = false
    @State private var isPreviewPlaying = !MotionPolicy.shared.shouldReduceMotion

    let isNew: Bool
    let soundVolume: Double
    let onTestLive: (CustomWellnessReminder) -> Void
    let onSave: (CustomWellnessReminder) -> Void
    let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private let motionPolicy = MotionPolicy.shared

    private let symbols = [
        "drop.fill", "figure.flexibility", "lungs.fill", "cup.and.saucer.fill",
        "sun.max.fill", "heart.fill", "sparkles", "hand.raised.fill", "leaf.fill"
    ]

    init(
        initial: CustomWellnessReminder,
        isNew: Bool,
        soundVolume: Double,
        onTestLive: @escaping (CustomWellnessReminder) -> Void,
        onSave: @escaping (CustomWellnessReminder) -> Void,
        onCancel: @escaping () -> Void
    ) {
        _draft = State(initialValue: initial)
        self.initialSnapshot = initial
        self.isNew = isNew
        self.soundVolume = soundVolume
        self.onTestLive = onTestLive
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var estimatedWidth: CGFloat {
        let contentEstimated = CGFloat(max(draft.title.count, draft.message.count / 2)) * 8.2 + 128.0
        return min(460.0, max(250.0, contentEstimated)) * 0.7
    }

    private var holdReadout: Double {
        CustomReminderFoldView.dynamicHoldDuration(forWidth: estimatedWidth / 0.7)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 260pt live CustomReminderFoldView preview stage (LookAway REA doc 04)
            ZStack {
                OnboardingAtmosphericMetalView(palette: .blended, isAnimating: isPreviewPlaying && !motionPolicy.shouldReduceMotion)
                    .overlay(Color.black.opacity(0.32))

                VStack(spacing: 12) {
                    Spacer()

                    CustomReminderFoldView(
                        config: .preview(isPlaying: isPreviewPlaying, scale: 0.7, sound: .softChime),
                        title: draft.title.isEmpty ? "Wellness Reminder" : draft.title,
                        message: draft.message,
                        symbolName: draft.symbolName,
                        staysUntilCheckedOff: draft.staysUntilCheckedOff,
                        compactSize: 660.0 / 7.0
                    )
                    .id("\(replayToken)-\(draft.staysUntilCheckedOff)-\(draft.symbolName)")
                    .previewAnimationGate(forPreview: true, forcePlay: isPreviewPlaying && !motionPolicy.shouldReduceMotion)

                    Spacer()

                    HStack(spacing: 10) {
                        SettingsPillBadge(
                            text: String(format: "Shows for %.1f sec", holdReadout),
                            color: DesignTokens.overlayMint,
                            icon: "clock",
                            onDarkSurface: true
                        )
                        SettingsPillBadge(
                            text: draft.staysUntilCheckedOff ? "Minimizes until checked off" : "Auto-dismiss",
                            color: draft.staysUntilCheckedOff ? DesignTokens.overlayOrchid : .white.opacity(0.85),
                            onDarkSurface: true
                        )
                        Spacer()
                        Button {
                            isPreviewPlaying.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isPreviewPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .decorativeAccessibilityHidden()
                                Text(isPreviewPlaying ? "Pause" : "Play")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background {
                                Capsule(style: .continuous).fill(Color.white.opacity(0.16))
                            }
                        }
                        .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: motionPolicy.shouldReduceMotion))
                        .accessibilityLabel(isPreviewPlaying ? "Pause preview animation" : "Play preview animation")

                        Button {
                            replayToken &+= 1
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 10, weight: .bold))
                                    .decorativeAccessibilityHidden()
                                Text("Replay")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background {
                                Capsule(style: .continuous).fill(Color.white.opacity(0.16))
                            }
                        }
                        .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: motionPolicy.shouldReduceMotion))

                        Button {
                            onTestLive(draft)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .decorativeAccessibilityHidden()
                                Text("Test On Screen")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(DesignTokens.ctaInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background {
                                Capsule(style: .continuous).fill(DesignTokens.ctaTeal)
                            }
                        }
                        .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: motionPolicy.shouldReduceMotion))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: 0))

            // Scrollable form body revealed with easeOut(0.25, delay: 0.08)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(isNew ? "New Custom Reminder" : "Edit Custom Reminder")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))

                    TextField("Title (e.g. Drink Water)", text: $draft.title)
                        .textFieldStyle(.roundedBorder)
                    TextField("Supporting message (optional)", text: $draft.message)
                        .textFieldStyle(.roundedBorder)

                    HStack(alignment: .top, spacing: 12) {
                        SettingsCompactStepper(
                            label: "Interval",
                            value: $draft.intervalMinutes,
                            range: 5...240,
                            step: 5,
                            style: .field,
                            formatValue: { TimeFormatting.formatMinutes($0) }
                        )

                        styledMenuField(
                            title: "Position",
                            options: ReminderPosition.allCases,
                            selection: $draft.position,
                            label: { $0.displayName }
                        )
                    }

                    HStack(alignment: .bottom, spacing: 12) {
                        styledMenuField(
                            title: "Size",
                            options: ReminderSize.allCases,
                            selection: $draft.size,
                            label: sizePresetLabel(for:)
                        )

                        styledMenuField(
                            title: "Sound",
                            options: SoundChoice.allCases,
                            selection: $draft.sound,
                            label: { $0.displayName }
                        )

                        AccessibleIconButton(
                            accessibilityLabel: "Preview custom reminder sound",
                            help: "Preview sound",
                            minHitTarget: 24
                        ) {
                            SoundEngine.shared.play(draft.sound, volume: soundVolume)
                        } label: {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .background {
                                    Circle().fill(DesignTokens.subtleSurface(for: colorScheme))
                                }
                        }
                        .buttonStyle(.pressShrink(scale: 0.90, reduceMotion: motionPolicy.shouldReduceMotion))
                        .disabled(draft.sound == .none)
                    }

                    AccessibleIconPicker(title: "Icon", symbols: symbols, selection: $draft.symbolName)

                    Toggle("Stay on screen until checked off (minimizes to top edge)", isOn: $draft.staysUntilCheckedOff)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(DesignTokens.accentOrchid)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .opacity(isRevealed ? 1.0 : 0.0)
                .offset(y: isRevealed ? 0 : 8)
                .animation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.editorContentReveal, value: isRevealed)
            }

            SettingsRowDivider()

            // Pinned footer with validation and actions
            VStack(alignment: .leading, spacing: 10) {
                InlineValidationMessage(
                    message: draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Enter a title for this reminder before saving."
                        : nil
                )

                HStack {
                    Spacer()
                    Button("Cancel") {
                        if draft != initialSnapshot {
                            showDiscardAlert = true
                        } else {
                            onCancel()
                        }
                    }
                    .keyboardShortcut(.cancelAction)
                    Button(isNew ? "Create Reminder" : "Save Changes") {
                        onSave(draft)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.ctaTeal)
                    .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 560, height: 540)
        .onAppear {
            isRevealed = true
        }
        .alert("Discard unsaved changes?", isPresented: $showDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive, action: onCancel)
        }
    }

    private func sizePresetLabel(for size: ReminderSize) -> String {
        switch size {
        case .small: return "Compact"
        case .medium: return "Balanced"
        case .large: return "Large"
        }
    }

    private func styledMenuField<Option: Identifiable & Equatable>(
        title: String,
        options: [Option],
        selection: Binding<Option>,
        label: @escaping (Option) -> String
    ) -> some View {
        let currentLabel = label(selection.wrappedValue)
        return VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            Menu {
                ForEach(options) { option in
                    Button {
                        selection.wrappedValue = option
                    } label: {
                        if selection.wrappedValue == option {
                            Label(label(option), systemImage: "checkmark")
                        } else {
                            Text(label(option))
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(currentLabel)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel("\(title): \(currentLabel)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
