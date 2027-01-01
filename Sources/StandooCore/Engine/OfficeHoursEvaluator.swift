import Foundation

public enum OfficeHoursEvaluator {
    /// Returns true if the supplied timestamp falls within configured office hours,
    /// properly handling both daytime ranges (09:00-18:00) and overnight shifts (22:00-04:00).
    public static func isWithinOfficeHours(
        at date: Date,
        config: OfficeHoursConfig,
        calendar: Calendar = .current
    ) -> Bool {
        guard config.isEnabled else { return true }

        let comps = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = comps.weekday,
            let hour = comps.hour,
            let minute = comps.minute
        else {
            return true
        }
        let nowMinutes = hour * 60 + minute

        // 1. Check today's schedule directly.
        if let today = config.schedule(for: weekday), today.isEnabled {
            let start = today.startHour * 60 + today.startMinute
            let end = today.endHour * 60 + today.endMinute

            if end > start {
                // Normal daytime shift
                if nowMinutes >= start && nowMinutes < end {
                    return true
                }
            } else {
                // Overnight shift starting today (e.g., 22:00 -> 04:00) or full 24h when equal
                if start == end || nowMinutes >= start {
                    return true
                }
            }
        }

        // 2. Check previous weekday's overnight tail extending into this morning.
        let previousWeekday = weekday == 1 ? 7 : (weekday - 1)
        if let yesterday = config.schedule(for: previousWeekday), yesterday.isEnabled {
            let prevStart = yesterday.startHour * 60 + yesterday.startMinute
            let prevEnd = yesterday.endHour * 60 + yesterday.endMinute
            if prevEnd < prevStart && nowMinutes < prevEnd {
                return true
            }
        }

        return false
    }

    /// Computes the next scheduled office-hours start timestamp strictly after `date`,
    /// handling both daytime and overnight weekday schedules across the 7-day cycle.
    public static func nextOfficeHoursStart(
        after date: Date,
        config: OfficeHoursConfig,
        calendar: Calendar = .current
    ) -> Date? {
        guard config.isEnabled else { return nil }

        for dayOffset in 0...7 {
            guard let candidateDay = calendar.date(byAdding: .day, value: dayOffset, to: date) else {
                continue
            }
            let weekday = calendar.component(.weekday, from: candidateDay)
            guard let schedule = config.schedule(for: weekday), schedule.isEnabled else {
                continue
            }

            var components = calendar.dateComponents([.year, .month, .day], from: candidateDay)
            components.hour = schedule.startHour
            components.minute = schedule.startMinute
            components.second = 0

            if let startDate = calendar.date(from: components), startDate > date {
                return startDate
            }
        }

        return nil
    }
}

public struct OfficeHoursMinuteCache {
    private var cachedMinuteBucket: Int64?
    private var cachedConfig: OfficeHoursConfig?
    private var cachedTimeZone: TimeZone?
    private var cachedCalendarIdentifier: Calendar.Identifier?
    private var cachedResult: Bool = true

    public private(set) var evaluationCount: Int = 0

    public init() {}

    public mutating func isWithinOfficeHours(
        at date: Date,
        config: OfficeHoursConfig,
        calendar: Calendar = .current
    ) -> Bool {
        guard config.isEnabled else { return true }

        let minuteBucket = Int64(floor(date.timeIntervalSinceReferenceDate / 60.0))
        let isCacheHit =
            cachedMinuteBucket == minuteBucket
            && cachedConfig == config
            && cachedTimeZone == calendar.timeZone
            && cachedCalendarIdentifier == calendar.identifier
        if isCacheHit {
            return cachedResult
        }

        evaluationCount += 1
        let result = OfficeHoursEvaluator.isWithinOfficeHours(at: date, config: config, calendar: calendar)
        cachedMinuteBucket = minuteBucket
        cachedConfig = config
        cachedTimeZone = calendar.timeZone
        cachedCalendarIdentifier = calendar.identifier
        cachedResult = result
        return result
    }
}
