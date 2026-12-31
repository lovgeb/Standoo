import Foundation

public final class SmartPauseEvaluator {
    private var lastActiveReasonDate: Date?
    private var wasPausedLastTick: Bool = false

    public init() {}

    public func reset() {
        lastActiveReasonDate = nil
        wasPausedLastTick = false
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

        if settings.pauseDuringMeetings {
            let excludedMeetingApps = Set(settings.excludedMeetingBundleIDs)
            let isFrontmostExcluded = snapshot.frontmostAppBundleID.map { excludedMeetingApps.contains($0) } ?? false

            let ignoredMics = Set(settings.ignoredMicUIDs)
            let nonIgnoredMicActive = snapshot.isMicActive && (
                snapshot.activeMicUIDs.isEmpty ||
                snapshot.activeMicUIDs.contains { !ignoredMics.contains($0) }
            )

            let meetingDetectedByHardware = nonIgnoredMicActive || (settings.pauseOnCameraOnly && snapshot.isCameraActive)
            let activeAppIsExcluded = snapshot.activeMeetingBundleID.map { excludedMeetingApps.contains($0) } ?? false
            let meetingDetectedByApp = snapshot.activeMeetingAppName != nil && !activeAppIsExcluded && nonIgnoredMicActive

            if !isFrontmostExcluded && (meetingDetectedByHardware || meetingDetectedByApp) {
                reasons.insert(.meeting)
            }
        }

        if settings.pauseDuringScreenRecording {
            let excludedRecorders = Set(settings.excludedRecordingBundleIDs)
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

    /// Evaluates active reasons plus a non-double-counting cooldown timer after all pause reasons clear.
    public func evaluateWithCooldown(
        now: Date,
        snapshot: ActivitySnapshot,
        settings: AppSettings
    ) -> (reasons: Set<SmartPauseReason>, cooldownRemaining: Int?) {
        let reasons = activeReasons(for: snapshot, settings: settings)
        if !reasons.isEmpty {
            lastActiveReasonDate = now
            wasPausedLastTick = true
            return (reasons, nil)
        }

        if wasPausedLastTick,
           let lastActive = lastActiveReasonDate,
           settings.smartPauseCooldownSeconds > 0 {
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
}
