import StandooCore
import SwiftUI

struct ScreenBreaksSettingsView: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        Form {
            Section("Rhythm Presets") {
                Picker("Preset", selection: Binding(
                    get: { coordinator.settings.preset },
                    set: { preset in
                        var copy = coordinator.settings
                        preset.apply(to: &copy)
                        coordinator.settings = copy
                    }
                )) {
                    ForEach(BreakPreset.allCases) { preset in
                        VStack(alignment: .leading) {
                            Text(preset.displayName)
                        }.tag(preset)
                    }
                }
                Text(coordinator.settings.preset.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Intervals") {
                Stepper("Focus duration: \(coordinator.settings.workIntervalMinutes) min",
                        value: $coordinator.settings.workIntervalMinutes, in: 5...120)
                Stepper("Short eye break: \(coordinator.settings.shortBreakSeconds) sec",
                        value: $coordinator.settings.shortBreakSeconds, in: 10...180, step: 5)

                Toggle("Enable Stand-Up & Stretch break", isOn: $coordinator.settings.standBreakEnabled)
                if coordinator.settings.standBreakEnabled {
                    Stepper("Every \(coordinator.settings.standBreakEveryNBreaks) breaks",
                            value: $coordinator.settings.standBreakEveryNBreaks, in: 2...8)
                    Stepper("Stand duration: \(coordinator.settings.standBreakSeconds / 60) min",
                            value: Binding(
                                get: { max(1, coordinator.settings.standBreakSeconds / 60) },
                                set: { coordinator.settings.standBreakSeconds = $0 * 60 }
                            ), in: 1...15)
                }

                Toggle("Enable Long Break", isOn: $coordinator.settings.longBreakEnabled)
                if coordinator.settings.longBreakEnabled {
                    Stepper("Every \(coordinator.settings.longBreakEveryNBreaks) breaks",
                            value: $coordinator.settings.longBreakEveryNBreaks, in: 2...10)
                    Stepper("Long duration: \(coordinator.settings.longBreakSeconds / 60) min",
                            value: Binding(
                                get: { max(1, coordinator.settings.longBreakSeconds / 60) },
                                set: { coordinator.settings.longBreakSeconds = $0 * 60 }
                            ), in: 1...30)
                }
            }

            Section("Pre-Break & Nudges") {
                Toggle("Show reminder before break appears", isOn: $coordinator.settings.showPreBreakWarning)
                if coordinator.settings.showPreBreakWarning {
                    Stepper("Warn \(coordinator.settings.preBreakWarningSeconds)s in advance",
                            value: $coordinator.settings.preBreakWarningSeconds, in: 15...180, step: 15)
                    if coordinator.settings.autoDismissNotifications {
                        Stepper("Keep banner visible for \(coordinator.settings.preBreakVisibleSeconds)s",
                                value: $coordinator.settings.preBreakVisibleSeconds, in: 5...100, step: 5)
                    }
                }
                Toggle("Floating countdown near cursor (last 15s)", isOn: $coordinator.settings.showCursorCountdown)
                Toggle("Overtime nudge when stretching too long", isOn: $coordinator.settings.showOvertimeNudge)
                if coordinator.settings.showOvertimeNudge {
                    Stepper("Nudge after +\(coordinator.settings.overtimeNudgeMinutes) min overtime",
                            value: $coordinator.settings.overtimeNudgeMinutes, in: 5...45, step: 5)
                    if coordinator.settings.autoDismissNotifications {
                        Stepper("Keep overtime nudge visible for \(coordinator.settings.overtimeNudgeDurationSeconds)s",
                                value: $coordinator.settings.overtimeNudgeDurationSeconds, in: 9...90, step: 9)
                    }
                }
                Toggle("Auto-dismiss interactive banners & toasts", isOn: $coordinator.settings.autoDismissNotifications)
                if coordinator.settings.autoDismissNotifications {
                    Stepper("Natural break Undo toast duration: \(coordinator.settings.naturalBreakToastDurationSeconds)s",
                            value: $coordinator.settings.naturalBreakToastDurationSeconds, in: 8...80, step: 8)
                }
            }

            Section("Skip Difficulty & Enforcement") {
                Picker("Skip Difficulty", selection: $coordinator.settings.skipDifficulty) {
                    ForEach(SkipDifficulty.allCases) { diff in
                        Text(diff.displayName).tag(diff)
                    }
                }
                .pickerStyle(.segmented)
                Text(coordinator.settings.skipDifficulty.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if coordinator.settings.skipDifficulty == .balanced {
                    Stepper("Skip delay: \(coordinator.settings.skipDelaySeconds)s",
                            value: $coordinator.settings.skipDelaySeconds, in: 2...30)
                }

                Toggle("Allow \"End Break\" early when nearly done", isOn: $coordinator.settings.allowEndBreakEarly)
                Toggle("Lock Mac automatically when a break starts", isOn: $coordinator.settings.lockMacOnBreakStart)
                Stepper("Daily postpone limit: \(coordinator.settings.dailyPostponeLimit)",
                        value: $coordinator.settings.dailyPostponeLimit, in: 0...20)
                Toggle("Allow Advance Skips (-4 Screen Score each)", isOn: $coordinator.settings.allowAdvanceSkip)
                if coordinator.settings.allowAdvanceSkip {
                    Stepper("Advance skip daily limit: \(coordinator.settings.dailyAdvanceSkipLimit)",
                            value: $coordinator.settings.dailyAdvanceSkipLimit, in: 1...10)
                }
            }
        }
        .formStyle(.grouped)
    }
}
