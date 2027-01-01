import AppKit
import Combine
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

struct SmartPauseSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject var permissions: SystemPermissionsManager
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var audioDevices: [AudioInputDeviceInfo] = []

    init(coordinator: AppCoordinator) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self._permissions = ObservedObject(wrappedValue: coordinator.permissions)
    }

    private var disconnectedIgnoredMicUIDs: [String] {
        let connectedUIDs = Set(audioDevices.map(\.uid))
        return coordinator.settings.ignoredMicUIDs.filter { !connectedUIDs.contains($0) }
    }

    var body: some View {
        SettingsPageContainer(tab: .smartPause) {
            // Input & Flow Protection
            SettingsSectionCard("Input & Flow Protection") {
                SettingsToggleRow(
                    title: "Hold off breaks while typing, dragging, or dictating",
                    subtitle: "Waits politely until you pause your hands before dimming the screen.",
                    icon: "keyboard",
                    iconColor: DesignTokens.accentTeal,
                    isOn: $coordinator.settings.holdWhileTypingOrDragging
                )
                SettingsRowDivider()
                SettingsStepperRow(
                    title: "Cooldown after activity ends",
                    subtitle: "Grace window before resuming the countdown.",
                    value: $coordinator.settings.smartPauseCooldownSeconds,
                    range: 0...300,
                    step: 15,
                    formatValue: { "\($0)s" }
                )
            }

            // High-Engagement Activities
            SettingsSectionCard("High-Engagement Activities") {
                SettingsToggleRow(
                    title: "Meetings & calls (mic / camera)",
                    subtitle: "Automatically pauses during Zoom, Meet, Teams, FaceTime, and calls.",
                    icon: "video.fill",
                    iconColor: DesignTokens.accentIndigo,
                    isOn: $coordinator.settings.pauseDuringMeetings
                )
                if coordinator.settings.pauseDuringMeetings {
                    SettingsRowDivider()
                    SettingsToggleRow(
                        title: "Also pause when camera alone is active",
                        isOn: $coordinator.settings.pauseOnCameraOnly
                    )
                }

                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Video playback",
                    subtitle: "Detects active media playback so breaks don't interrupt viewing.",
                    icon: "play.rectangle.fill",
                    iconColor: DesignTokens.accentOrchid,
                    isOn: $coordinator.settings.pauseDuringVideo
                )
                if coordinator.settings.pauseDuringVideo {
                    SettingsRowDivider()
                    SettingsRow(title: "Video detection scope") {
                        HiddenLabelPicker("Video detection scope", selection: $coordinator.settings.videoDetectionMode) {
                            ForEach(VideoDetectionMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .frame(width: 190)
                    }
                }

                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Screen recording & sharing",
                    subtitle: "Prevents break overlays and chimes from appearing in captures.",
                    icon: "record.circle",
                    iconColor: DesignTokens.accentCoral,
                    isOn: $coordinator.settings.pauseDuringScreenRecording
                )

                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Fullscreen games",
                    icon: "gamecontroller.fill",
                    iconColor: DesignTokens.accentAmber,
                    isOn: $coordinator.settings.pauseDuringFullscreenGames
                )

                SettingsRowDivider()
                VStack(alignment: .leading, spacing: 6) {
                    SettingsRow(
                        title: "Active calendar events",
                        subtitle: "Honors busy meetings on your macOS Calendar.",
                        icon: "calendar",
                        iconColor: DesignTokens.accentWarmAmber
                    ) {
                        HStack(spacing: 10) {
                            if coordinator.settings.pauseDuringCalendarEvents {
                                switch permissions.calendarState {
                                case .granted:
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(DesignTokens.accentMint)
                                        .help("Calendar access granted")
                                case .notDetermined:
                                    Button("Grant Calendar Access") {
                                        permissions.requestCalendarAccess()
                                    }
                                    .controlSize(.small)
                                    .buttonStyle(.borderedProminent)
                                    .tint(DesignTokens.accentWarmAmber)
                                case .denied, .restricted:
                                    Button("Open Calendar Settings") {
                                        permissions.openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
                                    }
                                    .controlSize(.small)
                                }
                            }
                            HiddenLabelToggle("Active calendar events", isOn: $coordinator.settings.pauseDuringCalendarEvents)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .tint(DesignTokens.accentTeal)
                        }
                    }

                    if coordinator.settings.pauseDuringCalendarEvents && (permissions.calendarState == .denied || permissions.calendarState == .restricted) {
                        Text("Calendar access is denied in System Settings. Enable Standoo under Privacy & Security → Calendars, then return to Standoo.")
                            .font(.caption)
                            .foregroundStyle(DesignTokens.accentAmber)
                            .padding(.leading, 38)
                            .padding(.bottom, 6)
                    }
                }
            }

            // Microphones Excluded
            SettingsSectionCard(
                "Microphones Included in Meeting Detection",
                footer: "Turn off always-on virtual mics or audio interfaces that shouldn't pause breaks."
            ) {
                if audioDevices.isEmpty && disconnectedIgnoredMicUIDs.isEmpty {
                    Text("No audio input devices detected.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                } else {
                    ForEach(Array(audioDevices.enumerated()), id: \.element.id) { idx, dev in
                        if idx > 0 { SettingsRowDivider() }
                        let included = !coordinator.settings.ignoredMicUIDs.contains(dev.uid)
                        SettingsToggleRow(
                            title: dev.name,
                            icon: included ? "mic.fill" : "mic.slash",
                            iconColor: included ? DesignTokens.accentMint : .secondary,
                            isOn: Binding(
                                get: { included },
                                set: { enabled in
                                    if enabled {
                                        coordinator.settings.ignoredMicUIDs.removeAll { $0 == dev.uid }
                                    } else if !coordinator.settings.ignoredMicUIDs.contains(dev.uid) {
                                        coordinator.settings.ignoredMicUIDs.append(dev.uid)
                                    }
                                }
                            )
                        )
                    }

                    ForEach(disconnectedIgnoredMicUIDs, id: \.self) { uid in
                        SettingsRowDivider()
                        SettingsRow(title: uid, subtitle: "Disconnected excluded device") {
                            ScopedRowActionButton(
                                "Remove",
                                accessibilityLabel: "Remove excluded microphone \(uid)",
                                role: .destructive
                            ) {
                                coordinator.settings.ignoredMicUIDs.removeAll { $0 == uid }
                            }
                            .controlSize(.small)
                            .minimumHitTarget()
                        }
                    }
                }
            }

            // Excluded Meeting Apps
            SettingsSectionCard(
                "Excluded Meeting Apps",
                headerTrailing: {
                    let availableKnownMeetings = MeetingMonitor.knownMeetingApps.filter {
                        !coordinator.settings.excludedMeetingBundleIDs.contains($0.bundleID)
                    }
                    HStack(spacing: 10) {
                        if !availableKnownMeetings.isEmpty {
                            Menu("Quick Add") {
                                ForEach(availableKnownMeetings, id: \.bundleID) { app in
                                    Button(app.name) {
                                        if !coordinator.settings.excludedMeetingBundleIDs.contains(app.bundleID) {
                                            coordinator.settings.excludedMeetingBundleIDs.append(app.bundleID)
                                        }
                                    }
                                }
                            }
                            .fixedSize()
                            .controlSize(.small)
                        }
                        Button {
                            pickApp { bundleID, _ in
                                if !coordinator.settings.excludedMeetingBundleIDs.contains(bundleID) {
                                    coordinator.settings.excludedMeetingBundleIDs.append(bundleID)
                                }
                            }
                        } label: {
                            Label("Add…", systemImage: "plus")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(DesignTokens.accentTeal)
                        }
                        .buttonStyle(.plain)
                    }
                },
                content: {
                    if coordinator.settings.excludedMeetingBundleIDs.isEmpty {
                        Text("No excluded meeting apps.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 10)
                    } else {
                        ForEach(Array(coordinator.settings.excludedMeetingBundleIDs.enumerated()), id: \.element) { idx, bundleID in
                            if idx > 0 { SettingsRowDivider() }
                            SettingsRow(
                                title: displayName(for: bundleID, knownMap: MeetingMonitor.knownMeetingBundleIDs),
                                subtitle: bundleID,
                                icon: "video.slash",
                                iconColor: .secondary
                            ) {
                                ScopedRowActionButton(
                                    "Remove",
                                    accessibilityLabel: "Remove excluded meeting app \(bundleID)",
                                    role: .destructive
                                ) {
                                    coordinator.settings.excludedMeetingBundleIDs.removeAll { $0 == bundleID }
                                }
                                .controlSize(.small)
                                .minimumHitTarget()
                            }
                        }
                    }
                })

            // Excluded Screen Recorders
            SettingsSectionCard(
                "Excluded Screen Recorders",
                headerTrailing: {
                    let availableKnownRecorders = WindowAndMediaMonitor.knownRecorderApps.filter {
                        !coordinator.settings.excludedRecordingBundleIDs.contains($0.bundleID)
                    }
                    HStack(spacing: 10) {
                        if !availableKnownRecorders.isEmpty {
                            Menu("Quick Add") {
                                ForEach(availableKnownRecorders, id: \.bundleID) { app in
                                    Button(app.name) {
                                        if !coordinator.settings.excludedRecordingBundleIDs.contains(app.bundleID) {
                                            coordinator.settings.excludedRecordingBundleIDs.append(app.bundleID)
                                        }
                                    }
                                }
                            }
                            .fixedSize()
                            .controlSize(.small)
                        }
                        Button {
                            pickApp { bundleID, _ in
                                if !coordinator.settings.excludedRecordingBundleIDs.contains(bundleID) {
                                    coordinator.settings.excludedRecordingBundleIDs.append(bundleID)
                                }
                            }
                        } label: {
                            Label("Add…", systemImage: "plus")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(DesignTokens.accentTeal)
                        }
                        .buttonStyle(.plain)
                    }
                },
                content: {
                    if coordinator.settings.excludedRecordingBundleIDs.isEmpty {
                        Text("No excluded screen recorders.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 10)
                    } else {
                        ForEach(Array(coordinator.settings.excludedRecordingBundleIDs.enumerated()), id: \.element) { idx, bundleID in
                            if idx > 0 { SettingsRowDivider() }
                            SettingsRow(
                                title: displayName(for: bundleID, knownMap: WindowAndMediaMonitor.recorderBundleIDs),
                                subtitle: bundleID,
                                icon: "record.circle",
                                iconColor: .secondary
                            ) {
                                ScopedRowActionButton(
                                    "Remove",
                                    accessibilityLabel: "Remove excluded recorder \(bundleID)",
                                    role: .destructive
                                ) {
                                    coordinator.settings.excludedRecordingBundleIDs.removeAll { $0 == bundleID }
                                }
                                .controlSize(.small)
                                .minimumHitTarget()
                            }
                        }
                    }
                })

            // Deep Focus Apps
            SettingsSectionCard(
                "Deep Focus Apps",
                headerTrailing: {
                    Text("\(coordinator.settings.deepFocusRules.count) rules")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                },
                content: {
                    VStack(alignment: .leading, spacing: 8) {
                        if coordinator.settings.deepFocusRules.isEmpty {
                            Text("No deep-focus apps added yet. Add creative tools, IDEs, or presentation apps to pause automatically.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 10)
                        } else {
                            ForEach(Array($coordinator.settings.deepFocusRules.enumerated()), id: \.element.id) { idx, $rule in
                                if idx > 0 { SettingsRowDivider() }
                                let ruleID = rule.id
                                HStack(spacing: 12) {
                                    SettingsIconBadge(symbol: "app.dashed", color: DesignTokens.accentIndigo, size: 28, isActive: true)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(rule.appName)
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        Text(rule.bundleIdentifier)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    HiddenLabelPicker("\(rule.appName) trigger mode", selection: $rule.triggerMode) {
                                        ForEach(DeepFocusTriggerMode.allCases) { mode in
                                            Text(mode.displayName).tag(mode)
                                        }
                                    }
                                    .frame(width: 196)
                                    AccessibleIconButton(
                                        accessibilityLabel: "Delete \(rule.appName) Deep Focus rule",
                                        help: "Delete \(rule.appName)",
                                        minHitTarget: 24
                                    ) {
                                        coordinator.settings.deepFocusRules.removeAll { $0.id == ruleID }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 8)
                                .contextMenu {
                                    Button("Delete", role: .destructive) {
                                        coordinator.settings.deepFocusRules.removeAll { $0.id == ruleID }
                                    }
                                }
                            }
                        }

                        SettingsRowDivider()

                        Button {
                            pickApp { bundleID, name in
                                if !coordinator.settings.deepFocusRules.contains(where: { $0.bundleIdentifier == bundleID }) {
                                    coordinator.settings.deepFocusRules.append(
                                        DeepFocusAppRule(bundleIdentifier: bundleID, appName: name)
                                    )
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(DesignTokens.accentTeal)
                                Text("Add Deep Focus App…")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            }
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: a11y.isReduceMotionEnabled))
                    }
                })

            // Idle & Natural Break Handling
            SettingsSectionCard("Idle & Natural Break Handling") {
                SettingsStepperRow(
                    title: "Pause timer when idle",
                    value: $coordinator.settings.idlePauseThresholdSeconds,
                    range: 30...300,
                    step: 15,
                    formatValue: { "\($0)s" }
                )
                SettingsRowDivider()
                SettingsStepperRow(
                    title: "Classify as natural break after",
                    value: Binding(
                        get: { max(1, coordinator.settings.naturalBreakIdleThresholdSeconds / 60) },
                        set: { coordinator.settings.naturalBreakIdleThresholdSeconds = $0 * 60 }
                    ),
                    range: 1...30,
                    formatValue: { "\($0) min" }
                )
                SettingsRowDivider()
                SettingsStepperRow(
                    title: "Auto-restart session after away",
                    value: Binding(
                        get: { max(2, coordinator.settings.naturalBreakRestartThresholdSeconds / 60) },
                        set: { coordinator.settings.naturalBreakRestartThresholdSeconds = $0 * 60 }
                    ),
                    range: 2...60,
                    formatValue: { "\($0) min" }
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Show non-blocking undo toast on return",
                    subtitle: "Compact floating glass pill letting you switch Resume vs Restart in one click.",
                    icon: "arrow.uturn.backward.circle",
                    iconColor: DesignTokens.accentMint,
                    isOn: $coordinator.settings.showNaturalBreakToast
                )
            }
        }
        .onAppear {
            audioDevices = MeetingMonitor.shared.listAudioInputDevices()
            permissions.refreshSyncStatuses()
            MeetingMonitor.shared.beginObservingAudioDevices()
        }
        .onDisappear {
            MeetingMonitor.shared.endObservingAudioDevices()
        }
        .onReceive(MeetingMonitor.shared.audioInputDevicesPublisher) { devices in
            audioDevices = devices
        }
    }

    private func displayName(for bundleID: String, knownMap: [String: String]) -> String {
        if let known = knownMap[bundleID] {
            return known
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID), let bundle = Bundle(url: url) {
            return bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
        }
        return bundleID
    }

    private func pickApp(onPicked: (String, String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let bid = bundle.bundleIdentifier {
            let name =
                bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            onPicked(bid, name)
        }
    }
}
