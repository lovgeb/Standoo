import Foundation

public final class BreakSchedulerEngine {
    public var settings: AppSettings {
        didSet {
            if settings.workIntervalMinutes != oldValue.workIntervalMinutes && !isOnBreak {
                // Clamp elapsed gracefully without ambushing the user.
                if currentIntervalTargetSeconds - elapsedWorkSeconds < 10 {
                    elapsedWorkSeconds = max(0, currentIntervalTargetSeconds - 10)
                }
            }
        }
    }

    public private(set) var state: EngineState = .running
    public private(set) var dailyStats: DailyStats
    public private(set) var elapsedWorkSeconds: Int = 0
    public private(set) var completedBreaksInCycle: Int = 0
    public private(set) var lastNaturalBreakDecision: NaturalBreakDecision?

    public let smartPauseEvaluator = SmartPauseEvaluator()
    public let plannedBreakScheduler = PlannedBreakScheduler()
    public let wellnessEngine = WellnessReminderEngine()

    private var calendar: Calendar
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
    private var currentActiveBreak: ActiveBreakSession?
    private var breakElapsedSeconds: Int = 0

    public init(
        settings: AppSettings = .default,
        initialStats: DailyStats? = nil,
        calendar: Calendar = .current,
        now: Date = Date()
    ) {
        self.settings = settings
        self.calendar = calendar
        let dateKey = DailyStats.dateKey(for: now, calendar: calendar)
        self.dailyStats = initialStats ?? DailyStats(dateKey: dateKey)
        self.lastTickDate = now
    }

    public var currentIntervalTargetSeconds: Int {
        max(60, settings.workIntervalMinutes * 60)
    }

    public var secondsUntilNextBreak: Int {
        if case .onBreak(let session) = state {
            return session.remainingSeconds
        }
        return max(0, currentIntervalTargetSeconds - elapsedWorkSeconds)
    }

    public var isOnBreak: Bool {
        if case .onBreak = state { return true }
        return false
    }

    public var screenScore: ScreenScoreBreakdown {
        ScreenScoreCalculator.calculate(
            stats: dailyStats,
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

    public var canPostponeToday: Bool {
        postponesRemainingToday > 0
    }

    public var canAdvanceSkipToday: Bool {
        settings.allowAdvanceSkip && advanceSkipsRemainingToday > 0
    }

    public func syncDayIfNeeded(now: Date) {
        let todayKey = DailyStats.dateKey(for: now, calendar: calendar)
        if dailyStats.dateKey != todayKey {
            dailyStats = DailyStats(dateKey: todayKey)
        }
        plannedBreakScheduler.resetDayIfNeeded(for: now, calendar: calendar)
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
        elapsedWorkSeconds = 0
        completedBreaksInCycle = 0
        preBreakBannerShownForCycle = false
        overtimeNudgeShownForCycle = false
        isManuallyPaused = false
        manualPauseUntil = nil
        idleStartDate = nil
        wasLockedDuringIdle = false
        lastNaturalBreakDecision = nil
        smartPauseEvaluator.reset()
        wellnessEngine.resetAll()
        dailyStats.currentSessionSeconds = 0
        lastTickDate = now
        state = .running
        return [.hidePreBreakHUD, .updateCursorCountdown(secondsRemaining: nil), .statsUpdated]
    }

    public func pauseManual(for seconds: Int? = nil, now: Date = Date()) -> [EngineEffect] {
        guard !isStopped else { return [] }
        isManuallyPaused = true
        if let seconds, seconds > 0 {
            manualPauseUntil = now.addingTimeInterval(TimeInterval(seconds))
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
        let minBuffer = min(30, max(10, settings.preBreakWarningSeconds))
        if currentIntervalTargetSeconds - elapsedWorkSeconds < minBuffer {
            elapsedWorkSeconds = max(0, currentIntervalTargetSeconds - minBuffer)
        }
        preBreakBannerShownForCycle = false
        state = .running
        return []
    }

    public func startNextBreakNow(now: Date = Date()) -> [EngineEffect] {
        return beginBreak(kind: nextBreakKind, duration: duration(for: nextBreakKind), now: now, savedWorkSeconds: nil)
    }

    public func startLongBreakNow(now: Date = Date()) -> [EngineEffect] {
        let dur = max(30, settings.longBreakSeconds)
        return beginBreak(kind: .long, duration: dur, now: now, savedWorkSeconds: nil)
    }

    public func startStandBreakNow(now: Date = Date()) -> [EngineEffect] {
        let dur = max(30, settings.standBreakSeconds)
        return beginBreak(kind: .standUp, duration: dur, now: now, savedWorkSeconds: nil)
    }

    public func startCustomBreak(seconds: Int, message: String? = nil, now: Date = Date(), isPreview: Bool = false) -> [EngineEffect] {
        let dur = max(5, seconds)
        let saved = isOnBreak ? currentActiveBreak?.savedWorkSecondsBeforeCustom : elapsedWorkSeconds
        return beginBreak(
            kind: .custom(message: message),
            duration: dur,
            now: now,
            savedWorkSeconds: saved,
            isPreview: isPreview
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

    public func postponeBreak(by seconds: Int, now: Date = Date()) -> [EngineEffect] {
        guard !isStopped, !isOnBreak, seconds > 0 else { return [] }
        syncDayIfNeeded(now: now)
        guard canPostponeToday else { return [] }

        dailyStats.postponesUsed += 1
        dailyStats.breakHistory.append(
            BreakEventRecord(
                timestamp: now,
                kindKey: nextBreakKind.kindKey,
                title: nextBreakKind.displayTitle,
                durationSeconds: seconds,
                outcome: .postponed
            )
        )
        elapsedWorkSeconds = max(0, currentIntervalTargetSeconds - seconds)
        preBreakBannerShownForCycle = false
        overtimeNudgeShownForCycle = false
        state = .running
        return [.hidePreBreakHUD, .updateCursorCountdown(secondsRemaining: nil), .statsUpdated]
    }

    public func advanceSkipNextBreak(now: Date = Date()) -> [EngineEffect] {
        guard !isStopped, !isOnBreak else { return [] }
        syncDayIfNeeded(now: now)
        guard canAdvanceSkipToday else { return [] }

        let kind = nextBreakKind
        dailyStats.advanceSkipsUsed += 1
        dailyStats.breakHistory.append(
            BreakEventRecord(
                timestamp: now,
                kindKey: kind.kindKey,
                title: kind.displayTitle,
                durationSeconds: 0,
                outcome: .advanceSkipped
            )
        )
        elapsedWorkSeconds = 0
        dailyStats.currentSessionSeconds = 0
        preBreakBannerShownForCycle = false
        overtimeNudgeShownForCycle = false
        completedBreaksInCycle += 1
        state = .running
        return [.hidePreBreakHUD, .updateCursorCountdown(secondsRemaining: nil), .statsUpdated]
    }

    public func skipCurrentBreak(now: Date = Date()) -> [EngineEffect] {
        guard let active = currentActiveBreak else { return [] }
        syncDayIfNeeded(now: now)

        // Custom breaks always allow exit and restore prior countdown.
        if !active.isCustom && !active.isPreview && !active.canSkip {
            return []
        }

        currentActiveBreak = nil
        breakElapsedSeconds = 0
        state = .running

        if active.isPreview {
            return [.endBreakOverlay(completed: false, kind: active.kind)]
        }

        if active.isCustom {
            if let saved = active.savedWorkSecondsBeforeCustom {
                elapsedWorkSeconds = saved
            }
            return [.endBreakOverlay(completed: false, kind: active.kind)]
        }

        if case .planned(let id, _, _) = active.kind {
            plannedBreakScheduler.markSkippedToday(id: id)
        } else {
            dailyStats.skippedBreaks += 1
            completedBreaksInCycle += 1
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
        elapsedWorkSeconds = 0
        dailyStats.currentSessionSeconds = 0
        preBreakBannerShownForCycle = false
        overtimeNudgeShownForCycle = false
        return [
            .endBreakOverlay(completed: false, kind: active.kind),
            .triggerAutomation(.breakEnd, kind: active.kind, durationSeconds: active.totalDuration),
            .statsUpdated
        ]
    }

    public func endBreakEarly(now: Date = Date()) -> [EngineEffect] {
        guard let active = currentActiveBreak else { return [] }
        if active.isCustom || active.isPreview || active.canEndEarly {
            return finalizeBreak(active, completedNormally: !active.isPreview, outcome: .endedEarly, now: now)
        }
        return []
    }

    public func undoNaturalBreakDecision() -> [EngineEffect] {
        guard let decision = lastNaturalBreakDecision else { return [] }
        switch decision.action {
        case .restartedSession:
            elapsedWorkSeconds = min(currentIntervalTargetSeconds, decision.priorElapsedWorkSeconds)
            dailyStats.currentSessionSeconds = decision.priorElapsedWorkSeconds
            lastNaturalBreakDecision = NaturalBreakDecision(
                action: .resumedSession,
                idleDurationSeconds: decision.idleDurationSeconds,
                priorElapsedWorkSeconds: decision.priorElapsedWorkSeconds,
                wasScreenLocked: decision.wasScreenLocked,
                decidedAt: decision.decidedAt
            )
        case .resumedSession:
            elapsedWorkSeconds = 0
            dailyStats.currentSessionSeconds = 0
            preBreakBannerShownForCycle = false
            overtimeNudgeShownForCycle = false
            lastNaturalBreakDecision = NaturalBreakDecision(
                action: .restartedSession,
                idleDurationSeconds: decision.idleDurationSeconds,
                priorElapsedWorkSeconds: decision.priorElapsedWorkSeconds,
                wasScreenLocked: decision.wasScreenLocked,
                decidedAt: decision.decidedAt
            )
        }
        return [.statsUpdated]
    }

    public func clearNaturalBreakDecision() {
        lastNaturalBreakDecision = nil
    }

    public func tick(now: Date, snapshot: ActivitySnapshot) -> [EngineEffect] {
        syncDayIfNeeded(now: now)

        let delta: Int
        if let last = lastTickDate {
            delta = max(0, min(60, Int(now.timeIntervalSince(last).rounded())))
        } else {
            delta = 1
        }
        lastTickDate = now

        guard !isStopped else {
            state = .stopped
            return []
        }

        var effects: [EngineEffect] = []

        // 1. Handle active break countdown regardless of office hours/smart pause.
        if var active = currentActiveBreak {
            let step = max(1, delta)
            breakElapsedSeconds += step
            active.remainingSeconds = max(0, active.totalDuration - breakElapsedSeconds)

            if !active.isCustom && !active.isPreview {
                switch settings.skipDifficulty {
                case .casual:
                    active.canSkip = true
                    active.skipUnlockRemaining = 0
                case .balanced:
                    let rem = max(0, settings.skipDelaySeconds - breakElapsedSeconds)
                    active.skipUnlockRemaining = rem
                    active.canSkip = rem == 0
                case .hardcore:
                    active.canSkip = false
                    active.skipUnlockRemaining = 0
                }
                let progress = Double(breakElapsedSeconds) / Double(max(1, active.totalDuration))
                active.canEndEarly = settings.allowEndBreakEarly && progress >= settings.endBreakEarlyRatio
            } else {
                active.canSkip = true
                active.canEndEarly = true
            }

            currentActiveBreak = active
            state = .onBreak(active)

            if active.remainingSeconds <= 0 {
                return finalizeBreak(active, completedNormally: true, outcome: .completed, now: now)
            } else {
                return [.updateBreakOverlay(active)]
            }
        }

        // 2. Check manual pause & temporary pause expiry.
        if isManuallyPaused {
            if let until = manualPauseUntil, now >= until {
                isManuallyPaused = false
                manualPauseUntil = nil
                let minBuffer = min(30, max(10, settings.preBreakWarningSeconds))
                if currentIntervalTargetSeconds - elapsedWorkSeconds < minBuffer {
                    elapsedWorkSeconds = max(0, currentIntervalTargetSeconds - minBuffer)
                }
                preBreakBannerShownForCycle = false
                state = .running
            } else {
                state = .manualPaused(until: manualPauseUntil)
                return []
            }
        }

        // 3. Check Office Hours (with overnight support).
        if !OfficeHoursEvaluator.isWithinOfficeHours(at: now, config: settings.officeHours, calendar: calendar) {
            state = .outsideOfficeHours
            effects.append(.hidePreBreakHUD)
            effects.append(.updateCursorCountdown(secondsRemaining: nil))
            return effects
        }

        // 4. Evaluate Smart Pause (with unified cooldown timer).
        let smartPause = smartPauseEvaluator.evaluateWithCooldown(now: now, snapshot: snapshot, settings: settings)
        let isSmartPaused = !smartPause.reasons.isEmpty || (smartPause.cooldownRemaining ?? 0) > 0

        // 5. Handle Screen Lock / System Sleep / Idle Away.
        let isAwayNow = snapshot.isScreenLocked ||
            snapshot.isSystemAsleep ||
            Int(snapshot.idleSeconds) >= settings.idlePauseThresholdSeconds

        if isAwayNow {
            if idleStartDate == nil {
                idleStartDate = now.addingTimeInterval(-min(snapshot.idleSeconds, 600))
                lastActiveWorkSecondsBeforeIdle = elapsedWorkSeconds
            }
            if snapshot.isScreenLocked || snapshot.isSystemAsleep {
                wasLockedDuringIdle = true
            }

            // Credit away time toward any active Planned Break window.
            let planEval = plannedBreakScheduler.evaluateTick(
                now: now,
                elapsedSeconds: delta,
                isUserAwayOrLocked: true,
                smartPauseReasons: smartPause.reasons,
                plannedBreaks: settings.plannedBreaks,
                calendar: calendar
            )
            if case .autoCompleted = planEval {
                effects.append(.statsUpdated)
            }

            state = .idleAway(since: idleStartDate ?? now)
            effects.append(.hidePreBreakHUD)
            effects.append(.updateCursorCountdown(secondsRemaining: nil))
            return effects
        } else if let startedIdle = idleStartDate {
            // Returning from idle!
            let totalIdle = max(0, Int(now.timeIntervalSince(startedIdle)))
            let wasLocked = wasLockedDuringIdle
            idleStartDate = nil
            wasLockedDuringIdle = false

            if totalIdle >= settings.naturalBreakIdleThresholdSeconds {
                if TimeInterval(totalIdle) >= ReminderGathering.sessionResetThresholdSeconds {
                    _ = wellnessEngine.handleReturnFromAway(
                        awayDurationSeconds: TimeInterval(totalIdle),
                        config: settings.wellness,
                        now: now
                    )
                }
                let decision = NaturalBreakClassifier.classify(
                    idleDurationSeconds: totalIdle,
                    wasScreenLocked: wasLocked,
                    priorElapsedWorkSeconds: lastActiveWorkSecondsBeforeIdle,
                    settings: settings,
                    now: now
                )
                lastNaturalBreakDecision = decision
                if decision.action == .restartedSession {
                    if lastActiveWorkSecondsBeforeIdle >= 60 {
                        dailyStats.completedSessionLengths.append(lastActiveWorkSecondsBeforeIdle)
                    }
                    elapsedWorkSeconds = 0
                    dailyStats.currentSessionSeconds = 0
                    preBreakBannerShownForCycle = false
                    overtimeNudgeShownForCycle = false
                }
                if settings.showNaturalBreakToast {
                    effects.append(.showNaturalBreakToast(decision))
                }
                effects.append(.statsUpdated)
            }
        }

        // 6. Check Planned Breaks (independent of interval timer, respects Smart Pause).
        let plannedEval = plannedBreakScheduler.evaluateTick(
            now: now,
            elapsedSeconds: delta,
            isUserAwayOrLocked: false,
            smartPauseReasons: smartPause.reasons,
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
        case .autoCompleted:
            effects.append(.statsUpdated)
        case .deferred, .none:
            break
        }

        // 7. If Smart Paused or in Cooldown, track state without firing breaks or wellness nudges.
        if isSmartPaused {
            state = .smartPaused(reasons: smartPause.reasons, cooldownRemaining: smartPause.cooldownRemaining)
            effects.append(.hidePreBreakHUD)
            effects.append(.updateCursorCountdown(secondsRemaining: nil))
            // Track active screen time stats even during meetings so Screen Score reflects actual screen hours.
            if delta > 0 {
                dailyStats.totalActiveSeconds += delta
                dailyStats.currentSessionSeconds += delta
                if settings.trackAppUsage, let bundleID = snapshot.frontmostAppBundleID, let name = snapshot.frontmostAppName {
                    dailyStats.recordAppActive(bundleID: bundleID, displayName: name, seconds: delta)
                }
                if let domain = snapshot.activeBrowserDomain, !domain.isEmpty {
                    dailyStats.recordDomainActive(domain: domain, seconds: delta)
                }
                effects.append(.statsUpdated)
            }
            return effects
        }

        // 8. Active focused work tick.
        if delta > 0 {
            elapsedWorkSeconds += delta
            dailyStats.totalActiveSeconds += delta
            dailyStats.currentSessionSeconds += delta

            if settings.trackAppUsage, let bundleID = snapshot.frontmostAppBundleID, let name = snapshot.frontmostAppName {
                dailyStats.recordAppActive(bundleID: bundleID, displayName: name, seconds: delta)
            }
            if let domain = snapshot.activeBrowserDomain, !domain.isEmpty {
                dailyStats.recordDomainActive(domain: domain, seconds: delta)
            }
            effects.append(.statsUpdated)
        }

        // 9. Check if interval break should be suppressed due to imminent Planned Break.
        let suppressForPlanned = plannedBreakScheduler.shouldSuppressIntervalBreak(
            now: now,
            plannedBreaks: settings.plannedBreaks,
            calendar: calendar
        )

        let remaining = currentIntervalTargetSeconds - elapsedWorkSeconds
        let upcomingKind = nextBreakKind

        // 10. Wellness Reminders with -8s pre-break avoidance (independent of interval break resets unless user opts in).
        let upcomingBreakSeconds: Int? = suppressForPlanned ? nil : max(0, remaining)
        let dueReminders = wellnessEngine.tick(
            now: now,
            elapsedSeconds: delta,
            config: settings.wellness,
            isSuppressed: false,
            secondsUntilNextBreak: upcomingBreakSeconds
        )
        if !dueReminders.isEmpty {
            effects.append(.showWellnessReminders(dueReminders))
            let muteWellnessSound = settings.wellness.muteDuringScreenRecording && snapshot.isScreenRecording
            if !muteWellnessSound, let firstSound = dueReminders.first(where: { $0.sound != .none })?.sound {
                effects.append(.playSound(firstSound))
            }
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
            if settings.showPreBreakWarning && !preBreakBannerShownForCycle {
                preBreakBannerShownForCycle = true
                effects.append(.showPreBreakHUD(
                    nextKind: upcomingKind,
                    secondsRemaining: remaining,
                    visibleSeconds: settings.preBreakVisibleSeconds
                ))
                if settings.preBreakSound != .none {
                    effects.append(.playSound(settings.preBreakSound))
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

    private func beginBreak(
        kind: BreakKind,
        duration: Int,
        now: Date,
        savedWorkSeconds: Int?,
        isPreview: Bool = false
    ) -> [EngineEffect] {
        let canSkipInitially: Bool
        let skipUnlock: Int
        if kind.isCustom || isPreview {
            canSkipInitially = true
            skipUnlock = 0
        } else {
            switch settings.skipDifficulty {
            case .casual:
                canSkipInitially = true
                skipUnlock = 0
            case .balanced:
                skipUnlock = settings.skipDelaySeconds
                canSkipInitially = skipUnlock == 0
            case .hardcore:
                canSkipInitially = false
                skipUnlock = 0
            }
        }

        let subtitle = messageForBreak(kind: kind)
        let session = ActiveBreakSession(
            kind: kind,
            title: kind.displayTitle,
            subtitle: subtitle,
            startedAt: now,
            totalDuration: max(1, duration),
            remainingSeconds: max(1, duration),
            isCustom: kind.isCustom,
            canSkip: canSkipInitially,
            skipUnlockRemaining: skipUnlock,
            canEndEarly: kind.isCustom || isPreview,
            savedWorkSecondsBeforeCustom: savedWorkSeconds,
            isPreview: isPreview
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

        effects.append(.triggerAutomation(.breakEnd, kind: active.kind, durationSeconds: active.totalDuration))
        if case .long = active.kind {
            effects.append(.triggerAutomation(.longBreakEnd, kind: active.kind, durationSeconds: active.totalDuration))
        }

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
            switch active.kind {
            case .short:
                dailyStats.shortBreaksCompleted += 1
                completedBreaksInCycle += 1
            case .long:
                dailyStats.longBreaksCompleted += 1
                completedBreaksInCycle = 0
            case .standUp:
                dailyStats.standBreaksCompleted += 1
                completedBreaksInCycle = 0
            case .planned(let id, _, _):
                plannedBreakScheduler.markCompleted(id: id)
                completedBreaksInCycle = 0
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
            elapsedWorkSeconds = 0
            dailyStats.currentSessionSeconds = 0
            preBreakBannerShownForCycle = false
            overtimeNudgeShownForCycle = false
            wellnessEngine.handleBreakCompleted(resetTimersAfterBreak: settings.wellness.resetTimersAfterBreak)
            effects.append(.statsUpdated)
        }

        return effects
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
            if let trimmed = customMsg?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
            return nextRotatedMessage(from: settings.customBreakMessages, fallback: "Rest your eyes and breathe slowly.")
        case .planned(let id, _, _):
            if let item = settings.plannedBreaks.first(where: { $0.id == id }),
               !item.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return item.message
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
