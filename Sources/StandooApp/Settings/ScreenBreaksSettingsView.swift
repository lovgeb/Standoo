import StandooCore
import SwiftUI

struct ScreenBreaksSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    private let motionPolicy = MotionPolicy.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SettingsPageContainer(tab: .screenBreaks) {
            // Rhythm Preset Visual Cards
            SettingsSectionCard("Rhythm Presets") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(BreakPreset.allCases) { preset in
                        let isSelected = coordinator.settings.preset == preset
                        Button {
                            withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                                var copy = coordinator.settings
                                preset.apply(to: &copy)
                                coordinator.settings = copy
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(preset.displayName)
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(DesignTokens.accentTeal)
                                    }
                                }
                                Text(preset.subtitle)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
                            .background {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        isSelected
                                            ? DesignTokens.accentTeal.opacity(colorScheme == .dark ? 0.14 : 0.08)
                                            : DesignTokens.subtleSurface(for: colorScheme)
                                    )
                            }
                            .selectableTile(isSelected: isSelected, cornerRadius: 12, accentColor: DesignTokens.accentTeal)
                        }
                        .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: motionPolicy.shouldReduceMotion))
                    }
                }
                .padding(.vertical, 10)
            }

            // Intervals Card
            SettingsSectionCard("Break Intervals") {
                SettingsStepperRow(
                    title: "Focus duration",
                    subtitle: "Time between eye breaks.",
                    value: $coordinator.settings.workIntervalMinutes,
                    range: 5...120,
                    formatValue: { TimeFormatting.formatMinutes($0) }
                )
                SettingsRowDivider()
                SettingsStepperRow(
                    title: "Short eye break",
                    subtitle: "Follow the 20-20-20 rule to give your eyes a quick rest.",
                    value: $coordinator.settings.shortBreakSeconds,
                    range: 10...180,
                    step: 5,
                    formatValue: { TimeFormatting.formatSeconds($0) }
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Stand-Up & Stretch Break",
                    subtitle: "Periodically upgrades an eye break into a full posture reset.",
                    icon: "figure.stand",
                    iconColor: DesignTokens.accentWarmAmber,
                    isOn: $coordinator.settings.standBreakEnabled
                )
                if coordinator.settings.standBreakEnabled {
                    SettingsRowDivider()
                    SettingsStepperRow(
                        title: "Stand break frequency",
                        value: $coordinator.settings.standBreakEveryNBreaks,
                        range: 2...8,
                        formatValue: { "Every \($0)" }
                    )
                    SettingsRowDivider()
                    SettingsStepperRow(
                        title: "Stand duration",
                        value: Binding(
                            get: { max(1, coordinator.settings.standBreakSeconds / 60) },
                            set: { coordinator.settings.standBreakSeconds = $0 * 60 }
                        ),
                        range: 1...15,
                        formatValue: { TimeFormatting.formatMinutes($0) }
                    )
                }
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Long Recovery Break",
                    subtitle: "Extended screen-free pause after multiple focus cycles.",
                    icon: "leaf.fill",
                    iconColor: DesignTokens.accentMint,
                    isOn: $coordinator.settings.longBreakEnabled
                )
                if coordinator.settings.longBreakEnabled {
                    SettingsRowDivider()
                    SettingsStepperRow(
                        title: "Long break frequency",
                        value: $coordinator.settings.longBreakEveryNBreaks,
                        range: 2...10,
                        formatValue: { "Every \($0)" }
                    )
                    SettingsRowDivider()
                    SettingsStepperRow(
                        title: "Long duration",
                        value: Binding(
                            get: { max(1, coordinator.settings.longBreakSeconds / 60) },
                            set: { coordinator.settings.longBreakSeconds = $0 * 60 }
                        ),
                        range: 1...30,
                        formatValue: { TimeFormatting.formatMinutes($0) }
                    )
                }
            }

            // Pre-Break & Nudges Card
            SettingsSectionCard("Pre-Break & Nudges") {
                SettingsToggleRow(
                    title: "Show reminder before break appears",
                    subtitle: "Floating glass heads-up pill so a break never surprises you.",
                    icon: "bell.badge",
                    iconColor: DesignTokens.accentIndigo,
                    isOn: $coordinator.settings.showPreBreakWarning
                )
                if coordinator.settings.showPreBreakWarning {
                    SettingsRowDivider()
                    SettingsStepperRow(
                        title: "Advance warning lead time",
                        value: $coordinator.settings.preBreakWarningSeconds,
                        range: 15...180,
                        step: 15,
                        formatValue: { TimeFormatting.formatSeconds($0) }
                    )
                    if coordinator.settings.autoDismissNotifications {
                        SettingsRowDivider()
                        SettingsStepperRow(
                            title: "Keep banner visible for",
                            value: $coordinator.settings.preBreakVisibleSeconds,
                            range: 5...100,
                            step: 5,
                            formatValue: { TimeFormatting.formatSeconds($0) }
                        )
                    }
                }
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Floating countdown near cursor",
                    subtitle: "Subtle luminous mini-ring during the final 15 seconds.",
                    icon: "cursorarrow.rays",
                    iconColor: DesignTokens.accentTeal,
                    isOn: $coordinator.settings.showCursorCountdown
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Overtime nudge",
                    subtitle: "Gentle check-in if you keep working far past a scheduled break.",
                    icon: "hourglass",
                    iconColor: DesignTokens.accentAmber,
                    isOn: $coordinator.settings.showOvertimeNudge
                )
                if coordinator.settings.showOvertimeNudge {
                    SettingsRowDivider()
                    SettingsStepperRow(
                        title: "Overtime threshold",
                        value: $coordinator.settings.overtimeNudgeMinutes,
                        range: 5...45,
                        step: 5,
                        formatValue: { "+\(TimeFormatting.formatMinutes($0))" }
                    )
                    if coordinator.settings.autoDismissNotifications {
                        SettingsRowDivider()
                        SettingsStepperRow(
                            title: "Keep overtime nudge visible for",
                            value: $coordinator.settings.overtimeNudgeDurationSeconds,
                            range: 9...90,
                            step: 9,
                            formatValue: { TimeFormatting.formatSeconds($0) }
                        )
                    }
                }
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Auto-dismiss interactive banners & toasts",
                    subtitle: "When off, pre-break banners and Undo toasts stay until you dismiss them.",
                    icon: "timer",
                    iconColor: DesignTokens.accentIndigo,
                    isOn: $coordinator.settings.autoDismissNotifications
                )
                if coordinator.settings.autoDismissNotifications {
                    SettingsRowDivider()
                    SettingsStepperRow(
                        title: "Natural break Undo toast duration",
                        value: $coordinator.settings.naturalBreakToastDurationSeconds,
                        range: 8...80,
                        step: 8,
                        formatValue: { TimeFormatting.formatSeconds($0) }
                    )
                }
            }

            // Skip Difficulty & Enforcement
            SettingsSectionCard("Skip Difficulty & Enforcement") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ForEach(SkipDifficulty.allCases) { diff in
                            let selected = coordinator.settings.skipDifficulty == diff
                            Button {
                                withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                                    coordinator.settings.skipDifficulty = diff
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(diff.displayName)
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        Spacer()
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 13))
                                                .foregroundStyle(skipColor(for: diff))
                                        }
                                    }
                                    Text(diff.description)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(11)
                                .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
                                .background {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(
                                            selected
                                                ? skipColor(for: diff).opacity(colorScheme == .dark ? 0.14 : 0.08)
                                                : DesignTokens.subtleSurface(for: colorScheme)
                                        )
                                }
                                .selectableTile(isSelected: selected, cornerRadius: 12, accentColor: skipColor(for: diff))
                            }
                            .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: motionPolicy.shouldReduceMotion))
                        }
                    }
                    .padding(.vertical, 6)

                    if coordinator.settings.skipDifficulty == .balanced {
                        SettingsRowDivider()
                        SettingsStepperRow(
                            title: "Mindful skip unlock delay",
                            value: $coordinator.settings.skipDelaySeconds,
                            range: 2...30,
                            formatValue: { TimeFormatting.formatSeconds($0) }
                        )
                    }

                    SettingsRowDivider()
                    SettingsToggleRow(
                        title: "Allow \"End Break\" early when nearly done",
                        subtitle: coordinator.settings.skipDifficulty == .hardcore
                            ? "Unavailable in Hardcore mode — breaks must run to completion."
                            : nil,
                        isOn: $coordinator.settings.allowEndBreakEarly
                    )
                    .disabled(coordinator.settings.skipDifficulty == .hardcore)
                    .opacity(coordinator.settings.skipDifficulty == .hardcore ? 0.5 : 1.0)
                    SettingsRowDivider()
                    SettingsToggleRow(
                        title: "Lock Mac automatically when a break starts",
                        isOn: $coordinator.settings.lockMacOnBreakStart
                    )
                    SettingsRowDivider()
                    SettingsStepperRow(
                        title: "Daily postpone limit",
                        value: $coordinator.settings.dailyPostponeLimit,
                        range: 0...20,
                        formatValue: { "\($0)" }
                    )
                    SettingsRowDivider()
                    SettingsToggleRow(
                        title: "Allow Advance Skips",
                        subtitle: coordinator.settings.skipDifficulty == .hardcore
                            ? "Unavailable in Hardcore mode — breaks cannot be skipped."
                            : "Skip an upcoming break ahead of time (-4 Screen Score each).",
                        isOn: $coordinator.settings.allowAdvanceSkip
                    )
                    .disabled(coordinator.settings.skipDifficulty == .hardcore)
                    .opacity(coordinator.settings.skipDifficulty == .hardcore ? 0.5 : 1.0)
                    if coordinator.settings.allowAdvanceSkip {
                        SettingsRowDivider()
                        SettingsStepperRow(
                            title: "Advance skip daily limit",
                            value: $coordinator.settings.dailyAdvanceSkipLimit,
                            range: 1...10,
                            formatValue: { "\($0)" }
                        )
                        .disabled(coordinator.settings.skipDifficulty == .hardcore)
                        .opacity(coordinator.settings.skipDifficulty == .hardcore ? 0.5 : 1.0)
                    }
                }
            }
        }
    }

    private func skipColor(for diff: SkipDifficulty) -> Color {
        switch diff {
        case .casual: return DesignTokens.accentMint
        case .balanced: return DesignTokens.accentTeal
        case .hardcore: return DesignTokens.accentCoral
        }
    }
}
