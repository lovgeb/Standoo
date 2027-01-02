import Foundation

public final class SmartPauseEvaluator {
    private var lastActiveReasonDate: Date?
    private var wasPausedLastTick: Bool = false
    private var lastEngagementReasonDate: Date?
    private var wasEngagedLastTick: Bool = false
    private var overriddenReasons: Set<SmartPauseReason> = []
    public private(set) var isActiveEngagementOrCooldown: Bool = false
    public private(set) var lastActiveAttributions: [SmartPauseAttribution] = []

    private var cachedExcludedMeetingArray: [String]?
    private var cachedExcludedMeetingSet: Set<String> = []
    private var cachedIgnoredMicArray: [String]?
    private var cachedIgnoredMicSet: Set<String> = []
    private var cachedExcludedRecordingArray: [String]?
    private var cachedExcludedRecordingSet: Set<String> = []
    private var cachedExcludedKeepAwakeArray: [String]?
    private var cachedExcludedKeepAwakeSet: Set<String> = []
    public private(set) var exclusionSetRebuildCount: Int = 0

    public init() {}

    public func reset() {
        lastActiveReasonDate = nil
        wasPausedLastTick = false
        lastEngagementReasonDate = nil
        wasEngagedLastTick = false
        overriddenReasons.removeAll()
        isActiveEngagementOrCooldown = false
        lastActiveAttributions = []
    }

    /// Temporarily overrides currently active Smart Pause reasons until they clear naturally.
    public func overrideCurrentReasons() {
        let currentReasons = Set(lastActiveAttributions.map(\.reason))
        overriddenReasons.formUnion(currentReasons)
        lastActiveAttributions = []
        lastActiveReasonDate = nil
        wasPausedLastTick = false
        lastEngagementReasonDate = nil
        wasEngagedLastTick = false
        isActiveEngagementOrCooldown = false
    }

    public static let defaultBrowserBundleIDs: Set<String> = [
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
        "com.kagi.kagimacOS",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "org.mozilla.firefox"
    ]

    public static let defaultGameBundlePrefixes: [String] = [
        "com.valvesoftware.steam",
        "com.epicgames.",
        "com.blizzard.",
        "com.riotgames.",
        "com.unity3d.",
        "com.feralinteractive."
    ]

    public static let defaultPresentationBundleIDs: Set<String> = [
        "com.apple.iWork.Keynote",
        "com.apple.Keynote",
        "com.microsoft.Powerpoint",
        "org.libreoffice.script"
    ]

    /// Determines whether WindowServer fullscreen probing is needed for the current frontmost app and settings.
    public static func shouldProbeFullscreen(
        frontmostBundleID: String?,
        settings: AppSettings,
        browserBundleIDs: Set<String> = defaultBrowserBundleIDs,
        gameBundlePrefixes: [String] = defaultGameBundlePrefixes,
        presentationBundleIDs: Set<String> = defaultPresentationBundleIDs
    ) -> Bool {
        guard let bid = frontmostBundleID else { return false }
        if settings.pauseDuringFullscreenApps {
            return true
        }
        if settings.pauseDuringPresentations && presentationBundleIDs.contains(bid) {
            return true
        }
        if settings.pauseDuringVideo && browserBundleIDs.contains(bid) {
            return true
        }
        if settings.pauseDuringFullscreenGames && gameBundlePrefixes.contains(where: { bid.hasPrefix($0) }) {
            return true
        }
        if settings.deepFocusRules.contains(where: {
            $0.triggerMode == .foregroundAndFullscreen && $0.bundleIdentifier == bid
        }) {
            return true
        }
        return false
    }

    /// Evaluates current active Smart Pause reasons with structured attribution metadata.
    public func activeAttributions(
        for snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> [SmartPauseAttribution] {
        var attributions: [SmartPauseAttribution] = []

        if snapshot.isFocusFilterPaused {
            attributions.append(SmartPauseAttribution(reason: .focusFilter))
        }

        if let meetingAttribution = evaluateMeetingAttribution(for: snapshot, settings: settings) {
            attributions.append(meetingAttribution)
        }

        if let recorderAttribution = evaluateRecorderAttribution(for: snapshot, settings: settings) {
            attributions.append(recorderAttribution)
        }

        if settings.pauseDuringVideo {
            let isVideoActive: Bool
            switch settings.videoDetectionMode {
            case .foregroundOnly:
                isVideoActive = snapshot.isVideoPlayingForeground
            case .foregroundAndBackground:
                isVideoActive = snapshot.isVideoPlayingForeground || snapshot.isVideoPlayingBackground
            }
            if isVideoActive {
                let videoDetail = snapshot.activeVideoAppName ?? (snapshot.isVideoPlayingForeground ? snapshot.frontmostAppName : nil)
                attributions.append(SmartPauseAttribution(reason: .videoPlayback, detail: videoDetail))
            }
        }

        if settings.pauseDuringFullscreenGames && snapshot.isFullscreenGame {
            attributions.append(SmartPauseAttribution(reason: .fullscreenGame, detail: snapshot.frontmostAppName))
        }

        if settings.pauseDuringKeepAwake && !snapshot.activeKeepAwakeIdentifiers.isEmpty {
            let excluded = excludedKeepAwakeSet(for: settings.excludedKeepAwakeIdentifiers)
            if let identifier = snapshot.activeKeepAwakeIdentifiers.sorted().first(where: { !excluded.contains($0) }) {
                let displayName = snapshot.activeKeepAwakeNames[identifier] ?? identifier
                attributions.append(
                    SmartPauseAttribution(
                        reason: .keepAwake,
                        detail: displayName,
                        exclusionAction: .excludeKeepAwake(identifier: identifier, displayName: displayName)
                    )
                )
            }
        }

        let isPresentation =
            snapshot.isPresentationActive
            || (snapshot.isFrontmostFullscreen
                && (snapshot.frontmostAppBundleID.map { Self.defaultPresentationBundleIDs.contains($0) } ?? false))
        let matchedPresentation = settings.pauseDuringPresentations && isPresentation
        if matchedPresentation {
            attributions.append(SmartPauseAttribution(reason: .presentation, detail: snapshot.frontmostAppName))
        }

        let matchedGame = settings.pauseDuringFullscreenGames && snapshot.isFullscreenGame
        if settings.pauseDuringFullscreenApps && snapshot.isFrontmostFullscreen && !matchedPresentation && !matchedGame {
            attributions.append(SmartPauseAttribution(reason: .fullscreenApp, detail: snapshot.frontmostAppName))
        }

        if settings.pauseDuringCalendarEvents && snapshot.isInCalendarMeeting {
            let trimmedTitle = snapshot.activeCalendarEventTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = (trimmedTitle?.isEmpty == false) ? trimmedTitle : nil
            attributions.append(SmartPauseAttribution(reason: .calendarEvent, detail: detail))
        }

        if let matchedRule = matchingDeepFocusRule(snapshot: snapshot, rules: settings.deepFocusRules) {
            attributions.append(SmartPauseAttribution(reason: .deepFocusApp, detail: matchedRule.appName))
        }

        return attributions
    }

    /// Evaluates current active Smart Pause reasons cleanly.
    public func activeReasons(
        for snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> Set<SmartPauseReason> {
        Set(activeAttributions(for: snapshot, settings: settings).map(\.reason))
    }

    /// Returns true if any active Smart Pause reason indicates active physical screen engagement
    /// (meetings, video playback, screen recording, fullscreen games, presentations, fullscreen apps, or foreground deep-focus rules).
    public func hasActiveScreenEngagement(
        reasons: Set<SmartPauseReason>,
        snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> Bool {
        if !reasons.isDisjoint(with: SmartPauseReason.activeEngagementReasons) {
            return true
        }
        if reasons.contains(.deepFocusApp) {
            return matchesDeepFocusRule(snapshot: snapshot, rules: settings.deepFocusRules, includeWhenOpen: false)
        }
        return false
    }

    /// Evaluates active reasons plus a non-double-counting cooldown timer after all pause reasons clear.
    public func evaluateWithCooldown(
        now: Date,
        snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> (reasons: Set<SmartPauseReason>, cooldownRemaining: Int?) {
        let rawAttributions = activeAttributions(for: snapshot, settings: settings)
        let rawReasons = Set(rawAttributions.map(\.reason))
        overriddenReasons.formIntersection(rawReasons)

        let effectiveAttributions = rawAttributions.filter { !overriddenReasons.contains($0.reason) }
        let reasons = Set(effectiveAttributions.map(\.reason))
        updateEngagementCooldown(now: now, reasons: reasons, snapshot: snapshot, settings: settings)

        if !reasons.isEmpty {
            lastActiveAttributions = effectiveAttributions
            lastActiveReasonDate = now
            wasPausedLastTick = true
            return (reasons, nil)
        }

        lastActiveAttributions = []

        if wasPausedLastTick, let lastActive = lastActiveReasonDate, settings.smartPauseCooldownSeconds > 0 {
            let elapsed = now.timeIntervalSince(lastActive)
            let remaining = settings.smartPauseCooldownSeconds - Int(elapsed.rounded(.down))
            if remaining > 0 {
                return ([], remaining)
            }
        }

        wasPausedLastTick = false
        lastActiveReasonDate = nil
        return ([], nil)
    }

    private func evaluateMeetingAttribution(
        for snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> SmartPauseAttribution? {
        let hasCandidateMic = snapshot.isMicActive
        let hasCandidateCamera = settings.pauseOnCameraOnly && snapshot.isCameraActive
        guard settings.pauseDuringMeetings && (hasCandidateMic || hasCandidateCamera) else {
            return nil
        }

        let excludedMeetingApps = excludedMeetingSet(for: settings.excludedMeetingBundleIDs)
        let isFrontmostExcluded = snapshot.frontmostAppBundleID.map { excludedMeetingApps.contains($0) } ?? false

        let activeNonIgnoredMicUIDs: [String]
        let nonIgnoredMicActive: Bool
        if hasCandidateMic {
            if snapshot.activeMicUIDs.isEmpty {
                activeNonIgnoredMicUIDs = []
                nonIgnoredMicActive = true
            } else {
                let ignoredMics = ignoredMicSet(for: settings.ignoredMicUIDs)
                activeNonIgnoredMicUIDs = snapshot.activeMicUIDs.filter { !ignoredMics.contains($0) }
                nonIgnoredMicActive = !activeNonIgnoredMicUIDs.isEmpty
            }
        } else {
            activeNonIgnoredMicUIDs = []
            nonIgnoredMicActive = false
        }

        let nonExcludedMicProcessBid = snapshot.activeMicProcessBundleIDs
            .sorted()
            .first(where: { !excludedMeetingApps.contains($0) })

        let micTriggersMeeting: Bool
        if !nonIgnoredMicActive {
            micTriggersMeeting = false
        } else if !snapshot.activeMicProcessBundleIDs.isEmpty {
            let hasNonExcludedMicProcess = nonExcludedMicProcessBid != nil
            let hasUnattributedAllowed = snapshot.hasUnattributedMicProcess && !isFrontmostExcluded
            micTriggersMeeting = hasNonExcludedMicProcess || hasUnattributedAllowed
        } else {
            // macOS 14.0-14.1 fallback (no per-process attribution) or unattributed-only capture.
            micTriggersMeeting = !isFrontmostExcluded
        }

        let cameraTriggersMeeting = hasCandidateCamera && !isFrontmostExcluded
        guard micTriggersMeeting || cameraTriggersMeeting else {
            return nil
        }

        if let meetingBid = snapshot.activeMeetingBundleID, !excludedMeetingApps.contains(meetingBid) {
            let displayName = snapshot.activeMeetingAppName ?? meetingBid
            return SmartPauseAttribution(
                reason: .meeting,
                detail: displayName,
                exclusionAction: .excludeMeetingApp(bundleID: meetingBid, displayName: displayName)
            )
        }

        if let micProcessBid = nonExcludedMicProcessBid {
            let displayName =
                (micProcessBid == snapshot.frontmostAppBundleID ? snapshot.frontmostAppName : nil)
                ?? micProcessBid
            return SmartPauseAttribution(
                reason: .meeting,
                detail: displayName,
                exclusionAction: .excludeMeetingApp(bundleID: micProcessBid, displayName: displayName)
            )
        }

        if micTriggersMeeting, let micUID = activeNonIgnoredMicUIDs.first {
            let micName = snapshot.activeMicNamesByUID[micUID] ?? micUID
            return SmartPauseAttribution(
                reason: .meeting,
                detail: micName,
                exclusionAction: .ignoreMicrophone(uid: micUID, displayName: micName)
            )
        }

        if let frontBid = snapshot.frontmostAppBundleID, !isFrontmostExcluded {
            let displayName = snapshot.frontmostAppName ?? frontBid
            return SmartPauseAttribution(
                reason: .meeting,
                detail: displayName,
                exclusionAction: .excludeMeetingApp(bundleID: frontBid, displayName: displayName)
            )
        }

        return SmartPauseAttribution(reason: .meeting, detail: snapshot.activeMeetingAppName)
    }

    private func evaluateRecorderAttribution(
        for snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> SmartPauseAttribution? {
        let hasCandidateRecorder = !snapshot.activeScreenRecorderBundleIDs.isEmpty || snapshot.screenRecordingAppName != nil
        guard settings.pauseDuringScreenRecording && hasCandidateRecorder else {
            return nil
        }
        let excludedRecorders = excludedRecordingSet(for: settings.excludedRecordingBundleIDs)
        if !snapshot.activeScreenRecorderBundleIDs.isEmpty {
            guard let recorderBid = snapshot.activeScreenRecorderBundleIDs.sorted().first(where: { !excludedRecorders.contains($0) }) else {
                return nil
            }
            let displayName =
                (recorderBid == snapshot.screenRecordingBundleID ? snapshot.screenRecordingAppName : nil)
                ?? recorderBid
            return SmartPauseAttribution(
                reason: .screenRecording,
                detail: displayName,
                exclusionAction: .excludeScreenRecorder(bundleID: recorderBid, displayName: displayName)
            )
        }
        if let appName = snapshot.screenRecordingAppName {
            let isExcluded = snapshot.screenRecordingBundleID.map { excludedRecorders.contains($0) } ?? false
            guard !isExcluded else { return nil }
            let action = snapshot.screenRecordingBundleID.map {
                SmartPauseExclusionAction.excludeScreenRecorder(bundleID: $0, displayName: appName)
            }
            return SmartPauseAttribution(
                reason: .screenRecording,
                detail: appName,
                exclusionAction: action
            )
        }
        return nil
    }

    private func updateEngagementCooldown(
        now: Date,
        reasons: Set<SmartPauseReason>,
        snapshot: ActivitySnapshot,
        settings: AppSettings
    ) {
        if hasActiveScreenEngagement(reasons: reasons, snapshot: snapshot, settings: settings) {
            lastEngagementReasonDate = now
            wasEngagedLastTick = true
            isActiveEngagementOrCooldown = true
            return
        }

        if wasEngagedLastTick, let lastEngaged = lastEngagementReasonDate, settings.smartPauseCooldownSeconds > 0 {
            let elapsed = now.timeIntervalSince(lastEngaged)
            let remaining = settings.smartPauseCooldownSeconds - Int(elapsed.rounded(.down))
            if remaining > 0 {
                isActiveEngagementOrCooldown = true
                return
            }
        }

        wasEngagedLastTick = false
        lastEngagementReasonDate = nil
        isActiveEngagementOrCooldown = false
    }

    private func matchesDeepFocusRule(
        snapshot: ActivitySnapshot,
        rules: [DeepFocusAppRule],
        includeWhenOpen: Bool
    ) -> Bool {
        for rule in rules {
            switch rule.triggerMode {
            case .whenOpen:
                if includeWhenOpen && snapshot.runningAppBundleIDs.contains(rule.bundleIdentifier) {
                    return true
                }
            case .foreground:
                if snapshot.frontmostAppBundleID == rule.bundleIdentifier {
                    return true
                }
            case .foregroundAndFullscreen:
                if snapshot.frontmostAppBundleID == rule.bundleIdentifier && snapshot.isFrontmostFullscreen {
                    return true
                }
            }
        }
        return false
    }

    private func matchingDeepFocusRule(
        snapshot: ActivitySnapshot,
        rules: [DeepFocusAppRule]
    ) -> DeepFocusAppRule? {
        for rule in rules {
            switch rule.triggerMode {
            case .whenOpen:
                if snapshot.runningAppBundleIDs.contains(rule.bundleIdentifier) {
                    return rule
                }
            case .foreground:
                if snapshot.frontmostAppBundleID == rule.bundleIdentifier {
                    return rule
                }
            case .foregroundAndFullscreen:
                if snapshot.frontmostAppBundleID == rule.bundleIdentifier && snapshot.isFrontmostFullscreen {
                    return rule
                }
            }
        }
        return nil
    }

    private func excludedMeetingSet(for bundleIDs: [String]) -> Set<String> {
        if cachedExcludedMeetingArray != bundleIDs {
            cachedExcludedMeetingArray = bundleIDs
            cachedExcludedMeetingSet = Set(bundleIDs)
            exclusionSetRebuildCount += 1
        }
        return cachedExcludedMeetingSet
    }

    private func ignoredMicSet(for micUIDs: [String]) -> Set<String> {
        if cachedIgnoredMicArray != micUIDs {
            cachedIgnoredMicArray = micUIDs
            cachedIgnoredMicSet = Set(micUIDs)
            exclusionSetRebuildCount += 1
        }
        return cachedIgnoredMicSet
    }

    private func excludedRecordingSet(for bundleIDs: [String]) -> Set<String> {
        if cachedExcludedRecordingArray != bundleIDs {
            cachedExcludedRecordingArray = bundleIDs
            cachedExcludedRecordingSet = Set(bundleIDs)
            exclusionSetRebuildCount += 1
        }
        return cachedExcludedRecordingSet
    }

    private func excludedKeepAwakeSet(for identifiers: [String]) -> Set<String> {
        if cachedExcludedKeepAwakeArray != identifiers {
            cachedExcludedKeepAwakeArray = identifiers
            cachedExcludedKeepAwakeSet = Set(identifiers)
            exclusionSetRebuildCount += 1
        }
        return cachedExcludedKeepAwakeSet
    }
}
