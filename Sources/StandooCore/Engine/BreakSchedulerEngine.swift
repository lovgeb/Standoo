import Foundation

public final class BreakSchedulerEngine {
    public var settings: AppSettings {
        didSet {
            if settings.workIntervalMinutes != oldValue.workIntervalMinutes && !isOnBreak {
                // Clamp elapsed gracefully without ambushing the user.
                if effectiveIntervalTargetSeconds - elapsedWorkSeconds < 10 {
                    elapsedWorkSeconds = max(0, effectiveIntervalTargetSeconds - 10)
                }
            }
        }
    }

    public var suppressAutomaticBreaks: Bool = false
    public private(set) var state: EngineState = .running
    public private(set) var dailyStats: DailyStats {
        didSet {
            statsRevision &+= 1
        }
    }
    public private(set) var statsRevision: Int = 0
    public private(set) var elapsedWorkSeconds: Int = 0
    public private(set) var completedBreaksInCycle: Int = 0
    public private(set) var postponesUsedInCurrentCycle: Int = 0
    public private(set) var lastNaturalBreakDecision: NaturalBreakDecision?

    public let smartPauseEvaluator = SmartPauseEvaluator()
    public let plannedBreakScheduler = PlannedBreakScheduler()
    public let wellnessEngine = WellnessReminderEngine()

    private var calendar: Calendar
    private var cachedDayContext: CalendarDayContext
    private var officeHoursCache = OfficeHoursMinuteCache()
    private var screenScoreCache = ScreenScoreCache()

    public var screenScoreCalculationCount: Int { screenScoreCache.calculationCount }
    public private(set) var dayContextRebuildCount: Int = 0
    public var officeHoursEvaluationCount: Int { officeHoursCache.evaluationCount }

    private var lastTickDate: Date?
    private var manualPauseUntil: Date?
    private var isManuallyPaused: Bool = false
    private var isStopped: Bool = false
    private var preBreakBannerShownForCycle: Bool = false
    private var overtimeNudgeShownForCycle: Bool = false
    private var idleStartDate: Date?
    private var wasLockedDuringIdle: Bool = false
    private var lastActiveWorkSecondsBeforeIdle: Int = 0
    private var messageRotationIndex: Int = 0
    private struct PendingSkipRefund {
        let timestamp: Date
        let isAdvanceSkip: Bool
    }

    private var currentActiveBreak: ActiveBreakSession?
    private var breakElapsedSeconds: Int = 0
    private var postponeExtensionSeconds: Int = 0
    private var pendingSkipRefund: PendingSkipRefund?

    private static let maxSingleGapAwaySeconds = 12 * 3600
    public static let maxPostponeExtensionSeconds = 24 * 3600
    public static let skipRefundWindowSeconds: TimeInterval = 300

    public init(
        settings: AppSettings = .default,
        initialStats: DailyStats? = nil,
        calendar: Calendar = .current,
        now: Date = Date()
    ) {
        self.settings = settings
        self.calendar = calendar
        let dayContext = CalendarDayContext(date: now, calendar: calendar)
        self.cachedDayContext = dayContext
        self.dailyStats = initialStats ?? DailyStats(dateKey: dayContext.dateKey)
        self.lastTickDate = now
    }

    public var currentIntervalTargetSeconds: Int {
        max(60, settings.workIntervalMinutes * 60)
    }

    public var effectiveIntervalTargetSeconds: Int {
        let (sum, overflow) = currentIntervalTargetSeconds.addingReportingOverflow(postponeExtensionSeconds)
        return overflow ? Int.max : sum
    }

    public var secondsUntilNextBreak: Int {
        if case .onBreak(let session) = state {
            return session.remainingSeconds
        }
        return max(0, effectiveIntervalTargetSeconds - elapsedWorkSeconds)
    }

    public var isOnBreak: Bool {
        if case .onBreak = state { return true }
        return false
    }

    public var activeSmartPauseAttributions: [SmartPauseAttribution] {
        smartPauseEvaluator.lastActiveAttributions
    }

    /// Returns true only when `holdWhileTypingOrDragging` is enabled and a break is imminent or already held,
    /// allowing callers to skip WindowServer typing/drag IPC during normal work ticks.
    public func shouldCheckTypingOrDragging(at now: Date) -> Bool {
        guard settings.holdWhileTypingOrDragging, !isStopped, !isOnBreak, !isManuallyPaused else {
            return false
        }
        if case .holdingForInput = state {
            return true
        }
        let rawDelta = lastTickDate.map { max(0, Int(now.timeIntervalSince($0).rounded())) } ?? 1
        let activeDelta = rawDelta > 60 ? 0 : min(rawDelta, 60)
        let projectedRemaining = effectiveIntervalTargetSeconds - (elapsedWorkSeconds + activeDelta)
        if projectedRemaining <= 0 {
            return true
        }
        let dayContext = resolvedDayContext(for: now)
        if plannedBreakScheduler.hasDuePlannedBreak(
            at: now,
            plannedBreaks: settings.plannedBreaks,
            calendar: calendar,
            dayContext: dayContext
        ) {
            return true
        }
        return false
    }

    /// Temporarily overrides active Smart Pause reasons for the current session and resumes the timer.
    public func overrideSmartPause(now: Date = Date()) -> [EngineEffect] {
        guard !isStopped, !isOnBreak else { return [] }
        smartPauseEvaluator.overrideCurrentReasons()
        lastTickDate = now
        if case .smartPaused = state {
            state = .running
        }
        return []
    }

    public var screenScore: ScreenScoreBreakdown {
        screenScoreCache.score(
            for: dailyStats,
            statsRevision: statsRevision,
            targetIntervalMinutes: settings.workIntervalMinutes
        )
    }

    public var nextBreakKind: BreakKind {
        let nextIndex = completedBreaksInCycle + 1
        if settings.standBreakEnabled && settings.standBreakEveryNBreaks > 0 {
            if nextIndex % settings.standBreakEveryNBreaks == 0 {
                return .standUp
            }
        }
        if settings.longBreakEnabled && settings.longBreakEveryNBreaks > 0 {
            if nextIndex % settings.longBreakEveryNBreaks == 0 {
                return .long
            }
        }
        return .short
    }

    public var postponesRemainingToday: Int {
        max(0, settings.dailyPostponeLimit - dailyStats.postponesUsed)
    }

    public var advanceSkipsRemainingToday: Int {
        max(0, settings.dailyAdvanceSkipLimit - dailyStats.advanceSkipsUsed)
    }

    public var maxPostponesPerBreak: Int {
        settings.skipDifficulty == .hardcore ? 1 : 2
    }

    public var postponesRemainingInCurrentCycle: Int {
        max(0, maxPostponesPerBreak - postponesUsedInCurrentCycle)
    }

    public var canPostponeToday: Bool {
        postponesRemainingToday > 0
    }

    public var canPostponeCurrentBreak: Bool {
        canPostponeToday && postponesRemainingInCurrentCycle > 0
    }

    public var canAdvanceSkipToday: Bool {
        settings.skipDifficulty != .hardcore && settings.allowAdvanceSkip && advanceSkipsRemainingToday > 0
    }

    @discardableResult
    public func syncDayIfNeeded(now: Date) -> [EngineEffect] {
        let context = resolvedDayContext(for: now)
        if let rollover = syncDayIfNeeded(now: now, dayContext: context) {
            return [rollover]
        }
        return []
    }

    public func resetDailyStats(for dateKey: String) {
        guard dailyStats.dateKey == dateKey else { return }
        dailyStats = DailyStats(dateKey: dateKey)
        completedBreaksInCycle = 0
        postponeExtensionSeconds = 0
    }

    public func nextUpcomingPlannedBreak(after now: Date) -> (item: PlannedBreak, date: Date)? {
        let context = resolvedDayContext(for: now)
        return plannedBreakScheduler.nextUpcomingPlannedBreak(
            after: now,
            plannedBreaks: settings.plannedBreaks,
            calendar: calendar,
            dayContext: context
        )
    }

    public func start(now: Date = Date()) -> [EngineEffect] {
        isStopped = false
        isManuallyPaused = false
        manualPauseUntil = nil
        lastTickDate = now
        state = .running
        return []
    }

    public func stop() -> [EngineEffect] {
        var effects: [EngineEffect] = []
        if let active = currentActiveBreak {
            currentActiveBreak = nil
            effects.append(.endBreakOverlay(completed: false, kind: active.kind))
            appendBreakEndAutomations(for: active, to: &effects)
        }
        isStopped = true
        isManuallyPaused = false
        manualPauseUntil = nil
        state = .stopped
        effects.append(.hidePreBreakHUD)
        effects.append(.updateCursorCountdown(secondsRemaining: nil))
        return effects
    }

    public func restart(now: Date = Date()) -> [EngineEffect] {
        guard !isStopped, !isOnBreak else { return [] }
        resetWorkCycleProgress(resetSessionSeconds: true)
        completedBreaksInCycle = 0
        isManuallyPaused = false
        manualPauseUntil = nil
        idleStartDate = nil
        wasLockedDuringIdle = false
        lastNaturalBreakDecision = nil
        smartPauseEvaluator.reset()
        wellnessEngine.resetAll()
        lastTickDate = now
        state = .running
        return [.hidePreBreakHUD, .updateCursorCountdown(secondsRemaining: nil), .statsUpdated]
    }

    public func pauseManual(for seconds: Int? = nil, now: Date = Date()) -> [EngineEffect] {
        guard !isStopped else { return [] }
        isManuallyPaused = true
        if let seconds, seconds > 0 {
            let clamped = min(seconds, URLCommandParser.pauseSecondsRange.upperBound)
            manualPauseUntil = now.addingTimeInterval(TimeInterval(clamped))
        } else {
            manualPauseUntil = nil
        }
        state = .manualPaused(until: manualPauseUntil)
        return [.hidePreBreakHUD, .updateCursorCountdown(secondsRemaining: nil)]
    }

    public func resumeManual(now: Date = Date()) -> [EngineEffect] {
        guard !isStopped else { return start(now: now) }
        isManuallyPaused = false
        manualPauseUntil = nil
        lastTickDate = now

        // LookAway 2.5 fix: resuming right before a break guarantees a humane warning buffer.
        applyResumeWarningBuffer()
        state = .running
        return []
    }

    public func startNextBreakNow(
        now: Date = Date(),
        isExternalURL: Bool = false,
        allowExternalSideEffects: Bool = false
    ) -> [EngineEffect] {
        return beginBreak(
            kind: nextBreakKind,
            duration: duration(for: nextBreakKind),
            now: now,
            savedWorkSeconds: nil,
            isExternalURL: isExternalURL,
            allowExternalSideEffects: allowExternalSideEffects
        )
    }

    public func startLongBreakNow(
        now: Date = Date(),
        isExternalURL: Bool = false,
        allowExternalSideEffects: Bool = false
    ) -> [EngineEffect] {
        let dur = max(30, settings.longBreakSeconds)
        return beginBreak(
            kind: .long,
            duration: dur,
            now: now,
            savedWorkSeconds: nil,
            isExternalURL: isExternalURL,
            allowExternalSideEffects: allowExternalSideEffects
        )
    }

    public func startStandBreakNow(
        now: Date = Date(),
        isExternalURL: Bool = false,
        allowExternalSideEffects: Bool = false
    ) -> [EngineEffect] {
        let dur = max(30, settings.standBreakSeconds)
        return beginBreak(
            kind: .standUp,
            duration: dur,
            now: now,
            savedWorkSeconds: nil,
            isExternalURL: isExternalURL,
            allowExternalSideEffects: allowExternalSideEffects
        )
    }

    public func startCustomBreak(
        seconds: Int,
        message: String? = nil,
        now: Date = Date(),
        isPreview: Bool = false,
        isExternalURL: Bool = false,
        allowExternalSideEffects: Bool = false
    ) -> [EngineEffect] {
        let range = isPreview ? 5...URLCommandParser.customBreakSecondsRange.upperBound : URLCommandParser.customBreakSecondsRange
        let dur = URLCommandParser.clamp(seconds, to: range)
        let sanitizedMessage = message.flatMap { URLCommandParser.sanitizeMessage($0) }
        let saved = isOnBreak ? currentActiveBreak?.savedWorkSecondsBeforeCustom : elapsedWorkSeconds
        return beginBreak(
            kind: .custom(message: sanitizedMessage),
            duration: dur,
            now: now,
            savedWorkSeconds: saved,
            isPreview: isPreview,
            isExternalURL: isExternalURL,
            allowExternalSideEffects: allowExternalSideEffects
        )
    }

    public func startPlannedBreakNow(_ item: PlannedBreak, remainingSeconds: Int? = nil, now: Date = Date()) -> [EngineEffect] {
        let dur = max(10, remainingSeconds ?? item.durationSeconds)
        return beginBreak(
            kind: .planned(id: item.id, name: item.name, icon: item.icon),
            duration: dur,
            now: now,
            savedWorkSeconds: nil
        )
    }

    public func postponeCurrentOrUpcomingBreak(by seconds: Int, now: Date = Date()) -> [EngineEffect] {
        if isOnBreak {
            return postponeActiveBreak(by: seconds, now: now)
        }
        return postponeBreak(by: seconds, now: now)
    }

    public func postponeBreak(by seconds: Int, now: Date = Date()) -> [EngineEffect] {
        guard !isStopped, !isOnBreak, seconds > 0 else { return [] }
        let rolloverEffects = syncDayIfNeeded(now: now)
        guard canPostponeCurrentBreak else { return rolloverEffects }

        let clampedSeconds = URLCommandParser.clamp(seconds, to: URLCommandParser.postponeSecondsRange)
        dailyStats.postponesUsed += 1
        postponesUsedInCurrentCycle += 1
        dailyStats.breakHistory.append(
            BreakEventRecord(
                timestamp: now,
                kindKey: nextBreakKind.kindKey,
                title: nextBreakKind.displayTitle,
                durationSeconds: clampedSeconds,
                outcome: .postponed
            )
        )
        let (nextExt, overflow) = postponeExtensionSeconds.addingReportingOverflow(clampedSeconds)
        postponeExtensionSeconds = overflow ? Self.maxPostponeExtensionSeconds : min(Self.maxPostponeExtensionSeconds, nextExt)
        preBreakBannerShownForCycle = false
        overtimeNudgeShownForCycle = false
        state = .running
        return rolloverEffects + [.hidePreBreakHUD, .updateCursorCountdown(secondsRemaining: nil), .statsUpdated]
    }

    public func postponeActiveBreak(by seconds: Int, now: Date = Date()) -> [EngineEffect] {
        guard !isStopped, seconds > 0, let active = currentActiveBreak else { return [] }
        let rolloverEffects = syncDayIfNeeded(now: now)
        guard !active.isPreview, !active.isCustom, !active.kind.isPlanned else { return rolloverEffects }
        guard active.canSkip, canPostponeCurrentBreak else { return rolloverEffects }

        let clampedSeconds = URLCommandParser.clamp(seconds, to: URLCommandParser.postponeSecondsRange)
        currentActiveBreak = nil
        breakElapsedSeconds = 0
        state = .running

        dailyStats.postponesUsed += 1
        postponesUsedInCurrentCycle += 1
        dailyStats.breakHistory.append(
            BreakEventRecord(
                timestamp: now,
                kindKey: active.kind.kindKey,
                title: active.title,
                durationSeconds: clampedSeconds,
                outcome: .postponed
            )
        )

        elapsedWorkSeconds = max(0, currentIntervalTargetSeconds - clampedSeconds)
        postponeExtensionSeconds = min(Self.maxPostponeExtensionSeconds, max(0, clampedSeconds - currentIntervalTargetSeconds))
        preBreakBannerShownForCycle = false
        overtimeNudgeShownForCycle = false

        return rolloverEffects + nonCompletedBreakEndEffects(for: active)
    }

    public func advanceSkipNextBreak(now: Date = Date()) -> [EngineEffect] {
        guard !isStopped, !isOnBreak else { return [] }
        let rolloverEffects = syncDayIfNeeded(now: now)
        guard canAdvanceSkipToday else { return rolloverEffects }

        let kind = nextBreakKind
        dailyStats.advanceSkipsUsed += 1
        pendingSkipRefund = PendingSkipRefund(timestamp: now, isAdvanceSkip: true)
        dailyStats.breakHistory.append(
            BreakEventRecord(
                timestamp: now,
                kindKey: kind.kindKey,
                title: kind.displayTitle,
                durationSeconds: 0,
                outcome: .advanceSkipped
            )
        )
        resetWorkCycleProgress(resetSessionSeconds: false)
        completedBreaksInCycle += 1
        state = .running
        return rolloverEffects + [.hidePreBreakHUD, .updateCursorCountdown(secondsRemaining: nil), .statsUpdated]
    }

    public func skipCurrentBreak(now: Date = Date()) -> [EngineEffect] {
        guard let active = currentActiveBreak else { return [] }
        let rolloverEffects = syncDayIfNeeded(now: now)

        // Custom breaks always allow exit and restore prior countdown.
        if !active.isCustom && !active.isPreview && !active.canSkip {
            return rolloverEffects
        }

        currentActiveBreak = nil
        breakElapsedSeconds = 0
        state = .running

        if active.isPreview {
            return rolloverEffects + [.endBreakOverlay(completed: false, kind: active.kind)]
        }

        if active.isCustom {
            if let saved = active.savedWorkSecondsBeforeCustom {
                elapsedWorkSeconds = saved
            }
            return rolloverEffects + [.endBreakOverlay(completed: false, kind: active.kind)]
        }

        if case .planned(let id, _, _) = active.kind {
            plannedBreakScheduler.markSkippedToday(id: id)
        } else {
            dailyStats.skippedBreaks += 1
            completedBreaksInCycle += 1
            pendingSkipRefund = PendingSkipRefund(timestamp: now, isAdvanceSkip: false)
        }
        dailyStats.breakHistory.append(
            BreakEventRecord(
                timestamp: now,
                kindKey: active.kind.kindKey,
                title: active.title,
                durationSeconds: active.totalDuration - active.remainingSeconds,
                outcome: .skipped
            )
        )
        resetWorkCycleProgress(resetSessionSeconds: false)
        return rolloverEffects + nonCompletedBreakEndEffects(for: active)
    }

    public func endBreakEarly(now: Date = Date()) -> [EngineEffect] {
        guard let active = currentActiveBreak else { return [] }
        if active.isCustom || active.isPreview {
            return finalizeBreak(active, completedNormally: !active.isPreview, outcome: .endedEarly, now: now)
        }
        guard settings.skipDifficulty != .hardcore, active.canEndEarly else { return [] }
        return finalizeBreak(active, completedNormally: true, outcome: .endedEarly, now: now)
    }

    public func undoNaturalBreakDecision() -> [EngineEffect] {
        guard let decision = lastNaturalBreakDecision else { return [] }
        switch decision.action {
        case .restartedSession:
            elapsedWorkSeconds = min(currentIntervalTargetSeconds, decision.priorElapsedWorkSeconds)
            postponeExtensionSeconds = 0
            dailyStats.currentSessionSeconds = decision.priorElapsedWorkSeconds
            lastNaturalBreakDecision = decisionWithToggledAction(decision)
        case .resumedSession:
            resetWorkCycleProgress(resetSessionSeconds: true)
            lastNaturalBreakDecision = decisionWithToggledAction(decision)
        }
        return [.statsUpdated]
    }

    public func tick(now: Date, snapshot: ActivitySnapshot) -> [EngineEffect] {
        let dayContext = resolvedDayContext(for: now)
        var effects: [EngineEffect] = []
        if let rollover = syncDayIfNeeded(now: now, dayContext: dayContext) {
            effects.append(rollover)
        }

        let previousTickDate = lastTickDate
        let rawDelta: Int
        if let last = previousTickDate {
            let interval = now.timeIntervalSince(last)
            rawDelta = interval > 0 ? Int(interval.rounded()) : 0
        } else {
            rawDelta = 1
        }
        let delta = min(60, rawDelta)
        let cappedAwayDelta = min(Self.maxSingleGapAwaySeconds, rawDelta)
        let isSleepGap = rawDelta > 60
        lastTickDate = now

        guard !isStopped else {
            state = .stopped
            return effects
        }

        // 1. Handle active break countdown regardless of office hours/smart pause.
        if var active = currentActiveBreak {
            let step = max(1, delta)
            breakElapsedSeconds += step
            active.remainingSeconds = max(0, active.totalDuration - breakElapsedSeconds)

            let caps = skipCapabilities(
                isCustom: active.isCustom,
                isPreview: active.isPreview,
                elapsedSeconds: breakElapsedSeconds
            )
            active.canSkip = caps.canSkip
            active.skipUnlockRemaining = caps.skipUnlockRemaining
            active.canPostpone = !active.isPreview && !active.isCustom && !active.kind.isPlanned && canPostponeCurrentBreak
            if !active.isCustom && !active.isPreview {
                let progress = Double(breakElapsedSeconds) / Double(max(1, active.totalDuration))
                active.canEndEarly = settings.skipDifficulty != .hardcore && settings.allowEndBreakEarly && progress >= settings.endBreakEarlyRatio
            } else {
                active.canEndEarly = true
            }

            currentActiveBreak = active
            state = .onBreak(active)

            if active.remainingSeconds <= 0 {
                return effects + finalizeBreak(active, completedNormally: true, outcome: .completed, now: now)
            } else {
                return effects + [.updateBreakOverlay(active)]
            }
        }

        // 2. Check manual pause & temporary pause expiry.
        if isManuallyPaused {
            if let until = manualPauseUntil, now >= until {
                isManuallyPaused = false
                manualPauseUntil = nil
                applyResumeWarningBuffer()
                state = .running
                return effects
            } else {
                state = .manualPaused(until: manualPauseUntil)
                return effects
            }
        }

        // 3. Check Office Hours (with overnight support).
        if !officeHoursCache.isWithinOfficeHours(at: now, config: settings.officeHours, calendar: calendar) {
            state = .outsideOfficeHours
            effects.append(.hidePreBreakHUD)
            effects.append(.updateCursorCountdown(secondsRemaining: nil))
            return effects
        }

        // 4. Evaluate Smart Pause (with unified cooldown timer).
        let smartPause = smartPauseEvaluator.evaluateWithCooldown(now: now, snapshot: snapshot, settings: settings)
        let isSmartPaused = !smartPause.reasons.isEmpty || (smartPause.cooldownRemaining ?? 0) > 0

        // 5. Handle Screen Lock / System Sleep / Idle Away (with sleep-gap dual-delta recovery).
        if handleAwayOrSleepGap(
            now: now,
            previousTickDate: previousTickDate,
            rawDelta: rawDelta,
            cappedAwayDelta: cappedAwayDelta,
            isSleepGap: isSleepGap,
            snapshot: snapshot,
            smartPause: smartPause,
            effects: &effects
        ) {
            return effects
        }

        let activeDelta = isSleepGap ? 0 : delta

        // 6. Check Planned Breaks (independent of interval timer, respects Smart Pause, cooldown, and onboarding suppression).
        if !suppressAutomaticBreaks {
            let plannedEval = plannedBreakScheduler.evaluateTick(
                now: now,
                elapsedSeconds: activeDelta,
                isUserAwayOrLocked: false,
                smartPauseReasons: smartPause.reasons,
                smartPauseCooldownRemaining: smartPause.cooldownRemaining,
                plannedBreaks: settings.plannedBreaks,
                calendar: calendar
            )
            switch plannedEval {
            case .startNow(let item, let remaining):
                if settings.holdWhileTypingOrDragging && (snapshot.isTyping || snapshot.isDragging) {
                    state = .holdingForInput(nextKind: .planned(id: item.id, name: item.name, icon: item.icon))
                    return effects
                }
                let breakEffects = startPlannedBreakNow(item, remainingSeconds: remaining, now: now)
                effects.append(contentsOf: breakEffects)
                return effects
            case .autoCompleted(let item):
                recordAutoCompletedPlannedBreak(item, now: now, effects: &effects)
            case .deferred, .none:
                break
            }
        }

        // 7. If Smart Paused or in Cooldown, track total screen time without advancing focused session or firing breaks/nudges.
        if isSmartPaused {
            state = .smartPaused(reasons: smartPause.reasons, cooldownRemaining: smartPause.cooldownRemaining)
            effects.append(.hidePreBreakHUD)
            effects.append(.updateCursorCountdown(secondsRemaining: nil))
            recordActiveUsage(delta: activeDelta, snapshot: snapshot, includeSessionTime: false, effects: &effects)
            return effects
        }

        // 8. Active focused work tick.
        if activeDelta > 0 {
            elapsedWorkSeconds += activeDelta
            if suppressAutomaticBreaks {
                elapsedWorkSeconds = min(elapsedWorkSeconds, max(0, effectiveIntervalTargetSeconds - 1))
            }
            recordActiveUsage(delta: activeDelta, snapshot: snapshot, includeSessionTime: true, effects: &effects)
        }

        if suppressAutomaticBreaks {
            state = .running
            effects.append(.hidePreBreakHUD)
            effects.append(.updateCursorCountdown(secondsRemaining: nil))
            return effects
        }

        // 9. Check if interval break should be suppressed due to imminent Planned Break.
        let suppressForPlanned = plannedBreakScheduler.shouldSuppressIntervalBreak(
            now: now,
            plannedBreaks: settings.plannedBreaks,
            calendar: calendar,
            dayContext: dayContext
        )

        let remaining = effectiveIntervalTargetSeconds - elapsedWorkSeconds
        let upcomingKind = nextBreakKind

        // 10. Wellness Reminders with -8s pre-break avoidance (sleep-gap safe via activeDelta).
        let upcomingBreakSeconds: Int? = suppressForPlanned ? nil : max(0, remaining)
        let dueReminders = wellnessEngine.tick(
            now: now,
            elapsedSeconds: activeDelta,
            config: settings.wellness,
            isSuppressed: false,
            secondsUntilNextBreak: upcomingBreakSeconds
        )
        if !dueReminders.isEmpty {
            effects.append(.showWellnessReminders(dueReminders))
        }

        // 11. Overtime nudge.
        if settings.showOvertimeNudge && !overtimeNudgeShownForCycle {
            let threshold = currentIntervalTargetSeconds + settings.overtimeNudgeMinutes * 60
            if dailyStats.currentSessionSeconds >= threshold {
                overtimeNudgeShownForCycle = true
                effects.append(.showOvertimeNudge(overtimeSeconds: dailyStats.currentSessionSeconds - currentIntervalTargetSeconds))
            }
        }

        // 12. Pre-break warning HUD & cursor countdown.
        if !suppressForPlanned && remaining > 0 && remaining <= settings.preBreakWarningSeconds {
            state = .preBreakWarning(nextKind: upcomingKind, secondsRemaining: remaining)
            if settings.showPreBreakWarning {
                if !preBreakBannerShownForCycle {
                    preBreakBannerShownForCycle = true
                    effects.append(
                        .showPreBreakHUD(
                            nextKind: upcomingKind,
                            secondsRemaining: remaining,
                            visibleSeconds: settings.preBreakVisibleSeconds
                        ))
                    if settings.preBreakSound != .none {
                        effects.append(.playSound(settings.preBreakSound))
                    }
                } else {
                    effects.append(
                        .updatePreBreakHUD(
                            nextKind: upcomingKind,
                            secondsRemaining: remaining
                        ))
                }
            }
            if settings.showCursorCountdown && remaining <= 15 {
                effects.append(.updateCursorCountdown(secondsRemaining: remaining))
            } else {
                effects.append(.updateCursorCountdown(secondsRemaining: nil))
            }
            return effects
        }

        // 13. Break due!
        if !suppressForPlanned && remaining <= 0 {
            if settings.holdWhileTypingOrDragging && (snapshot.isTyping || snapshot.isDragging) {
                state = .holdingForInput(nextKind: upcomingKind)
                effects.append(.updateCursorCountdown(secondsRemaining: 0))
                return effects
            }
            let breakEffects = beginBreak(
                kind: upcomingKind,
                duration: duration(for: upcomingKind),
                now: now,
                savedWorkSeconds: nil
            )
            effects.append(contentsOf: breakEffects)
            return effects
        }

        state = .running
        effects.append(.updateCursorCountdown(secondsRemaining: nil))
        return effects
    }
}

extension BreakSchedulerEngine {
    private func handleAwayOrSleepGap(
        now: Date,
        previousTickDate: Date?,
        rawDelta: Int,
        cappedAwayDelta: Int,
        isSleepGap: Bool,
        snapshot: ActivitySnapshot,
        smartPause: (reasons: Set<SmartPauseReason>, cooldownRemaining: Int?),
        effects: inout [EngineEffect]
    ) -> Bool {
        let isHardAway = snapshot.isScreenLocked || snapshot.isSystemAsleep
        let isSoftInputIdle = Int(snapshot.idleSeconds) >= settings.idlePauseThresholdSeconds
        let isEngagedSmartPause = smartPauseEvaluator.isActiveEngagementOrCooldown
        let isAwayNow = isHardAway || (isSoftInputIdle && !isEngagedSmartPause)

        let effectiveAwayStart: Date
        if rawDelta <= Self.maxSingleGapAwaySeconds, let prev = previousTickDate, prev <= now {
            effectiveAwayStart = prev
        } else {
            effectiveAwayStart = now.addingTimeInterval(-TimeInterval(cappedAwayDelta))
        }
        let awayInterval = DateInterval(start: effectiveAwayStart, end: now)

        if isAwayNow {
            if idleStartDate == nil {
                let snapshotIdleStart = now.addingTimeInterval(-min(snapshot.idleSeconds, 600))
                idleStartDate = isSleepGap ? min(effectiveAwayStart, snapshotIdleStart) : snapshotIdleStart
                lastActiveWorkSecondsBeforeIdle = elapsedWorkSeconds
            }
            if isHardAway || isSleepGap {
                wasLockedDuringIdle = true
            }

            creditAwayPlannedBreaks(
                now: now,
                cappedAwayDelta: cappedAwayDelta,
                awayInterval: awayInterval,
                awayState: (isHardAway || isSleepGap) ? .hardAway : .softIdle,
                smartPause: smartPause,
                effects: &effects
            )

            state = .idleAway(since: idleStartDate ?? now)
            effects.append(.hidePreBreakHUD)
            effects.append(.updateCursorCountdown(secondsRemaining: nil))
            return true
        }

        if isSleepGap {
            creditAwayPlannedBreaks(
                now: now,
                cappedAwayDelta: cappedAwayDelta,
                awayInterval: awayInterval,
                awayState: .hardAway,
                smartPause: smartPause,
                effects: &effects
            )
        }

        if let startedIdle = idleStartDate {
            // Returning from tracked idle (possibly including a sleep gap).
            let totalIdle = min(Self.maxSingleGapAwaySeconds, max(0, Int(now.timeIntervalSince(startedIdle))))
            let wasLocked = wasLockedDuringIdle || isSleepGap
            idleStartDate = nil
            wasLockedDuringIdle = false

            if totalIdle >= settings.naturalBreakIdleThresholdSeconds {
                applyNaturalBreakClassification(
                    idleDurationSeconds: totalIdle,
                    wasScreenLocked: wasLocked,
                    priorElapsedWorkSeconds: lastActiveWorkSecondsBeforeIdle,
                    now: now,
                    effects: &effects
                )
                handleWellnessReturnFromAway(
                    awayDurationSeconds: TimeInterval(totalIdle),
                    now: now,
                    smartPause: smartPause,
                    effects: &effects
                )
            }
        } else if isSleepGap {
            // Woke from a sleep gap (> 60s) directly into an awake tick with idleStartDate == nil.
            if cappedAwayDelta >= settings.naturalBreakIdleThresholdSeconds {
                let priorWork = elapsedWorkSeconds
                applyNaturalBreakClassification(
                    idleDurationSeconds: cappedAwayDelta,
                    wasScreenLocked: true,
                    priorElapsedWorkSeconds: priorWork,
                    now: now,
                    effects: &effects
                )
            }
            handleWellnessReturnFromAway(
                awayDurationSeconds: TimeInterval(cappedAwayDelta),
                now: now,
                smartPause: smartPause,
                effects: &effects
            )
        }
        return false
    }

    private func handleWellnessReturnFromAway(
        awayDurationSeconds: TimeInterval,
        now: Date,
        smartPause: (reasons: Set<SmartPauseReason>, cooldownRemaining: Int?),
        effects: inout [EngineEffect]
    ) {
        let outcome = wellnessEngine.handleReturnFromAway(
            awayDurationSeconds: awayDurationSeconds,
            config: settings.wellness,
            now: now
        )
        guard case .showNow(let overdue) = outcome, !overdue.isEmpty else { return }

        let isSmartPaused = !smartPause.reasons.isEmpty || (smartPause.cooldownRemaining ?? 0) > 0
        guard !isSmartPaused else { return }

        let remaining = effectiveIntervalTargetSeconds - elapsedWorkSeconds
        let avoidance = max(0, settings.wellness.preBreakAvoidanceSeconds)
        let isPreBreakSuppressed = avoidance > 0 && remaining >= 0 && remaining <= avoidance
        guard !isPreBreakSuppressed else { return }

        let due = wellnessEngine.consumeOverdueReminders(
            overdue,
            config: settings.wellness,
            now: now
        )
        if !due.isEmpty {
            effects.append(.showWellnessReminders(due))
        }
    }

    private func creditAwayPlannedBreaks(
        now: Date,
        cappedAwayDelta: Int,
        awayInterval: DateInterval,
        awayState: PlannedBreakAwayState,
        smartPause: (reasons: Set<SmartPauseReason>, cooldownRemaining: Int?),
        effects: inout [EngineEffect]
    ) {
        let planEval = plannedBreakScheduler.evaluateTick(
            now: now,
            elapsedSeconds: cappedAwayDelta,
            awayState: awayState,
            awayInterval: awayInterval,
            smartPauseReasons: smartPause.reasons,
            smartPauseCooldownRemaining: smartPause.cooldownRemaining,
            plannedBreaks: settings.plannedBreaks,
            calendar: calendar
        )
        if case .autoCompleted(let item) = planEval {
            recordAutoCompletedPlannedBreak(item, now: now, effects: &effects)
        }
    }

    private func recordAutoCompletedPlannedBreak(
        _ item: PlannedBreak,
        now: Date,
        effects: inout [EngineEffect]
    ) {
        dailyStats.completedBreaks += 1
        dailyStats.breakHistory.append(
            BreakEventRecord(
                timestamp: now,
                kindKey: BreakKind.planned(id: item.id, name: item.name, icon: item.icon).kindKey,
                title: item.name,
                durationSeconds: item.durationSeconds,
                outcome: .completed
            )
        )
        effects.append(.statsUpdated)
    }

    private func refundRecentSkipIfEligible(at referenceDate: Date) {
        guard let pending = pendingSkipRefund else { return }
        let elapsed = referenceDate.timeIntervalSince(pending.timestamp)
        if elapsed >= 0 && elapsed <= Self.skipRefundWindowSeconds {
            if pending.isAdvanceSkip {
                dailyStats.advanceSkipsUsed = max(0, dailyStats.advanceSkipsUsed - 1)
            } else {
                dailyStats.skippedBreaks = max(0, dailyStats.skippedBreaks - 1)
            }
            pendingSkipRefund = nil
        } else if elapsed > Self.skipRefundWindowSeconds {
            pendingSkipRefund = nil
        }
    }

    private func nonCompletedBreakEndEffects(for active: ActiveBreakSession) -> [EngineEffect] {
        var effects: [EngineEffect] = [
            .endBreakOverlay(completed: false, kind: active.kind)
        ]
        appendBreakEndAutomations(for: active, to: &effects)
        effects.append(.statsUpdated)
        return effects
    }

    private func applyNaturalBreakClassification(
        idleDurationSeconds: Int,
        wasScreenLocked: Bool,
        priorElapsedWorkSeconds: Int,
        now: Date,
        effects: inout [EngineEffect]
    ) {
        let decision = NaturalBreakClassifier.classify(
            idleDurationSeconds: idleDurationSeconds,
            wasScreenLocked: wasScreenLocked,
            priorElapsedWorkSeconds: priorElapsedWorkSeconds,
            settings: settings,
            now: now
        )
        lastNaturalBreakDecision = decision
        if decision.action == .restartedSession {
            if priorElapsedWorkSeconds >= 60 {
                dailyStats.completedSessionLengths.append(priorElapsedWorkSeconds)
            }
            let awayStartDate = now.addingTimeInterval(-TimeInterval(idleDurationSeconds))
            refundRecentSkipIfEligible(at: awayStartDate)
            resetWorkCycleProgress(resetSessionSeconds: true)
        }
        if settings.showNaturalBreakToast {
            effects.append(.showNaturalBreakToast(decision))
        }
        effects.append(.statsUpdated)
    }

    private func appendBreakEndAutomations(for active: ActiveBreakSession, to effects: inout [EngineEffect]) {
        guard !active.isPreview, !active.suppressExternalSideEffects else { return }
        effects.append(.triggerAutomation(.breakEnd, kind: active.kind, durationSeconds: active.totalDuration))
        if case .long = active.kind {
            effects.append(.triggerAutomation(.longBreakEnd, kind: active.kind, durationSeconds: active.totalDuration))
        } else if case .standUp = active.kind {
            effects.append(.triggerAutomation(.standBreakEnd, kind: active.kind, durationSeconds: active.totalDuration))
        }
    }

    private func beginBreak(
        kind: BreakKind,
        duration: Int,
        now: Date,
        savedWorkSeconds: Int?,
        isPreview: Bool = false,
        isExternalURL: Bool = false,
        allowExternalSideEffects: Bool = false
    ) -> [EngineEffect] {
        if isStopped && !isPreview {
            return []
        }

        let suppressSideEffects = isExternalURL && !allowExternalSideEffects
        let caps = skipCapabilities(isCustom: kind.isCustom, isPreview: isPreview, elapsedSeconds: 0)
        let subtitle = messageForBreak(kind: kind)
        let session = ActiveBreakSession(
            kind: kind,
            title: kind.displayTitle,
            subtitle: subtitle,
            startedAt: now,
            totalDuration: max(1, duration),
            remainingSeconds: max(1, duration),
            isCustom: kind.isCustom,
            canSkip: caps.canSkip,
            skipUnlockRemaining: caps.skipUnlockRemaining,
            canEndEarly: kind.isCustom || isPreview,
            canPostpone: !isPreview && !kind.isCustom && !kind.isPlanned && canPostponeCurrentBreak,
            savedWorkSecondsBeforeCustom: savedWorkSeconds,
            isPreview: isPreview,
            isTriggeredByURL: isExternalURL,
            suppressExternalSideEffects: suppressSideEffects
        )

        currentActiveBreak = session
        breakElapsedSeconds = 0
        state = .onBreak(session)

        var effects: [EngineEffect] = [
            .hidePreBreakHUD,
            .updateCursorCountdown(secondsRemaining: nil),
            .startBreakOverlay(session)
        ]

        if !isPreview {
            if settings.breakStartSound != .none {
                effects.append(.playSound(settings.breakStartSound))
            }
            if !suppressSideEffects {
                effects.append(.triggerAutomation(.breakStart, kind: kind, durationSeconds: session.totalDuration))
                if case .long = kind {
                    effects.append(.triggerAutomation(.longBreakStart, kind: kind, durationSeconds: session.totalDuration))
                } else if case .standUp = kind {
                    effects.append(.triggerAutomation(.standBreakStart, kind: kind, durationSeconds: session.totalDuration))
                }
                if settings.lockMacOnBreakStart && !kind.isCustom {
                    effects.append(.lockScreen)
                }
            }
        }

        return effects
    }

    private func finalizeBreak(
        _ active: ActiveBreakSession,
        completedNormally: Bool,
        outcome: BreakEventRecord.BreakOutcome,
        now: Date
    ) -> [EngineEffect] {
        currentActiveBreak = nil
        breakElapsedSeconds = 0
        state = .running

        if active.isPreview {
            return [.endBreakOverlay(completed: completedNormally, kind: active.kind)]
        }

        var effects: [EngineEffect] = [
            .endBreakOverlay(completed: completedNormally, kind: active.kind)
        ]

        if settings.breakEndSound != .none {
            effects.append(.playSound(settings.breakEndSound))
        }

        appendBreakEndAutomations(for: active, to: &effects)

        if active.isCustom {
            if let saved = active.savedWorkSecondsBeforeCustom {
                elapsedWorkSeconds = saved
            }
            return effects
        }

        if completedNormally {
            if dailyStats.currentSessionSeconds >= 60 {
                dailyStats.completedSessionLengths.append(dailyStats.currentSessionSeconds)
            }
            dailyStats.completedBreaks += 1
            refundRecentSkipIfEligible(at: now)
            switch active.kind {
            case .short:
                dailyStats.shortBreaksCompleted += 1
                completedBreaksInCycle += 1
            case .long:
                dailyStats.longBreaksCompleted += 1
                completedBreaksInCycle += 1
            case .standUp:
                dailyStats.standBreaksCompleted += 1
                completedBreaksInCycle += 1
            case .planned(let id, _, _):
                plannedBreakScheduler.markCompleted(id: id)
            case .custom:
                break
            }

            dailyStats.breakHistory.append(
                BreakEventRecord(
                    timestamp: now,
                    kindKey: active.kind.kindKey,
                    title: active.title,
                    durationSeconds: active.totalDuration - active.remainingSeconds,
                    outcome: outcome
                )
            )
            resetWorkCycleProgress(resetSessionSeconds: true)
            wellnessEngine.handleBreakCompleted(resetTimersAfterBreak: settings.wellness.resetTimersAfterBreak)
            effects.append(.statsUpdated)
        }

        return effects
    }

    private func recordActiveUsage(
        delta: Int,
        snapshot: ActivitySnapshot,
        includeSessionTime: Bool,
        effects: inout [EngineEffect]
    ) {
        guard delta > 0 else { return }
        dailyStats.totalActiveSeconds += delta
        if includeSessionTime {
            dailyStats.currentSessionSeconds += delta
        }
        if settings.trackAppUsage, let bundleID = snapshot.frontmostAppBundleID, let name = snapshot.frontmostAppName {
            dailyStats.recordAppActive(bundleID: bundleID, displayName: name, seconds: delta)
        }
        if let domain = snapshot.activeBrowserDomain, !domain.isEmpty {
            dailyStats.recordDomainActive(domain: domain, seconds: delta)
        }
        effects.append(.statsUpdated)
    }

    private func skipCapabilities(
        isCustom: Bool,
        isPreview: Bool,
        elapsedSeconds: Int
    ) -> (canSkip: Bool, skipUnlockRemaining: Int) {
        if isCustom || isPreview {
            return (true, 0)
        }
        switch settings.skipDifficulty {
        case .casual:
            return (true, 0)
        case .balanced:
            let remaining = max(0, settings.skipDelaySeconds - elapsedSeconds)
            return (remaining == 0, remaining)
        case .hardcore:
            return (false, 0)
        }
    }

    private func applyResumeWarningBuffer() {
        let minBuffer = min(30, max(10, settings.preBreakWarningSeconds))
        if effectiveIntervalTargetSeconds - elapsedWorkSeconds < minBuffer {
            elapsedWorkSeconds = max(0, effectiveIntervalTargetSeconds - minBuffer)
        }
        preBreakBannerShownForCycle = false
    }

    private func resetWorkCycleProgress(resetSessionSeconds: Bool) {
        elapsedWorkSeconds = 0
        postponeExtensionSeconds = 0
        postponesUsedInCurrentCycle = 0
        if resetSessionSeconds && dailyStats.currentSessionSeconds != 0 {
            dailyStats.currentSessionSeconds = 0
        }
        preBreakBannerShownForCycle = false
        overtimeNudgeShownForCycle = false
    }

    private func resolvedDayContext(for now: Date) -> CalendarDayContext {
        if !cachedDayContext.contains(now, calendar: calendar) {
            cachedDayContext = CalendarDayContext(date: now, calendar: calendar)
            dayContextRebuildCount += 1
        }
        return cachedDayContext
    }

    @discardableResult
    private func syncDayIfNeeded(now: Date, dayContext: CalendarDayContext) -> EngineEffect? {
        var rolloverEffect: EngineEffect?
        if dailyStats.dateKey != dayContext.dateKey {
            let previousStats = dailyStats
            dailyStats = DailyStats(dateKey: dayContext.dateKey)
            completedBreaksInCycle = 0
            postponeExtensionSeconds = 0
            postponesUsedInCurrentCycle = 0
            pendingSkipRefund = nil
            rolloverEffect = .dayRolledOver(previousDayStats: previousStats, newDateKey: dayContext.dateKey)
        }
        plannedBreakScheduler.resetDayIfNeeded(for: now, calendar: calendar, dayContext: dayContext)
        return rolloverEffect
    }

    private func decisionWithToggledAction(_ decision: NaturalBreakDecision) -> NaturalBreakDecision {
        let toggled: NaturalBreakAction = decision.action == .restartedSession ? .resumedSession : .restartedSession
        return NaturalBreakDecision(
            action: toggled,
            idleDurationSeconds: decision.idleDurationSeconds,
            priorElapsedWorkSeconds: decision.priorElapsedWorkSeconds,
            wasScreenLocked: decision.wasScreenLocked,
            decidedAt: decision.decidedAt
        )
    }

    private func duration(for kind: BreakKind) -> Int {
        switch kind {
        case .short: return max(5, settings.shortBreakSeconds)
        case .long: return max(15, settings.longBreakSeconds)
        case .standUp: return max(15, settings.standBreakSeconds)
        case .custom: return 120
        case .planned(let id, _, _):
            return settings.plannedBreaks.first(where: { $0.id == id })?.durationSeconds ?? 600
        }
    }

    private func messageForBreak(kind: BreakKind) -> String {
        switch kind {
        case .custom(let customMsg):
            if let sanitized = customMsg.flatMap({ URLCommandParser.sanitizeMessage($0) }) {
                return sanitized
            }
            return nextRotatedMessage(from: settings.customBreakMessages, fallback: "Rest your eyes and breathe slowly.")
        case .planned(let id, _, _):
            if let item = settings.plannedBreaks.first(where: { $0.id == id }) {
                if !item.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return item.message
                }
            }
            return "Enjoy your planned break away from the screen."
        case .standUp:
            return nextRotatedMessage(from: settings.standBreakMessages, fallback: "Stand up, stretch, and look into the distance.")
        case .long:
            return nextRotatedMessage(from: settings.standBreakMessages, fallback: "Take a full reset away from your desk.")
        case .short:
            return nextRotatedMessage(from: settings.customBreakMessages, fallback: "Look 20 feet away and blink gently.")
        }
    }

    private func nextRotatedMessage(from pool: [String], fallback: String) -> String {
        let valid = pool.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !valid.isEmpty else { return fallback }
        let msg = valid[messageRotationIndex % valid.count]
        messageRotationIndex = (messageRotationIndex + 1) % max(1, valid.count)
        return msg
    }
}
