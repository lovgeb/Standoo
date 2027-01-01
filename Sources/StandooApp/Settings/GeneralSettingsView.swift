import AppKit
import StandooCore
import SwiftUI

struct GeneralSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject var permissions: SystemPermissionsManager
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme

    init(coordinator: AppCoordinator) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self._permissions = ObservedObject(wrappedValue: coordinator.permissions)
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
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Previous settings.json was corrupted and reset to defaults")
                                    .scaledFont(size: 13, weight: .semibold, design: .rounded)
                                Text("Backup saved to \(backupURL.lastPathComponent).")
                                    .scaledFont(size: 11.5)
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
                                .scaledFont(size: 13, weight: .semibold, design: .rounded)
                            Text(saveError)
                                .scaledFont(size: 11.5)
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
                        .scaledFont(size: 13, weight: .medium)
                        .padding(.top, 8)

                    HStack(spacing: 10) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            let selected = coordinator.settings.menuBarDisplayMode == mode
                            Button {
                                withAnimation(MotionTokens.settingsGridAndStep) {
                                    coordinator.settings.menuBarDisplayMode = mode
                                }
                            } label: {
                                VStack(spacing: 8) {
                                    HStack(spacing: 5) {
                                        if mode != .timeOnly {
                                            Image(systemName: "eye")
                                                .scaledFont(size: 12, weight: .semibold)
                                        }
                                        if mode != .iconOnly {
                                            Text("14:20")
                                                .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                                                .monospacedDigit()
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule(style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.07)))
                                    .decorativeAccessibilityHidden()

                                    Text(mode.displayName)
                                        .scaledFont(size: 11, weight: .semibold, design: .rounded)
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
                            .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: a11y.isReduceMotionEnabled))
                            .accessibilityLabel("Menu bar display: \(mode.displayName)")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(.bottom, 8)
                }

                SettingsRowDivider()
                SettingsRow(
                    title: "Welcome Walkthrough",
                    subtitle: "Revisit Standoo's atmospheric setup & live wellness demos.",
                    icon: "sparkles",
                    iconColor: DesignTokens.accentOrchid
                ) {
                    Button("Show Again") {
                        coordinator.showOnboarding()
                    }
                    .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                    .scaledFont(size: 12, weight: .semibold, design: .rounded)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .minimumHitTarget(minSize: 24)
                }
            }

            // Appearance & Text Size
            SettingsSectionCard(
                "Appearance & Text Size",
                footer: "Scale interface text up to 200% across Settings, Quick Look, and break overlays without clipping."
            ) {
                SettingsRow(
                    title: "Text Size",
                    subtitle: "Adjusts typography scale across Standoo.",
                    icon: "textformat.size",
                    iconColor: DesignTokens.accentTeal
                ) {
                    HStack(spacing: 10) {
                        Slider(
                            value: Binding(
                                get: { coordinator.settings.textScale },
                                set: { coordinator.settings.textScale = AppSettings.clampTextScale($0) }
                            ),
                            in: AppSettings.minimumTextScale...AppSettings.maximumTextScale,
                            step: 0.1
                        )
                        .frame(width: 150)
                        .tint(DesignTokens.accentTeal)
                        .accessibilityLabel("Text Size")
                        .accessibilityValue("\(Int((coordinator.settings.textScale * 100).rounded()))%")

                        Text("\(Int((coordinator.settings.textScale * 100).rounded()))%")
                            .scaledFont(size: 12, weight: .semibold, design: .rounded)
                            .monospacedDigit()
                            .frame(minWidth: 42, alignment: .trailing)

                        Button("Reset") {
                            coordinator.settings.textScale = AppSettings.minimumTextScale
                            AccessibilityAnnouncer.shared.announce("Text size reset to 100 percent.", priority: .medium)
                        }
                        .buttonStyle(.plain)
                        .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                        .foregroundStyle(coordinator.settings.textScale > AppSettings.minimumTextScale ? DesignTokens.accentTeal : .secondary)
                        .minimumHitTarget(minSize: 24)
                        .disabled(coordinator.settings.textScale <= AppSettings.minimumTextScale)
                        .accessibilityLabel("Reset text size to 100%")
                    }
                }
            }

            // Permissions & Privacy
            SettingsSectionCard(
                "Permissions & Privacy",
                headerTrailing: {
                    Button("Refresh") {
                        permissions.refreshAll(browserPreferences: coordinator.settings.browserTracking)
                        AccessibilityAnnouncer.shared.announce("Permissions status refreshed.", priority: .medium)
                    }
                    .buttonStyle(.plain)
                    .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                    .foregroundStyle(DesignTokens.accentTeal)
                    .minimumHitTarget(minSize: 24)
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
                                AccessibilityAnnouncer.shared.announce("Requested Screen Recording access.", priority: .medium)
                            }
                            .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                            .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.16)))
                            .minimumHitTarget(minSize: 24)
                        }
                        settingsOpenButton(
                            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
                            accessibilityLabel: "Open Screen Recording Settings"
                        )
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
                                AccessibilityAnnouncer.shared.announce("Requested Calendar access.", priority: .medium)
                            }
                            .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                            .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.16)))
                            .minimumHitTarget(minSize: 24)
                        }
                        settingsOpenButton(
                            "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars",
                            accessibilityLabel: "Open Calendar Settings"
                        )
                    }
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
                                    AccessibilityAnnouncer.shared.announce("Retrying Automation permission check.", priority: .medium)
                                }
                                .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                                .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule(style: .continuous).fill(DesignTokens.accentAmber.opacity(0.18)))
                                .minimumHitTarget(minSize: 24)
                            }
                            settingsOpenButton(
                                "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation",
                                accessibilityLabel: "Open Automation Settings"
                            )
                        }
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
                    .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                    .scaledFont(size: 12, weight: .semibold, design: .rounded)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .minimumHitTarget(minSize: 24)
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
                            .scaledFont(size: 24, weight: .semibold)
                            .foregroundStyle(.white)
                            .decorativeAccessibilityHidden()
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("Standoo")
                                .scaledFont(size: 16, weight: .bold, design: .rounded)
                            SettingsPillBadge(text: "v1.0.0", color: DesignTokens.accentTeal)
                        }
                        Text("Native macOS 14.0+ · 20-20-20 Eye Care & Stand-Up Wellness")
                            .scaledFont(size: 12)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 10)
            }
        }
        .onAppear {
            permissions.refreshAll(browserPreferences: coordinator.settings.browserTracking)
        }
        .onChange(of: permissions.calendarState) { _, newValue in
            AccessibilityAnnouncer.shared.announce("Calendar permission: \(calendarBadgeText).", priority: .medium)
            _ = newValue
        }
        .onChange(of: permissions.screenRecordingGranted) { _, granted in
            AccessibilityAnnouncer.shared.announce(
                "Screen Recording permission: \(granted ? "Granted" : "Not granted").",
                priority: .medium
            )
        }
    }

    private func settingsOpenButton(_ urlString: String, accessibilityLabel: String) -> some View {
        Button("Open Settings") {
            permissions.openSystemSettings(urlString)
        }
        .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
        .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
        .minimumHitTarget(minSize: 24)
        .accessibilityLabel(accessibilityLabel)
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
