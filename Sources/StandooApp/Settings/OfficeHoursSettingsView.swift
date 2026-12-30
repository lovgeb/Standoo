import StandooCore
import SwiftUI

struct OfficeHoursSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator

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
                                .frame(width: 120, alignment: .leading)
                            if day.isEnabled {
                                timePicker(hour: $day.startHour, minute: $day.startMinute)
                                Text("→").foregroundStyle(.secondary)
                                timePicker(hour: $day.endHour, minute: $day.endMinute)
                                if day.isOvernight {
                                    Text("Overnight")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(DesignTokens.accentIndigo)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(DesignTokens.accentIndigo.opacity(0.14)))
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

    private func timePicker(hour: Binding<Int>, minute: Binding<Int>) -> some View {
        HStack(spacing: 2) {
            Picker("", selection: hour) {
                ForEach(0..<24, id: \.self) { h in
                    Text(String(format: "%02d", h)).tag(h)
                }
            }
            .labelsHidden()
            .frame(width: 58)
            Text(":")
            Picker("", selection: minute) {
                ForEach([0, 15, 30, 45], id: \.self) { m in
                    Text(String(format: "%02d", m)).tag(m)
                }
            }
            .labelsHidden()
            .frame(width: 58)
        }
    }
}
