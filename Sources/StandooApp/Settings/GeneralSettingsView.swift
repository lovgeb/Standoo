import AppKit
import CoreGraphics
import StandooCore
import SwiftUI

struct GeneralSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var screenCaptureGranted = CGPreflightScreenCaptureAccess()
    @State private var calendarGranted = CalendarMonitor.shared.hasAccess

    var body: some View {
        SettingsPageContainer(tab: .general) {
            // Menu Bar & Startup
            SettingsSectionCard("Menu Bar & Startup") {
                SettingsToggleRow(
                    title: "Launch Standoo at login",
                    subtitle: "Quietly starts in the background when you sign in.",
                    icon: "arrow.up.forward.app",
                    iconColor: DesignTokens.accentTeal,
                    isOn: Binding(
                        get: { coordinator.settings.launchAtLogin },
                        set: { enabled in
                            coordinator.settings.launchAtLogin = enabled
                            LaunchAtLoginManager.setEnabled(enabled)
                        }
                    )
                )
                SettingsRowDivider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Menu Bar Display")
                        .font(.system(size: 13, weight: .medium))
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

                                    Text(mode.displayName)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundStyle(selected ? .primary : .secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(selected ? DesignTokens.accentTeal.opacity(colorScheme == .dark ? 0.14 : 0.08) : DesignTokens.subtleSurface(for: colorScheme))
                                )
                                .selectableTile(isSelected: selected, cornerRadius: 11, accentColor: DesignTokens.accentTeal)
                            }
                            .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: a11y.isReduceMotionEnabled))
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
                        screenCaptureGranted = CGPreflightScreenCaptureAccess()
                        calendarGranted = CalendarMonitor.shared.hasAccess
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(DesignTokens.accentTeal)
                }
            ) {
                permissionRow(
                    title: "Screen Recording",
                    subtitle: "Used only by Split the Screen to slide your live desktop apart.",
                    granted: screenCaptureGranted,
                    settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
                )
                SettingsRowDivider()
                permissionRow(
                    title: "Calendar Access",
                    subtitle: "Used when pausing breaks during active calendar events.",
                    granted: calendarGranted,
                    settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
                )
                SettingsRowDivider()
                permissionRow(
                    title: "Automation",
                    subtitle: "Used for AppleScript break hooks and opt-in browser domain stats.",
                    granted: true,
                    settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
                )
            }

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
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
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
                            SettingsPillBadge(text: "v1.0.0", color: DesignTokens.accentTeal)
                        }
                        Text("Native macOS 14.0+ · 20-20-20 Eye Care & Stand-Up Wellness")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 10)
            }
        }
        .onAppear {
            screenCaptureGranted = CGPreflightScreenCaptureAccess()
            calendarGranted = CalendarMonitor.shared.hasAccess
        }
    }

    private func permissionRow(title: String, subtitle: String, granted: Bool, settingsURL: String) -> some View {
        SettingsRow(title: title, subtitle: subtitle) {
            HStack(spacing: 10) {
                SettingsPillBadge(
                    text: granted ? "Ready" : "Optional",
                    color: granted ? DesignTokens.accentMint : .secondary,
                    icon: granted ? "checkmark.circle.fill" : "circle.dashed"
                )
                Button("Open Settings") {
                    if let url = URL(string: settingsURL) {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
            }
        }
    }
}
