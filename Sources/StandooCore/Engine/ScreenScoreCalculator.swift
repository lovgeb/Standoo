import Foundation

public enum ScreenScoreCalculator {
    public static let maxSessionDiscipline = 60
    public static let maxBreakAdherence = 40
    public static let skipPenalty = 6
    public static let advanceSkipPenalty = 4
    public static let excessPostponePenalty = 2
    public static let gracePostponesPerDay = 1

    public static func calculate(
        stats: DailyStats,
        targetIntervalMinutes: Int
    ) -> ScreenScoreBreakdown {
        let hasActivity = stats.totalActiveSeconds > 0 ||
            stats.currentSessionSeconds > 0 ||
            !stats.completedSessionLengths.isEmpty ||
            stats.completedBreaks > 0 ||
            stats.skippedBreaks > 0 ||
            stats.advanceSkipsUsed > 0 ||
            stats.postponesUsed > 0

        guard hasActivity else {
            return ScreenScoreBreakdown(
                totalScore: 0,
                sessionDisciplineScore: 0,
                breakAdherenceScore: 0,
                longestSessionSeconds: 0,
                medianSessionSeconds: 0,
                hasActivity: false
            )
        }

        let targetSeconds = max(60, targetIntervalMinutes * 60)

        var sessions = stats.completedSessionLengths.filter { $0 > 0 }
        if stats.currentSessionSeconds > 0 {
            sessions.append(stats.currentSessionSeconds)
        }

        let longest = sessions.max() ?? 0
        let median = calculateMedian(of: sessions)

        // Session discipline (up to 60 points):
        // Starts at 60. Penalizes longest session & median session exceeding target interval.
        var discipline = Double(maxSessionDiscipline)
        if longest > targetSeconds {
            let overtimeRatio = Double(longest - targetSeconds) / Double(targetSeconds)
            let longestPenalty = min(38.0, overtimeRatio * 20.0)
            discipline -= longestPenalty
        }
        if median > targetSeconds {
            let medianOvertimeRatio = Double(median - targetSeconds) / Double(targetSeconds)
            let medianPenalty = min(22.0, medianOvertimeRatio * 18.0)
            discipline -= medianPenalty
        }

        // Break adherence (up to 40 points):
        // Each regular skip deducts 6 pts, each advance skip deducts 4 pts (matching LookAway 2.3),
        // postpones beyond the first grace postpone deduct 2 pts each.
        let regularSkipLoss = stats.skippedBreaks * skipPenalty
        let advanceSkipLoss = stats.advanceSkipsUsed * advanceSkipPenalty
        let excessPostpones = max(0, stats.postponesUsed - gracePostponesPerDay)
        let postponeLoss = excessPostpones * excessPostponePenalty
        let adherence = max(0, maxBreakAdherence - regularSkipLoss - advanceSkipLoss - postponeLoss)

        let clampedDiscipline = max(0, min(maxSessionDiscipline, Int(discipline.rounded())))
        let clampedAdherence = max(0, min(maxBreakAdherence, adherence))
        let total = max(0, min(100, clampedDiscipline + clampedAdherence))

        return ScreenScoreBreakdown(
            totalScore: total,
            sessionDisciplineScore: clampedDiscipline,
            breakAdherenceScore: clampedAdherence,
            longestSessionSeconds: longest,
            medianSessionSeconds: median
        )
    }

    private static func calculateMedian(of values: [Int]) -> Int {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[mid]
        } else {
            return (sorted[mid - 1] + sorted[mid]) / 2
        }
    }
}
