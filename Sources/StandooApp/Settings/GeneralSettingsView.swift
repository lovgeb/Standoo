import AppKit
import StandooCore
import SwiftUI

struct GeneralSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    let permissions: SystemPermissionsManager
    private let motionPolicy = MotionPolicy.shared
    @Environment(\.colorScheme) private var colorScheme

    init(coordinator: AppCoordinator) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self.permissions = coordinator.permissions
    }

    var body: some View {
        SettingsPageContainer(tab: .general) {
            // Settings Recovery Notice
            if let backupURL = coordinator.corruptSettingsBackupURL {
                SettingsSectionCard("Settings Recovery") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(DesignTokens.accentAmber)
                                .decorativeAccessibilityHidden()
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Previous settings couldn't be read and were reset to defaults")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                Text("Standoo saved a backup copy of your previous settings.")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                TechnicalDetailsDisclosure("Backup file: \(backupURL.lastPathComponent)")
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
                    .padding(.vertical, 8)
                }
            }

            // Storage Save Error Notice
            if let saveError = coordinator.settingsSaveErrorMessage {
                SettingsSectionCard("Storage Warning") {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(DesignTokens.accentCoral)
                            .decorativeAccessibilityHidden()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Could not save settings to disk")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Text(saveError)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Reveal Folder") {
                            NSWorkspace.shared.open(SettingsStore.defaultBaseDirectory())
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 8)
                }
            }

            // Menu Bar & Startup
            SettingsSectionCard("Menu Bar & Startup") {
                VStack(alignment: .leading, spacing: 4) {
                    SettingsToggleRow(
                        title: "Launch Standoo at login",
                        subtitle: "Quietly starts in the background when you sign in.",
                        icon: "arrow.up.forward.app",
                        iconColor: DesignTokens.accentTeal,
                        isOn: Binding(
                            get: { permissions.launchAtLoginStatus.isEffectivelyEnabled },
                            set: { enabled in
                                coordinator.setLaunchAtLogin(enabled)
                            }
                        )
                    )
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
                        .padding(.leading, 38)
                        .padding(.bottom, 6)
                    }
                }
                SettingsRowDivider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Menu Bar Display")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.top, 8)

                    HStack(spacing: 10) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            let selected = coordinator.settings.menuBarDisplayMode == mode
                            Button {
                                withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                                    coordinator.settings.menuBarDisplayMode = mode
                                }
                            } label: {
                                VStack(spacing: 8) {
                                    HStack(spacing: 5) {
                                        if mode != .timeOnly {
                                            Image(systemName: "eye")
                                                .font(.system(size: 12, weight: .semibold))
                                        }
                                        if mode != .iconOnly {
                                            Text("14:20")
                                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                                .monospacedDigit()
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule(style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.07)))
                                    .decorativeAccessibilityHidden()

                                    Text(mode.displayName)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundStyle(selected ? .primary : .secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(
                                            selected
                                                ? DesignTokens.accentTeal.opacity(colorScheme == .dark ? 0.14 : 0.08)
                                                : DesignTokens.subtleSurface(for: colorScheme)
                                        )
                                )
                                .selectableTile(isSelected: selected, cornerRadius: 11, accentColor: DesignTokens.accentTeal)
                            }
                            .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: motionPolicy.shouldReduceMotion))
                            .accessibilityLabel("Menu bar display: \(mode.displayName)")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(.bottom, 8)
                }

                SettingsRowDivider()
                SettingsRow(
                    title: "Welcome Walkthrough",
                    subtitle: "Revisit Standoo's quick setup and preset picker.",
                    icon: "sparkles",
                    iconColor: DesignTokens.accentOrchid
                ) {
                    Button("Show Again") {
                        coordinator.showOnboarding()
                    }
                    .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                }
            }

            // Permissions & Privacy
            SettingsSectionCard(
                "Permissions & Privacy",
                headerTrailing: {
                    Button("Refresh") {
                        permissions.refreshAll(browserPreferences: coordinator.settings.browserTracking)
                    }
                    .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(DesignTokens.accentTeal)
                },
                content: {
                    // Screen Recording
                SettingsRow(
                    title: "Screen Recording (Optional)",
                    subtitle: "Used only by Split the Screen to slide your live desktop apart."
                ) {
                    HStack(spacing: 8) {
                        SettingsPillBadge(
                            text: permissions.screenRecordingGranted ? "Granted" : "Optional",
                            color: permissions.screenRecordingGranted ? DesignTokens.accentMint : .secondary,
                            icon: permissions.screenRecordingGranted ? "checkmark.circle.fill" : "circle.dashed"
                        )
                        if !permissions.screenRecordingGranted {
                            Button("Request Access") {
                                permissions.requestScreenRecordingAccess()
                            }
                            .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.16)))
                        }
                        settingsOpenButton("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                    }
                }

                SettingsRowDivider()

                // Calendar Access
                SettingsRow(
                    title: "Calendar Access (Optional)",
                    subtitle: calendarSubtitle
                ) {
                    HStack(spacing: 8) {
                        SettingsPillBadge(
                            text: calendarBadgeText,
                            color: calendarColor,
                            icon: calendarIcon
                        )
                        if permissions.calendarState == .notDetermined {
                            Button("Grant Access") {
                                permissions.requestCalendarAccess()
                            }
                            .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.16)))
                        }
                        settingsOpenButton("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
                    }
                }

                SettingsRowDivider()

                // Automation
                VStack(alignment: .leading, spacing: 6) {
                    SettingsRow(
                        title: "Screen Recording (Optional)",
                        subtitle: "Used only by Split the Screen to slide your live desktop apart."
                    ) {
                        HStack(spacing: 8) {
                            SettingsPillBadge(
                                text: permissions.screenRecordingGranted ? "Granted" : "Optional",
                                color: permissions.screenRecordingGranted ? DesignTokens.accentMint : .secondary,
                                icon: permissions.screenRecordingGranted ? "checkmark.circle.fill" : "circle.dashed"
                            )
                            if !permissions.screenRecordingGranted {
                                Button("Request Access") {
                                    permissions.requestScreenRecordingAccess()
                                }
                                .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.16)))
                            }
                            settingsOpenButton("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                        }
                    }

                    if !permissions.deniedAutomationBundleIDs.isEmpty {
                        let deniedNames = coordinator.settings.browserTracking
                            .filter { permissions.deniedAutomationBundleIDs.contains($0.bundleIdentifier) }
                            .map { $0.displayName }
                        let summary = deniedNames.isEmpty
                            ? permissions.deniedAutomationBundleIDs.sorted().joined(separator: ", ")
                            : deniedNames.joined(separator: ", ")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(
                                "Blocked by macOS Automation permission: \(summary). "
                                    + "Enable Standoo in System Settings → Privacy & Security → Automation, then click Retry."
                            )
                            .font(.caption)
                            .foregroundStyle(DesignTokens.accentAmber)
                            TechnicalDetailsDisclosure("System permission error: TCC -1743")
                        }
                        .padding(.bottom, 8)
                    }

                    SettingsRowDivider()

                    // Automation
                    VStack(alignment: .leading, spacing: 6) {
                        SettingsRow(
                            title: "Automation (Optional)",
                            subtitle: automationSubtitle
                        ) {
                            HStack(spacing: 8) {
                                SettingsPillBadge(
                                    text: automationBadgeText,
                                    color: automationColor,
                                    icon: automationIcon
                                )
                                if permissions.aggregateAutomationState == .denied {
                                    Button("Retry") {
                                        permissions.retryAutomation()
                                    }
                                    .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule(style: .continuous).fill(DesignTokens.accentAmber.opacity(0.18)))
                                }
                                settingsOpenButton("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                            }
                        }

                        if !permissions.deniedAutomationBundleIDs.isEmpty {
                            let deniedNames = coordinator.settings.browserTracking
                                .filter { permissions.deniedAutomationBundleIDs.contains($0.bundleIdentifier) }
                                .map { $0.displayName }
                            let summary =
                                deniedNames.isEmpty
                                ? permissions.deniedAutomationBundleIDs.sorted().joined(separator: ", ")
                                : deniedNames.joined(separator: ", ")
                            Text("Blocked by macOS Automation (TCC -1743): \(summary). Enable Standoo in Privacy & Security → Automation, then click Retry.")
                                .font(.caption)
                                .foregroundStyle(DesignTokens.accentAmber)
                                .padding(.bottom, 8)
                        }
                    }
                })

            // Local Storage
            SettingsSectionCard("Local Storage") {
                SettingsRow(
                    title: "All data stays on your Mac",
                    subtitle: SettingsStore.defaultBaseDirectory().path,
                    icon: "internaldrive",
                    iconColor: DesignTokens.accentIndigo
                ) {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.open(SettingsStore.defaultBaseDirectory())
                    }
                    .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                }

                SettingsRowDivider()

                SettingsRow(
                    title: "Settings Backup & Reset",
                    subtitle: "Export a copy of your preferences, import a backup, or restore defaults.",
                    icon: "externaldrive.badge.checkmark",
                    iconColor: DesignTokens.accentTeal
                ) {
                    HStack(spacing: 8) {
                        Button("Export…") {
                            coordinator.exportSettingsInteractive()
                        }
                        .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))

                        Button("Import…") {
                            coordinator.importSettingsInteractive()
                        }
                        .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))

                        Button("Reset…", role: .destructive) {
                            coordinator.resetSettingsToDefaultsInteractive()
                        }
                        .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(DesignTokens.accentCoral)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule(style: .continuous).fill(DesignTokens.accentCoral.opacity(0.14)))
                    }
                }
            }

            // About
            SettingsSectionCard("About Standoo") {
                HStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(DesignTokens.standooAuroraGradient)
                            .frame(width: 52, height: 52)
                            .shadow(color: DesignTokens.accentTeal.opacity(0.32), radius: 10, x: 0, y: 4)
                        Image(systemName: "eye.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("Standoo")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                            SettingsPillBadge(text: coordinator.updater.formattedVersionBadge, color: DesignTokens.accentTeal)
                        }
                        Text("Native macOS 14.0+ · 20-20-20 Eye Care & Stand-Up Wellness")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 10)

                SettingsRowDivider()

                SettingsToggleRow(
                    title: "Automatically check for updates",
                    subtitle: "Checks GitHub Releases at most once every 24 hours.",
                    icon: "arrow.triangle.2.circlepath",
                    iconColor: DesignTokens.accentMint,
                    isOn: $coordinator.settings.automaticallyCheckForUpdates
                )

                SettingsRowDivider()

                SettingsRow(
                    title: "Software Updates",
                    subtitle: coordinator.updater.statusSummaryText,
                    icon: "arrow.down.circle",
                    iconColor: DesignTokens.accentTeal
                ) {
                    HStack(spacing: 8) {
                        if let version = coordinator.updater.availableUpdateVersion {
                            SettingsPrimaryActionButton(
                                title: "Download v\(version.description)",
                                icon: "arrow.down",
                                size: .compact
                            ) {
                                coordinator.updater.openAvailableUpdate()
                            }
                        }
                        Button(coordinator.updater.isChecking ? "Checking…" : "Check for Updates") {
                            coordinator.checkForUpdates(userInitiated: true)
                        }
                        .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                        .disabled(coordinator.updater.isChecking)
                    }
                }

                SettingsRowDivider()

                SettingsRow(
                    title: "Support & Diagnostics",
                    subtitle: "Export a privacy-redacted report or open the feedback page.",
                    icon: "stethoscope",
                    iconColor: DesignTokens.accentIndigo
                ) {
                    HStack(spacing: 8) {
                        Button("Export Diagnostics…") {
                            coordinator.exportDiagnostics()
                        }
                        .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))

                        Button("Send Feedback…") {
                            coordinator.openFeedbackPage()
                        }
                        .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    }
                }
            }
        }
        .onAppear {
            permissions.refreshAll(browserPreferences: coordinator.settings.browserTracking)
        }
    }

    private func settingsOpenButton(_ urlString: String) -> some View {
        Button("Open Settings") {
            permissions.openSystemSettings(urlString)
        }
        .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: motionPolicy.shouldReduceMotion))
        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
    }

    private var calendarIcon: String {
        switch permissions.calendarState {
        case .granted: return "checkmark.circle.fill"
        case .denied, .restricted: return "exclamationmark.triangle.fill"
        case .notDetermined: return "circle.dashed"
        }
    }

    private var calendarBadgeText: String {
        switch permissions.calendarState {
        case .granted: return "Granted"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Optional"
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

    private var automationBadgeText: String {
        switch permissions.aggregateAutomationState {
        case .granted: return "Granted"
        case .denied: return "Denied"
        case .notDetermined, .noneConfigured: return "Optional"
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
