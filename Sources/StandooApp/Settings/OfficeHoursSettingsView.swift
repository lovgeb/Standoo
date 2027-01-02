import StandooCore
import SwiftUI

struct OfficeHoursSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    private let a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(SettingsUndoBuffer.self) private var undoBuffer: SettingsUndoBuffer?

    @ScaledMetric(relativeTo: .body) private var weekdayMinWidth: CGFloat = 92
    @ScaledMetric(relativeTo: .body) private var timePickerMinWidth: CGFloat = 58

    var body: some View {
        SettingsPageContainer(tab: .officeHours) {
            SettingsSectionCard(
                "Active Hours Window",
                footer: "Overnight shifts are supported automatically — for example, 22:00 to 04:00 carries smoothly into the next morning."
            ) {
                SettingsToggleRow(
                    title: "Only show break reminders during Office Hours",
                    subtitle: "Outside these windows, Standoo pauses silently in your menu bar.",
                    icon: "clock.badge.checkmark",
                    iconColor: DesignTokens.accentIndigo,
                    isOn: $coordinator.settings.officeHours.isEnabled
                )
            }

            if coordinator.settings.officeHours.isEnabled {
                SettingsSectionCard("Weekly Schedule") {
                    VStack(spacing: 0) {
                        HStack {
                            Text("Visual coverage across 24 hours")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Copy Monday to Weekdays") {
                                applyMondayToWeekdays()
                            }
                            .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(DesignTokens.accentTeal)
                        }
                        .padding(.vertical, 8)

                        SettingsRowDivider()

                        ForEach(Array(coordinator.settings.officeHours.schedules.enumerated()), id: \.element.id) { idx, _ in
                            if idx > 0 { SettingsRowDivider() }
                            dayRow(schedule: $coordinator.settings.officeHours.schedules[idx])
                        }
                    }
                }
            }
        }
    }

    private func dayRow(schedule: Binding<DaySchedule>) -> some View {
        let day = schedule.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                HiddenLabelToggle("Enable \(day.weekdayName)", isOn: schedule.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(DesignTokens.accentTeal)

                Text(day.weekdayName)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(day.isEnabled ? .primary : .secondary)
                    .frame(minWidth: weekdayMinWidth, alignment: .leading)

                if day.isEnabled {
                    timePicker(dayName: day.weekdayName, boundary: "start", hour: schedule.startHour, minute: schedule.startMinute)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .decorativeAccessibilityHidden()
                    timePicker(dayName: day.weekdayName, boundary: "end", hour: schedule.endHour, minute: schedule.endMinute)
                    if day.isAllDay {
                        SettingsPillBadge(text: "All Day", color: DesignTokens.textMint, icon: "sun.max.fill")
                    } else if day.isOvernight {
                        SettingsPillBadge(text: "Overnight", color: DesignTokens.textIndigo, icon: "moon.stars.fill")
                    }
                } else {
                    Text("Day off · reminders paused")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            if day.isEnabled {
                dayTimelineBar(for: day)
            }
        }
        .padding(.vertical, 10)
    }

    private func dayTimelineBar(for day: DaySchedule) -> some View {
        let startFrac = CGFloat(day.startHour * 60 + day.startMinute) / 1440.0
        let endFrac = CGFloat(day.endHour * 60 + day.endMinute) / 1440.0

        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))

                if day.isAllDay {
                    Capsule(style: .continuous)
                        .fill(DesignTokens.softGradient)
                        .frame(width: geo.size.width)
                } else if day.isOvernight {
                    Capsule(style: .continuous)
                        .fill(DesignTokens.accentIndigo.opacity(0.65))
                        .frame(width: max(4, geo.size.width * endFrac))
                    Capsule(style: .continuous)
                        .fill(DesignTokens.softGradient)
                        .frame(width: max(4, geo.size.width * (1.0 - startFrac)))
                        .offset(x: geo.size.width * startFrac)
                } else {
                    Capsule(style: .continuous)
                        .fill(DesignTokens.softGradient)
                        .frame(width: max(6, geo.size.width * max(0.01, endFrac - startFrac)))
                        .offset(x: geo.size.width * startFrac)
                }
            }
        }
        .frame(height: 5)
        .padding(.leading, 44)
    }

    private func timePicker(
        dayName: String,
        boundary: String,
        hour: Binding<Int>,
        minute: Binding<Int>
    ) -> some View {
        HStack(spacing: 2) {
            HiddenLabelPicker("\(dayName) \(boundary) hour", selection: hour) {
                ForEach(0..<24, id: \.self) { h in
                    Text(String(format: "%02d", h)).tag(h)
                }
            }
            .frame(minWidth: timePickerMinWidth)

            Text(":")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .decorativeAccessibilityHidden()

            HiddenLabelPicker("\(dayName) \(boundary) minute", selection: minute) {
                ForEach([0, 15, 30, 45], id: \.self) { m in
                    Text(String(format: "%02d", m)).tag(m)
                }
            }
            .frame(minWidth: timePickerMinWidth)
        }
    }

    private func applyMondayToWeekdays() {
        guard let monday = coordinator.settings.officeHours.schedules.first(where: { $0.weekday == 2 }) else { return }
        let previousSchedules = coordinator.settings.officeHours.schedules
        for idx in coordinator.settings.officeHours.schedules.indices {
            let wd = coordinator.settings.officeHours.schedules[idx].weekday
            if (2...6).contains(wd) {
                coordinator.settings.officeHours.schedules[idx].isEnabled = monday.isEnabled
                coordinator.settings.officeHours.schedules[idx].startHour = monday.startHour
                coordinator.settings.officeHours.schedules[idx].startMinute = monday.startMinute
                coordinator.settings.officeHours.schedules[idx].endHour = monday.endHour
                coordinator.settings.officeHours.schedules[idx].endMinute = monday.endMinute
            }
        }
        if coordinator.settings.officeHours.schedules != previousSchedules {
            undoBuffer?.register(message: "Copied Monday schedule to weekdays") {
                coordinator.settings.officeHours.schedules = previousSchedules
            }
        }
    }
}
