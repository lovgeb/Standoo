import SwiftUI

struct SettingsRootView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        NavigationSplitView {
            List(selection: $coordinator.selectedSettingsTab) {
                Section("Overview") {
                    row(for: .stats)
                }
                Section("Breaks") {
                    row(for: .screenBreaks)
                    row(for: .plannedBreaks)
                    row(for: .breakScreen)
                    row(for: .wellness)
                }
                Section("Smart Timing") {
                    row(for: .smartPause)
                    row(for: .officeHours)
                }
                Section("System") {
                    row(for: .soundsAndShortcuts)
                    row(for: .automations)
                    row(for: .general)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 240)
        } detail: {
            Group {
                switch coordinator.selectedSettingsTab {
                case .stats:
                    StatsDashboardView(coordinator: coordinator)
                case .screenBreaks:
                    ScreenBreaksSettingsView(coordinator: coordinator)
                case .plannedBreaks:
                    PlannedBreaksSettingsView(coordinator: coordinator)
                case .breakScreen:
                    BreakScreenSettingsView(coordinator: coordinator)
                case .wellness:
                    WellnessSettingsView(coordinator: coordinator)
                case .smartPause:
                    SmartPauseSettingsView(coordinator: coordinator)
                case .officeHours:
                    OfficeHoursSettingsView(coordinator: coordinator)
                case .soundsAndShortcuts:
                    SoundsAndShortcutsSettingsView(coordinator: coordinator)
                case .automations:
                    AutomationsSettingsView(coordinator: coordinator)
                case .general:
                    GeneralSettingsView(coordinator: coordinator)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 780, minHeight: 540)
    }

    private func row(for tab: SettingsTab) -> some View {
        Label(tab.title, systemImage: tab.symbolName)
            .tag(tab)
    }
}
