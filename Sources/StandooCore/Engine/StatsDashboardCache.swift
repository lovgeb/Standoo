import Foundation

public struct DailyScoreEntry: Equatable, Identifiable {
    public let dateKey: String
    public let totalScore: Int
    public let hasActivity: Bool

    public var id: String { dateKey }
    public var shortLabel: String { String(dateKey.suffix(5)) }

    public init(dateKey: String, totalScore: Int, hasActivity: Bool = true) {
        self.dateKey = dateKey
        self.totalScore = totalScore
        self.hasActivity = hasActivity
    }
}

public enum SevenDayWindowMerger {
    /// Merges `todayStats` into `cachedRecentStats` without overwriting yesterday's slot at midnight.
    public static func merging(
        cachedRecentStats: [DailyStats],
        todayStats: DailyStats,
        windowSize: Int = 7
    ) -> [DailyStats] {
        guard !cachedRecentStats.isEmpty else {
            return [todayStats]
        }
        var list = cachedRecentStats
        if let idx = list.firstIndex(where: { $0.dateKey == todayStats.dateKey }) {
            list[idx] = todayStats
            return list
        }
        if let last = list.last, todayStats.dateKey > last.dateKey {
            list.append(todayStats)
            let maxCount = max(1, windowSize)
            if list.count > maxCount {
                list = Array(list.suffix(maxCount))
            }
        }
        return list
    }
}

public struct WeeklyStatsSummary: Equatable {
    public let activeDaysCount: Int
    public let averageScore: Int?
    public let totalActiveSeconds: Int
    public let totalCompletedBreaks: Int

    public init(recentStats: [DailyStats], scoreEntries: [DailyScoreEntry]) {
        let activeEntries = scoreEntries.filter(\.hasActivity)
        self.activeDaysCount = activeEntries.count
        if activeEntries.isEmpty {
            self.averageScore = nil
        } else {
            let sum = activeEntries.reduce(0) { $0 + $1.totalScore }
            self.averageScore = Int((Double(sum) / Double(activeEntries.count)).rounded())
        }
        self.totalActiveSeconds = recentStats.reduce(0) { $0 + $1.totalActiveSeconds }
        self.totalCompletedBreaks = recentStats.reduce(0) { $0 + $1.completedBreaks }
    }
}

public final class SevenDayScoreCache {
    private var cachedRecentStats: [DailyStats]?
    private var cachedRecentStatsRevision: Int?
    private var cachedTodayDateKey: String?
    private var cachedTargetIntervalMinutes: Int?
    private var cachedTodaySlotIndex: Int?
    private var cachedEntriesTemplate: [DailyScoreEntry] = []
    private var cachedBreakdownsByDateKey: [String: ScreenScoreBreakdown] = [:]

    public private(set) var historicalCalculationCount: Int = 0
    public private(set) var deepComparisonCount: Int = 0

    public init() {}

    public func scores(
        recentStats: [DailyStats],
        recentStatsRevision: Int? = nil,
        todayDateKey: String,
        todayScore: Int,
        todayHasActivity: Bool? = nil,
        targetIntervalMinutes: Int
    ) -> [DailyScoreEntry] {
        let needsRebuild: Bool
        if let revision = recentStatsRevision {
            needsRebuild =
                cachedRecentStatsRevision != revision
                || cachedTodayDateKey != todayDateKey
                || cachedTargetIntervalMinutes != targetIntervalMinutes
        } else {
            deepComparisonCount += 1
            needsRebuild =
                cachedRecentStatsRevision != nil
                || cachedRecentStats != recentStats
                || cachedTodayDateKey != todayDateKey
                || cachedTargetIntervalMinutes != targetIntervalMinutes
        }

        if needsRebuild {
            rebuildHistoricalCache(
                recentStats: recentStats,
                recentStatsRevision: recentStatsRevision,
                todayDateKey: todayDateKey,
                targetIntervalMinutes: targetIntervalMinutes
            )
        }

        let resolvedTodayHasActivity = todayHasActivity ?? (todayScore > 0)
        var result = cachedEntriesTemplate
        if let idx = cachedTodaySlotIndex, idx < result.count {
            result[idx] = DailyScoreEntry(
                dateKey: todayDateKey,
                totalScore: todayScore,
                hasActivity: resolvedTodayHasActivity
            )
        } else if result.isEmpty {
            result = [
                DailyScoreEntry(
                    dateKey: todayDateKey,
                    totalScore: todayScore,
                    hasActivity: resolvedTodayHasActivity
                )
            ]
        }
        return result
    }

    public func breakdown(for dateKey: String) -> ScreenScoreBreakdown? {
        cachedBreakdownsByDateKey[dateKey]
    }

    private func rebuildHistoricalCache(
        recentStats: [DailyStats],
        recentStatsRevision: Int?,
        todayDateKey: String,
        targetIntervalMinutes: Int
    ) {
        cachedRecentStats = recentStats
        cachedRecentStatsRevision = recentStatsRevision
        cachedTodayDateKey = todayDateKey
        cachedTargetIntervalMinutes = targetIntervalMinutes
        cachedBreakdownsByDateKey.removeAll(keepingCapacity: true)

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
                entries.append(DailyScoreEntry(dateKey: todayDateKey, totalScore: 0, hasActivity: false))
            } else {
                historicalCalculationCount += 1
                let breakdown = ScreenScoreCalculator.calculate(
                    stats: day,
                    targetIntervalMinutes: targetIntervalMinutes
                )
                cachedBreakdownsByDateKey[day.dateKey] = breakdown
                entries.append(
                    DailyScoreEntry(
                        dateKey: day.dateKey,
                        totalScore: breakdown.totalScore,
                        hasActivity: breakdown.hasActivity
                    )
                )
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
    public let refreshInterval: TimeInterval

    private var cachedAppDateKey: String?
    private var cachedAppKeys: Set<String> = []
    private var cachedAppUsage: [String: Int]?
    private var cachedAppDisplayNames: [String: String]?
    private var lastAppRefreshDate: Date?
    private var cachedTopApps: [UsageRankingItem] = []

    private var cachedWebsiteDateKey: String?
    private var cachedWebsiteKeys: Set<String> = []
    private var cachedWebsiteUsage: [String: Int]?
    private var lastWebsiteRefreshDate: Date?
    private var cachedTopWebsites: [UsageRankingItem] = []

    public private(set) var appSortCount: Int = 0
    public private(set) var websiteSortCount: Int = 0

    public init(refreshInterval: TimeInterval = 0) {
        self.refreshInterval = max(0, refreshInterval)
    }

    public func invalidate() {
        cachedAppDateKey = nil
        cachedAppKeys.removeAll(keepingCapacity: true)
        cachedAppUsage = nil
        cachedAppDisplayNames = nil
        lastAppRefreshDate = nil
        cachedWebsiteDateKey = nil
        cachedWebsiteKeys.removeAll(keepingCapacity: true)
        cachedWebsiteUsage = nil
        lastWebsiteRefreshDate = nil
    }

    public func topApps(
        from stats: DailyStats,
        now: Date = Date(),
        forceRefresh: Bool = false
    ) -> [UsageRankingItem] {
        let keysChanged =
            stats.appUsageSeconds.count != cachedAppKeys.count
            || !stats.appUsageSeconds.keys.allSatisfy { cachedAppKeys.contains($0) }
        let isColdOrDayChanged = cachedAppUsage == nil || cachedAppDateKey != stats.dateKey
        let shouldImmediateRefresh = forceRefresh || isColdOrDayChanged || keysChanged

        if !shouldImmediateRefresh && refreshInterval > 0 {
            if let lastRefresh = lastAppRefreshDate, now.timeIntervalSince(lastRefresh) < refreshInterval {
                return cachedTopApps
            }
        }

        if shouldImmediateRefresh || cachedAppUsage != stats.appUsageSeconds || cachedAppDisplayNames != stats.appDisplayNames {
            appSortCount += 1
            cachedAppDateKey = stats.dateKey
            cachedAppKeys = Set(stats.appUsageSeconds.keys)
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
        lastAppRefreshDate = now
        return cachedTopApps
    }

    public func topWebsites(
        from stats: DailyStats,
        now: Date = Date(),
        forceRefresh: Bool = false
    ) -> [UsageRankingItem] {
        let keysChanged =
            stats.websiteUsageSeconds.count != cachedWebsiteKeys.count
            || !stats.websiteUsageSeconds.keys.allSatisfy { cachedWebsiteKeys.contains($0) }
        let isColdOrDayChanged = cachedWebsiteUsage == nil || cachedWebsiteDateKey != stats.dateKey
        let shouldImmediateRefresh = forceRefresh || isColdOrDayChanged || keysChanged

        if !shouldImmediateRefresh && refreshInterval > 0 {
            if let lastRefresh = lastWebsiteRefreshDate, now.timeIntervalSince(lastRefresh) < refreshInterval {
                return cachedTopWebsites
            }
        }

        if shouldImmediateRefresh || cachedWebsiteUsage != stats.websiteUsageSeconds {
            websiteSortCount += 1
            cachedWebsiteDateKey = stats.dateKey
            cachedWebsiteKeys = Set(stats.websiteUsageSeconds.keys)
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
        lastWebsiteRefreshDate = now
        return cachedTopWebsites
    }
}
