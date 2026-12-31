import AppKit
import Combine
import Darwin
import Foundation
import StandooCore

@MainActor
public final class AppCoordinator: ObservableObject {
    public static let shared = AppCoordinator()

    @Published public var settings: AppSettings {
        didSet {
            settingsStore.save(settings)
            engine.settings = settings
            if oldValue.hotKeys != settings.hotKeys {
                registerHotKeys()
            }
            if oldValue.menuBarDisplayMode != settings.menuBarDisplayMode {
                statusBarController?.updateDisplay()
            }
            if oldValue.browserTracking != settings.browserTracking {
                permissions.refreshAutomationStatuses(for: settings.browserTracking)
            }
        }
    }

    public let permissions = SystemPermissionsManager()

    @Published public var selectedSettingsTab: SettingsTab = .screenBreaks
    @Published public private(set) var engineState: EngineState = .running
    @Published public private(set) var secondsUntilNextBreak: Int = 1200
    @Published public private(set) var nextBreakKind: BreakKind = .short
    @Published public private(set) var todayStats: DailyStats
    @Published public private(set) var currentScore: ScreenScoreBreakdown
    @Published public private(set) var lastNaturalBreakDecision: NaturalBreakDecision?
    @Published public private(set) var deferredPlannedBreak: DeferredPlannedBreakInfo?
    @Published public private(set) var nextUpcomingPlannedBreak: PlannedBreak?
    @Published public private(set) var manualPauseRemainingSeconds: Int?
    @Published public private(set) var hotKeyStatuses: [HotKeyAction: HotKeyRegistrationStatus] = [:]
    @Published public var corruptSettingsBackupURL: URL?
    @Published public var corruptSettingsErrorMessage: String?
    @Published public var settingsSaveErrorMessage: String?

    private let settingsStore = SettingsStore()
    private let statsStore = StatsStore()
    private let engine: BreakSchedulerEngine
    private let overlayController = MultiDisplayOverlayController()
    private let preBreakHUDController = PreBreakHUDController()
    private let wellnessOverlayController = WellnessOverlayController()
    private let naturalBreakToastController = NaturalBreakToastController()

    private var statusBarController: StatusBarController?
    private var settingsWindowController: SettingsWindowController?
    private var tickTimer: Timer?
    private var previewTimer: Timer?
    private var isFocusFilterPaused: Bool = false
    private var statsDirtyTicks: Int = 0
    private var cachedRecentStats: [DailyStats] = []
    private var hasStarted = false
    private var hasShownCorruptSettingsAlert = false
    private static let cachedLockScreenFn: (@convention(c) () -> Void)? = {
        typealias LockScreenFn = @convention(c) () -> Void
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let sym = dlsym(handle, "SACLockScreenImmediate") else {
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
        self.engine = BreakSchedulerEngine(settings: loadedSettings, initialStats: loadedStats)
        self.currentScore = engine.screenScore
        self.secondsUntilNextBreak = engine.secondsUntilNextBreak
        self.nextBreakKind = engine.nextBreakKind
        self.cachedRecentStats = statsStore.loadRecentDays(count: 7)
    }

    public func bootstrap() {
        guard !hasStarted else { return }
        hasStarted = true

        wireCallbacks()
        permissions.bind { [weak self] in
            self?.settings.browserTracking ?? []
        }
        statusBarController = StatusBarController(coordinator: self)
        settingsWindowController = SettingsWindowController(coordinator: self)
        registerHotKeys()

        if !settings.hasCompletedOnboarding {
            settingsWindowController?.showOnboarding()
        } else {
            startTickLoop()
        }

        syncPublishedState()
        presentCorruptSettingsAlertIfNeeded()
    }

    public func completeOnboarding() {
        if !settings.hasCompletedOnboarding {
            settings.hasCompletedOnboarding = true
        }
        previewTimer?.invalidate()
        previewTimer = nil
        if tickTimer == nil {
            startTickLoop()
        }
        syncPublishedState()
    }

    public var canPostponeToday: Bool { engine.canPostponeToday }
    public var postponesRemainingToday: Int { engine.postponesRemainingToday }
    public var canAdvanceSkipToday: Bool { engine.canAdvanceSkipToday }
    public var advanceSkipsRemainingToday: Int { engine.advanceSkipsRemainingToday }

    public var preBreakCapabilities: PreBreakCapabilities {
        PreBreakCapabilities(
            canPostponeToday: engine.canPostponeToday,
            postponesRemainingToday: engine.postponesRemainingToday,
            canAdvanceSkipToday: engine.canAdvanceSkipToday,
            advanceSkipsRemainingToday: engine.advanceSkipsRemainingToday
        )
    }

    public func startNextBreakNow() {
        applyEffects(engine.startNextBreakNow())
        syncPublishedState()
    }

    public func startLongBreakNow() {
        applyEffects(engine.startLongBreakNow())
        syncPublishedState()
    }

    public func startStandBreakNow() {
        applyEffects(engine.startStandBreakNow())
        syncPublishedState()
    }

    public func startCustomBreak(seconds: Int, message: String?) {
        applyEffects(engine.startCustomBreak(seconds: seconds, message: message))
        syncPublishedState()
    }

    public func startPlannedBreakNow(_ item: PlannedBreak, remainingSeconds: Int) {
        applyEffects(engine.startPlannedBreakNow(item, remainingSeconds: remainingSeconds))
        syncPublishedState()
    }

    public func previewBreakScreen() {
        applyEffects(engine.startCustomBreak(seconds: 8, message: "Previewing your calm Standoo break screen.", isPreview: true))
        syncPublishedState()
        if tickTimer == nil {
            startPreviewTickLoop()
        }
    }

    public func previewWellnessReminder(_ custom: CustomWellnessReminder) {
        let due = custom.toDueReminder(sourceId: "preview.\(custom.id.uuidString)", triggeredAt: Date())
        wellnessOverlayController.show(reminders: [due], config: settings.wellness)
        if custom.sound != .none {
            SoundEngine.shared.play(custom.sound, volume: settings.soundVolume)
        }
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
        applyEffects(engine.postponeBreak(by: seconds))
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

    public func showOnboarding() {
        settingsWindowController?.showOnboarding()
    }

    public func toggleQuickLook() {
        statusBarController?.togglePopover()
    }

    public func closeQuickLook() {
        statusBarController?.closePopover()
    }

    public func recentSevenDaysStats() -> [DailyStats] {
        var list = cachedRecentStats
        if let idx = list.firstIndex(where: { $0.dateKey == todayStats.dateKey }) {
            list[idx] = todayStats
        } else if !list.isEmpty {
            list[list.count - 1] = todayStats
        } else {
            list = [todayStats]
        }
        return list
    }

    public func refreshRecentStats() {
        statsStore.save(engine.dailyStats)
        cachedRecentStats = statsStore.loadRecentDays(count: 7)
        syncPublishedState()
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
            alert.messageText = "Standoo Reset Corrupted Settings"
            alert.informativeText = "Your previous settings.json could not be read, so Standoo backed it up to \(backupURL.lastPathComponent) and loaded default settings."
            alert.addButton(withTitle: "Reveal Backup in Finder")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([backupURL])
            }
        }
    }

    public func handleURL(_ url: URL) {
        guard let cmd = URLCommandParser.parse(url) else { return }
        switch cmd {
        case .startNextBreak: startNextBreakNow()
        case .startLongBreak: startLongBreakNow()
        case .startStandBreak: startStandBreakNow()
        case .startCustomBreak(let seconds, let message): startCustomBreak(seconds: seconds, message: message)
        case .pause(let seconds): pauseManual(for: seconds)
        case .postpone(let seconds): postponeBreak(by: seconds)
        case .resume: resumeManual()
        case .skip: skipOrAdvanceSkip()
        case .restart: restartCycle()
        case .openSettings(let tab): openSettings(tab: SettingsTab.from(query: tab))
        case .toggleQuickLook: toggleQuickLook()
        }
    }

    public func statusJSONString() -> String {
        let score = engine.screenScore
        let payload: [String: Any] = [
            "state": engine.state.statusLabel,
            "secondsUntilNextBreak": engine.secondsUntilNextBreak,
            "nextBreakKind": engine.nextBreakKind.kindKey,
            "screenScore": score.hasActivity ? score.totalScore : NSNull(),
            "screenScoreGrade": score.gradeLabel,
            "completedBreaksToday": engine.dailyStats.completedBreaks,
            "standBreaksToday": engine.dailyStats.standBreaksCompleted,
            "totalActiveSecondsToday": engine.dailyStats.totalActiveSeconds
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let str = String(data: data, encoding: .utf8) else {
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

    private func registerHotKeys() {
        hotKeyStatuses = GlobalHotKeyManager.shared.configure(config: settings.hotKeys) { [weak self] action in
            guard let self = self else { return }
            switch action {
            case .toggleQuickLook: self.toggleQuickLook()
            case .startNextBreak: self.startNextBreakNow()
            case .startCustomBreak: self.startCustomBreak(seconds: 120, message: nil)
            case .togglePause: self.togglePauseOrResume()
            case .restartCycle: self.restartCycle()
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
        let shouldSkipHardwarePolling: Bool
        switch engine.state {
        case .stopped, .manualPaused:
            shouldSkipHardwarePolling = true
        default:
            shouldSkipHardwarePolling = false
        }

        let snapshot: ActivitySnapshot
        if shouldSkipHardwarePolling {
            snapshot = ActivitySnapshot(isFocusFilterPaused: isFocusFilterPaused)
        } else {
            let idle = IdleAndInputMonitor.shared
            let meeting = MeetingMonitor.shared.detectStatus()
            let wm = WindowAndMediaMonitor.shared.detectStatus()
            let calendarBusy = settings.pauseDuringCalendarEvents ? CalendarMonitor.shared.isCurrentlyInEvent(now: now) : false
            let domain = ActiveUsageTracker.shared.currentDomain(
                frontmostBundleID: wm.frontmostBundleID,
                browserPreferences: settings.browserTracking,
                now: now
            )

            snapshot = ActivitySnapshot(
                idleSeconds: idle.currentIdleSeconds(),
                isTyping: idle.isCurrentlyTyping(),
                isDragging: idle.isCurrentlyDragging(),
                isScreenLocked: idle.isScreenLocked,
                isSystemAsleep: idle.isSystemAsleep,
                isMicActive: meeting.isMicActive,
                activeMicUIDs: meeting.activeMicUIDs,
                isCameraActive: meeting.isCameraActive,
                activeMeetingAppName: meeting.activeMeetingAppName,
                activeMeetingBundleID: meeting.activeMeetingBundleID,
                frontmostAppBundleID: wm.frontmostBundleID,
                frontmostAppName: wm.frontmostAppName,
                isFrontmostFullscreen: wm.isFrontmostFullscreen,
                runningAppBundleIDs: wm.runningBundleIDs,
                isVideoPlayingForeground: wm.isVideoPlayingForeground,
                isVideoPlayingBackground: wm.isVideoPlayingBackground,
                isFullscreenGame: wm.isFullscreenGame,
                screenRecordingAppName: wm.screenRecordingAppName,
                screenRecordingBundleID: wm.screenRecordingBundleID,
                isInCalendarMeeting: calendarBusy,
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
            case .hidePreBreakHUD:
                preBreakHUDController.hidePreBreakBanner()
            case .updateCursorCountdown(let secondsRemaining):
                preBreakHUDController.updateCursorCountdown(secondsRemaining: secondsRemaining)
            case .startBreakOverlay(let session):
                overlayController.show(session: session, settings: settings, canPostpone: session.canPostpone)
            case .updateBreakOverlay(let session):
                overlayController.update(session: session, settings: settings, canPostpone: session.canPostpone)
            case .endBreakOverlay:
                overlayController.hide(settings: settings)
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
                wellnessOverlayController.show(reminders: reminders, config: settings.wellness)
            case .showNaturalBreakToast(let decision):
                naturalBreakToastController.show(decision: decision)
            case .showOvertimeNudge(let overtimeSeconds):
                preBreakHUDController.showOvertimeNudge(overtimeSeconds: overtimeSeconds)
            case .lockScreen:
                lockMacScreen()
            case .statsUpdated:
                statsDirtyTicks += 1
                if statsDirtyTicks >= 15 {
                    statsDirtyTicks = 0
                    statsStore.save(engine.dailyStats)
                }
            }
        }
    }

    private func syncPublishedState() {
        let now = Date()
        engineState = engine.state
        secondsUntilNextBreak = engine.secondsUntilNextBreak
        nextBreakKind = engine.nextBreakKind
        todayStats = engine.dailyStats
        currentScore = engine.screenScore
        lastNaturalBreakDecision = engine.lastNaturalBreakDecision
        deferredPlannedBreak = engine.plannedBreakScheduler.currentDeferredBreak
        manualPauseRemainingSeconds = MenuBarStateFormatter.manualPauseRemainingSeconds(state: engine.state, now: now)
        nextUpcomingPlannedBreak = engine.plannedBreakScheduler.nextUpcomingPlannedBreak(
            after: now,
            plannedBreaks: settings.plannedBreaks
        )?.item
        statusBarController?.updateDisplay()
    }

    private func lockMacScreen() {
        Self.cachedLockScreenFn?()
    }
}
