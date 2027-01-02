import Foundation

public enum PlannedBreakAwayState: Equatable {
    case active
    case softIdle
    case hardAway
}

public enum PlannedBreakEvaluation: Equatable {
    case none
    case startNow(PlannedBreak, remainingSeconds: Int)
    case autoCompleted(PlannedBreak)
    case deferred(DeferredPlannedBreakInfo)
}

public final class PlannedBreakScheduler {
    private var trackedDateKey: String = ""
    private var completedTodayIDs: Set<UUID> = []
    private var skippedTodayIDs: Set<UUID> = []
    private var activeWindowCreditByID: [UUID: Int] = [:]
    private var deferredInfo: DeferredPlannedBreakInfo?

    private var cachedDayContext: CalendarDayContext?
    private var cachedTargetsDateKey: String = ""
    private var cachedTargetsTimeZone: TimeZone?
    private var cachedTargetsCalendarIdentifier: Calendar.Identifier?
    private var cachedPlannedBreaks: [PlannedBreak] = []
    private var cachedDayTargets: [(item: PlannedBreak, targetDate: Date)] = []

    public private(set) var targetDateRebuildCount: Int = 0
    public let suppressionWindowSeconds: Int

    public init(suppressionWindowSeconds: Int = 180) {
        self.suppressionWindowSeconds = suppressionWindowSeconds
    }

    public var currentDeferredBreak: DeferredPlannedBreakInfo? {
        deferredInfo
    }

    public func resetDayIfNeeded(
        for date: Date,
        calendar: Calendar = .current,
        dayContext: CalendarDayContext? = nil
    ) {
        let context = resolveDayContext(for: date, calendar: calendar, provided: dayContext)
        if context.dateKey != trackedDateKey {
            trackedDateKey = context.dateKey
            completedTodayIDs.removeAll()
            skippedTodayIDs.removeAll()
            activeWindowCreditByID.removeAll()
            deferredInfo = nil
        }
    }

    public func markCompleted(id: UUID) {
        completedTodayIDs.insert(id)
        activeWindowCreditByID.removeValue(forKey: id)
        if deferredInfo?.plannedBreak.id == id {
            deferredInfo = nil
        }
    }

    public func markSkippedToday(id: UUID) {
        skippedTodayIDs.insert(id)
        activeWindowCreditByID.removeValue(forKey: id)
        if deferredInfo?.plannedBreak.id == id {
            deferredInfo = nil
        }
    }

    /// Returns true if an enabled, unfinished planned break is currently due within its firing grace window.
    public func hasDuePlannedBreak(
        at now: Date,
        plannedBreaks: [PlannedBreak],
        calendar: Calendar = .current,
        dayContext: CalendarDayContext? = nil
    ) -> Bool {
        let context = resolveDayContext(for: now, calendar: calendar, provided: dayContext)
        resetDayIfNeeded(for: now, calendar: calendar, dayContext: context)
        let targets = resolvedTargets(for: context, plannedBreaks: plannedBreaks, calendar: calendar)

        for entry in targets {
            let item = entry.item
            if completedTodayIDs.contains(item.id) || skippedTodayIDs.contains(item.id) {
                continue
            }
            let secondsPastStart = now.timeIntervalSince(entry.targetDate)
            guard secondsPastStart >= 0 else { continue }
            if secondsPastStart <= Double(item.durationSeconds + 7200) || deferredInfo?.plannedBreak.id == item.id {
                return true
            }
        }
        return false
    }

    /// Returns true if an enabled, unfinished planned break is due within suppressionWindowSeconds,
    /// allowing the scheduler to suppress regular interval breaks right before Lunch / Walk / EOD.
    public func shouldSuppressIntervalBreak(
        now: Date,
        plannedBreaks: [PlannedBreak],
        calendar: Calendar = .current,
        dayContext: CalendarDayContext? = nil
    ) -> Bool {
        let context = resolveDayContext(for: now, calendar: calendar, provided: dayContext)
        resetDayIfNeeded(for: now, calendar: calendar, dayContext: context)
        let targets = resolvedTargets(for: context, plannedBreaks: plannedBreaks, calendar: calendar)

        for entry in targets {
            let item = entry.item
            if completedTodayIDs.contains(item.id) || skippedTodayIDs.contains(item.id) {
                continue
            }
            let secondsUntil = entry.targetDate.timeIntervalSince(now)
            if secondsUntil >= -Double(item.durationSeconds) && secondsUntil <= Double(suppressionWindowSeconds) {
                return true
            }
        }
        return false
    }

    public func nextUpcomingPlannedBreak(
        after now: Date,
        plannedBreaks: [PlannedBreak],
        calendar: Calendar = .current,
        dayContext: CalendarDayContext? = nil
    ) -> (item: PlannedBreak, date: Date)? {
        let context = resolveDayContext(for: now, calendar: calendar, provided: dayContext)
        resetDayIfNeeded(for: now, calendar: calendar, dayContext: context)
        let targets = resolvedTargets(for: context, plannedBreaks: plannedBreaks, calendar: calendar)

        var best: (PlannedBreak, Date)?
        for entry in targets {
            let item = entry.item
            if completedTodayIDs.contains(item.id) || skippedTodayIDs.contains(item.id) {
                continue
            }
            let target = entry.targetDate
            if target.timeIntervalSince(now) > -Double(item.durationSeconds) {
                if let currentBest = best {
                    if target < currentBest.1 {
                        best = (item, target)
                    }
                } else {
                    best = (item, target)
                }
            }
        }
        return best
    }

    public func evaluateTick(
        now: Date,
        elapsedSeconds: Int,
        isUserAwayOrLocked: Bool,
        awayInterval: DateInterval? = nil,
        smartPauseReasons: Set<SmartPauseReason>,
        smartPauseCooldownRemaining: Int? = nil,
        plannedBreaks: [PlannedBreak],
        calendar: Calendar = .current
    ) -> PlannedBreakEvaluation {
        let awayState: PlannedBreakAwayState
        if !isUserAwayOrLocked {
            awayState = .active
        } else if awayInterval == nil && !smartPauseReasons.isDisjoint(with: SmartPauseReason.activeEngagementReasons) {
            awayState = .softIdle
        } else {
            awayState = .hardAway
        }
        return evaluateTick(
            now: now,
            elapsedSeconds: elapsedSeconds,
            awayState: awayState,
            awayInterval: awayInterval,
            smartPauseReasons: smartPauseReasons,
            smartPauseCooldownRemaining: smartPauseCooldownRemaining,
            plannedBreaks: plannedBreaks,
            calendar: calendar
        )
    }

    public func evaluateTick(
        now: Date,
        elapsedSeconds: Int,
        awayState: PlannedBreakAwayState,
        awayInterval: DateInterval? = nil,
        smartPauseReasons: Set<SmartPauseReason>,
        smartPauseCooldownRemaining: Int? = nil,
        plannedBreaks: [PlannedBreak],
        calendar: Calendar = .current
    ) -> PlannedBreakEvaluation {
        let context = resolveDayContext(for: now, calendar: calendar, provided: nil)
        resetDayIfNeeded(for: now, calendar: calendar, dayContext: context)
        let targets = resolvedTargets(for: context, plannedBreaks: plannedBreaks, calendar: calendar)

        let activeCooldown = (smartPauseCooldownRemaining ?? 0) > 0 ? smartPauseCooldownRemaining : nil
        let hasActiveEngagement = !smartPauseReasons.isDisjoint(with: SmartPauseReason.activeEngagementReasons)

        for entry in targets {
            let item = entry.item
            if completedTodayIDs.contains(item.id) || skippedTodayIDs.contains(item.id) {
                continue
            }

            let target = entry.targetDate
            let secondsPastStart = now.timeIntervalSince(target)

            // Not due yet.
            guard secondsPastStart >= 0 else { continue }

            // Credit genuine away time (hard away, or soft idle when not actively engaged in screen media/meetings).
            let shouldCreditAway: Bool
            switch awayState {
            case .hardAway:
                shouldCreditAway = true
            case .softIdle:
                shouldCreditAway = !hasActiveEngagement
            case .active:
                shouldCreditAway = false
            }

            if shouldCreditAway {
                let creditSeconds: Int
                if let awayInterval {
                    let overlapStart = max(awayInterval.start, target)
                    let overlapEnd = min(awayInterval.end, now)
                    creditSeconds = max(0, Int(overlapEnd.timeIntervalSince(overlapStart).rounded()))
                } else {
                    creditSeconds = min(max(0, elapsedSeconds), max(0, Int(secondsPastStart.rounded())))
                }

                if creditSeconds > 0 {
                    let updatedCredit = (activeWindowCreditByID[item.id] ?? 0) + creditSeconds
                    activeWindowCreditByID[item.id] = updatedCredit
                    if updatedCredit >= item.durationSeconds {
                        markCompleted(id: item.id)
                        return .autoCompleted(item)
                    }
                }
                return .none
            }

            // Avoid firing stale planned breaks hours late (grace window: duration + 2h).
            if secondsPastStart > Double(item.durationSeconds + 7200) && deferredInfo?.plannedBreak.id != item.id {
                markSkippedToday(id: item.id)
                continue
            }

            let credited = activeWindowCreditByID[item.id] ?? 0
            let remaining = max(1, item.durationSeconds - credited)

            // Respect Smart Pause reasons and post-pause cooldown (defer politely and report why).
            if !smartPauseReasons.isEmpty || activeCooldown != nil {
                let info = DeferredPlannedBreakInfo(
                    plannedBreak: item,
                    reasons: smartPauseReasons,
                    remainingSeconds: remaining,
                    cooldownRemaining: activeCooldown
                )
                deferredInfo = info
                return .deferred(info)
            }

            deferredInfo = nil
            return .startNow(item, remainingSeconds: remaining)
        }

        deferredInfo = nil
        return .none
    }

    private func resolveDayContext(
        for date: Date,
        calendar: Calendar,
        provided: CalendarDayContext?
    ) -> CalendarDayContext {
        if let provided {
            cachedDayContext = provided
            return provided
        }
        if let cached = cachedDayContext, cached.contains(date, calendar: calendar) {
            return cached
        }
        let created = CalendarDayContext(date: date, calendar: calendar)
        cachedDayContext = created
        return created
    }

    private func resolvedTargets(
        for context: CalendarDayContext,
        plannedBreaks: [PlannedBreak],
        calendar: Calendar
    ) -> [(item: PlannedBreak, targetDate: Date)] {
        let isCacheHit =
            cachedTargetsDateKey == context.dateKey
            && cachedTargetsTimeZone == calendar.timeZone
            && cachedTargetsCalendarIdentifier == calendar.identifier
            && cachedPlannedBreaks == plannedBreaks
        if isCacheHit {
            return cachedDayTargets
        }

        targetDateRebuildCount += 1
        var targets: [(item: PlannedBreak, targetDate: Date)] = []
        targets.reserveCapacity(plannedBreaks.count)
        for item in plannedBreaks where item.isEnabled && item.weekdays.contains(context.weekday) {
            let target = targetDate(for: item, context: context, calendar: calendar)
            targets.append((item: item, targetDate: target))
        }
        cachedTargetsDateKey = context.dateKey
        cachedTargetsTimeZone = calendar.timeZone
        cachedTargetsCalendarIdentifier = calendar.identifier
        cachedPlannedBreaks = plannedBreaks
        cachedDayTargets = targets
        return targets
    }

    private func targetDate(for item: PlannedBreak, context: CalendarDayContext, calendar: Calendar) -> Date {
        var comps = DateComponents()
        comps.year = context.year
        comps.month = context.month
        comps.day = context.day
        comps.hour = item.hour
        comps.minute = item.minute
        comps.second = 0
        return calendar.date(from: comps) ?? context.startOfDay
    }
}
