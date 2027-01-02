import AppKit
import Combine
import StandooCore
import SwiftUI
import UniformTypeIdentifiers

struct SmartPauseSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    let permissions: SystemPermissionsManager
    private let a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(SettingsUndoBuffer.self) private var undoBuffer: SettingsUndoBuffer?
    @State private var audioDevices: [AudioInputDeviceInfo] = []

    init(coordinator: AppCoordinator) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self.permissions = coordinator.permissions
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
                    formatValue: { TimeFormatting.formatSeconds($0) }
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
                                    SettingsActionButton(
                                        title: "Grant Calendar Access",
                                        role: .tinted(DesignTokens.accentWarmAmber),
                                        size: .compact
                                    ) {
                                        permissions.requestCalendarAccess()
                                    }
                                case .denied, .restricted:
                                    SettingsActionButton(
                                        title: "Open Calendar Settings",
                                        role: .neutral,
                                        size: .compact
                                    ) {
                                        permissions.openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
                                    }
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
                    SettingsEmptyStateCard(
                        icon: "mic.slash",
                        iconColor: .secondary,
                        title: "No microphones detected",
                        subtitle: "Connect a microphone or audio interface to choose which inputs pause breaks during meetings."
                    )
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
                                        coordinator.settings.ignoredMicNames.removeValue(forKey: dev.uid)
                                    } else {
                                        if !coordinator.settings.ignoredMicUIDs.contains(dev.uid) {
                                            coordinator.settings.ignoredMicUIDs.append(dev.uid)
                                        }
                                        coordinator.settings.ignoredMicNames[dev.uid] = dev.name
                                    }
                                }
                            )
                        )
                    }

                    ForEach(Array(disconnectedIgnoredMicUIDs.enumerated()), id: \.element) { idx, uid in
                        if idx > 0 || !audioDevices.isEmpty { SettingsRowDivider() }
                        let friendlyName = coordinator.settings.ignoredMicNames[uid] ?? "Disconnected microphone"
                        VStack(alignment: .leading, spacing: 4) {
                            SettingsRow(
                                title: friendlyName,
                                subtitle: "Disconnected",
                                icon: "mic.slash",
                                iconColor: .secondary
                            ) {
                                SettingsActionButton(
                                    title: "Remove",
                                    role: .destructive,
                                    size: .compact,
                                    accessibilityLabel: "Remove excluded microphone \(friendlyName)"
                                ) {
                                    removeDisconnectedIgnoredMic(uid: uid, friendlyName: friendlyName)
                                }
                            }
                            .help(uid)

                            TechnicalDetailsDisclosure("Device ID: \(uid)")
                                .padding(.leading, 38)
                                .padding(.bottom, 6)
                        }
                    }
                }
            }

            // Excluded Meeting Apps
            excludedAppsSection(
                title: "Excluded Meeting Apps",
                emptyState: (
                    title: "No excluded meeting apps",
                    subtitle: "Add apps that should never trigger meeting detection when running in the background."
                ),
                icon: "video.slash",
                removeLabelPrefix: "Remove excluded meeting app",
                knownApps: MeetingMonitor.knownMeetingApps,
                knownMap: MeetingMonitor.knownMeetingBundleIDs,
                bundleIDs: $coordinator.settings.excludedMeetingBundleIDs
            )

            // Excluded Screen Recorders
            excludedAppsSection(
                title: "Excluded Screen Recorders",
                emptyState: (
                    title: "No excluded screen recorders",
                    subtitle: "Add capture tools that shouldn't pause breaks while open."
                ),
                icon: "record.circle",
                removeLabelPrefix: "Remove excluded recorder",
                knownApps: WindowAndMediaMonitor.knownRecorderApps,
                knownMap: WindowAndMediaMonitor.recorderBundleIDs,
                bundleIDs: $coordinator.settings.excludedRecordingBundleIDs
            )

            // Deep Focus Apps
            SettingsSectionCard(
                "Deep Focus Apps",
                headerTrailing: {
                    Text(TimeFormatting.formatCount(coordinator.settings.deepFocusRules.count, singular: "rule"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                },
                content: {
                    VStack(alignment: .leading, spacing: 8) {
                        if coordinator.settings.deepFocusRules.isEmpty {
                            SettingsEmptyStateCard(
                                icon: "app.dashed",
                                iconColor: DesignTokens.accentIndigo,
                                title: "No Deep Focus apps yet",
                                subtitle: "Add creative tools, IDEs, or presentation apps to pause breaks automatically.",
                                actionTitle: "Add Deep Focus App…",
                                actionIcon: "plus"
                            ) {
                                addDeepFocusApp()
                            }
                        } else {
                            ForEach(Array($coordinator.settings.deepFocusRules.enumerated()), id: \.element.id) { idx, $rule in
                                if idx > 0 { SettingsRowDivider() }
                                let ruleSnapshot = rule
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 12) {
                                        SettingsIconBadge(symbol: "app.dashed", color: DesignTokens.accentIndigo, size: 28, isActive: true)
                                        Text(rule.appName)
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                            .lineLimit(1)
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
                                            deleteDeepFocusRule(ruleSnapshot, at: idx)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
                                    }
                                    .padding(.top, 8)
                                    .help(rule.bundleIdentifier)

                                    TechnicalDetailsDisclosure("Bundle ID: \(rule.bundleIdentifier)")
                                        .padding(.leading, 40)
                                        .padding(.bottom, 6)
                                }
                                .contextMenu {
                                    Button("Delete", role: .destructive) {
                                        deleteDeepFocusRule(ruleSnapshot, at: idx)
                                    }
                                }
                            }

                            SettingsRowDivider()

                            Button {
                                addDeepFocusApp()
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
                    }
                })

            // Idle & Natural Break Handling
            SettingsSectionCard("Idle & Natural Break Handling") {
                SettingsStepperRow(
                    title: "Pause timer when idle",
                    value: Binding(
                        get: { coordinator.settings.idlePauseThresholdSeconds },
                        set: { updateIdleThresholds(idlePauseSeconds: $0, edited: .idlePause) }
                    ),
                    range: 30...300,
                    step: 15,
                    formatValue: { TimeFormatting.formatSeconds($0) }
                )
                SettingsRowDivider()
                SettingsStepperRow(
                    title: "Classify as natural break after",
                    value: Binding(
                        get: { max(1, coordinator.settings.naturalBreakIdleThresholdSeconds / 60) },
                        set: { updateIdleThresholds(naturalBreakSeconds: $0 * 60, edited: .naturalBreak) }
                    ),
                    range: 1...30,
                    formatValue: { TimeFormatting.formatMinutes($0) }
                )
                SettingsRowDivider()
                VStack(alignment: .leading, spacing: 4) {
                    SettingsStepperRow(
                        title: "Auto-restart session after away",
                        value: Binding(
                            get: { max(2, coordinator.settings.naturalBreakRestartThresholdSeconds / 60) },
                            set: { updateIdleThresholds(restartSeconds: $0 * 60, edited: .restart) }
                        ),
                        range: 2...60,
                        formatValue: { TimeFormatting.formatMinutes($0) }
                    )
                    let effectiveRestart = NaturalBreakClassifier.effectiveRestartThresholdSeconds(for: coordinator.settings)
                    if effectiveRestart > coordinator.settings.naturalBreakRestartThresholdSeconds {
                        Text(
                            "Long breaks are enabled (\(TimeFormatting.formatDurationSummary(coordinator.settings.longBreakSeconds))), "
                                + "so sessions auto-restart after \(TimeFormatting.formatDurationSummary(effectiveRestart)) away."
                        )
                        .font(.caption)
                        .foregroundStyle(DesignTokens.accentAmber)
                        .padding(.bottom, 8)
                    }
                }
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

    private func excludedAppsSection(
        title: String,
        emptyState: (title: String, subtitle: String),
        icon: String,
        removeLabelPrefix: String,
        knownApps: [(bundleID: String, name: String)],
        knownMap: [String: String],
        bundleIDs: Binding<[String]>
    ) -> some View {
        SettingsSectionCard(
            title,
            headerTrailing: {
                let availableKnown = knownApps.filter { !bundleIDs.wrappedValue.contains($0.bundleID) }
                HStack(spacing: 10) {
                    if !availableKnown.isEmpty {
                        Menu("Quick Add") {
                            ForEach(availableKnown, id: \.bundleID) { app in
                                Button(app.name) {
                                    if !bundleIDs.wrappedValue.contains(app.bundleID) {
                                        bundleIDs.wrappedValue.append(app.bundleID)
                                    }
                                }
                            }
                        }
                        .fixedSize()
                        .controlSize(.small)
                    }
                    Button {
                        pickApp { bundleID, _ in
                            if !bundleIDs.wrappedValue.contains(bundleID) {
                                bundleIDs.wrappedValue.append(bundleID)
                            }
                        }
                    } label: {
                        Label("Add…", systemImage: "plus")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(DesignTokens.accentTeal)
                    }
                    .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
                }
            },
            content: {
                if bundleIDs.wrappedValue.isEmpty {
                    SettingsEmptyStateCard(
                        icon: icon,
                        iconColor: .secondary,
                        title: emptyState.title,
                        subtitle: emptyState.subtitle
                    )
                } else {
                    ForEach(Array(bundleIDs.wrappedValue.enumerated()), id: \.element) { idx, bundleID in
                        if idx > 0 { SettingsRowDivider() }
                        let appName = displayName(for: bundleID, knownMap: knownMap)
                        VStack(alignment: .leading, spacing: 4) {
                            SettingsRow(
                                title: appName,
                                icon: icon,
                                iconColor: .secondary
                            ) {
                                SettingsActionButton(
                                    title: "Remove",
                                    role: .destructive,
                                    size: .compact,
                                    accessibilityLabel: "\(removeLabelPrefix) \(appName)"
                                ) {
                                    bundleIDs.wrappedValue.removeAll { $0 == bundleID }
                                    undoBuffer?.register(message: "Removed \"\(appName)\"") {
                                        guard !bundleIDs.wrappedValue.contains(bundleID) else { return }
                                        let insertionIndex = min(idx, bundleIDs.wrappedValue.count)
                                        bundleIDs.wrappedValue.insert(bundleID, at: insertionIndex)
                                    }
                                }
                            }
                            .help(bundleID)

                            TechnicalDetailsDisclosure("Bundle ID: \(bundleID)")
                                .padding(.leading, 38)
                                .padding(.bottom, 6)
                        }
                    }
                }
            }
        )
    }

    private func addDeepFocusApp() {
        pickApp { bundleID, name in
            if !coordinator.settings.deepFocusRules.contains(where: { $0.bundleIdentifier == bundleID }) {
                coordinator.settings.deepFocusRules.append(
                    DeepFocusAppRule(bundleIdentifier: bundleID, appName: name)
                )
            }
        }
    }

    private func removeDisconnectedIgnoredMic(uid: String, friendlyName: String) {
        let originalIndex = coordinator.settings.ignoredMicUIDs.firstIndex(of: uid) ?? coordinator.settings.ignoredMicUIDs.count
        let savedName = coordinator.settings.ignoredMicNames[uid]
        coordinator.settings.ignoredMicUIDs.removeAll { $0 == uid }
        coordinator.settings.ignoredMicNames.removeValue(forKey: uid)
        undoBuffer?.register(message: "Removed excluded microphone \"\(friendlyName)\"") {
            if !coordinator.settings.ignoredMicUIDs.contains(uid) {
                let insertionIndex = min(originalIndex, coordinator.settings.ignoredMicUIDs.count)
                coordinator.settings.ignoredMicUIDs.insert(uid, at: insertionIndex)
            }
            if let savedName {
                coordinator.settings.ignoredMicNames[uid] = savedName
            }
        }
    }

    private func deleteDeepFocusRule(_ rule: DeepFocusAppRule, at index: Int) {
        coordinator.settings.deepFocusRules.removeAll { $0.id == rule.id }
        undoBuffer?.register(message: "Deleted \"\(rule.appName)\" Deep Focus rule") {
            guard !coordinator.settings.deepFocusRules.contains(where: { $0.id == rule.id }) else { return }
            let insertionIndex = min(index, coordinator.settings.deepFocusRules.count)
            coordinator.settings.deepFocusRules.insert(rule, at: insertionIndex)
        }
    }

    private func updateIdleThresholds(
        idlePauseSeconds: Int? = nil,
        naturalBreakSeconds: Int? = nil,
        restartSeconds: Int? = nil,
        edited: IdleThresholdEditedField
    ) {
        let normalized = NaturalBreakClassifier.normalizeIdleThresholds(
            idlePauseSeconds: idlePauseSeconds ?? coordinator.settings.idlePauseThresholdSeconds,
            naturalBreakSeconds: naturalBreakSeconds ?? coordinator.settings.naturalBreakIdleThresholdSeconds,
            restartSeconds: restartSeconds ?? coordinator.settings.naturalBreakRestartThresholdSeconds,
            edited: edited
        )
        coordinator.settings.idlePauseThresholdSeconds = normalized.idlePauseSeconds
        coordinator.settings.naturalBreakIdleThresholdSeconds = normalized.naturalBreakSeconds
        coordinator.settings.naturalBreakRestartThresholdSeconds = normalized.restartSeconds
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
