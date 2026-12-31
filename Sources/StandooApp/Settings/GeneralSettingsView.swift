import AppKit
import StandooCore
import SwiftUI

struct GeneralSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject var permissions: SystemPermissionsManager

    init(coordinator: AppCoordinator) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self._permissions = ObservedObject(wrappedValue: coordinator.permissions)
    }

    var body: some View {
        Form {
            if let backupURL = coordinator.corruptSettingsBackupURL {
                Section("Settings Recovery") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(DesignTokens.accentAmber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Previous settings.json was corrupted and reset to defaults")
                                    .font(.body.weight(.medium))
                                Text("Backup saved to \(backupURL.lastPathComponent).")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        HStack(spacing: 8) {
                            Button("Reveal Backup in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([backupURL])
                            }
                            .controlSize(.small)
                            Button("Dismiss") {
                                coordinator.dismissCorruptSettingsNotice()
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            if let saveError = coordinator.settingsSaveErrorMessage {
                Section("Storage Warning") {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(DesignTokens.accentCoral)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Could not save settings to disk")
                                .font(.body.weight(.medium))
                            Text(saveError)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Reveal Folder") {
                            NSWorkspace.shared.open(SettingsStore.defaultBaseDirectory())
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section("Menu Bar & Startup") {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Launch Standoo at login", isOn: Binding(
                        get: { permissions.launchAtLoginStatus.isEffectivelyEnabled },
                        set: { enabled in
                            coordinator.setLaunchAtLogin(enabled)
                        }
                    ))
                    if let message = permissions.launchAtLoginMessage {
                        HStack(spacing: 8) {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(DesignTokens.accentAmber)
                            if permissions.launchAtLoginStatus == .requiresApproval {
                                Spacer()
                                Button("Open Login Items") {
                                    permissions.openSystemSettings("x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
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
                // Screen Recording
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: permissions.screenRecordingGranted ? "checkmark.circle.fill" : "circle.dashed")
                                .foregroundStyle(permissions.screenRecordingGranted ? DesignTokens.accentMint : .secondary)
                            Text("Screen Recording (Optional)").font(.body.weight(.medium))
                        }
                        Text("Used only by Split the Screen to slide your live desktop apart.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !permissions.screenRecordingGranted {
                        Button("Request Access") {
                            permissions.requestScreenRecordingAccess()
                        }
                        .controlSize(.small)
                    }
                    Button("Open Settings") {
                        permissions.openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                    }
                    .controlSize(.small)
                }

                // Calendar Access
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: calendarIcon)
                                .foregroundStyle(calendarColor)
                            Text("Calendar Access (Optional)").font(.body.weight(.medium))
                        }
                        Text(calendarSubtitle)
                            .font(.caption)
                            .foregroundStyle(
                                permissions.calendarState == .denied || permissions.calendarState == .restricted
                                    ? DesignTokens.accentAmber
                                    : .secondary
                            )
                    }
                    Spacer()
                    if permissions.calendarState == .notDetermined {
                        Button("Grant Access") {
                            permissions.requestCalendarAccess()
                        }
                        .controlSize(.small)
                    }
                    Button("Open Settings") {
                        permissions.openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
                    }
                    .controlSize(.small)
                }

                // Automation
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Image(systemName: automationIcon)
                                    .foregroundStyle(automationColor)
                                Text("Automation (Optional)").font(.body.weight(.medium))
                            }
                            Text(automationSubtitle)
                                .font(.caption)
                                .foregroundStyle(permissions.aggregateAutomationState == .denied ? DesignTokens.accentAmber : .secondary)
                        }
                        Spacer()
                        if permissions.aggregateAutomationState == .denied {
                            Button("Retry") {
                                permissions.retryAutomation()
                            }
                            .controlSize(.small)
                        }
                        Button("Open Settings") {
                            permissions.openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                        }
                        .controlSize(.small)
                    }

                    if !permissions.deniedAutomationBundleIDs.isEmpty {
                        let deniedNames = coordinator.settings.browserTracking
                            .filter { permissions.deniedAutomationBundleIDs.contains($0.bundleIdentifier) }
                            .map { $0.displayName }
                        let summary = deniedNames.isEmpty
                            ? permissions.deniedAutomationBundleIDs.sorted().joined(separator: ", ")
                            : deniedNames.joined(separator: ", ")
                        Text("Blocked by macOS Automation (TCC -1743): \(summary). Enable Standoo in Privacy & Security → Automation, then click Retry.")
                            .font(.caption)
                            .foregroundStyle(DesignTokens.accentAmber)
                    }
                }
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
        .onAppear {
            permissions.refreshAll(browserPreferences: coordinator.settings.browserTracking)
        }
    }

    private var calendarIcon: String {
        switch permissions.calendarState {
        case .granted: return "checkmark.circle.fill"
        case .denied, .restricted: return "exclamationmark.triangle.fill"
        case .notDetermined: return "circle.dashed"
        }
    }

    private var calendarColor: Color {
        switch permissions.calendarState {
        case .granted: return DesignTokens.accentMint
        case .denied, .restricted: return DesignTokens.accentAmber
        case .notDetermined: return .secondary
        }
    }

    private var calendarSubtitle: String {
        switch permissions.calendarState {
        case .granted:
            return "Granted — active calendar events can pause breaks automatically."
        case .notDetermined:
            return "Used when Pause during active calendar events is turned on."
        case .denied:
            return "Denied in System Settings. Re-enable Standoo under Privacy & Security → Calendars."
        case .restricted:
            return "Restricted by macOS Screen Time or device policy."
        }
    }

    private var automationIcon: String {
        switch permissions.aggregateAutomationState {
        case .granted: return "checkmark.circle.fill"
        case .denied: return "exclamationmark.triangle.fill"
        case .notDetermined, .noneConfigured: return "circle.dashed"
        }
    }

    private var automationColor: Color {
        switch permissions.aggregateAutomationState {
        case .granted: return DesignTokens.accentMint
        case .denied: return DesignTokens.accentAmber
        case .notDetermined, .noneConfigured: return .secondary
        }
    }

    private var automationSubtitle: String {
        switch permissions.aggregateAutomationState {
        case .granted:
            return "Granted for at least one enabled browser or automation target."
        case .denied:
            return "Automation permission was denied for an enabled browser."
        case .notDetermined:
            return "Not yet verified — macOS will prompt when an enabled browser is active."
        case .noneConfigured:
            return "Used for AppleScript break hooks and opt-in browser domain stats."
        }
    }
}
