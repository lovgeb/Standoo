import Foundation

extension AppSettings {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings.default

        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion

        // General & Onboarding
        self.hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? d.hasCompletedOnboarding
        self.launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        self.menuBarDisplayMode = try container.decodeIfPresent(MenuBarDisplayMode.self, forKey: .menuBarDisplayMode) ?? d.menuBarDisplayMode
        let decodedTextScale = try container.decodeIfPresent(Double.self, forKey: .textScale) ?? d.textScale
        self.textScale = Self.clampTextScale(decodedTextScale)

        // Break Engine
        self.preset = try container.decodeIfPresent(BreakPreset.self, forKey: .preset) ?? d.preset
        self.workIntervalMinutes = try container.decodeIfPresent(Int.self, forKey: .workIntervalMinutes) ?? d.workIntervalMinutes
        self.shortBreakSeconds = try container.decodeIfPresent(Int.self, forKey: .shortBreakSeconds) ?? d.shortBreakSeconds
        self.longBreakEnabled = try container.decodeIfPresent(Bool.self, forKey: .longBreakEnabled) ?? d.longBreakEnabled
        self.longBreakEveryNBreaks = try container.decodeIfPresent(Int.self, forKey: .longBreakEveryNBreaks) ?? d.longBreakEveryNBreaks
        self.longBreakSeconds = try container.decodeIfPresent(Int.self, forKey: .longBreakSeconds) ?? d.longBreakSeconds
        self.standBreakEnabled = try container.decodeIfPresent(Bool.self, forKey: .standBreakEnabled) ?? d.standBreakEnabled
        self.standBreakEveryNBreaks = try container.decodeIfPresent(Int.self, forKey: .standBreakEveryNBreaks) ?? d.standBreakEveryNBreaks
        self.standBreakSeconds = try container.decodeIfPresent(Int.self, forKey: .standBreakSeconds) ?? d.standBreakSeconds

        // Pre-break & Nudges
        self.showPreBreakWarning = try container.decodeIfPresent(Bool.self, forKey: .showPreBreakWarning) ?? d.showPreBreakWarning
        self.preBreakWarningSeconds = try container.decodeIfPresent(Int.self, forKey: .preBreakWarningSeconds) ?? d.preBreakWarningSeconds
        self.preBreakVisibleSeconds = try container.decodeIfPresent(Int.self, forKey: .preBreakVisibleSeconds) ?? d.preBreakVisibleSeconds
        self.showCursorCountdown = try container.decodeIfPresent(Bool.self, forKey: .showCursorCountdown) ?? d.showCursorCountdown
        self.showOvertimeNudge = try container.decodeIfPresent(Bool.self, forKey: .showOvertimeNudge) ?? d.showOvertimeNudge
        self.overtimeNudgeMinutes = try container.decodeIfPresent(Int.self, forKey: .overtimeNudgeMinutes) ?? d.overtimeNudgeMinutes
        self.autoDismissNotifications = try container.decodeIfPresent(Bool.self, forKey: .autoDismissNotifications) ?? d.autoDismissNotifications
        self.naturalBreakToastDurationSeconds =
            try container.decodeIfPresent(
                Int.self,
                forKey: .naturalBreakToastDurationSeconds
            ) ?? d.naturalBreakToastDurationSeconds
        self.overtimeNudgeDurationSeconds = try container.decodeIfPresent(Int.self, forKey: .overtimeNudgeDurationSeconds) ?? d.overtimeNudgeDurationSeconds

        // Discipline & Enforcement
        self.skipDifficulty = try container.decodeIfPresent(SkipDifficulty.self, forKey: .skipDifficulty) ?? d.skipDifficulty
        self.skipDelaySeconds = try container.decodeIfPresent(Int.self, forKey: .skipDelaySeconds) ?? d.skipDelaySeconds
        self.allowEndBreakEarly = try container.decodeIfPresent(Bool.self, forKey: .allowEndBreakEarly) ?? d.allowEndBreakEarly
        self.endBreakEarlyRatio = try container.decodeIfPresent(Double.self, forKey: .endBreakEarlyRatio) ?? d.endBreakEarlyRatio
        self.lockMacOnBreakStart = try container.decodeIfPresent(Bool.self, forKey: .lockMacOnBreakStart) ?? d.lockMacOnBreakStart
        self.dailyPostponeLimit = try container.decodeIfPresent(Int.self, forKey: .dailyPostponeLimit) ?? d.dailyPostponeLimit
        self.allowAdvanceSkip = try container.decodeIfPresent(Bool.self, forKey: .allowAdvanceSkip) ?? d.allowAdvanceSkip
        self.dailyAdvanceSkipLimit = try container.decodeIfPresent(Int.self, forKey: .dailyAdvanceSkipLimit) ?? d.dailyAdvanceSkipLimit

        // Smart Pause & Idle
        self.holdWhileTypingOrDragging = try container.decodeIfPresent(Bool.self, forKey: .holdWhileTypingOrDragging) ?? d.holdWhileTypingOrDragging
        self.pauseDuringMeetings = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringMeetings) ?? d.pauseDuringMeetings
        self.pauseOnCameraOnly = try container.decodeIfPresent(Bool.self, forKey: .pauseOnCameraOnly) ?? d.pauseOnCameraOnly
        self.ignoredMicUIDs = try container.decodeIfPresent([String].self, forKey: .ignoredMicUIDs) ?? d.ignoredMicUIDs
        self.ignoredMicNames = try container.decodeIfPresent([String: String].self, forKey: .ignoredMicNames) ?? d.ignoredMicNames
        self.excludedMeetingBundleIDs = try container.decodeIfPresent([String].self, forKey: .excludedMeetingBundleIDs) ?? d.excludedMeetingBundleIDs
        self.pauseDuringVideo = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringVideo) ?? d.pauseDuringVideo
        self.videoDetectionMode = try container.decodeIfPresent(VideoDetectionMode.self, forKey: .videoDetectionMode) ?? d.videoDetectionMode
        self.pauseDuringScreenRecording = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringScreenRecording) ?? d.pauseDuringScreenRecording
        self.excludedRecordingBundleIDs = try container.decodeIfPresent([String].self, forKey: .excludedRecordingBundleIDs) ?? d.excludedRecordingBundleIDs
        self.pauseDuringFullscreenGames = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringFullscreenGames) ?? d.pauseDuringFullscreenGames
        self.pauseDuringKeepAwake = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringKeepAwake) ?? d.pauseDuringKeepAwake
        self.excludedKeepAwakeIdentifiers =
            try container.decodeIfPresent([String].self, forKey: .excludedKeepAwakeIdentifiers) ?? d.excludedKeepAwakeIdentifiers
        self.pauseDuringPresentations = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringPresentations) ?? d.pauseDuringPresentations
        self.pauseDuringFullscreenApps = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringFullscreenApps) ?? d.pauseDuringFullscreenApps
        self.pauseDuringCalendarEvents = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringCalendarEvents) ?? d.pauseDuringCalendarEvents
        self.excludedCalendarIdentifiers =
            try container.decodeIfPresent([String].self, forKey: .excludedCalendarIdentifiers) ?? d.excludedCalendarIdentifiers
        self.calendarPauseOnlyWithAttendees =
            try container.decodeIfPresent(Bool.self, forKey: .calendarPauseOnlyWithAttendees) ?? d.calendarPauseOnlyWithAttendees
        self.calendarPauseIgnoreTentativeInvites =
            try container.decodeIfPresent(Bool.self, forKey: .calendarPauseIgnoreTentativeInvites) ?? d.calendarPauseIgnoreTentativeInvites
        self.deepFocusRules = try container.decodeIfPresent([DeepFocusAppRule].self, forKey: .deepFocusRules) ?? d.deepFocusRules
        self.smartPauseCooldownSeconds = try container.decodeIfPresent(Int.self, forKey: .smartPauseCooldownSeconds) ?? d.smartPauseCooldownSeconds
        self.idlePauseThresholdSeconds = try container.decodeIfPresent(Int.self, forKey: .idlePauseThresholdSeconds) ?? d.idlePauseThresholdSeconds
        self.naturalBreakIdleThresholdSeconds =
            try container.decodeIfPresent(
                Int.self,
                forKey: .naturalBreakIdleThresholdSeconds
            ) ?? d.naturalBreakIdleThresholdSeconds
        self.naturalBreakRestartThresholdSeconds =
            try container.decodeIfPresent(
                Int.self,
                forKey: .naturalBreakRestartThresholdSeconds
            ) ?? d.naturalBreakRestartThresholdSeconds
        self.showNaturalBreakToast = try container.decodeIfPresent(Bool.self, forKey: .showNaturalBreakToast) ?? d.showNaturalBreakToast

        // Schedules
        self.officeHours = try container.decodeIfPresent(OfficeHoursConfig.self, forKey: .officeHours) ?? d.officeHours
        self.plannedBreaks = try container.decodeIfPresent([PlannedBreak].self, forKey: .plannedBreaks) ?? d.plannedBreaks

        // Break Screen Customization
        self.breakScreenStyle = try container.decodeIfPresent(BreakScreenStyle.self, forKey: .breakScreenStyle) ?? d.breakScreenStyle
        self.coverBackground = try container.decodeIfPresent(CoverBackgroundType.self, forKey: .coverBackground) ?? d.coverBackground
        self.splitTexture = try container.decodeIfPresent(SplitTexturePreset.self, forKey: .splitTexture) ?? d.splitTexture
        self.blurIntensity = try container.decodeIfPresent(Double.self, forKey: .blurIntensity) ?? d.blurIntensity
        self.showClockDuringBreak = try container.decodeIfPresent(Bool.self, forKey: .showClockDuringBreak) ?? d.showClockDuringBreak
        self.showMotivationalMessage = try container.decodeIfPresent(Bool.self, forKey: .showMotivationalMessage) ?? d.showMotivationalMessage
        self.showBreathingRing = try container.decodeIfPresent(Bool.self, forKey: .showBreathingRing) ?? d.showBreathingRing
        self.showSecondaryScreenTimer = try container.decodeIfPresent(Bool.self, forKey: .showSecondaryScreenTimer) ?? d.showSecondaryScreenTimer
        self.pauseAnimations = try container.decodeIfPresent(Bool.self, forKey: .pauseAnimations) ?? d.pauseAnimations
        self.customBreakMessages = try container.decodeIfPresent([String].self, forKey: .customBreakMessages) ?? d.customBreakMessages
        self.standBreakMessages = try container.decodeIfPresent([String].self, forKey: .standBreakMessages) ?? d.standBreakMessages

        // Sounds & Wellness Reminders (seed legacy wellness.soundVolume from global soundVolume when absent)
        self.breakStartSound = try container.decodeIfPresent(SoundChoice.self, forKey: .breakStartSound) ?? d.breakStartSound
        self.breakEndSound = try container.decodeIfPresent(SoundChoice.self, forKey: .breakEndSound) ?? d.breakEndSound
        self.preBreakSound = try container.decodeIfPresent(SoundChoice.self, forKey: .preBreakSound) ?? d.preBreakSound
        self.soundVolume = try container.decodeIfPresent(Double.self, forKey: .soundVolume) ?? d.soundVolume
        var decodedWellness = try container.decodeIfPresent(WellnessConfig.self, forKey: .wellness) ?? d.wellness
        if container.contains(.wellness) {
            if let wellnessContainer = try? container.nestedContainer(keyedBy: WellnessConfig.CodingKeys.self, forKey: .wellness) {
                if !wellnessContainer.contains(.soundVolume) {
                    decodedWellness.soundVolume = min(1.0, max(0.0, self.soundVolume))
                }
            }
        }
        self.wellness = decodedWellness

        // Stats & Browsers
        self.trackAppUsage = try container.decodeIfPresent(Bool.self, forKey: .trackAppUsage) ?? d.trackAppUsage
        self.browserTracking = try container.decodeIfPresent([BrowserTrackingPreference].self, forKey: .browserTracking) ?? d.browserTracking

        // Automations & Shortcuts
        self.automations = try container.decodeIfPresent([AutomationRule].self, forKey: .automations) ?? d.automations
        self.hotKeys = try container.decodeIfPresent(HotKeysConfig.self, forKey: .hotKeys) ?? d.hotKeys
        self.enableURLSchemeControl = try container.decodeIfPresent(Bool.self, forKey: .enableURLSchemeControl) ?? d.enableURLSchemeControl
        self.confirmPrivilegedURLActions = try container.decodeIfPresent(Bool.self, forKey: .confirmPrivilegedURLActions) ?? d.confirmPrivilegedURLActions
        self.allowUnconfirmedURLSideEffects =
            try container.decodeIfPresent(Bool.self, forKey: .allowUnconfirmedURLSideEffects) ?? d.allowUnconfirmedURLSideEffects
        self.automaticallyCheckForUpdates = try container.decodeIfPresent(Bool.self, forKey: .automaticallyCheckForUpdates) ?? d.automaticallyCheckForUpdates
        self.lastUpdateCheckTimestamp = try container.decodeIfPresent(TimeInterval.self, forKey: .lastUpdateCheckTimestamp)
    }
}
