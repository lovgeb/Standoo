import Foundation

public struct DailyScoreEntry: Equatable, Identifiable {
    public let dateKey: String
    public let totalScore: Int

    public var id: String { dateKey }
    public var shortLabel: String { String(dateKey.suffix(5)) }

    public init(dateKey: String, totalScore: Int) {
        self.dateKey = dateKey
        self.totalScore = totalScore
    }
}

public final class SevenDayScoreCache {
    private var cachedRecentStats: [DailyStats]?
    private var cachedTodayDateKey: String?
    private var cachedTargetIntervalMinutes: Int?
    private var cachedTodaySlotIndex: Int?
    private var cachedEntriesTemplate: [DailyScoreEntry] = []

    public private(set) var historicalCalculationCount: Int = 0

    public init() {}

    public func scores(
        recentStats: [DailyStats],
        todayDateKey: String,
        todayScore: Int,
        targetIntervalMinutes: Int
    ) -> [DailyScoreEntry] {
        let needsRebuild =
            cachedRecentStats != recentStats
            || cachedTodayDateKey != todayDateKey
            || cachedTargetIntervalMinutes != targetIntervalMinutes
        if needsRebuild {
            rebuildHistoricalCache(
                recentStats: recentStats,
                todayDateKey: todayDateKey,
                targetIntervalMinutes: targetIntervalMinutes
            )
        }

        var result = cachedEntriesTemplate
        if let idx = cachedTodaySlotIndex, idx < result.count {
            result[idx] = DailyScoreEntry(dateKey: todayDateKey, totalScore: todayScore)
        } else if result.isEmpty {
            result = [DailyScoreEntry(dateKey: todayDateKey, totalScore: todayScore)]
        }
        return result
    }

    private func rebuildHistoricalCache(
        recentStats: [DailyStats],
        todayDateKey: String,
        targetIntervalMinutes: Int
    ) {
        cachedRecentStats = recentStats
        cachedTodayDateKey = todayDateKey
        cachedTargetIntervalMinutes = targetIntervalMinutes

        guard !recentStats.isEmpty else {
            cachedTodaySlotIndex = nil
            cachedEntriesTemplate = []
            return
        }

        let todaySlotIndex = recentStats.firstIndex(where: { $0.dateKey == todayDateKey })
        cachedTodaySlotIndex = todaySlotIndex

        var entries: [DailyScoreEntry] = []
        entries.reserveCapacity(recentStats.count)
        for (index, day) in recentStats.enumerated() {
            if index == todaySlotIndex {
                entries.append(DailyScoreEntry(dateKey: todayDateKey, totalScore: 0))
            } else {
                historicalCalculationCount += 1
                let score = ScreenScoreCalculator.calculate(
                    stats: day,
                    targetIntervalMinutes: targetIntervalMinutes
                ).totalScore
                entries.append(DailyScoreEntry(dateKey: day.dateKey, totalScore: score))
            }
        }
        cachedEntriesTemplate = entries
    }
}

public struct UsageRankingItem: Equatable, Identifiable {
    public let id: String
    public let name: String
    public let seconds: Int

    public init(id: String, name: String, seconds: Int) {
        self.id = id
        self.name = name
        self.seconds = seconds
    }
}

public final class UsageRankingCache {
    private var cachedAppUsage: [String: Int]?
    private var cachedAppDisplayNames: [String: String]?
    private var cachedTopApps: [UsageRankingItem] = []

    private var cachedWebsiteUsage: [String: Int]?
    private var cachedTopWebsites: [UsageRankingItem] = []

    public private(set) var appSortCount: Int = 0
    public private(set) var websiteSortCount: Int = 0

    public init() {}

    public func topApps(from stats: DailyStats) -> [UsageRankingItem] {
        if cachedAppUsage != stats.appUsageSeconds || cachedAppDisplayNames != stats.appDisplayNames {
            appSortCount += 1
            cachedAppUsage = stats.appUsageSeconds
            cachedAppDisplayNames = stats.appDisplayNames
            cachedTopApps = stats.appUsageSeconds
                .map { key, secs in
                    UsageRankingItem(id: key, name: stats.appDisplayNames[key] ?? key, seconds: secs)
                }
                .sorted { lhs, rhs in
                    if lhs.seconds != rhs.seconds {
                        return lhs.seconds > rhs.seconds
                    }
                    return lhs.name < rhs.name
                }
        }
        return cachedTopApps
    }

    public func topWebsites(from stats: DailyStats) -> [UsageRankingItem] {
        if cachedWebsiteUsage != stats.websiteUsageSeconds {
            websiteSortCount += 1
            cachedWebsiteUsage = stats.websiteUsageSeconds
            cachedTopWebsites = stats.websiteUsageSeconds
                .map { key, secs in
                    UsageRankingItem(id: key, name: key, seconds: secs)
                }
                .sorted { lhs, rhs in
                    if lhs.seconds != rhs.seconds {
                        return lhs.seconds > rhs.seconds
                    }
                    return lhs.name < rhs.name
                }
        }
        return cachedTopWebsites
    }
}
