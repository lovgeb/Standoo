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
        let hasActivity =
            stats.totalActiveSeconds > 0 || stats.currentSessionSeconds > 0 || !stats.completedSessionLengths.isEmpty || stats.completedBreaks > 0
            || stats.skippedBreaks > 0 || stats.advanceSkipsUsed > 0 || stats.postponesUsed > 0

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

public struct ScreenScoreCache {
    private struct ScoreInputKey: Equatable {
        let workIntervalMinutes: Int
        let hasActivity: Bool
        let skippedBreaks: Int
        let advanceSkipsUsed: Int
        let postponesUsed: Int
        let effectiveLongestSessionSeconds: Int
        let effectiveMedianSessionSeconds: Int
    }

    private var cachedScore: ScreenScoreBreakdown?
    private var cachedInputKey: ScoreInputKey?
    private var cachedStatsRevision: Int = -1
    private var cachedIntervalMinutes: Int = -1
    private var cachedSortedDateKey: String = ""
    private var cachedSortedCount: Int = -1
    private var cachedSortedCompleted: [Int] = []

    public private(set) var calculationCount: Int = 0

    public init() {}

    public mutating func score(
        for stats: DailyStats,
        statsRevision: Int,
        targetIntervalMinutes: Int
    ) -> ScreenScoreBreakdown {
        if cachedStatsRevision == statsRevision && cachedIntervalMinutes == targetIntervalMinutes, let cached = cachedScore {
            return cached
        }

        let key = inputKey(for: stats, targetIntervalMinutes: targetIntervalMinutes)
        if cachedInputKey == key, let cached = cachedScore {
            cachedStatsRevision = statsRevision
            cachedIntervalMinutes = targetIntervalMinutes
            return cached
        }

        calculationCount += 1
        let computed = ScreenScoreCalculator.calculate(
            stats: stats,
            targetIntervalMinutes: targetIntervalMinutes
        )
        cachedScore = computed
        cachedInputKey = key
        cachedStatsRevision = statsRevision
        cachedIntervalMinutes = targetIntervalMinutes
        return computed
    }

    private mutating func inputKey(for stats: DailyStats, targetIntervalMinutes: Int) -> ScoreInputKey {
        let hasActivity =
            stats.totalActiveSeconds > 0
            || stats.currentSessionSeconds > 0
            || !stats.completedSessionLengths.isEmpty
            || stats.completedBreaks > 0
            || stats.skippedBreaks > 0
            || stats.advanceSkipsUsed > 0
            || stats.postponesUsed > 0

        guard hasActivity else {
            return ScoreInputKey(
                workIntervalMinutes: targetIntervalMinutes,
                hasActivity: false,
                skippedBreaks: 0,
                advanceSkipsUsed: 0,
                postponesUsed: 0,
                effectiveLongestSessionSeconds: 0,
                effectiveMedianSessionSeconds: 0
            )
        }

        if cachedSortedDateKey != stats.dateKey || cachedSortedCount != stats.completedSessionLengths.count {
            cachedSortedDateKey = stats.dateKey
            cachedSortedCount = stats.completedSessionLengths.count
            cachedSortedCompleted = stats.completedSessionLengths.filter { $0 > 0 }.sorted()
        }

        let (longest, median) = effectiveSessionStats(
            sortedCompleted: cachedSortedCompleted,
            currentSessionSeconds: stats.currentSessionSeconds
        )
        return ScoreInputKey(
            workIntervalMinutes: targetIntervalMinutes,
            hasActivity: true,
            skippedBreaks: stats.skippedBreaks,
            advanceSkipsUsed: stats.advanceSkipsUsed,
            postponesUsed: stats.postponesUsed,
            effectiveLongestSessionSeconds: longest,
            effectiveMedianSessionSeconds: median
        )
    }

    private func effectiveSessionStats(
        sortedCompleted: [Int],
        currentSessionSeconds: Int
    ) -> (longest: Int, median: Int) {
        let count = sortedCompleted.count
        guard currentSessionSeconds > 0 else {
            guard count > 0 else { return (0, 0) }
            let longest = sortedCompleted[count - 1]
            let mid = count / 2
            let median = count % 2 == 1 ? sortedCompleted[mid] : (sortedCompleted[mid - 1] + sortedCompleted[mid]) / 2
            return (longest, median)
        }

        if count == 0 {
            return (currentSessionSeconds, currentSessionSeconds)
        }

        let longest = max(sortedCompleted[count - 1], currentSessionSeconds)
        let totalCount = count + 1
        let mid = totalCount / 2
        let median: Int
        if totalCount % 2 == 1 {
            if currentSessionSeconds <= sortedCompleted[mid - 1] {
                median = sortedCompleted[mid - 1]
            } else if currentSessionSeconds >= sortedCompleted[mid] {
                median = sortedCompleted[mid]
            } else {
                median = currentSessionSeconds
            }
        } else if count == 1 {
            median = (sortedCompleted[0] + currentSessionSeconds) / 2
        } else {
            let low = sortedCompleted[mid - 2]
            let center = sortedCompleted[mid - 1]
            let high = sortedCompleted[mid]
            if currentSessionSeconds <= low {
                median = (low + center) / 2
            } else if currentSessionSeconds <= center {
                median = (currentSessionSeconds + center) / 2
            } else if currentSessionSeconds <= high {
                median = (center + currentSessionSeconds) / 2
            } else {
                median = (center + high) / 2
            }
        }
        return (longest, median)
    }
}
