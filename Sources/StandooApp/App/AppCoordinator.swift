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
            scheduleSettingsSave()
            engine.settings = settings
            SoundEngine.shared.muteNonCriticalDuringScreenRecording = settings.wellness.muteDuringScreenRecording
            if oldValue.hotKeys != settings.hotKeys {
                registerHotKeys()
            }
            if oldValue.menuBarDisplayMode != settings.menuBarDisplayMode {
                statusBarController?.updateDisplay()
            }
            objectWillChange.send()
        }
    }

    @Published public var selectedSettingsTab: SettingsTab = .screenBreaks
    @Published public private(set) var engineState: EngineState = .running
    @Published public private(set) var secondsUntilNextBreak: Int = 1200
    @Published public private(set) var nextBreakKind: BreakKind = .short
    @Published public private(set) var completedBreaksInCycle: Int = 0
    @Published public private(set) var todayStats: DailyStats
    @Published public private(set) var currentScore: ScreenScoreBreakdown
    @Published public private(set) var lastNaturalBreakDecision: NaturalBreakDecision?
    @Published public private(set) var deferredPlannedBreak: DeferredPlannedBreakInfo?
    @Published public private(set) var nextUpcomingPlannedBreak: PlannedBreak?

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
    private var settingsSaveWorkItem: DispatchWorkItem?
    private var isFocusFilterPaused: Bool = false
    private var statsDirtyTicks: Int = 0
    private var cachedRecentStats: [DailyStats] = []
    private var hasStarted = false
    private var previewStyleRestore: BreakScreenStyle?
    private static let cachedLockScreenFn: (@convention(c) () -> Void)? = {
        typealias LockScreenFn = @convention(c) () -> Void
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let sym = dlsym(handle, "SACLockScreenImmediate") else {
            return nil
        }
        return unsafeBitCast(sym, to: LockScreenFn.self)
    }()

    private init() {
        let loadedSettings = settingsStore.load()
        let todayKey = DailyStats.dateKey(for: Date())
        let loadedStats = statsStore.loadDay(dateKey: todayKey)
        self.settings = loadedSettings
        self.todayStats = loadedStats
        self.engine = BreakSchedulerEngine(settings: loadedSettings, initialStats: loadedStats)
        self.currentScore = engine.screenScore
        self.secondsUntilNextBreak = engine.secondsUntilNextBreak
        self.nextBreakKind = engine.nextBreakKind
        self.completedBreaksInCycle = engine.completedBreaksInCycle
        self.cachedRecentStats = statsStore.loadRecentDays(count: 7)
    }

    public func bootstrap() {
        guard !hasStarted else { return }
        hasStarted = true

        SoundEngine.shared.muteNonCriticalDuringScreenRecording = settings.wellness.muteDuringScreenRecording
        SoundEngine.shared.isScreenCaptureActiveProvider = {
            WindowAndMediaMonitor.shared.detectStatus().screenRecordingBundleID != nil
        }

        wireCallbacks()
        statusBarController = StatusBarController(coordinator: self)
        settingsWindowController = SettingsWindowController(coordinator: self)
        registerHotKeys()

        if !settings.hasCompletedOnboarding {
            settingsWindowController?.showOnboarding()
        }

        startTickLoop()
        syncPublishedState()
    }

    public var canPostponeToday: Bool { engine.canPostponeToday }
    public var canAdvanceSkipToday: Bool { engine.canAdvanceSkipToday }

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

    public func previewBreakScreen(mode: BreakScreenStyle? = nil) {
        if let mode {
            previewStyleRestore = settings.breakScreenStyle
            settings.breakScreenStyle = mode
        }
        let message = mode == .splitScreen
            ? "Split the Screen — gently step back and soften your gaze."
            : "Previewing your calm Standoo break screen."
        applyEffects(engine.startCustomBreak(seconds: 8, message: message, isPreview: true))
        syncPublishedState()
    }

    /// Triggers any built-in wellness choreography (`blink`, `posture`, `standUp`) or sample custom banner immediately.
    public func previewBuiltInWellness(_ kind: WellnessReminderKind, messageOverride: String? = nil, titleOverride: String? = nil, staysUntilCheckedOff: Bool? = nil) {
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
            soundVolume: settings.soundVolume,
            playsAudio: true
        )
    }

    public func previewWellnessReminder(_ custom: CustomWellnessReminder) {
        let due = DueWellnessReminder(
            sourceId: "preview.\(custom.id.uuidString)",
            kind: .custom,
            title: custom.title.isEmpty ? "Wellness Reminder" : custom.title,
            message: custom.message,
            symbolName: custom.symbolName,
            sound: custom.sound,
            size: custom.size,
            position: custom.position,
            staysUntilCheckedOff: custom.staysUntilCheckedOff,
            triggeredAt: Date()
        )
        wellnessOverlayController.show(
            reminders: [due],
            config: settings.wellness,
            soundVolume: settings.soundVolume,
            playsAudio: custom.sound != .none
        )
    }

    public func highlightDisplayForSettings(_ screen: NSScreen?) {
        if let screen {
            wellnessOverlayController.highlightDisplay(screen)
        } else {
            wellnessOverlayController.hideDisplayHighlight()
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

    public func flushStatsBeforeTerminate() {
        settingsSaveWorkItem?.cancel()
        settingsSaveWorkItem = nil
        if let restore = previewStyleRestore {
            settings.breakScreenStyle = restore
            previewStyleRestore = nil
        }
        settingsStore.save(settings)
        statsStore.save(engine.dailyStats)
    }

    private func scheduleSettingsSave() {
        settingsSaveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.settingsStore.save(self.settings)
        }
        settingsSaveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// Handles both core `URLCommandParser` commands and deterministic preview routes for QA verification:
    /// - `standoo://preview-wellness?kind=blink|posture|standup|custom`
    /// - `standoo://onboarding`
    /// - `standoo://preview-break?mode=cover|split`
    /// - `standoo://settings?tab=wellness|breakScreen|stats|...`
    /// - `standoo://quicklook`
    public func handleURL(_ url: URL) {
        if handlePreviewURL(url) {
            return
        }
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

    private func handlePreviewURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "standoo" else { return false }
        let host = (url.host ?? "").lowercased()
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let verb = host.isEmpty ? path : host
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        func query(_ name: String) -> String? {
            items.first(where: { $0.name.lowercased() == name.lowercased() })?.value
        }

        switch verb {
        case "preview-wellness", "wellness-preview":
            let kindRaw = (query("kind") ?? "blink").lowercased()
            let title = query("title")
            let msg = query("message")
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

        case "end-break", "hide-break":
            if engine.isOnBreak {
                applyEffects(engine.skipCurrentBreak())
                syncPublishedState()
            }
            return true

        default:
            return false
        }
    }

    public func statusJSONString() -> String {
        let payload: [String: Any] = [
            "state": engine.state.statusLabel,
            "secondsUntilNextBreak": engine.secondsUntilNextBreak,
            "nextBreakKind": engine.nextBreakKind.kindKey,
            "completedBreaksInCycle": engine.completedBreaksInCycle,
            "screenScore": engine.screenScore.totalScore,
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
            self?.endOrSkipForPostpone()
        }
        overlayController.onLockScreen = { [weak self] in self?.lockMacScreen() }

        preBreakHUDController.onStartNow = { [weak self] in self?.startNextBreakNow() }
        preBreakHUDController.onPostpone = { [weak self] secs in self?.postponeBreak(by: secs) }
        preBreakHUDController.onAdvanceSkip = { [weak self] in self?.skipOrAdvanceSkip() }

        wellnessOverlayController.onCheckOff = { [weak self] sourceId in
            self?.engine.wellnessEngine.acknowledgeCheckOff(sourceId: sourceId)
        }

        naturalBreakToastController.onUndo = { [weak self] in
            self?.undoNaturalBreakDecision()
        }
    }

    private func endOrSkipForPostpone() {
        if engine.isOnBreak {
            applyEffects(engine.skipCurrentBreak())
        }
        applyEffects(engine.postponeBreak(by: 300))
        syncPublishedState()
    }

    private func registerHotKeys() {
        GlobalHotKeyManager.shared.configure(config: settings.hotKeys) { [weak self] action in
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
        // When wellness reminders fire in this batch, their choreography views emit phase-locked
        // `SoundEngine.shared.playCue(...)` audio at the exact visual peak — skip the duplicate immediate chime.
        let wellnessSoundsInBatch: Set<SoundChoice> = effects.reduce(into: []) { set, effect in
            if case .showWellnessReminders(let reminders) = effect {
                for r in reminders where r.sound != .none {
                    set.insert(r.sound)
                }
            }
        }

        for effect in effects {
            switch effect {
            case .showPreBreakHUD(let nextKind, let secondsRemaining, let visibleSeconds):
                preBreakHUDController.showPreBreakBanner(
                    nextKind: nextKind,
                    secondsRemaining: secondsRemaining,
                    visibleSeconds: visibleSeconds,
                    settings: settings
                )
            case .hidePreBreakHUD:
                preBreakHUDController.hidePreBreakBanner()
            case .updateCursorCountdown(let secondsRemaining):
                preBreakHUDController.updateCursorCountdown(secondsRemaining: secondsRemaining)
            case .startBreakOverlay(let session):
                overlayController.show(session: session, settings: settings, canPostpone: engine.canPostponeToday)
            case .updateBreakOverlay(let session):
                overlayController.update(session: session, settings: settings, canPostpone: engine.canPostponeToday)
            case .endBreakOverlay:
                overlayController.hide(settings: settings)
                if let restore = previewStyleRestore {
                    settings.breakScreenStyle = restore
                    previewStyleRestore = nil
                }
            case .playSound(let sound):
                if !wellnessSoundsInBatch.contains(sound) {
                    SoundEngine.shared.play(sound, volume: settings.soundVolume)
                }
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
                    soundVolume: settings.soundVolume,
                    playsAudio: true
                )
            case .showNaturalBreakToast(let decision):
                naturalBreakToastController.show(decision: decision)
            case .showOvertimeNudge(let overtimeSeconds):
                preBreakHUDController.showOvertimeNudge(overtimeSeconds: overtimeSeconds)
            case .showPlannedBreakPrompt(let item, let remaining):
                startPlannedBreakNow(item, remainingSeconds: remaining)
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
        engineState = engine.state
        secondsUntilNextBreak = engine.secondsUntilNextBreak
        nextBreakKind = engine.nextBreakKind
        completedBreaksInCycle = engine.completedBreaksInCycle
        todayStats = engine.dailyStats
        currentScore = engine.screenScore
        lastNaturalBreakDecision = engine.lastNaturalBreakDecision
        deferredPlannedBreak = engine.plannedBreakScheduler.currentDeferredBreak
        nextUpcomingPlannedBreak = engine.plannedBreakScheduler.nextUpcomingPlannedBreak(
            after: Date(),
            plannedBreaks: settings.plannedBreaks
        )?.item
        statusBarController?.updateDisplay()
    }

    private func lockMacScreen() {
        Self.cachedLockScreenFn?()
    }
}
