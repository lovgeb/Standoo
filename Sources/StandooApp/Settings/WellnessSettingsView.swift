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
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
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
            case .blink: return Color(red: 0.91, green: 0.43, blue: 0.56)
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
            SettingsPillBadge(
                text: "-\(coordinator.settings.wellness.preBreakAvoidanceSeconds)s break avoidance",
                color: DesignTokens.accentMint,
                icon: "waveform.path.ecg"
            )
        } content: {
            // Live Interactive Wellness Studio (3 PreviewAnimationModifier cards)
            SettingsSectionCard(
                "Wellness Studio",
                footer: "Hover any card to animate its choreography inline, or click Preview Live to launch the real glass orb across your display."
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

            // Spatial Placement, Size & Precision Volume
            SettingsSectionCard("Placement, Scale & Acoustics") {
                VStack(spacing: 12) {
                    HStack(alignment: .top, spacing: 20) {
                        // LookAway-grade mini display position picker
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Screen Anchor · \(selectedBuiltIn.title)")
                                .scaledFont(size: 12, weight: .semibold, design: .rounded)
                                .foregroundStyle(.secondary)
                            positionGridPicker(selection: selectedConfigBinding.position)
                        }
                        // Size scale selector (Small 0.65x / Medium 0.825x / Large 1.0x)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Orb Size")
                                .scaledFont(size: 12, weight: .semibold, design: .rounded)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                ForEach(ReminderSize.allCases) { size in
                                    let active = selectedConfigBinding.wrappedValue.size == size
                                    Button {
                                        withAnimation(a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : MotionTokens.settingsGridAndStep) {
                                            selectedConfigBinding.wrappedValue.size = size
                                        }
                                    } label: {
                                        VStack(spacing: 3) {
                                            Text(size.displayName)
                                                .scaledFont(size: 12, weight: .semibold, design: .rounded)
                                            Text(scaleLabel(for: size))
                                                .scaledFont(size: 10, design: .monospaced)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(
                                                    active
                                                        ? selectedBuiltIn.accent.opacity(colorScheme == .dark ? 0.16 : 0.10)
                                                        : DesignTokens.subtleSurface(for: colorScheme)
                                                )
                                        )
                                        .selectableTile(isSelected: active, cornerRadius: 10, accentColor: selectedBuiltIn.accent)
                                    }
                                    .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                                    .accessibilityLabel("\(size.displayName) orb size")
                                    .accessibilityAddTraits(active ? .isSelected : [])
                                }
                            }

                            Text("Wellness Sound Volume")
                                .scaledFont(size: 12, weight: .semibold, design: .rounded)
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)

                            HStack(spacing: 10) {
                                Image(systemName: volumeIcon)
                                    .scaledFont(size: 12.5, weight: .semibold)
                                    .foregroundStyle(DesignTokens.accentWarmAmber)
                                    .frame(width: 18)
                                    .decorativeAccessibilityHidden()
                                Slider(value: $coordinator.settings.soundVolume, in: 0.0...1.0, step: 0.0078125)
                                    .tint(DesignTokens.accentTeal)
                                    .accessibilityLabel("Wellness sound volume")
                                    .accessibilityValue("\(Int(round(coordinator.settings.soundVolume * 100)))%")
                                Text("\(Int(round(coordinator.settings.soundVolume * 100)))%")
                                    .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                                    .monospacedDigit()
                                    .frame(minWidth: 36, alignment: .trailing)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 8)
                }
            }

            // Behavior
            SettingsSectionCard("Orchestration & Behavior") {
                SettingsToggleRow(
                    title: "Combine reminders due at the same time",
                    subtitle: "Deduplicates and parks simultaneous orbs symmetrically with 24pt spacing.",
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
                    subtitle: "Triggers the Display P3 chromatic dispersion ripple around active orbs.",
                    icon: "circle.dashed",
                    iconColor: DesignTokens.accentOrchid,
                    isOn: $coordinator.settings.wellness.rippleScreenOnReminder
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Mute wellness sounds during screen recording",
                    subtitle: "Protects meetings and recordings from accidental cue chimes.",
                    icon: "waveform.slash",
                    iconColor: DesignTokens.accentCoral,
                    isOn: $coordinator.settings.wellness.muteDuringScreenRecording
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
                        formatValue: { "\($0)s" }
                    )
                }
            }

            // Custom Reminders Studio with 82pt LookAway preview strip
            SettingsSectionCard(
                "Custom Reminders (\(coordinator.settings.wellness.customReminders.count)/\(WellnessConfig.maxCustomReminders))",
                footer: "Create up to 5 personal cues. Reminders set to stay until checked off fold into a breathing orb near the top edge.",
                headerTrailing: {
                    Button {
                        sheetMode = .create
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .scaledFont(size: 10, weight: .bold)
                                .decorativeAccessibilityHidden()
                            Text("Create New")
                                .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                        }
                        .foregroundStyle(Color(red: 0.027, green: 0.102, blue: 0.098))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule(style: .continuous).fill(DesignTokens.softGradient))
                    }
                    .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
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
                        VStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .scaledFont(size: 26, weight: .light)
                                .foregroundStyle(.secondary)
                                .decorativeAccessibilityHidden()
                            Text("No custom reminders yet")
                                .scaledFont(size: 13.5, weight: .semibold, design: .rounded)
                            Text("Hydration, breathing, wrist stretches, or tea checks — each with live fold/unfold preview.")
                                .scaledFont(size: 12)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        ForEach(Array($coordinator.settings.wellness.customReminders.enumerated()), id: \.element.id) { idx, $item in
                            if idx > 0 { SettingsRowDivider() }
                            let displayTitle = item.displayTitle
                            let itemID = item.id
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
                                            .scaledFont(size: 13, weight: .semibold, design: .rounded)
                                        if item.staysUntilCheckedOff {
                                            SettingsPillBadge(text: "Hold Orb", color: DesignTokens.accentOrchid)
                                        }
                                    }
                                    Text("Every \(item.intervalMinutes)m · \(item.position.displayName) · \(item.sound.displayName)")
                                        .scaledFont(size: 11)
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
                                        .scaledFont(size: 10, weight: .bold)
                                        .foregroundStyle(DesignTokens.accentTeal)
                                        .frame(width: 26, height: 24)
                                        .background(Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.14)))
                                }
                                .buttonStyle(.pressShrink(scale: 0.90, reduceMotion: a11y.isReduceMotionEnabled))

                                ScopedRowActionButton("Edit", accessibilityLabel: "Edit \(displayTitle)") {
                                    sheetMode = .edit(itemSnapshot)
                                }
                                .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                                .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                                .minimumHitTarget()

                                AccessibleIconButton(
                                    accessibilityLabel: "Delete \(displayTitle)",
                                    help: "Delete \(displayTitle)",
                                    minHitTarget: 24
                                ) {
                                    coordinator.settings.wellness.customReminders.removeAll { $0.id == itemID }
                                } label: {
                                    Image(systemName: "trash")
                                        .scaledFont(size: 12)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)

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
                                    coordinator.settings.wellness.customReminders.removeAll { $0.id == itemID }
                                }
                            }
                        }
                    }
                }
            })
        }
        .onAppear {
            isMessageFieldFocused = false
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
        .sheet(item: $sheetMode) { mode in
            let existing: CustomWellnessReminder? = {
                if case .edit(let item) = mode { return item }
                return nil
            }()
            let draft = existing ?? CustomWellnessReminder(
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
                soundVolume: coordinator.settings.soundVolume,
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
                withAnimation(a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : MotionTokens.settingsGridAndStep) {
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
                    forPreview: true,
                    isPlaying: true,
                    scale: 0.72,
                    playsAudio: false
                )
            case .posture:
                PostureChoreographyView(
                    forPreview: true,
                    isPlaying: true,
                    scale: 0.56,
                    playsAudio: false
                )
            case .standUp:
                StandUpChoreographyView(
                    forPreview: true,
                    isPlaying: true,
                    scale: 0.52,
                    showsCheckOff: false,
                    playsAudio: false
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
                        .scaledFont(size: 13, weight: .semibold, design: .rounded)
                    Text("Every \(binding.wrappedValue.intervalMinutes) min · \(binding.wrappedValue.sound.displayName)")
                        .scaledFont(size: 11)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    coordinator.previewBuiltInWellness(selectedBuiltIn.kind)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").scaledFont(size: 9.5, weight: .bold)
                        Text("Preview Live")
                            .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                    }
                    .foregroundStyle(selectedBuiltIn.accent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(selectedBuiltIn.accent.opacity(0.14)))
                }
                .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                .minimumHitTarget(minSize: 24)
            }

            HStack(spacing: 12) {
                // Inline interval control
                HStack(spacing: 4) {
                    Text("Every")
                        .scaledFont(size: 12)
                        .foregroundStyle(.secondary)
                    Button {
                        binding.wrappedValue.intervalMinutes = max(3, binding.wrappedValue.intervalMinutes - 1)
                    } label: {
                        Image(systemName: "minus").scaledFont(size: 9.5, weight: .bold).frame(minWidth: 24, minHeight: 24)
                    }
                    .buttonStyle(.plain)
                    .minimumHitTarget(minSize: 24)
                    .accessibilityLabel("Decrease \(selectedBuiltIn.title) interval")
                    Text("\(binding.wrappedValue.intervalMinutes)m")
                        .scaledFont(size: 12, weight: .semibold, design: .rounded)
                        .monospacedDigit()
                        .frame(minWidth: 34)
                    Button {
                        binding.wrappedValue.intervalMinutes = min(120, binding.wrappedValue.intervalMinutes + 1)
                    } label: {
                        Image(systemName: "plus").scaledFont(size: 9.5, weight: .bold).frame(minWidth: 24, minHeight: 24)
                    }
                    .buttonStyle(.plain)
                    .minimumHitTarget(minSize: 24)
                    .accessibilityLabel("Increase \(selectedBuiltIn.title) interval")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                .overlay(Capsule(style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75))

                // Styled neutral Menu pill matching the interval pill (replaces bright-blue stock Picker chrome)
                Menu {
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
                            .scaledFont(size: 12, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.up.chevron.down")
                            .scaledFont(size: 9, weight: .bold)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .overlay(Capsule(style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("\(selectedBuiltIn.title) sound: \(binding.wrappedValue.sound.displayName)")

                AccessibleIconButton(
                    accessibilityLabel: "Preview \(selectedBuiltIn.title) sound",
                    help: "Preview sound",
                    minHitTarget: 24
                ) {
                    SoundEngine.shared.play(binding.wrappedValue.sound, volume: coordinator.settings.soundVolume)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .scaledFont(size: 11.5)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 26)
                        .background(Circle().fill(DesignTokens.subtleSurface(for: colorScheme)))
                }
                .buttonStyle(.pressShrink(scale: 0.90, reduceMotion: a11y.isReduceMotionEnabled))
                .disabled(binding.wrappedValue.sound == .none)

                Spacer()
            }

            TextField("Reminder message", text: binding.message)
                .textFieldStyle(.plain)
                .scaledFont(size: 12.5)
                .focused($isMessageFieldFocused)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(DesignTokens.subtleSurface(for: colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isMessageFieldFocused
                                ? selectedBuiltIn.accent.opacity(0.55)
                                : DesignTokens.hairlineBorder(for: colorScheme),
                            lineWidth: isMessageFieldFocused ? 1 : 0.75
                        )
                )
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
            AnchorCell(row: 0, col: 0, position: .topCenter),
            AnchorCell(row: 0, col: 1, position: .topCenter),
            AnchorCell(row: 0, col: 2, position: .topRight),
            AnchorCell(row: 1, col: 0, position: .center),
            AnchorCell(row: 1, col: 1, position: .center),
            AnchorCell(row: 1, col: 2, position: .center),
            AnchorCell(row: 2, col: 0, position: .bottomCenter),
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
                                    a11y.isReduceMotionEnabled
                                        ? .easeInOut(duration: a11y.indicatorTransitionDuration)
                                        : MotionTokens.settingsGridAndStep
                                ) {
                                    selection.wrappedValue = cell.position
                                }
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(
                                            isExact
                                                ? selectedBuiltIn.accent.opacity(0.88)
                                                : Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(isExact ? Color.white.opacity(0.75) : Color.clear, lineWidth: 1.25)
                                        )
                                        .shadow(color: isExact ? selectedBuiltIn.accent.opacity(0.45) : .clear, radius: 5, x: 0, y: 1)
                                    if isExact {
                                        Image(systemName: "checkmark")
                                            .scaledFont(size: 10, weight: .bold)
                                            .foregroundStyle(.white)
                                            .decorativeAccessibilityHidden()
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .minimumHitTarget(minSize: 24)
                            .help(cell.position.displayName)
                            .accessibilityLabel(cell.position.displayName)
                            .accessibilityAddTraits(isExact ? .isSelected : [])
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
        case .topCenter: return row == 0 && col == 1
        case .topRight: return row == 0 && col == 2
        case .center: return row == 1 && col == 1
        case .bottomCenter: return row == 2 && col == 1
        case .bottomRight: return row == 2 && col == 2
        }
    }

    // MARK: - 82pt Horizontal Custom Reminder Preview Strip (LookAway parity)

    private var customPreviewStrip: some View {
        let items = coordinator.settings.wellness.customReminders
        let count = items.count
        return ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                let offset = (Double(idx) - 0.5 * Double(count - 1)) * 82.0 + (items.isEmpty ? 0 : -41.0)
                Button {
                    sheetMode = .edit(item)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.symbolName)
                            .scaledFont(size: 13, weight: .semibold)
                            .foregroundStyle(DesignTokens.accentMint)
                        Text(item.title.isEmpty ? "Reminder" : item.title)
                            .scaledFont(size: 11, weight: .semibold, design: .rounded)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule(style: .continuous).fill(Color.black.opacity(0.68)))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [DesignTokens.accentOrchid.opacity(0.65), DesignTokens.accentWarmAmber.opacity(0.55)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: .black.opacity(0.28), radius: 8, x: 0, y: 4)
                }
                .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                .offset(x: CGFloat(offset) * 0.45)
                .zIndex(Double(count - idx))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 54)
        .animation(
            a11y.isReduceMotionEnabled ? MotionTokens.reduceMotionPreviewList : MotionTokens.customLightBounce,
            value: items.count
        )
    }

    private var selectedConfigBinding: Binding<BuiltInWellnessConfig> {
        switch selectedBuiltIn {
        case .blink: return $coordinator.settings.wellness.blink
        case .posture: return $coordinator.settings.wellness.posture
        case .standUp: return $coordinator.settings.wellness.standUp
        }
    }

    private var volumeIcon: String {
        let v = coordinator.settings.soundVolume
        if v <= 0.01 { return "speaker.slash.fill" }
        if v < 0.34 { return "speaker.wave.1.fill" }
        if v < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func scaleLabel(for size: ReminderSize) -> String {
        switch size {
        case .small: return "0.65×"
        case .medium: return "0.825×"
        case .large: return "1.0×"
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
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                    colors: [accent.opacity(isHovering ? 0.28 : 0.14), .clear],
                    center: .center,
                    startRadius: 4,
                    endRadius: 88
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                stage()
                    .previewAnimationGate(forPreview: true, forcePlay: isHovering)
                    .allowsHitTesting(false)

                // Hover "Preview" capsule (LookAway .easeOut(0.125s))
                VStack {
                    Spacer()
                    Button(action: onPreview) {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .scaledFont(size: 8.5, weight: .bold)
                            Text("Preview")
                                .scaledFont(size: 10.5, weight: .semibold, design: .rounded)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule(style: .continuous).fill(Color.black.opacity(0.62)))
                        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
                    }
                    .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: a11y.isReduceMotionEnabled))
                    .minimumHitTarget(minSize: 24)
                    .opacity(isHovering ? 1.0 : 0.0)
                    .animation(MotionTokens.settingsCardHover, value: isHovering)
                    .padding(.bottom, 8)
                }
            }
            .frame(height: 118)
            .onHover { hovering in
                isHovering = hovering
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .scaledFont(size: 13.5, weight: .semibold, design: .rounded)
                    Text("\(intervalMinutes)m · \(subtitle)")
                        .scaledFont(size: 10.5)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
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
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(isSelected ? accent.opacity(colorScheme == .dark ? 0.12 : 0.07) : DesignTokens.subtleSurface(for: colorScheme))
        )
        .selectableTile(isSelected: isSelected, cornerRadius: 15, accentColor: accent)
        .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .onTapGesture(perform: onSelect)
    }
}

// MARK: - LookAway 260pt Real-Time Custom Reminder Editor Sheet

private struct CustomReminderEditorSheet: View {
    @State private var draft: CustomWellnessReminder
    private let initialSnapshot: CustomWellnessReminder
    @State private var showDiscardAlert = false
    @State private var replayToken = 0
    @State private var isRevealed = false

    let isNew: Bool
    let soundVolume: Double
    let onTestLive: (CustomWellnessReminder) -> Void
    let onSave: (CustomWellnessReminder) -> Void
    let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared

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
        ScrollView {
            VStack(spacing: 0) {
                // 260pt live CustomReminderFoldView preview stage (LookAway REA doc 04)
                ZStack {
                    OnboardingAtmosphericMetalView(palette: .blended, isAnimating: !a11y.isReduceMotionEnabled)
                        .overlay(Color.black.opacity(0.32))

                    VStack(spacing: 12) {
                        Spacer()

                        CustomReminderFoldView(
                            title: draft.title.isEmpty ? "Wellness Reminder" : draft.title,
                            message: draft.message,
                            symbolName: draft.symbolName,
                            staysUntilCheckedOff: draft.staysUntilCheckedOff,
                            forPreview: true,
                            isPlaying: true,
                            scale: 0.7,
                            compactSize: 660.0 / 7.0,
                            playsAudio: false
                        )
                        .id("\(replayToken)-\(draft.staysUntilCheckedOff)-\(draft.symbolName)")
                        .previewAnimationGate(forPreview: true, forcePlay: true)

                        Spacer()

                        HStack(spacing: 10) {
                            SettingsPillBadge(
                                text: String(format: "%.1fs hold @ 66 pt/s", holdReadout),
                                color: DesignTokens.accentMint,
                                icon: "speedometer"
                            )
                            SettingsPillBadge(
                                text: draft.staysUntilCheckedOff ? "Folds to Hold Orb" : "Auto-dismiss",
                                color: draft.staysUntilCheckedOff ? DesignTokens.accentOrchid : .white.opacity(0.85)
                            )
                            Spacer()
                            Button {
                                replayToken &+= 1
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.counterclockwise")
                                        .scaledFont(size: 10, weight: .bold)
                                    Text("Replay")
                                        .scaledFont(size: 11, weight: .semibold, design: .rounded)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.16)))
                            }
                            .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: a11y.isReduceMotionEnabled))
                            .minimumHitTarget(minSize: 24)

                            Button {
                                onTestLive(draft)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "play.fill")
                                        .scaledFont(size: 9.5, weight: .bold)
                                    Text("Test On Screen")
                                        .scaledFont(size: 11, weight: .semibold, design: .rounded)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.75)))
                            }
                            .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: a11y.isReduceMotionEnabled))
                            .minimumHitTarget(minSize: 24)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                    }
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 0))

                // Form body revealed with LookAway easeOut(0.25, delay: 0.08)
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(isNew ? "New Custom Reminder" : "Edit Custom Reminder")
                            .scaledFont(size: 16, weight: .semibold, design: .rounded)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                    }

                    TextField("Title (e.g. Drink Water)", text: $draft.title)
                        .textFieldStyle(.roundedBorder)
                    TextField("Supporting message (optional)", text: $draft.message)
                        .textFieldStyle(.roundedBorder)

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Interval")
                                .scaledFont(size: 11, weight: .semibold, design: .rounded)
                                .foregroundStyle(.secondary)
                            Stepper("Every \(draft.intervalMinutes) min", value: $draft.intervalMinutes, in: 5...240, step: 5)
                                .controlSize(.small)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Position")
                                .scaledFont(size: 11, weight: .semibold, design: .rounded)
                                .foregroundStyle(.secondary)
                            HiddenLabelPicker("Position", selection: $draft.position) {
                                ForEach(ReminderPosition.allCases) { Text($0.displayName).tag($0) }
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        Picker("Size", selection: $draft.size) {
                            ForEach(ReminderSize.allCases) { Text($0.displayName).tag($0) }
                        }
                        Picker("Sound", selection: $draft.sound) {
                            ForEach(SoundChoice.allCases) { Text($0.displayName).tag($0) }
                        }
                        Button {
                            SoundEngine.shared.playCue(.customUnfold, volume: soundVolume, respectsSyncDelay: false)
                        } label: {
                            Image(systemName: "speaker.wave.2.fill")
                                .scaledFont(size: 11.5)
                        }
                        .controlSize(.small)
                        .minimumHitTarget(minSize: 24)
                        .accessibilityLabel("Preview custom reminder sound")
                    }

                    AccessibleIconPicker(title: "Icon", symbols: symbols, selection: $draft.symbolName)

                    Toggle("Stay on screen until checked off (folds into breathing top orb)", isOn: $draft.staysUntilCheckedOff)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(DesignTokens.accentOrchid)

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
                .padding(22)
                .opacity(isRevealed ? 1.0 : 0.0)
                .offset(y: isRevealed ? 0 : 8)
                .animation(a11y.isReduceMotionEnabled ? .easeOut(duration: 0.2) : MotionTokens.editorContentReveal, value: isRevealed)
            }
        }
        .frame(minWidth: 480, idealWidth: 560, maxHeight: 720)
        .onAppear {
            isRevealed = true
        }
        .alert("Discard unsaved changes?", isPresented: $showDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive, action: onCancel)
        }
    }
}
