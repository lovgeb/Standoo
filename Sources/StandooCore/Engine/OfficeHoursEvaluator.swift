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
}
