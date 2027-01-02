import AppIntents
import AppKit
import Darwin
import Foundation
import Observation
import StandooCore

@MainActor
@Observable
public final class AppCoordinator {
    public static let shared = AppCoordinator()

    public var settings: AppSettings {
        didSet {
            guard !isReconcilingPreset else { return }
            let matched = BreakPreset.matching(settings)
            if settings.preset != matched {
                isReconcilingPreset = true
                settings.preset = matched
                isReconcilingPreset = false
            }
            settingsStore.save(settings)
            engine.settings = settings
            MotionPolicy.shared.pauseAnimations = settings.pauseAnimations
            SoundEngine.shared.muteNonCriticalDuringScreenRecording = settings.wellness.muteDuringScreenRecording
            if !settings.pauseDuringScreenRecording && !settings.wellness.muteDuringScreenRecording {
                SoundEngine.shared.setScreenCaptureActive(false)
                if isScreenCaptureActive {
                    isScreenCaptureActive = false
                }
            }
            if oldValue.hotKeys != settings.hotKeys {
                registerHotKeys()
            }
            if oldValue.menuBarDisplayMode != settings.menuBarDisplayMode {
                statusBarController?.updateDisplay()
            }
            if oldValue.browserTracking != settings.browserTracking {
                permissions.refreshAutomationStatuses(for: settings.browserTracking)
            }
            if oldValue.pauseDuringMeetings != settings.pauseDuringMeetings || oldValue.pauseOnCameraOnly != settings.pauseOnCameraOnly {
                MeetingMonitor.shared.configureMonitoring(
                    pauseDuringMeetings: settings.pauseDuringMeetings,
                    pauseOnCameraOnly: settings.pauseOnCameraOnly
                )
            }
            if oldValue.excludedMeetingBundleIDs != settings.excludedMeetingBundleIDs {
                cachedExcludedMeetingBundleIDs = Set(settings.excludedMeetingBundleIDs)
            }
            let calendarFiltersChanged =
                oldValue.excludedCalendarIdentifiers != settings.excludedCalendarIdentifiers
                || oldValue.calendarPauseOnlyWithAttendees != settings.calendarPauseOnlyWithAttendees
                || oldValue.calendarPauseIgnoreTentativeInvites != settings.calendarPauseIgnoreTentativeInvites
            if calendarFiltersChanged {
                CalendarMonitor.shared.updateFilterPreferences(calendarFilterPreferences)
            }
        }
    }

    @ObservationIgnored public let permissions = SystemPermissionsManager()
    @ObservationIgnored public let updater = UpdateController()

    public var selectedSettingsTab: SettingsTab = .screenBreaks
    public private(set) var engineState: EngineState = .running
    public private(set) var secondsUntilNextBreak: Int = 1200
    public private(set) var effectiveIntervalTargetSeconds: Int = 1200
    public private(set) var nextBreakKind: BreakKind = .short
    public private(set) var completedBreaksInCycle: Int = 0
    public private(set) var todayStats: DailyStats
    public private(set) var todayCompletedBreaks: Int
    public private(set) var todayStandBreaksCompleted: Int
    public private(set) var todayDateKey: String
    public private(set) var todayCurrentSessionSeconds: Int
    public private(set) var currentScore: ScreenScoreBreakdown
    public private(set) var lastNaturalBreakDecision: NaturalBreakDecision?
    public private(set) var deferredPlannedBreak: DeferredPlannedBreakInfo?
    public private(set) var nextUpcomingPlannedBreak: PlannedBreak?
    public private(set) var manualPauseRemainingSeconds: Int?
    public private(set) var nextOfficeHoursResumeDate: Date?
    public private(set) var hotKeyStatuses: [HotKeyAction: HotKeyRegistrationStatus] = [:]
    public var corruptSettingsBackupURL: URL?
    public var corruptSettingsErrorMessage: String?
    public var settingsSaveErrorMessage: String?
    public private(set) var cachedRecentStats: [DailyStats] = []
    public private(set) var recentStatsRevision: Int = 0
    public private(set) var earliestRecordedDateKey: String?
    public private(set) var activeSmartPauseAttributions: [SmartPauseAttribution] = []
    public private(set) var isScreenCaptureActive: Bool = false

    @ObservationIgnored internal let settingsStore = SettingsStore()
    @ObservationIgnored internal let statsStore = StatsStore()
    @ObservationIgnored private let engine: BreakSchedulerEngine
    @ObservationIgnored private let overlayController = MultiDisplayOverlayController()
    @ObservationIgnored private let preBreakHUDController = PreBreakHUDController()
    @ObservationIgnored private let wellnessOverlayController = WellnessOverlayController()
    @ObservationIgnored private let naturalBreakToastController = NaturalBreakToastController()

    @ObservationIgnored private var statusBarController: StatusBarController?
    @ObservationIgnored private var settingsWindowController: SettingsWindowController?
    @ObservationIgnored private var tickTimer: Timer?
    @ObservationIgnored private var previewTimer: Timer?
    @ObservationIgnored private var isFocusFilterPaused: Bool = false
    @ObservationIgnored private var statsDirtyTicks: Int = 0
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var hasShownCorruptSettingsAlert = false
    @ObservationIgnored private var isReconcilingPreset = false
    @ObservationIgnored private var urlCommandDeduplicator = URLCommandDeduplicator(windowSeconds: 1.0)
    @ObservationIgnored private var previewBreakStyleOverride: BreakScreenStyle?
    @ObservationIgnored private var lastSyncedStatsRevision: Int = -1
    @ObservationIgnored private var cachedExcludedMeetingBundleIDs: Set<String> = []
    @ObservationIgnored private var recentStatsTask: Task<Void, Never>?

    private static let cachedLockScreenFn: (@convention(c) () -> Void)? = {
        typealias LockScreenFn = @convention(c) () -> Void
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
            let sym = dlsym(handle, "SACLockScreenImmediate")
        else {
            return nil
        }
        return unsafeBitCast(sym, to: LockScreenFn.self)
    }()

    private init() {
        let loadResult = settingsStore.loadWithStatus()
        let loadedSettings = loadResult.settings
        let todayKey = DailyStats.dateKey(for: Date())
        let loadedStats = statsStore.loadDay(dateKey: todayKey)
        self.settings = loadedSettings
        self.corruptSettingsBackupURL = loadResult.corruptBackupURL
        self.corruptSettingsErrorMessage = loadResult.errorDescription
        self.todayStats = loadedStats
        self.todayCompletedBreaks = loadedStats.completedBreaks
        self.todayStandBreaksCompleted = loadedStats.standBreaksCompleted
        self.todayDateKey = loadedStats.dateKey
        self.todayCurrentSessionSeconds = loadedStats.currentSessionSeconds
        self.cachedExcludedMeetingBundleIDs = Set(loadedSettings.excludedMeetingBundleIDs)
        self.engine = BreakSchedulerEngine(settings: loadedSettings, initialStats: loadedStats)
        self.lastSyncedStatsRevision = engine.statsRevision
        self.currentScore = engine.screenScore
        self.secondsUntilNextBreak = engine.secondsUntilNextBreak
        self.effectiveIntervalTargetSeconds = engine.effectiveIntervalTargetSeconds
        self.nextBreakKind = engine.nextBreakKind
        self.completedBreaksInCycle = engine.completedBreaksInCycle
        self.cachedRecentStats = [loadedStats]
        self.earliestRecordedDateKey = loadedStats.hasActivity ? loadedStats.dateKey : nil
        MotionPolicy.shared.pauseAnimations = loadedSettings.pauseAnimations
    }

    public func bootstrap() {
        guard !hasStarted else { return }
        hasStarted = true

        SoundEngine.shared.muteNonCriticalDuringScreenRecording = settings.wellness.muteDuringScreenRecording
        SoundEngine.shared.setScreenCaptureActive(false)

        wireCallbacks()
        permissions.bind { [weak self] in
            self?.settings.browserTracking ?? []
        }
        settingsWindowController = SettingsWindowController(coordinator: self)
        registerHotKeys()

        MeetingMonitor.shared.configureMonitoring(
            pauseDuringMeetings: settings.pauseDuringMeetings,
            pauseOnCameraOnly: settings.pauseOnCameraOnly
        )
        CalendarMonitor.shared.updateFilterPreferences(calendarFilterPreferences)

        Task { @MainActor [weak self] in
            if let currentFilter = try? await StandooFocusFilter.current {
                self?.setFocusFilterPaused(currentFilter.shouldPause)
            }
        }

        statusBarController = StatusBarController(coordinator: self)
        startTickLoop()

        if !settings.hasCompletedOnboarding {
            showOnboarding(reopenedFromSettings: false)
        }

        syncPublishedState()
        hydrateRecentStatsAsync(forceRescanEarliest: false)
        presentCorruptSettingsAlertIfNeeded()
        performAutomaticUpdateCheckIfNeeded()
    }

    public func completeOnboarding() {
        SoundEngine.shared.stopAll()
        engine.suppressAutomaticBreaks = false
        if !settings.hasCompletedOnboarding {
            settings.hasCompletedOnboarding = true
        }
        if statusBarController == nil {
            statusBarController = StatusBarController(coordinator: self)
        }
        previewTimer?.invalidate()
        previewTimer = nil
        if tickTimer == nil {
            startTickLoop()
        }
        syncPublishedState()
    }

    public var canPostponeToday: Bool { engine.canPostponeToday }
    public var canPostponeCurrentBreak: Bool { engine.canPostponeCurrentBreak }
    public var postponesRemainingToday: Int { engine.postponesRemainingToday }
    public var postponesRemainingInCurrentCycle: Int { engine.postponesRemainingInCurrentCycle }
    public var maxPostponesPerBreak: Int { engine.maxPostponesPerBreak }
    public var canAdvanceSkipToday: Bool { engine.canAdvanceSkipToday }
    public var advanceSkipsRemainingToday: Int { engine.advanceSkipsRemainingToday }

    public var preBreakCapabilities: PreBreakCapabilities {
        PreBreakCapabilities(
            canPostponeToday: engine.canPostponeToday,
            postponesRemainingToday: engine.postponesRemainingToday,
            canAdvanceSkipToday: engine.canAdvanceSkipToday,
            advanceSkipsRemainingToday: engine.advanceSkipsRemainingToday,
            canPostponeCurrentBreak: engine.canPostponeCurrentBreak,
            postponesRemainingInCurrentCycle: engine.postponesRemainingInCurrentCycle,
            maxPostponesPerBreak: engine.maxPostponesPerBreak,
            isAdvanceSkipLockedByHardcore: settings.skipDifficulty == .hardcore
        )
    }

    public func startNextBreakNow(isExternalURL: Bool = false, allowExternalSideEffects: Bool = false) {
        applyEffects(engine.startNextBreakNow(isExternalURL: isExternalURL, allowExternalSideEffects: allowExternalSideEffects))
        syncPublishedState()
    }

    public func startLongBreakNow(isExternalURL: Bool = false, allowExternalSideEffects: Bool = false) {
        applyEffects(engine.startLongBreakNow(isExternalURL: isExternalURL, allowExternalSideEffects: allowExternalSideEffects))
        syncPublishedState()
    }

    public func startStandBreakNow(isExternalURL: Bool = false, allowExternalSideEffects: Bool = false) {
        applyEffects(engine.startStandBreakNow(isExternalURL: isExternalURL, allowExternalSideEffects: allowExternalSideEffects))
        syncPublishedState()
    }

    public func startCustomBreak(
        seconds: Int,
        message: String?,
        isExternalURL: Bool = false,
        allowExternalSideEffects: Bool = false
    ) {
        applyEffects(
            engine.startCustomBreak(
                seconds: seconds,
                message: message,
                isExternalURL: isExternalURL,
                allowExternalSideEffects: allowExternalSideEffects
            ))
        syncPublishedState()
    }

    public func startPlannedBreakNow(_ item: PlannedBreak, remainingSeconds: Int) {
        applyEffects(engine.startPlannedBreakNow(item, remainingSeconds: remainingSeconds))
        syncPublishedState()
    }

    public func previewBreakScreen(mode: BreakScreenStyle? = nil) {
        previewBreakStyleOverride = mode
        let message =
            mode == .splitScreen
            ? "Split the Screen — gently step back and soften your gaze."
            : "Previewing your calm Standoo break screen."
        applyEffects(engine.startCustomBreak(seconds: 8, message: message, isPreview: true))
        syncPublishedState()
        if tickTimer == nil {
            startPreviewTickLoop()
        }
    }

    /// Triggers any built-in wellness choreography (`blink`, `posture`, `standUp`) or sample custom banner immediately.
    public func previewBuiltInWellness(
        _ kind: WellnessReminderKind,
        messageOverride: String? = nil,
        titleOverride: String? = nil,
        staysUntilCheckedOff: Bool? = nil
    ) {
        let now = Date()
        let due: DueWellnessReminder
        switch kind {
        case .blink:
            due = DueWellnessReminder(
                sourceId: "preview.blink",
                kind: .blink,
                title: titleOverride ?? "Blink Reminder",
                message: messageOverride ?? settings.wellness.blink.message,
                symbolName: "eye",
                sound: settings.wellness.blink.sound,
                size: settings.wellness.blink.size,
                position: settings.wellness.blink.position,
                staysUntilCheckedOff: false,
                triggeredAt: now
            )
        case .posture:
            due = DueWellnessReminder(
                sourceId: "preview.posture",
                kind: .posture,
                title: titleOverride ?? "Posture Check",
                message: messageOverride ?? settings.wellness.posture.message,
                symbolName: "figure.seated.side",
                sound: settings.wellness.posture.sound,
                size: settings.wellness.posture.size,
                position: settings.wellness.posture.position,
                staysUntilCheckedOff: false,
                triggeredAt: now
            )
        case .standUp:
            let prompt = engine.wellnessEngine.nextStandUpPrompt()
            due = DueWellnessReminder(
                sourceId: "preview.standup",
                kind: .standUp,
                title: titleOverride ?? prompt.headline,
                message: messageOverride ?? prompt.instruction,
                symbolName: prompt.symbolName,
                sound: settings.wellness.standUp.sound,
                size: settings.wellness.standUp.size,
                position: settings.wellness.standUp.position,
                staysUntilCheckedOff: staysUntilCheckedOff ?? false,
                triggeredAt: now,
                ergonomicCue: prompt.headline
            )
        case .custom:
            due = DueWellnessReminder(
                sourceId: "preview.custom",
                kind: .custom,
                title: titleOverride ?? "Hydrate & Breathe",
                message: messageOverride ?? "Take a sip of water and drop your shoulders.",
                symbolName: "drop.fill",
                sound: .softChime,
                size: .medium,
                position: .topCenter,
                staysUntilCheckedOff: staysUntilCheckedOff ?? true,
                triggeredAt: now
            )
        }
        wellnessOverlayController.show(
            reminders: [due],
            config: settings.wellness,
            soundVolume: settings.wellness.soundVolume,
            playsAudio: due.sound != .none,
            pauseAnimations: settings.pauseAnimations
        )
    }

    public func previewWellnessReminder(_ custom: CustomWellnessReminder) {
        let due = custom.toDueReminder(sourceId: "preview.\(custom.id.uuidString)", triggeredAt: Date())
        wellnessOverlayController.show(
            reminders: [due],
            config: settings.wellness,
            soundVolume: settings.wellness.soundVolume,
            playsAudio: custom.sound != .none,
            pauseAnimations: settings.pauseAnimations
        )
    }

    public func pauseManual(for seconds: Int?) {
        applyEffects(engine.pauseManual(for: seconds))
        syncPublishedState()
    }

    public func resumeManual() {
        applyEffects(engine.resumeManual())
        syncPublishedState()
    }

    public func togglePauseOrResume() {
        switch engine.state {
        case .manualPaused, .stopped:
            resumeManual()
        default:
            pauseManual(for: nil)
        }
    }

    public func postponeBreak(by seconds: Int) {
        applyEffects(engine.postponeCurrentOrUpcomingBreak(by: seconds))
        syncPublishedState()
    }

    public func postponeActiveBreak(by seconds: Int) {
        applyEffects(engine.postponeActiveBreak(by: seconds))
        syncPublishedState()
    }

    public func skipOrAdvanceSkip() {
        if engine.isOnBreak {
            applyEffects(engine.skipCurrentBreak())
        } else {
            applyEffects(engine.advanceSkipNextBreak())
        }
        syncPublishedState()
    }

    public func endBreakEarly() {
        applyEffects(engine.endBreakEarly())
        syncPublishedState()
    }

    public func restartCycle() {
        applyEffects(engine.restart())
        syncPublishedState()
    }

    public func undoNaturalBreakDecision() {
        applyEffects(engine.undoNaturalBreakDecision())
        syncPublishedState()
    }

    public func setFocusFilterPaused(_ paused: Bool) {
        isFocusFilterPaused = paused
    }

    public func openSettings(tab: SettingsTab = .screenBreaks) {
        settingsWindowController?.showSettings(tab: tab)
    }

    public func showOnboarding(reopenedFromSettings: Bool = false) {
        engine.suppressAutomaticBreaks = true
        settingsWindowController?.showOnboarding(reopenedFromSettings: reopenedFromSettings)
    }

    public func toggleQuickLook() {
        statusBarController?.togglePopover()
    }

    public func closeQuickLook() {
        statusBarController?.closePopover()
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        let actual = permissions.setLaunchAtLogin(enabled)
        if settings.launchAtLogin != actual {
            settings.launchAtLogin = actual
        }
    }

    public func setHotKeysSuspended(_ suspended: Bool) {
        hotKeyStatuses = GlobalHotKeyManager.shared.setSuspended(suspended)
    }

    public func dismissCorruptSettingsNotice() {
        corruptSettingsBackupURL = nil
        corruptSettingsErrorMessage = nil
    }

    public func quitApp() {
        flushStatsBeforeTerminate()
        NSApp.terminate(nil)
    }

    public func flushStatsBeforeTerminate() {
        persistSettingsNow()
        statsStore.save(engine.dailyStats)
        statsStore.flush()
    }

    private func persistSettingsNow() {
        handleSettingsSaveResult(settingsStore.saveSync(settings))
    }

    private func handleSettingsSaveResult(_ result: Result<Void, Error>) {
        switch result {
        case .success:
            if settingsSaveErrorMessage != nil {
                settingsSaveErrorMessage = nil
            }
        case .failure(let error):
            settingsSaveErrorMessage = error.localizedDescription
        }
    }

    private func presentCorruptSettingsAlertIfNeeded() {
        guard !hasShownCorruptSettingsAlert, let backupURL = corruptSettingsBackupURL else { return }
        hasShownCorruptSettingsAlert = true
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Settings Reset to Defaults"
            alert.informativeText =
                "Your previous settings file couldn't be read, so Standoo saved a backup copy and restored the default settings."
            alert.addButton(withTitle: "Reveal Backup in Finder")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([backupURL])
            }
        }
    }

    public func statusJSONString() -> String {
        let score = engine.screenScore
        let payload: [String: Any] = [
            "state": engine.state.statusLabel,
            "secondsUntilNextBreak": engine.secondsUntilNextBreak,
            "nextBreakKind": engine.nextBreakKind.kindKey,
            "completedBreaksInCycle": engine.completedBreaksInCycle,
            "screenScore": score.hasActivity ? score.totalScore : NSNull(),
            "screenScoreGrade": score.gradeLabel,
            "completedBreaksToday": engine.dailyStats.completedBreaks,
            "standBreaksToday": engine.dailyStats.standBreaksCompleted,
            "totalActiveSecondsToday": engine.dailyStats.totalActiveSeconds
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
            let str = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return str
    }

    private func wireCallbacks() {
        overlayController.onSkip = { [weak self] in self?.skipOrAdvanceSkip() }
        overlayController.onEndEarly = { [weak self] in self?.endBreakEarly() }
        overlayController.onPostponeFive = { [weak self] in
            self?.postponeActiveBreak(by: 300)
        }
        overlayController.onLockScreen = { [weak self] in self?.lockMacScreen() }

        preBreakHUDController.onStartNow = { [weak self] in self?.startNextBreakNow() }
        preBreakHUDController.onPostpone = { [weak self] secs in
            guard let self = self else { return false }
            let effects = self.engine.postponeBreak(by: secs)
            guard !effects.isEmpty else { return false }
            self.applyEffects(effects)
            self.syncPublishedState()
            return true
        }
        preBreakHUDController.onAdvanceSkip = { [weak self] in
            guard let self = self else { return false }
            let effects = self.engine.advanceSkipNextBreak()
            guard !effects.isEmpty else { return false }
            self.applyEffects(effects)
            self.syncPublishedState()
            return true
        }

        wellnessOverlayController.onCheckOff = { [weak self] sourceId in
            self?.engine.wellnessEngine.acknowledgeCheckOff(sourceId: sourceId)
        }

        naturalBreakToastController.onUndo = { [weak self] in
            self?.undoNaturalBreakDecision()
        }

        ActiveUsageTracker.shared.onAutomationDenied = { [weak self] bundleID in
            Task { @MainActor in
                self?.permissions.recordAutomationDenied(bundleID: bundleID)
            }
        }
        ActiveUsageTracker.shared.onAutomationSucceeded = { [weak self] bundleID in
            Task { @MainActor in
                self?.permissions.recordAutomationSucceeded(bundleID: bundleID)
            }
        }

        settingsStore.onSaveResult = { [weak self] result in
            Task { @MainActor in
                self?.handleSettingsSaveResult(result)
            }
        }
    }

    public func focusActiveHUD() {
        if preBreakHUDController.focusIfVisible() { return }
        if naturalBreakToastController.focusIfVisible() { return }
        _ = wellnessOverlayController.focusIfVisible()
    }

    private func skipOrEndBreakFromShortcut() {
        if case .onBreak(let session) = engine.state {
            if session.isPreview || session.isCustom || (settings.skipDifficulty != .hardcore && session.canEndEarly) {
                endBreakEarly()
                return
            }
        }
        skipOrAdvanceSkip()
    }

    private func registerHotKeys() {
        hotKeyStatuses = GlobalHotKeyManager.shared.configure(config: settings.hotKeys) { [weak self] action in
            guard let self = self else { return }
            switch action {
            case .toggleQuickLook: self.toggleQuickLook()
            case .startNextBreak: self.startNextBreakNow()
            case .startStandBreak: self.startStandBreakNow()
            case .startLongBreak: self.startLongBreakNow()
            case .startCustomBreak:
                self.startCustomBreak(seconds: self.settings.hotKeys.customBreakShortcutSeconds, message: nil)
            case .togglePause: self.togglePauseOrResume()
            case .restartCycle: self.restartCycle()
            case .skipOrEndBreak: self.skipOrEndBreakFromShortcut()
            case .postponeBreak:
                self.postponeBreak(by: self.settings.hotKeys.postponeShortcutSeconds)
            case .focusActiveHUD: self.focusActiveHUD()
            }
        }
    }

    private func startTickLoop() {
        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.performTick()
            }
        }
        tickTimer?.tolerance = 0.2
    }

    private func startPreviewTickLoop() {
        previewTimer?.invalidate()
        previewTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                if !self.engine.isOnBreak || self.tickTimer != nil {
                    self.previewTimer?.invalidate()
                    self.previewTimer = nil
                    return
                }
                let effects = self.engine.tick(now: Date(), snapshot: ActivitySnapshot())
                self.applyEffects(effects)
                self.syncPublishedState()
                if !self.engine.isOnBreak {
                    self.previewTimer?.invalidate()
                    self.previewTimer = nil
                }
            }
        }
        previewTimer?.tolerance = 0.1
    }

    private func performTick() {
        let now = Date()
        let isEngineInactiveForSmartPause: Bool
        switch engine.state {
        case .stopped, .manualPaused, .onBreak, .outsideOfficeHours:
            isEngineInactiveForSmartPause = true
        default:
            isEngineInactiveForSmartPause = false
        }

        let idle = IdleAndInputMonitor.shared
        let isScreenAway = idle.isScreenLocked || idle.isSystemAsleep
        let shouldSkipMonitors = isEngineInactiveForSmartPause || isScreenAway

        let snapshot: ActivitySnapshot
        if shouldSkipMonitors {
            SoundEngine.shared.setScreenCaptureActive(false)
            if isScreenCaptureActive {
                isScreenCaptureActive = false
            }
            snapshot = ActivitySnapshot(
                idleSeconds: isScreenAway ? idle.currentIdleSeconds() : 0,
                isScreenLocked: idle.isScreenLocked,
                isSystemAsleep: idle.isSystemAsleep,
                isFocusFilterPaused: isFocusFilterPaused
            )
        } else {
            let meeting: MeetingDetectionStatus
            if settings.pauseDuringMeetings {
                meeting = MeetingMonitor.shared.detectStatus(
                    excludedBundleIDs: cachedExcludedMeetingBundleIDs
                )
            } else {
                meeting = MeetingDetectionStatus(
                    isMicActive: false,
                    activeMicUIDs: [],
                    activeMicProcessBundleIDs: [],
                    hasUnattributedMicProcess: false,
                    isCameraActive: false,
                    activeMeetingAppName: nil,
                    activeMeetingBundleID: nil
                )
            }

            let wm = WindowAndMediaMonitor.shared.detectStatus(
                settings: settings,
                isMonitoringActive: true,
                now: now
            )
            let shouldMonitorScreenCapture = settings.pauseDuringScreenRecording || settings.wellness.muteDuringScreenRecording
            let captureActive = shouldMonitorScreenCapture && wm.screenRecordingBundleID != nil
            SoundEngine.shared.setScreenCaptureActive(captureActive)
            if isScreenCaptureActive != captureActive {
                isScreenCaptureActive = captureActive
            }
            let calendarBusy = settings.pauseDuringCalendarEvents ? CalendarMonitor.shared.isCurrentlyInEvent(now: now) : false
            let calendarTitle = calendarBusy ? CalendarMonitor.shared.activeEventTitle : nil
            let domain = ActiveUsageTracker.shared.currentDomain(
                frontmostBundleID: wm.frontmostBundleID,
                browserPreferences: settings.browserTracking,
                now: now
            )
            let shouldCheckInput = engine.shouldCheckTypingOrDragging(at: now)

            snapshot = ActivitySnapshot(
                idleSeconds: idle.currentIdleSeconds(),
                isTyping: shouldCheckInput ? idle.isCurrentlyTyping() : false,
                isDragging: shouldCheckInput ? idle.isCurrentlyDragging() : false,
                isScreenLocked: idle.isScreenLocked,
                isSystemAsleep: idle.isSystemAsleep,
                isMicActive: meeting.isMicActive,
                activeMicUIDs: meeting.activeMicUIDs,
                activeMicNamesByUID: meeting.activeMicNamesByUID,
                activeMicProcessBundleIDs: meeting.activeMicProcessBundleIDs,
                hasUnattributedMicProcess: meeting.hasUnattributedMicProcess,
                isCameraActive: meeting.isCameraActive,
                activeMeetingAppName: meeting.activeMeetingAppName,
                activeMeetingBundleID: meeting.activeMeetingBundleID,
                frontmostAppBundleID: wm.frontmostBundleID,
                frontmostAppName: wm.frontmostAppName,
                isFrontmostFullscreen: wm.isFrontmostFullscreen,
                runningAppBundleIDs: wm.runningBundleIDs,
                isVideoPlayingForeground: wm.isVideoPlayingForeground,
                isVideoPlayingBackground: wm.isVideoPlayingBackground,
                activeVideoAppName: wm.activeVideoAppName,
                isFullscreenGame: wm.isFullscreenGame,
                isPresentationActive: wm.isPresentationActive,
                activeKeepAwakeIdentifiers: wm.activeKeepAwakeIdentifiers,
                activeKeepAwakeNames: wm.activeKeepAwakeNames,
                screenRecordingAppName: wm.screenRecordingAppName,
                screenRecordingBundleID: wm.screenRecordingBundleID,
                activeScreenRecorderBundleIDs: wm.activeScreenRecorderBundleIDs,
                isInCalendarMeeting: calendarBusy,
                activeCalendarEventTitle: calendarTitle,
                isFocusFilterPaused: isFocusFilterPaused,
                activeBrowserDomain: domain
            )
        }

        let effects = engine.tick(now: now, snapshot: snapshot)
        applyEffects(effects)
        syncPublishedState()
    }

    private func applyEffects(_ effects: [EngineEffect]) {
        for effect in effects {
            switch effect {
            case .showPreBreakHUD(let nextKind, let secondsRemaining, let visibleSeconds):
                preBreakHUDController.showPreBreakBanner(
                    nextKind: nextKind,
                    secondsRemaining: secondsRemaining,
                    visibleSeconds: visibleSeconds,
                    settings: settings,
                    capabilities: preBreakCapabilities
                )
            case .updatePreBreakHUD(let nextKind, let secondsRemaining):
                preBreakHUDController.updatePreBreakCountdown(
                    nextKind: nextKind,
                    secondsRemaining: secondsRemaining
                )
            case .hidePreBreakHUD:
                preBreakHUDController.hidePreBreakBanner()
            case .updateCursorCountdown(let secondsRemaining):
                preBreakHUDController.updateCursorCountdown(
                    secondsRemaining: secondsRemaining,
                    pauseAnimations: settings.pauseAnimations
                )
            case .startBreakOverlay(let session):
                wellnessOverlayController.hideAll()
                overlayController.show(session: session, settings: settingsForBreakOverlay(), canPostpone: session.canPostpone)
            case .updateBreakOverlay(let session):
                overlayController.update(session: session, settings: settingsForBreakOverlay(), canPostpone: session.canPostpone)
            case .endBreakOverlay:
                overlayController.hide(settings: settingsForBreakOverlay())
                previewBreakStyleOverride = nil
            case .playSound(let sound):
                SoundEngine.shared.play(sound, volume: settings.soundVolume)
            case .triggerAutomation(let trigger, let kind, let durationSeconds):
                AutomationExecutor.shared.execute(
                    rules: settings.automations,
                    trigger: trigger,
                    kind: kind,
                    durationSeconds: durationSeconds
                )
            case .showWellnessReminders(let reminders):
                // Sound cues are phase-locked inside each choreography view to avoid double-playing.
                wellnessOverlayController.show(
                    reminders: reminders,
                    config: settings.wellness,
                    soundVolume: settings.wellness.soundVolume,
                    playsAudio: true,
                    pauseAnimations: settings.pauseAnimations
                )
            case .showNaturalBreakToast(let decision):
                naturalBreakToastController.show(decision: decision, settings: settings)
            case .showOvertimeNudge(let overtimeSeconds):
                preBreakHUDController.showOvertimeNudge(overtimeSeconds: overtimeSeconds, settings: settings)
            case .lockScreen:
                lockMacScreen()
            case .statsUpdated:
                if engine.dailyStats.hasActivity {
                    recordEarliestDateKeyIfNeeded(engine.dailyStats.dateKey)
                }
                statsDirtyTicks += 1
                if statsDirtyTicks >= 15 {
                    statsDirtyTicks = 0
                    statsStore.save(engine.dailyStats)
                }
            case .dayRolledOver(let previousDayStats, _):
                statsDirtyTicks = 0
                statsStore.save(previousDayStats)
                if previousDayStats.hasActivity {
                    recordEarliestDateKeyIfNeeded(previousDayStats.dateKey)
                }
                let withPrevious = SevenDayWindowMerger.merging(
                    cachedRecentStats: cachedRecentStats,
                    todayStats: previousDayStats
                )
                cachedRecentStats = SevenDayWindowMerger.merging(
                    cachedRecentStats: withPrevious,
                    todayStats: engine.dailyStats
                )
                recentStatsRevision &+= 1
                hydrateRecentStatsAsync(forceRescanEarliest: false)
            }
        }
    }

}

extension AppCoordinator {
    internal func syncPublishedState() {
        let now = Date()

        let newEngineState = engine.state
        if engineState != newEngineState {
            engineState = newEngineState
        }

        let newSecondsUntilNextBreak = engine.secondsUntilNextBreak
        if secondsUntilNextBreak != newSecondsUntilNextBreak {
            secondsUntilNextBreak = newSecondsUntilNextBreak
        }

        let newEffectiveTarget = engine.effectiveIntervalTargetSeconds
        if effectiveIntervalTargetSeconds != newEffectiveTarget {
            effectiveIntervalTargetSeconds = newEffectiveTarget
        }

        let newNextBreakKind = engine.nextBreakKind
        if nextBreakKind != newNextBreakKind {
            nextBreakKind = newNextBreakKind
        }

        let newCompletedInCycle = engine.completedBreaksInCycle
        if completedBreaksInCycle != newCompletedInCycle {
            completedBreaksInCycle = newCompletedInCycle
        }

        let newStatsRevision = engine.statsRevision
        if lastSyncedStatsRevision != newStatsRevision {
            lastSyncedStatsRevision = newStatsRevision
            let newTodayStats = engine.dailyStats
            todayStats = newTodayStats
            if todayCompletedBreaks != newTodayStats.completedBreaks {
                todayCompletedBreaks = newTodayStats.completedBreaks
            }
            if todayStandBreaksCompleted != newTodayStats.standBreaksCompleted {
                todayStandBreaksCompleted = newTodayStats.standBreaksCompleted
            }
            if todayDateKey != newTodayStats.dateKey {
                todayDateKey = newTodayStats.dateKey
            }
            if todayCurrentSessionSeconds != newTodayStats.currentSessionSeconds {
                todayCurrentSessionSeconds = newTodayStats.currentSessionSeconds
            }
        }

        let newCurrentScore = engine.screenScore
        if currentScore != newCurrentScore {
            currentScore = newCurrentScore
        }

        let newLastNaturalBreakDecision = engine.lastNaturalBreakDecision
        if lastNaturalBreakDecision != newLastNaturalBreakDecision {
            lastNaturalBreakDecision = newLastNaturalBreakDecision
        }

        let newDeferredPlannedBreak = engine.plannedBreakScheduler.currentDeferredBreak
        if deferredPlannedBreak != newDeferredPlannedBreak {
            deferredPlannedBreak = newDeferredPlannedBreak
        }

        let newManualPauseRemaining = MenuBarStateFormatter.manualPauseRemainingSeconds(state: engine.state, now: now)
        if manualPauseRemainingSeconds != newManualPauseRemaining {
            manualPauseRemainingSeconds = newManualPauseRemaining
        }

        let newOfficeHoursResume: Date?
        if newEngineState == .outsideOfficeHours {
            newOfficeHoursResume = OfficeHoursEvaluator.nextOfficeHoursStart(
                after: now,
                config: settings.officeHours
            )
        } else {
            newOfficeHoursResume = nil
        }
        if nextOfficeHoursResumeDate != newOfficeHoursResume {
            nextOfficeHoursResumeDate = newOfficeHoursResume
        }

        let newNextUpcomingPlannedBreak = engine.nextUpcomingPlannedBreak(after: now)?.item
        if nextUpcomingPlannedBreak != newNextUpcomingPlannedBreak {
            nextUpcomingPlannedBreak = newNextUpcomingPlannedBreak
        }

        let newAttributions = engine.activeSmartPauseAttributions
        if activeSmartPauseAttributions != newAttributions {
            activeSmartPauseAttributions = newAttributions
        }

        statusBarController?.updateDisplay()
    }

    private func settingsForBreakOverlay() -> AppSettings {
        guard let overrideStyle = previewBreakStyleOverride else {
            return settings
        }
        var copy = settings
        copy.breakScreenStyle = overrideStyle
        return copy
    }

    private func lockMacScreen() {
        Self.cachedLockScreenFn?()
    }
}

extension AppCoordinator {
    public func timerStatePresentation() -> TimerStatePresentation {
        TimerStatePresentation(
            state: engineState,
            nextBreakKind: nextBreakKind,
            nextOfficeHoursResumeDate: nextOfficeHoursResumeDate
        )
    }

    public func timerLiveReadout(now: Date = Date(), calendar: Calendar = .current) -> TimerLiveReadout {
        TimerLiveReadout(
            state: engineState,
            secondsUntilNextBreak: secondsUntilNextBreak,
            effectiveIntervalTargetSeconds: effectiveIntervalTargetSeconds,
            nextBreakKind: nextBreakKind,
            currentSessionSeconds: todayCurrentSessionSeconds,
            manualPauseRemainingSeconds: manualPauseRemainingSeconds,
            nextOfficeHoursResumeDate: nextOfficeHoursResumeDate,
            now: now,
            calendar: calendar
        )
    }

    private var calendarFilterPreferences: CalendarFilterPreferences {
        CalendarFilterPreferences(
            excludedCalendarIdentifiers: Set(settings.excludedCalendarIdentifiers),
            onlyWithAttendees: settings.calendarPauseOnlyWithAttendees,
            ignoreTentativeInvites: settings.calendarPauseIgnoreTentativeInvites
        )
    }

    public func applySmartPauseExclusion(_ action: SmartPauseExclusionAction) {
        switch action {
        case .excludeMeetingApp(let bundleID, _):
            if !settings.excludedMeetingBundleIDs.contains(bundleID) {
                settings.excludedMeetingBundleIDs.append(bundleID)
            }
        case .ignoreMicrophone(let uid, _):
            if !settings.ignoredMicUIDs.contains(uid) {
                settings.ignoredMicUIDs.append(uid)
            }
        case .excludeScreenRecorder(let bundleID, _):
            if !settings.excludedRecordingBundleIDs.contains(bundleID) {
                settings.excludedRecordingBundleIDs.append(bundleID)
            }
        case .excludeKeepAwake(let identifier, _):
            if !settings.excludedKeepAwakeIdentifiers.contains(identifier) {
                settings.excludedKeepAwakeIdentifiers.append(identifier)
            }
        }
        performTick()
    }

    public func overrideSmartPause() {
        let effects = engine.overrideSmartPause(now: Date())
        applyEffects(effects)
        syncPublishedState()
    }

    public func timerPresentation(now: Date = Date(), calendar: Calendar = .current) -> TimerPresentationModel {
        TimerPresentationModel(
            state: engineState,
            secondsUntilNextBreak: secondsUntilNextBreak,
            effectiveIntervalTargetSeconds: effectiveIntervalTargetSeconds,
            nextBreakKind: nextBreakKind,
            currentSessionSeconds: todayCurrentSessionSeconds,
            manualPauseRemainingSeconds: manualPauseRemainingSeconds,
            nextOfficeHoursResumeDate: nextOfficeHoursResumeDate,
            smartPauseAttributions: activeSmartPauseAttributions,
            now: now,
            calendar: calendar
        )
    }

    public func recentSevenDaysStats() -> [DailyStats] {
        SevenDayWindowMerger.merging(
            cachedRecentStats: cachedRecentStats,
            todayStats: todayStats
        )
    }

    public func statsWeekWindow(
        weekOffset: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [DailyStats] {
        let clampedOffset = min(0, weekOffset)
        let endDate = calendar.date(byAdding: .day, value: clampedOffset * 7, to: now) ?? now
        var list = statsStore.loadRecentDays(count: 7, endingAt: endDate, calendar: calendar)
        if let idx = list.firstIndex(where: { $0.dateKey == todayStats.dateKey }) {
            list[idx] = todayStats
        }
        return list
    }

    public func statsWeekWindowAsync(
        weekOffset: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async -> [DailyStats] {
        let clampedOffset = min(0, weekOffset)
        let endDate = calendar.date(byAdding: .day, value: clampedOffset * 7, to: now) ?? now
        var list = await statsStore.loadRecentDaysAsync(count: 7, endingAt: endDate, calendar: calendar)
        if let idx = list.firstIndex(where: { $0.dateKey == todayStats.dateKey }) {
            list[idx] = todayStats
        }
        return list
    }

    public func hasStatsBefore(dateKey: String) -> Bool {
        guard let earliest = earliestRecordedDateKey else {
            return false
        }
        return earliest < dateKey
    }

    public func refreshRecentStats(forceRescanEarliest: Bool = true) {
        statsStore.save(engine.dailyStats)
        if engine.dailyStats.hasActivity {
            recordEarliestDateKeyIfNeeded(engine.dailyStats.dateKey)
        }
        hydrateRecentStatsAsync(forceRescanEarliest: forceRescanEarliest)
        syncPublishedState()
    }

    internal func hydrateRecentStatsAsync(forceRescanEarliest: Bool) {
        recentStatsTask?.cancel()
        recentStatsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let loaded = await self.statsStore.loadRecentDaysAsync(count: 7)
            let earliest = await self.statsStore.earliestRecordedDateKeyAsync(forceRescan: forceRescanEarliest)
            guard !Task.isCancelled else { return }
            if self.cachedRecentStats != loaded {
                self.cachedRecentStats = loaded
                self.recentStatsRevision &+= 1
            }
            if self.earliestRecordedDateKey != earliest {
                self.earliestRecordedDateKey = earliest
            }
        }
    }

    internal func flushTodayStatsForExport() {
        statsDirtyTicks = 0
        statsStore.save(engine.dailyStats)
        statsStore.flush()
    }

    internal func clearStatsDay(dateKey: String) throws {
        try statsStore.clearDay(dateKey: dateKey)
        if dateKey == engine.dailyStats.dateKey {
            engine.resetDailyStats(for: dateKey)
            statsDirtyTicks = 0
        }
        let loaded = statsStore.loadRecentDays(count: 7)
        cachedRecentStats = loaded
        recentStatsRevision &+= 1
        earliestRecordedDateKey = statsStore.earliestRecordedDateKey(forceRescan: true)
        syncPublishedState()
    }

    internal func clearAllRecordedStats() throws {
        try statsStore.clearAllStats()
        engine.resetDailyStats(for: engine.dailyStats.dateKey)
        statsDirtyTicks = 0
        cachedRecentStats = [engine.dailyStats]
        recentStatsRevision &+= 1
        earliestRecordedDateKey = nil
        syncPublishedState()
    }

    private func recordEarliestDateKeyIfNeeded(_ candidate: String) {
        if let current = earliestRecordedDateKey {
            if candidate < current {
                earliestRecordedDateKey = candidate
            }
        } else {
            earliestRecordedDateKey = candidate
        }
    }
}

extension AppCoordinator {
    /// Handles core `URLCommandParser` commands.
    /// In `DEBUG` builds, also handles deterministic preview routes for QA verification:
    /// - `standoo://preview-wellness?kind=blink|posture|standup|custom`
    /// - `standoo://hide-wellness`
    /// - `standoo://onboarding`
    /// - `standoo://preview-break?mode=cover|split`
    /// - `standoo://end-break`
    /// - `standoo://settings?tab=wellness|breakScreen|stats|...`
    /// - `standoo://quicklook`
    public func handleURL(_ url: URL) {
        guard settings.enableURLSchemeControl else { return }
        #if DEBUG
            if handlePreviewURL(url) {
                return
            }
        #endif
        guard let cmd = URLCommandParser.parse(url) else { return }

        let now = Date()
        guard urlCommandDeduplicator.shouldAllow(cmd, at: now) else {
            return
        }

        let confirmed: Bool
        if isPrivilegedURLCommand(cmd) {
            if settings.confirmPrivilegedURLActions {
                guard confirmURLCommand(cmd) else { return }
                confirmed = true
            } else {
                confirmed = false
            }
        } else {
            confirmed = false
        }

        let allowSideEffects = confirmed || settings.allowUnconfirmedURLSideEffects

        switch cmd {
        case .startNextBreak:
            startNextBreakNow(isExternalURL: true, allowExternalSideEffects: allowSideEffects)
        case .startLongBreak:
            startLongBreakNow(isExternalURL: true, allowExternalSideEffects: allowSideEffects)
        case .startStandBreak:
            startStandBreakNow(isExternalURL: true, allowExternalSideEffects: allowSideEffects)
        case .startCustomBreak(let seconds, let message):
            startCustomBreak(seconds: seconds, message: message, isExternalURL: true, allowExternalSideEffects: allowSideEffects)
        case .pause(let seconds):
            pauseManual(for: seconds)
        case .togglePause:
            togglePauseOrResume()
        case .postpone(let seconds):
            postponeBreak(by: seconds)
        case .resume:
            resumeManual()
        case .skip:
            skipOrAdvanceSkip()
        case .endBreak:
            endBreakEarly()
        case .restart:
            restartCycle()
        case .openSettings(let tab):
            openSettings(tab: SettingsTab.from(query: tab))
        case .toggleQuickLook:
            toggleQuickLook()
        }
    }

    #if DEBUG
        private func handlePreviewURL(_ url: URL) -> Bool {
            guard url.scheme?.lowercased() == "standoo" else { return false }
            let host = (url.host ?? "").lowercased()
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            let verb = host.isEmpty ? path : host
            let previewVerbs: Set<String> = [
                "preview-wellness", "wellness-preview",
                "hide-wellness", "onboarding",
                "preview-break", "break-preview",
                "hide-break"
            ]
            guard previewVerbs.contains(verb) else { return false }

            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

            func query(_ name: String) -> String? {
                items.first(where: { $0.name.lowercased() == name.lowercased() })?.value
            }

            switch verb {
            case "preview-wellness", "wellness-preview":
                let kindRaw = (query("kind") ?? "blink").lowercased()
                let title = query("title").flatMap { URLCommandParser.sanitizeMessage($0) }
                let msg = query("message").flatMap { URLCommandParser.sanitizeMessage($0) }
                let hold = query("hold").map { $0.lowercased() == "true" || $0 == "1" }
                let kind: WellnessReminderKind
                switch kindRaw {
                case "posture": kind = .posture
                case "standup", "stand-up", "stand": kind = .standUp
                case "custom": kind = .custom
                default: kind = .blink
                }
                previewBuiltInWellness(kind, messageOverride: msg, titleOverride: title, staysUntilCheckedOff: hold)
                return true

            case "hide-wellness":
                wellnessOverlayController.hideAll()
                return true

            case "onboarding":
                showOnboarding()
                return true

            case "preview-break", "break-preview":
                let modeRaw = (query("mode") ?? "").lowercased()
                let mode: BreakScreenStyle?
                switch modeRaw {
                case "split", "splitscreen": mode = .splitScreen
                case "cover": mode = .cover
                default: mode = nil
                }
                previewBreakScreen(mode: mode)
                return true

            case "hide-break":
                if settings.confirmPrivilegedURLActions {
                    guard confirmURLCommand(.skip) else { return true }
                }
                if engine.isOnBreak {
                    applyEffects(engine.skipCurrentBreak())
                    syncPublishedState()
                }
                return true

            default:
                return false
            }
        }
    #endif

    private func isPrivilegedURLCommand(_ command: StandooCommand) -> Bool {
        switch command {
        case .startNextBreak, .startLongBreak, .startStandBreak, .startCustomBreak,
            .pause, .togglePause, .postpone, .resume, .skip, .endBreak, .restart:
            return true
        case .openSettings, .toggleQuickLook:
            return false
        }
    }

    private func describeURLCommand(_ command: StandooCommand) -> String {
        switch command {
        case .startNextBreak:
            return "Start the next scheduled break now."
        case .startLongBreak:
            return "Start a long break now."
        case .startStandBreak:
            return "Start a stand-up break now."
        case .startCustomBreak(let seconds, let message):
            let duration = TimeFormatting.formatHumanDuration(seconds)
            if let message, !message.isEmpty {
                return "Start a custom break for \(duration) with message: \"\(message)\""
            }
            return "Start a custom break for \(duration)."
        case .pause(let seconds):
            if let seconds {
                return "Pause Standoo for \(TimeFormatting.formatHumanDuration(seconds))."
            }
            return "Pause Standoo indefinitely."
        case .togglePause:
            return "Toggle Standoo pause state."
        case .postpone(let seconds):
            return "Postpone the current or upcoming break by \(TimeFormatting.formatHumanDuration(seconds))."
        case .resume:
            return "Resume Standoo."
        case .skip:
            return "Skip the current or upcoming break."
        case .endBreak:
            return "End the current break early if allowed."
        case .restart:
            return "Restart the current break cycle."
        case .openSettings(let tab):
            if let tab, !tab.isEmpty {
                return "Open Settings (\(tab))."
            }
            return "Open Settings."
        case .toggleQuickLook:
            return "Toggle Quick Look."
        }
    }

    private func confirmURLCommand(_ command: StandooCommand) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Allow External standoo:// Command?"
        alert.informativeText = describeURLCommand(command)
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
