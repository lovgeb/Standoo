import AppKit
import CoreGraphics
import StandooCore
import SwiftUI

struct GeneralSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var screenCaptureGranted: Bool = CGPreflightScreenCaptureAccess()

    var body: some View {
        Form {
            Section("Menu Bar & Startup") {
                Toggle("Launch Standoo at login", isOn: Binding(
                    get: { coordinator.settings.launchAtLogin },
                    set: { enabled in
                        coordinator.settings.launchAtLogin = enabled
                        LaunchAtLoginManager.setEnabled(enabled)
                    }
                ))
                Picker("Menu bar display", selection: $coordinator.settings.menuBarDisplayMode) {
                    ForEach(MenuBarDisplayMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Button("Show Welcome Walkthrough Again") {
                    coordinator.showOnboarding()
                }
            }

            Section("Permissions & Privacy") {
                permissionRow(
                    title: "Screen Recording (Optional)",
                    subtitle: "Used only by Split the Screen to slide your live desktop apart.",
                    granted: screenCaptureGranted,
                    actionTitle: screenCaptureGranted ? "Open Settings" : "Request Access",
                    action: {
                        if !screenCaptureGranted {
                            let granted = CGRequestScreenCaptureAccess()
                            screenCaptureGranted = granted || CGPreflightScreenCaptureAccess()
                            if screenCaptureGranted { return }
                        }
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                )
                permissionRow(
                    title: "Calendar Access (Optional)",
                    subtitle: "Used when Pause during active calendar events is turned on.",
                    granted: CalendarMonitor.shared.hasAccess,
                    settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
                )
                permissionRow(
                    title: "Automation (Optional)",
                    subtitle: "Used for AppleScript break hooks and opt-in browser domain stats.",
                    granted: true,
                    settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
                )
            }

            Section("Local Storage") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("All data stays on your Mac").font(.body.weight(.medium))
                        Text(SettingsStore.defaultBaseDirectory().path)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.open(SettingsStore.defaultBaseDirectory())
                    }
                    .controlSize(.small)
                }
            }

            Section("About") {
                LabeledContent("App", value: "Standoo 1.0.0")
                LabeledContent("Platform", value: "Native macOS 14.0+ (SwiftUI & AppKit)")
                LabeledContent("Philosophy", value: "20-20-20 Eye Care + Stand-Up Wellness")
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            screenCaptureGranted = CGPreflightScreenCaptureAccess()
        }
    }

    private func permissionRow(
        title: String,
        subtitle: String,
        granted: Bool,
        actionTitle: String = "Open Settings",
        action: @escaping () -> Void
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(granted ? DesignTokens.accentMint : .secondary)
                    Text(title).font(.body.weight(.medium))
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(actionTitle, action: action)
                .controlSize(.small)
        }
    }

    private func permissionRow(title: String, subtitle: String, granted: Bool, settingsURL: String) -> some View {
        permissionRow(title: title, subtitle: subtitle, granted: granted) {
            if let url = URL(string: settingsURL) {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
