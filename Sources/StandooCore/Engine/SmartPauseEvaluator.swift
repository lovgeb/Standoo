import Foundation

public final class SmartPauseEvaluator {
    private var lastActiveReasonDate: Date?
    private var wasPausedLastTick: Bool = false
    private var lastEngagementReasonDate: Date?
    private var wasEngagedLastTick: Bool = false
    public private(set) var isActiveEngagementOrCooldown: Bool = false

    private var cachedExcludedMeetingArray: [String]?
    private var cachedExcludedMeetingSet: Set<String> = []
    private var cachedIgnoredMicArray: [String]?
    private var cachedIgnoredMicSet: Set<String> = []
    private var cachedExcludedRecordingArray: [String]?
    private var cachedExcludedRecordingSet: Set<String> = []
    public private(set) var exclusionSetRebuildCount: Int = 0

    public init() {}

    public func reset() {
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

    /// Determines whether WindowServer fullscreen probing is needed for the current frontmost app and settings.
    public static func shouldProbeFullscreen(
        frontmostBundleID: String?,
        settings: AppSettings,
        browserBundleIDs: Set<String> = defaultBrowserBundleIDs,
        gameBundlePrefixes: [String] = defaultGameBundlePrefixes
    ) -> Bool {
        guard let bid = frontmostBundleID else { return false }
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

    /// Evaluates current active Smart Pause reasons cleanly.
    public func activeReasons(
        for snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> Set<SmartPauseReason> {
        var reasons: Set<SmartPauseReason> = []

        if snapshot.isFocusFilterPaused {
            reasons.insert(.focusFilter)
        }

        let hasCandidateMic = snapshot.isMicActive
        let hasCandidateCamera = settings.pauseOnCameraOnly && snapshot.isCameraActive
        if settings.pauseDuringMeetings && (hasCandidateMic || hasCandidateCamera) {
            let excludedMeetingApps = excludedMeetingSet(for: settings.excludedMeetingBundleIDs)
            let isFrontmostExcluded = snapshot.frontmostAppBundleID.map { excludedMeetingApps.contains($0) } ?? false

            let nonIgnoredMicActive: Bool
            if hasCandidateMic {
                if snapshot.activeMicUIDs.isEmpty {
                    nonIgnoredMicActive = true
                } else {
                    let ignoredMics = ignoredMicSet(for: settings.ignoredMicUIDs)
                    nonIgnoredMicActive = snapshot.activeMicUIDs.contains { !ignoredMics.contains($0) }
                }
            } else {
                nonIgnoredMicActive = false
            }

            let micTriggersMeeting: Bool
            if !nonIgnoredMicActive {
                micTriggersMeeting = false
            } else if !snapshot.activeMicProcessBundleIDs.isEmpty {
                let hasNonExcludedMicProcess = snapshot.activeMicProcessBundleIDs.contains {
                    !excludedMeetingApps.contains($0)
                }
                let hasUnattributedAllowed = snapshot.hasUnattributedMicProcess && !isFrontmostExcluded
                micTriggersMeeting = hasNonExcludedMicProcess || hasUnattributedAllowed
            } else {
                // macOS 14.0-14.1 fallback (no per-process attribution) or unattributed-only capture.
                micTriggersMeeting = !isFrontmostExcluded
            }

            let cameraTriggersMeeting = hasCandidateCamera && !isFrontmostExcluded

            if micTriggersMeeting || cameraTriggersMeeting {
                reasons.insert(.meeting)
            }
        }

        let hasCandidateRecorder = !snapshot.activeScreenRecorderBundleIDs.isEmpty || snapshot.screenRecordingAppName != nil
        if settings.pauseDuringScreenRecording && hasCandidateRecorder {
            let excludedRecorders = excludedRecordingSet(for: settings.excludedRecordingBundleIDs)
            if !snapshot.activeScreenRecorderBundleIDs.isEmpty {
                if snapshot.activeScreenRecorderBundleIDs.contains(where: { !excludedRecorders.contains($0) }) {
                    reasons.insert(.screenRecording)
                }
            } else if snapshot.screenRecordingAppName != nil {
                let isExcluded = snapshot.screenRecordingBundleID.map { excludedRecorders.contains($0) } ?? false
                if !isExcluded {
                    reasons.insert(.screenRecording)
                }
            }
        }

        if settings.pauseDuringVideo {
            switch settings.videoDetectionMode {
            case .foregroundOnly:
                if snapshot.isVideoPlayingForeground {
                    reasons.insert(.videoPlayback)
                }
            case .foregroundAndBackground:
                if snapshot.isVideoPlayingForeground || snapshot.isVideoPlayingBackground {
                    reasons.insert(.videoPlayback)
                }
            }
        }

        if settings.pauseDuringFullscreenGames && snapshot.isFullscreenGame {
            reasons.insert(.fullscreenGame)
        }

        if settings.pauseDuringCalendarEvents && snapshot.isInCalendarMeeting {
            reasons.insert(.calendarEvent)
        }

        if matchesDeepFocusRule(snapshot: snapshot, rules: settings.deepFocusRules) {
            reasons.insert(.deepFocusApp)
        }

        return reasons
    }

    /// Returns true if any active Smart Pause reason indicates active physical screen engagement
    /// (meetings, video playback, screen recording, fullscreen games, or foreground deep-focus rules).
    public func hasActiveScreenEngagement(
        reasons: Set<SmartPauseReason>,
        snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> Bool {
        if !reasons.isDisjoint(with: SmartPauseReason.activeEngagementReasons) {
            return true
        }
        if reasons.contains(.deepFocusApp) && matchesForegroundDeepFocusRule(snapshot: snapshot, rules: settings.deepFocusRules) {
            return true
        }
        return false
    }

    /// Evaluates active reasons plus a non-double-counting cooldown timer after all pause reasons clear.
    public func evaluateWithCooldown(
        now: Date,
        snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> (reasons: Set<SmartPauseReason>, cooldownRemaining: Int?) {
        let reasons = activeReasons(for: snapshot, settings: settings)
        updateEngagementCooldown(now: now, reasons: reasons, snapshot: snapshot, settings: settings)

        if !reasons.isEmpty {
            lastActiveReasonDate = now
            wasPausedLastTick = true
            return (reasons, nil)
        }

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

    private func matchesForegroundDeepFocusRule(
        snapshot: ActivitySnapshot,
        rules: [DeepFocusAppRule]
    ) -> Bool {
        for rule in rules {
            switch rule.triggerMode {
            case .whenOpen:
                continue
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

    private func matchesDeepFocusRule(
        snapshot: ActivitySnapshot,
        rules: [DeepFocusAppRule]
    ) -> Bool {
        for rule in rules {
            switch rule.triggerMode {
            case .whenOpen:
                if snapshot.runningAppBundleIDs.contains(rule.bundleIdentifier) {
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
}
