import StandooCore
import SwiftUI

struct OfficeHoursSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator

    @ScaledMetric(relativeTo: .body) private var weekdayMinWidth: CGFloat = 120
    @ScaledMetric(relativeTo: .body) private var timePickerMinWidth: CGFloat = 58

    var body: some View {
        Form {
            Section {
                Toggle("Only show break reminders during Office Hours", isOn: $coordinator.settings.officeHours.isEnabled)
                Text("Overnight shifts are supported automatically — for example, 22:00 to 04:00 carries into the early morning of the next day.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if coordinator.settings.officeHours.isEnabled {
                Section("Weekly Schedule") {
                    ForEach($coordinator.settings.officeHours.schedules) { $day in
                        HStack(spacing: 12) {
                            Toggle(day.weekdayName, isOn: $day.isEnabled)
                                .frame(minWidth: weekdayMinWidth, alignment: .leading)
                            if day.isEnabled {
                                timePicker(
                                    dayName: day.weekdayName,
                                    boundary: "start",
                                    hour: $day.startHour,
                                    minute: $day.startMinute
                                )
                                Text("→")
                                    .foregroundStyle(.secondary)
                                    .decorativeAccessibilityHidden()
                                timePicker(
                                    dayName: day.weekdayName,
                                    boundary: "end",
                                    hour: $day.endHour,
                                    minute: $day.endMinute
                                )
                                if day.isOvernight {
                                    Text("Overnight")
                                        .font(DesignTokens.Typography.caption2Emphasis)
                                        .foregroundStyle(DesignTokens.textIndigo)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(DesignTokens.overnightPillFill))
                                }
                            } else {
                                Text("Off")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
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
                .decorativeAccessibilityHidden()

            HiddenLabelPicker("\(dayName) \(boundary) minute", selection: minute) {
                ForEach([0, 15, 30, 45], id: \.self) { m in
                    Text(String(format: "%02d", m)).tag(m)
                }
            }
            .frame(minWidth: timePickerMinWidth)
        }
    }
}
