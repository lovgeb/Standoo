import Foundation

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
    private var snoozedUntilByID: [UUID: Date] = [:]
    private var activeWindowCreditByID: [UUID: Int] = [:]
    private var deferredInfo: DeferredPlannedBreakInfo?

    public let suppressionWindowSeconds: Int

    public init(suppressionWindowSeconds: Int = 180) {
        self.suppressionWindowSeconds = suppressionWindowSeconds
    }

    public var currentDeferredBreak: DeferredPlannedBreakInfo? {
        deferredInfo
    }

    public func resetDayIfNeeded(for date: Date, calendar: Calendar = .current) {
        let key = DailyStats.dateKey(for: date, calendar: calendar)
        if key != trackedDateKey {
            trackedDateKey = key
            completedTodayIDs.removeAll()
            skippedTodayIDs.removeAll()
            snoozedUntilByID.removeAll()
            activeWindowCreditByID.removeAll()
            deferredInfo = nil
        }
    }

    public func markCompleted(id: UUID) {
        completedTodayIDs.insert(id)
        activeWindowCreditByID.removeValue(forKey: id)
        snoozedUntilByID.removeValue(forKey: id)
        if deferredInfo?.plannedBreak.id == id {
            deferredInfo = nil
        }
    }

    public func markSkippedToday(id: UUID) {
        skippedTodayIDs.insert(id)
        activeWindowCreditByID.removeValue(forKey: id)
        snoozedUntilByID.removeValue(forKey: id)
        if deferredInfo?.plannedBreak.id == id {
            deferredInfo = nil
        }
    }

    public func snooze(id: UUID, until date: Date) {
        snoozedUntilByID[id] = date
        if deferredInfo?.plannedBreak.id == id {
            deferredInfo = nil
        }
    }

    /// Returns true if an enabled, unfinished planned break is due within suppressionWindowSeconds,
    /// allowing the scheduler to suppress regular interval breaks right before Lunch / Walk / EOD.
    public func shouldSuppressIntervalBreak(
        now: Date,
        plannedBreaks: [PlannedBreak],
        calendar: Calendar = .current
    ) -> Bool {
        resetDayIfNeeded(for: now, calendar: calendar)
        guard let weekday = calendar.dateComponents([.weekday], from: now).weekday else {
            return false
        }

        for item in plannedBreaks where item.isEnabled && item.weekdays.contains(weekday) {
            if completedTodayIDs.contains(item.id) || skippedTodayIDs.contains(item.id) {
                continue
            }
            let target = targetDate(for: item, on: now, calendar: calendar)
            let effectiveTarget = snoozedUntilByID[item.id] ?? target
            let secondsUntil = effectiveTarget.timeIntervalSince(now)
            if secondsUntil >= -Double(item.durationSeconds) && secondsUntil <= Double(suppressionWindowSeconds) {
                return true
            }
        }
        return false
    }

    public func nextUpcomingPlannedBreak(
        after now: Date,
        plannedBreaks: [PlannedBreak],
        calendar: Calendar = .current
    ) -> (item: PlannedBreak, date: Date)? {
        resetDayIfNeeded(for: now, calendar: calendar)
        guard let weekday = calendar.dateComponents([.weekday], from: now).weekday else {
            return nil
        }

        var best: (PlannedBreak, Date)?
        for item in plannedBreaks where item.isEnabled && item.weekdays.contains(weekday) {
            if completedTodayIDs.contains(item.id) || skippedTodayIDs.contains(item.id) {
                continue
            }
            let target = snoozedUntilByID[item.id] ?? targetDate(for: item, on: now, calendar: calendar)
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
        smartPauseReasons: Set<SmartPauseReason>,
        plannedBreaks: [PlannedBreak],
        calendar: Calendar = .current
    ) -> PlannedBreakEvaluation {
        resetDayIfNeeded(for: now, calendar: calendar)
        guard let weekday = calendar.dateComponents([.weekday], from: now).weekday else {
            return .none
        }

        for item in plannedBreaks where item.isEnabled && item.weekdays.contains(weekday) {
            if completedTodayIDs.contains(item.id) || skippedTodayIDs.contains(item.id) {
                continue
            }
            if let snoozedUntil = snoozedUntilByID[item.id], now < snoozedUntil {
                continue
            }

            let target = targetDate(for: item, on: now, calendar: calendar)
            let secondsPastStart = now.timeIntervalSince(target)

            // Not due yet.
            guard secondsPastStart >= 0 else { continue }

            // Avoid firing stale planned breaks hours late (grace window: duration + 2h).
            if secondsPastStart > Double(item.durationSeconds + 7200) && deferredInfo?.plannedBreak.id != item.id {
                markSkippedToday(id: item.id)
                continue
            }

            // Credit idle or locked screen time during the planned window.
            if isUserAwayOrLocked && elapsedSeconds > 0 {
                let updatedCredit = (activeWindowCreditByID[item.id] ?? 0) + elapsedSeconds
                activeWindowCreditByID[item.id] = updatedCredit
                if updatedCredit >= item.durationSeconds {
                    markCompleted(id: item.id)
                    return .autoCompleted(item)
                }
                return .none
            }

            let credited = activeWindowCreditByID[item.id] ?? 0
            let remaining = max(1, item.durationSeconds - credited)

            // Respect Smart Pause (defer politely and report why).
            if !smartPauseReasons.isEmpty {
                let info = DeferredPlannedBreakInfo(
                    plannedBreak: item,
                    reasons: smartPauseReasons,
                    remainingSeconds: remaining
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

    private func targetDate(for item: PlannedBreak, on now: Date, calendar: Calendar) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day], from: now)
        comps.hour = item.hour
        comps.minute = item.minute
        comps.second = 0
        return calendar.date(from: comps) ?? now
    }
}
