import Observation
import XCTest

@testable import StandooCore

final class ObservableAndCachingTests: XCTestCase {

    // MARK: - Observation & Equality Guard Regression Tests

    @Observable
    final class MockObservableCoordinator {
        var settings: AppSettings = .default
        var engineState: EngineState = .running
        var secondsUntilNextBreak: Int = 1200
        var nextBreakKind: BreakKind = .short
        var todayStats: DailyStats = DailyStats(dateKey: "2026-12-30")
        var currentScore: ScreenScoreBreakdown = ScreenScoreCalculator.calculate(
            stats: DailyStats(dateKey: "2026-12-30"),
            targetIntervalMinutes: 20
        )

        func syncGuarded(
            engineState: EngineState,
            secondsUntilNextBreak: Int,
            nextBreakKind: BreakKind,
            todayStats: DailyStats,
            currentScore: ScreenScoreBreakdown
        ) {
            if self.engineState != engineState {
                self.engineState = engineState
            }
            if self.secondsUntilNextBreak != secondsUntilNextBreak {
                self.secondsUntilNextBreak = secondsUntilNextBreak
            }
            if self.nextBreakKind != nextBreakKind {
                self.nextBreakKind = nextBreakKind
            }
            if self.todayStats != todayStats {
                self.todayStats = todayStats
            }
            if self.currentScore != currentScore {
                self.currentScore = currentScore
            }
        }
    }

    private final class ChangeCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var _count = 0

        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return _count
        }

        func increment() {
            lock.lock()
            _count += 1
            lock.unlock()
        }
    }

    func testEqualityGuardedSyncDoesNotFireObservationWhenUnchanged() {
        let coordinator = MockObservableCoordinator()
        let counter = ChangeCounter()

        withObservationTracking {
            _ = coordinator.engineState
            _ = coordinator.secondsUntilNextBreak
            _ = coordinator.nextBreakKind
            _ = coordinator.todayStats
            _ = coordinator.currentScore
        } onChange: {
            counter.increment()
        }

        coordinator.syncGuarded(
            engineState: coordinator.engineState,
            secondsUntilNextBreak: coordinator.secondsUntilNextBreak,
            nextBreakKind: coordinator.nextBreakKind,
            todayStats: coordinator.todayStats,
            currentScore: coordinator.currentScore
        )

        XCTAssertEqual(counter.count, 0)
    }

    func testMutatingSecondsUntilNextBreakDoesNotInvalidateSettingsObserver() {
        let coordinator = MockObservableCoordinator()
        let settingsChanges = ChangeCounter()
        let countdownChanges = ChangeCounter()

        withObservationTracking {
            _ = coordinator.settings.workIntervalMinutes
        } onChange: {
            settingsChanges.increment()
        }

        withObservationTracking {
            _ = coordinator.secondsUntilNextBreak
        } onChange: {
            countdownChanges.increment()
        }

        coordinator.syncGuarded(
            engineState: coordinator.engineState,
            secondsUntilNextBreak: 1199,
            nextBreakKind: coordinator.nextBreakKind,
            todayStats: coordinator.todayStats,
            currentScore: coordinator.currentScore
        )

        XCTAssertEqual(settingsChanges.count, 0)
        XCTAssertEqual(countdownChanges.count, 1)

        coordinator.settings.workIntervalMinutes = 25
        XCTAssertEqual(settingsChanges.count, 1)
    }

    // MARK: - StatusBarDisplayState Diffing Tests

    func testStatusBarDiffingSuppressesRedundantUpdatesWithinSameMinute() {
        let first = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .running,
            secondsUntilNextBreak: 1200
        )
        let second = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .running,
            secondsUntilNextBreak: 1141
        )
        let nextMinute = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .running,
            secondsUntilNextBreak: 1140
        )

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.symbolName, "eye")
        XCTAssertEqual(first.title, " 20m")
        XCTAssertFalse(first.appearsDisabled)

        XCTAssertNotEqual(second, nextMinute)
        XCTAssertEqual(nextMinute.title, " 19m")
    }

    func testStatusBarDiffingSubMinuteUpdatesEverySecond() {
        let at59 = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .running,
            secondsUntilNextBreak: 59
        )
        let at58 = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .running,
            secondsUntilNextBreak: 58
        )

        XCTAssertNotEqual(at59, at58)
        XCTAssertEqual(at59.title, " 59s")
        XCTAssertEqual(at58.title, " 58s")
    }

    func testStatusBarDisplayModesAndStates() {
        let timeOnly = StatusBarDisplayState.compute(
            mode: .timeOnly,
            state: .running,
            secondsUntilNextBreak: 900
        )
        XCTAssertNil(timeOnly.symbolName)
        XCTAssertEqual(timeOnly.title, "15m")
        XCTAssertFalse(timeOnly.appearsDisabled)

        let iconOnly = StatusBarDisplayState.compute(
            mode: .iconOnly,
            state: .running,
            secondsUntilNextBreak: 900
        )
        let iconOnlyNextTick = StatusBarDisplayState.compute(
            mode: .iconOnly,
            state: .running,
            secondsUntilNextBreak: 899
        )
        XCTAssertEqual(iconOnly, iconOnlyNextTick)
        XCTAssertEqual(iconOnly.symbolName, "eye")
        XCTAssertEqual(iconOnly.title, "")

        let stopped = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .stopped,
            secondsUntilNextBreak: 0
        )
        XCTAssertEqual(stopped.symbolName, "eye.slash")
        XCTAssertEqual(stopped.title, "")
        XCTAssertTrue(stopped.appearsDisabled)

        let paused = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .manualPaused(until: nil),
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(paused.symbolName, "pause.circle")
        XCTAssertEqual(paused.title, " Paused")
        XCTAssertFalse(paused.appearsDisabled)

        let session = ActiveBreakSession(
            kind: .standUp,
            title: "Stand Up",
            subtitle: "Stretch",
            startedAt: Date(),
            totalDuration: 120,
            remainingSeconds: 45
        )
        let onBreak = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .onBreak(session),
            secondsUntilNextBreak: 45
        )
        XCTAssertEqual(onBreak.symbolName, BreakKind.standUp.symbolName)
        XCTAssertEqual(onBreak.title, " Break 45s")
        XCTAssertFalse(onBreak.appearsDisabled)

        let smartPaused = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .smartPaused(reasons: [.meeting], cooldownRemaining: nil),
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(smartPaused.symbolName, "moon.zzz")
        XCTAssertEqual(smartPaused.title, " Smart Pause")
        XCTAssertFalse(smartPaused.appearsDisabled)

        let smartCooldown = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .smartPaused(reasons: [], cooldownRemaining: 30),
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(smartCooldown.title, " Resume 30s")

        let idleAway = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .idleAway(since: Date()),
            secondsUntilNextBreak: 600
        )
        let offHours = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .outsideOfficeHours,
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(idleAway.symbolName, "eye.circle")
        XCTAssertEqual(idleAway.title, " Away")
        XCTAssertEqual(offHours.symbolName, "clock.badge.xmark")
        XCTAssertNotEqual(idleAway.symbolName, offHours.symbolName)
        XCTAssertEqual(offHours.title, " Off Hours")
        XCTAssertTrue(offHours.appearsDisabled)

        let holding = StatusBarDisplayState.compute(
            mode: .iconAndTime,
            state: .holdingForInput(nextKind: .short),
            secondsUntilNextBreak: 120
        )
        XCTAssertEqual(holding.symbolName, "hand.raised")
        XCTAssertEqual(holding.title, " Hold")
        XCTAssertFalse(holding.appearsDisabled)
    }

    // MARK: - SevenDayScoreCache Memoization Tests

    func testSevenDayScoreCacheMatchesCalculatorAndMemoizesPastSixDays() {
        let pastDays: [DailyStats] = [
            DailyStats(dateKey: "2026-12-24", completedSessionLengths: [1200, 1180]),
            DailyStats(dateKey: "2026-12-25", skippedBreaks: 1, completedSessionLengths: [1500]),
            DailyStats(dateKey: "2026-12-26", advanceSkipsUsed: 2, completedSessionLengths: [1200]),
            DailyStats(dateKey: "2026-12-27", postponesUsed: 3, completedSessionLengths: [1800]),
            DailyStats(dateKey: "2026-12-28", completedSessionLengths: [900, 1100]),
            DailyStats(dateKey: "2026-12-29", skippedBreaks: 2, completedSessionLengths: [2400]),
            DailyStats(dateKey: "2026-12-30", completedSessionLengths: [600])
        ]

        let cache = SevenDayScoreCache()
        let todayKey = "2026-12-30"
        let todayStatsV1 = DailyStats(dateKey: todayKey, currentSessionSeconds: 300)
        let todayScoreV1 = ScreenScoreCalculator.calculate(stats: todayStatsV1, targetIntervalMinutes: 20).totalScore

        let firstResult = cache.scores(
            recentStats: pastDays,
            todayDateKey: todayKey,
            todayScore: todayScoreV1,
            targetIntervalMinutes: 20
        )

        XCTAssertEqual(cache.historicalCalculationCount, 6)
        XCTAssertEqual(firstResult.count, 7)

        for i in 0..<6 {
            let expected = ScreenScoreCalculator.calculate(stats: pastDays[i], targetIntervalMinutes: 20).totalScore
            XCTAssertEqual(firstResult[i].dateKey, pastDays[i].dateKey)
            XCTAssertEqual(firstResult[i].totalScore, expected)
        }
        XCTAssertEqual(firstResult[6], DailyScoreEntry(dateKey: todayKey, totalScore: todayScoreV1))

        // Updating today's score must NOT recalculate the past 6 days.
        let secondResult = cache.scores(
            recentStats: pastDays,
            todayDateKey: todayKey,
            todayScore: 84,
            targetIntervalMinutes: 20
        )
        XCTAssertEqual(cache.historicalCalculationCount, 6)
        XCTAssertEqual(secondResult[6].totalScore, 84)
        for i in 0..<6 {
            XCTAssertEqual(secondResult[i], firstResult[i])
        }

        // Changing targetIntervalMinutes MUST recalculate the past 6 days.
        let thirdResult = cache.scores(
            recentStats: pastDays,
            todayDateKey: todayKey,
            todayScore: 84,
            targetIntervalMinutes: 45
        )
        XCTAssertEqual(cache.historicalCalculationCount, 12)
        for i in 0..<6 {
            let expected = ScreenScoreCalculator.calculate(stats: pastDays[i], targetIntervalMinutes: 45).totalScore
            XCTAssertEqual(thirdResult[i].totalScore, expected)
        }
    }

    func testSevenDayScoreCacheHandlesEmptyRecentStats() {
        let cache = SevenDayScoreCache()
        let result = cache.scores(
            recentStats: [],
            todayDateKey: "2026-12-30",
            todayScore: 95,
            targetIntervalMinutes: 20
        )
        XCTAssertEqual(result, [DailyScoreEntry(dateKey: "2026-12-30", totalScore: 95)])
        XCTAssertEqual(cache.historicalCalculationCount, 0)
    }

    func testSevenDayScoreCacheDoesNotOverwriteHistoricalWeekWithTodayScore() {
        let previousWeek: [DailyStats] = [
            DailyStats(dateKey: "2026-12-17", completedSessionLengths: [1200]),
            DailyStats(dateKey: "2026-12-18", skippedBreaks: 2, completedSessionLengths: [2400]),
            DailyStats(dateKey: "2026-12-19"),
            DailyStats(dateKey: "2026-12-20"),
            DailyStats(dateKey: "2026-12-21", completedSessionLengths: [1000]),
            DailyStats(dateKey: "2026-12-22", completedSessionLengths: [1100]),
            DailyStats(dateKey: "2026-12-23", skippedBreaks: 3, completedSessionLengths: [1500])
        ]
        let cache = SevenDayScoreCache()
        let result = cache.scores(
            recentStats: previousWeek,
            todayDateKey: "2026-12-30",
            todayScore: 99,
            targetIntervalMinutes: 20
        )

        XCTAssertEqual(cache.historicalCalculationCount, 7)
        XCTAssertEqual(result.count, 7)
        let expectedLast = ScreenScoreCalculator.calculate(stats: previousWeek[6], targetIntervalMinutes: 20).totalScore
        XCTAssertEqual(result[6], DailyScoreEntry(dateKey: "2026-12-23", totalScore: expectedLast))
        XCTAssertNotEqual(result[6].totalScore, 99)
    }

    // MARK: - UsageRankingCache Tests

    func testUsageRankingCacheSortsAndCachesAcrossUnrelatedStatsTicks() {
        let cache = UsageRankingCache()
        var stats = DailyStats(
            dateKey: "2026-12-30",
            totalActiveSeconds: 500,
            appUsageSeconds: ["com.apple.Safari": 120, "com.apple.dt.Xcode": 380],
            appDisplayNames: ["com.apple.Safari": "Safari", "com.apple.dt.Xcode": "Xcode"],
            websiteUsageSeconds: ["docs.apple.com": 80, "github.com": 240]
        )

        let apps1 = cache.topApps(from: stats)
        let sites1 = cache.topWebsites(from: stats)

        XCTAssertEqual(apps1.map(\.name), ["Xcode", "Safari"])
        XCTAssertEqual(apps1.map(\.seconds), [380, 120])
        XCTAssertEqual(sites1.map(\.name), ["github.com", "docs.apple.com"])
        XCTAssertEqual(cache.appSortCount, 1)
        XCTAssertEqual(cache.websiteSortCount, 1)

        // Mutating unrelated fields should hit cache without re-sorting.
        stats.totalActiveSeconds = 501
        stats.currentSessionSeconds = 100
        _ = cache.topApps(from: stats)
        _ = cache.topWebsites(from: stats)
        XCTAssertEqual(cache.appSortCount, 1)
        XCTAssertEqual(cache.websiteSortCount, 1)

        // Mutating only appUsageSeconds re-sorts apps but not websites.
        stats.recordAppActive(bundleID: "com.apple.Safari", displayName: "Safari", seconds: 400)
        let apps2 = cache.topApps(from: stats)
        _ = cache.topWebsites(from: stats)
        XCTAssertEqual(apps2.map(\.name), ["Safari", "Xcode"])
        XCTAssertEqual(cache.appSortCount, 2)
        XCTAssertEqual(cache.websiteSortCount, 1)
    }

    // MARK: - Fine-Grained Scalar Observation Tests

    @Observable
    final class MockScalarStatsCoordinator {
        var todayStats: DailyStats = DailyStats(dateKey: "2026-12-30")
        var todayCompletedBreaks: Int = 0
        var todayStandBreaksCompleted: Int = 0
        var todayDateKey: String = "2026-12-30"
        var todayCurrentSessionSeconds: Int = 0
        @ObservationIgnored private var lastSyncedStatsRevision: Int = -1

        func sync(from engine: BreakSchedulerEngine) {
            let revision = engine.statsRevision
            guard lastSyncedStatsRevision != revision else { return }
            lastSyncedStatsRevision = revision
            let latest = engine.dailyStats
            todayStats = latest
            if todayCompletedBreaks != latest.completedBreaks {
                todayCompletedBreaks = latest.completedBreaks
            }
            if todayStandBreaksCompleted != latest.standBreaksCompleted {
                todayStandBreaksCompleted = latest.standBreaksCompleted
            }
            if todayDateKey != latest.dateKey {
                todayDateKey = latest.dateKey
            }
            if todayCurrentSessionSeconds != latest.currentSessionSeconds {
                todayCurrentSessionSeconds = latest.currentSessionSeconds
            }
        }
    }

    func testActiveSecondsMutationDoesNotNotifyCompletedBreakScalarObservers() {
        let calendar = Calendar(identifier: .gregorian)
        let start = Date(timeIntervalSince1970: 1_798_632_000)
        let engine = BreakSchedulerEngine(settings: .default, calendar: calendar, now: start)
        let coordinator = MockScalarStatsCoordinator()
        coordinator.sync(from: engine)

        let completedCounter = ChangeCounter()
        let standCounter = ChangeCounter()
        let sessionCounter = ChangeCounter()

        withObservationTracking {
            _ = coordinator.todayCompletedBreaks
        } onChange: {
            completedCounter.increment()
        }

        withObservationTracking {
            _ = coordinator.todayStandBreaksCompleted
        } onChange: {
            standCounter.increment()
        }

        withObservationTracking {
            _ = coordinator.todayCurrentSessionSeconds
        } onChange: {
            sessionCounter.increment()
        }

        // 10 active 1 Hz ticks mutate totalActiveSeconds & currentSessionSeconds, NOT break counts.
        var now = start
        for _ in 0..<10 {
            now = now.addingTimeInterval(1)
            _ = engine.tick(
                now: now,
                snapshot: ActivitySnapshot(
                    frontmostAppBundleID: "com.apple.dt.Xcode",
                    frontmostAppName: "Xcode",
                    activeBrowserDomain: "github.com"
                )
            )
            coordinator.sync(from: engine)
        }

        XCTAssertEqual(completedCounter.count, 0)
        XCTAssertEqual(standCounter.count, 0)
        XCTAssertEqual(sessionCounter.count, 1)
        XCTAssertEqual(coordinator.todayCurrentSessionSeconds, 10)

        // Completing a stand break notifies both scalar observers.
        _ = engine.startStandBreakNow(now: now)
        let standDuration = engine.settings.standBreakSeconds
        for _ in 0..<standDuration {
            now = now.addingTimeInterval(1)
            _ = engine.tick(now: now, snapshot: ActivitySnapshot())
        }
        coordinator.sync(from: engine)

        XCTAssertEqual(completedCounter.count, 1)
        XCTAssertEqual(standCounter.count, 1)
        XCTAssertEqual(coordinator.todayCompletedBreaks, 1)
        XCTAssertEqual(coordinator.todayStandBreaksCompleted, 1)
    }

    // MARK: - BreakSchedulerEngine Cached ScreenScore & statsRevision Tests

    func testEngineScreenScoreMatchesCalculatorAndSkipsUnchangedTicks() {
        let calendar = Calendar(identifier: .gregorian)
        let start = Date(timeIntervalSince1970: 1_798_632_000)
        var settings = AppSettings.default
        settings.workIntervalMinutes = 20
        let initialStats = DailyStats(
            dateKey: DailyStats.dateKey(for: start, calendar: calendar),
            totalActiveSeconds: 3600,
            completedBreaks: 3,
            completedSessionLengths: [1100, 1200, 1300]
        )
        let engine = BreakSchedulerEngine(settings: settings, initialStats: initialStats, calendar: calendar, now: start)

        // Initial score read computes once.
        let initialScore = engine.screenScore
        XCTAssertEqual(initialScore, ScreenScoreCalculator.calculate(stats: engine.dailyStats, targetIntervalMinutes: 20))
        XCTAssertEqual(engine.screenScoreCalculationCount, 1)

        // Idle/paused ticks do not bump statsRevision or recompute screenScore.
        let revisionBeforeIdle = engine.statsRevision
        _ = engine.pauseManual(for: nil, now: start)
        var now = start
        for _ in 0..<20 {
            now = now.addingTimeInterval(1)
            _ = engine.tick(now: now, snapshot: ActivitySnapshot())
            XCTAssertEqual(engine.screenScore, initialScore)
        }
        XCTAssertEqual(engine.statsRevision, revisionBeforeIdle)
        XCTAssertEqual(engine.screenScoreCalculationCount, 1)

        // Resume and run 100 active ticks while currentSessionSeconds <= 1100 (below min completed session).
        // For sortedCompleted = [1100, 1200, 1300], any current <= 1100 has identical longest (1300) and median (1150).
        _ = engine.resumeManual(now: now)
        let calcsBeforeActive = engine.screenScoreCalculationCount
        for _ in 0..<100 {
            now = now.addingTimeInterval(1)
            _ = engine.tick(now: now, snapshot: ActivitySnapshot())
            let cached = engine.screenScore
            let expected = ScreenScoreCalculator.calculate(stats: engine.dailyStats, targetIntervalMinutes: 20)
            XCTAssertEqual(cached, expected)
        }
        // Only the very first active tick (currentSessionSeconds 0 -> 1) changes median from 1200 to 1150;
        // the remaining 99 active ticks skip ScreenScoreCalculator.calculate completely.
        XCTAssertEqual(engine.screenScoreCalculationCount, calcsBeforeActive + 1)

        // Postpone and push into overtime (> 1300s) -> screenScore updates and matches calculator.
        _ = engine.postponeBreak(by: 1800, now: now)
        for _ in 0..<1300 {
            now = now.addingTimeInterval(1)
            _ = engine.tick(now: now, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(
            engine.screenScore,
            ScreenScoreCalculator.calculate(stats: engine.dailyStats, targetIntervalMinutes: 20)
        )

        // Changing workIntervalMinutes invalidates cache immediately.
        let calcsBeforeIntervalChange = engine.screenScoreCalculationCount
        engine.settings.workIntervalMinutes = 15
        XCTAssertEqual(
            engine.screenScore,
            ScreenScoreCalculator.calculate(stats: engine.dailyStats, targetIntervalMinutes: 15)
        )
        XCTAssertEqual(engine.screenScoreCalculationCount, calcsBeforeIntervalChange + 1)
    }

    // MARK: - SevenDayScoreCache Revision Fast Path Tests

    func testSevenDayScoreCacheSkipsDeepComparisonWithRevisionFastPath() {
        let pastDays: [DailyStats] = [
            DailyStats(dateKey: "2026-12-24", completedSessionLengths: [1200]),
            DailyStats(dateKey: "2026-12-25", skippedBreaks: 1, completedSessionLengths: [1500]),
            DailyStats(dateKey: "2026-12-26", completedSessionLengths: [1100]),
            DailyStats(dateKey: "2026-12-27", postponesUsed: 2, completedSessionLengths: [1400]),
            DailyStats(dateKey: "2026-12-28", completedSessionLengths: [900]),
            DailyStats(dateKey: "2026-12-29", completedSessionLengths: [1200]),
            DailyStats(dateKey: "2026-12-30", completedSessionLengths: [600])
        ]

        let cache = SevenDayScoreCache()
        let first = cache.scores(
            recentStats: pastDays,
            recentStatsRevision: 1,
            todayDateKey: "2026-12-30",
            todayScore: 90,
            targetIntervalMinutes: 20
        )
        XCTAssertEqual(cache.historicalCalculationCount, 6)
        XCTAssertEqual(cache.deepComparisonCount, 0)
        XCTAssertEqual(first.last?.totalScore, 90)
        XCTAssertEqual(
            cache.breakdown(for: "2026-12-25"),
            ScreenScoreCalculator.calculate(stats: pastDays[1], targetIntervalMinutes: 20)
        )

        // Repeated calls with same revision skip both deep comparison and historical recalculation.
        for score in 91...95 {
            let next = cache.scores(
                recentStats: pastDays,
                recentStatsRevision: 1,
                todayDateKey: "2026-12-30",
                todayScore: score,
                targetIntervalMinutes: 20
            )
            XCTAssertEqual(next.last?.totalScore, score)
        }
        XCTAssertEqual(cache.historicalCalculationCount, 6)
        XCTAssertEqual(cache.deepComparisonCount, 0)

        // Revision bump invalidates immediately without deep comparison.
        _ = cache.scores(
            recentStats: pastDays,
            recentStatsRevision: 2,
            todayDateKey: "2026-12-30",
            todayScore: 95,
            targetIntervalMinutes: 20
        )
        XCTAssertEqual(cache.historicalCalculationCount, 12)
        XCTAssertEqual(cache.deepComparisonCount, 0)

        // Date rollover invalidates immediately.
        _ = cache.scores(
            recentStats: pastDays,
            recentStatsRevision: 2,
            todayDateKey: "2026-12-31",
            todayScore: 100,
            targetIntervalMinutes: 20
        )
        XCTAssertEqual(cache.historicalCalculationCount, 19)
        XCTAssertEqual(cache.deepComparisonCount, 0)

        // Target interval change invalidates immediately.
        _ = cache.scores(
            recentStats: pastDays,
            recentStatsRevision: 2,
            todayDateKey: "2026-12-31",
            todayScore: 100,
            targetIntervalMinutes: 30
        )
        XCTAssertEqual(cache.historicalCalculationCount, 26)
        XCTAssertEqual(cache.deepComparisonCount, 0)
    }

    // MARK: - UsageRankingCache Coalescing Refresh Tests

    func testUsageRankingCacheThrottlesContinuousIncrementsAndRefreshesOnKeyChangeOrForce() {
        let cache = UsageRankingCache(refreshInterval: 10)
        let t0 = Date(timeIntervalSince1970: 1_798_632_000)
        var stats = DailyStats(
            dateKey: "2026-12-30",
            appUsageSeconds: ["com.apple.dt.Xcode": 100, "com.apple.Safari": 50],
            appDisplayNames: ["com.apple.dt.Xcode": "Xcode", "com.apple.Safari": "Safari"],
            websiteUsageSeconds: ["github.com": 100, "docs.apple.com": 50]
        )

        _ = cache.topApps(from: stats, now: t0)
        _ = cache.topWebsites(from: stats, now: t0)
        XCTAssertEqual(cache.appSortCount, 1)
        XCTAssertEqual(cache.websiteSortCount, 1)

        // 9 seconds of 1 Hz active increments on existing keys should NOT re-sort.
        for sec in 1...9 {
            stats.recordAppActive(bundleID: "com.apple.dt.Xcode", displayName: "Xcode", seconds: 1)
            stats.recordDomainActive(domain: "github.com", seconds: 1)
            let now = t0.addingTimeInterval(TimeInterval(sec))
            _ = cache.topApps(from: stats, now: now)
            _ = cache.topWebsites(from: stats, now: now)
        }
        XCTAssertEqual(cache.appSortCount, 1)
        XCTAssertEqual(cache.websiteSortCount, 1)

        // At t + 10s, coalesced refresh runs once.
        let t10 = t0.addingTimeInterval(10)
        let appsAt10 = cache.topApps(from: stats, now: t10)
        let sitesAt10 = cache.topWebsites(from: stats, now: t10)
        XCTAssertEqual(cache.appSortCount, 2)
        XCTAssertEqual(cache.websiteSortCount, 2)
        XCTAssertEqual(appsAt10.first?.seconds, 109)
        XCTAssertEqual(sitesAt10.first?.seconds, 109)

        // Adding a new app or domain invalidates immediately even within 1 second.
        let t11 = t0.addingTimeInterval(11)
        stats.recordAppActive(bundleID: "com.figma.Desktop", displayName: "Figma", seconds: 1)
        stats.recordDomainActive(domain: "swift.org", seconds: 1)
        let appsWithNew = cache.topApps(from: stats, now: t11)
        let sitesWithNew = cache.topWebsites(from: stats, now: t11)
        XCTAssertEqual(cache.appSortCount, 3)
        XCTAssertEqual(cache.websiteSortCount, 3)
        XCTAssertEqual(appsWithNew.count, 3)
        XCTAssertEqual(sitesWithNew.count, 3)

        // Explicit forceRefresh bypasses throttle immediately.
        let t12 = t0.addingTimeInterval(12)
        stats.recordAppActive(bundleID: "com.apple.dt.Xcode", displayName: "Xcode", seconds: 5)
        let forcedApps = cache.topApps(from: stats, now: t12, forceRefresh: true)
        XCTAssertEqual(cache.appSortCount, 4)
        XCTAssertEqual(forcedApps.first?.seconds, 114)
    }

    // MARK: - 600-Tick Caching Benchmark

    func testSixHundredTickCachingBenchmarkConfirmsReducedCalculationsAndSorts() {
        let calendar = Calendar(identifier: .gregorian)
        let start = Date(timeIntervalSince1970: 1_798_632_000)
        var settings = AppSettings.default
        settings.workIntervalMinutes = 20

        var appUsage: [String: Int] = [:]
        var appNames: [String: String] = [:]
        var siteUsage: [String: Int] = [:]
        for i in 0..<25 {
            appUsage["com.example.app\(i)"] = (i + 1) * 30
            appNames["com.example.app\(i)"] = "App \(i)"
            siteUsage["site\(i).example.com"] = (i + 1) * 20
        }
        let todayKey = DailyStats.dateKey(for: start, calendar: calendar)
        let populatedStats = DailyStats(
            dateKey: todayKey,
            totalActiveSeconds: 7200,
            completedBreaks: 4,
            completedSessionLengths: [1100, 1150, 1200, 1250],
            appUsageSeconds: appUsage,
            appDisplayNames: appNames,
            websiteUsageSeconds: siteUsage
        )
        let recentDays =
            (0..<6).map { offset in
                DailyStats(
                    dateKey: "2026-12-\(24 + offset)",
                    totalActiveSeconds: 5000,
                    completedSessionLengths: [1000, 1100, 1200, 1300],
                    appUsageSeconds: appUsage,
                    appDisplayNames: appNames,
                    websiteUsageSeconds: siteUsage
                )
            } + [populatedStats]

        let engine = BreakSchedulerEngine(settings: settings, initialStats: populatedStats, calendar: calendar, now: start)
        let scoreCache = SevenDayScoreCache()
        let usageCache = UsageRankingCache(refreshInterval: 10)

        var now = start
        // 300 active ticks + 300 paused ticks = 600 ticks
        for tickIndex in 0..<600 {
            if tickIndex == 300 {
                _ = engine.pauseManual(for: nil, now: now)
            }
            now = now.addingTimeInterval(1)
            let snapshot = ActivitySnapshot(
                frontmostAppBundleID: "com.example.app0",
                frontmostAppName: "App 0",
                activeBrowserDomain: "site0.example.com"
            )
            _ = engine.tick(now: now, snapshot: snapshot)
            let score = engine.screenScore
            _ = scoreCache.scores(
                recentStats: recentDays,
                recentStatsRevision: 1,
                todayDateKey: engine.dailyStats.dateKey,
                todayScore: score.totalScore,
                targetIntervalMinutes: settings.workIntervalMinutes
            )
            _ = usageCache.topApps(from: engine.dailyStats, now: now)
            _ = usageCache.topWebsites(from: engine.dailyStats, now: now)
        }

        // Without caching: 600 screenScore calculations, 600 deep 7-day comparisons, 300 app sorts, 300 website sorts.
        // With caching: <= 2 screenScore calculations, 0 deep 7-day comparisons, <= 31 app/website sorts (1 per 10s while active).
        XCTAssertLessThanOrEqual(engine.screenScoreCalculationCount, 2)
        XCTAssertEqual(scoreCache.historicalCalculationCount, 6)
        XCTAssertEqual(scoreCache.deepComparisonCount, 0)
        XCTAssertLessThanOrEqual(usageCache.appSortCount, 31)
        XCTAssertLessThanOrEqual(usageCache.websiteSortCount, 31)
    }

    // MARK: - Quick Look 1 Hz Leaf Observation Isolation Tests

    @Observable
    final class MockQuickLookCoordinator {
        var engineState: EngineState = .running
        var secondsUntilNextBreak: Int = 1200
        var effectiveIntervalTargetSeconds: Int = 1200
        var nextBreakKind: BreakKind = .short
        var todayCurrentSessionSeconds: Int = 0
        var manualPauseRemainingSeconds: Int?
        var nextOfficeHoursResumeDate: Date?

        func timerStatePresentation() -> TimerStatePresentation {
            TimerStatePresentation(
                state: engineState,
                nextBreakKind: nextBreakKind,
                nextOfficeHoursResumeDate: nextOfficeHoursResumeDate
            )
        }

        func timerLiveReadout(now: Date = Date(), calendar: Calendar = .current) -> TimerLiveReadout {
            TimerLiveReadout(
                state: engineState,
                secondsUntilNextBreak: secondsUntilNextBreak,
                effectiveIntervalTargetSeconds: effectiveIntervalTargetSeconds,
                nextBreakKind: nextBreakKind,
                currentSessionSeconds: todayCurrentSessionSeconds,
                manualPauseRemainingSeconds: manualPauseRemainingSeconds,
                nextOfficeHoursResumeDate: nextOfficeHoursResumeDate,
                now: now,
                calendar: calendar
            )
        }

        func headerBadgeText(now: Date = Date()) -> String {
            let state = engineState
            let pauseRemaining: Int?
            if case .manualPaused = state {
                pauseRemaining = manualPauseRemainingSeconds
            } else {
                pauseRemaining = nil
            }
            return TimerLiveReadout.headerStatusText(
                state: state,
                manualPauseRemainingSeconds: pauseRemaining,
                now: now
            )
        }
    }

    func testThreeHundredActiveOneHzTicksIsolateStaticStateFromLiveReadout() {
        let coordinator = MockQuickLookCoordinator()
        let staticChanges = ChangeCounter()
        let headerChanges = ChangeCounter()
        let liveChanges = ChangeCounter()

        withObservationTracking {
            _ = coordinator.timerStatePresentation()
        } onChange: {
            staticChanges.increment()
        }

        withObservationTracking {
            _ = coordinator.headerBadgeText()
        } onChange: {
            headerChanges.increment()
        }

        for tick in 1...300 {
            withObservationTracking {
                _ = coordinator.timerLiveReadout()
            } onChange: {
                liveChanges.increment()
            }
            coordinator.secondsUntilNextBreak = 1200 - tick
            coordinator.todayCurrentSessionSeconds = tick
        }

        XCTAssertEqual(staticChanges.count, 0)
        XCTAssertEqual(headerChanges.count, 0)
        XCTAssertEqual(liveChanges.count, 300)
    }

    func testManualPauseRemainingSecondsTicksInvalidateLiveReadoutAndHeaderBadgeOnly() {
        let now = Date(timeIntervalSince1970: 1_798_632_000)
        let coordinator = MockQuickLookCoordinator()
        coordinator.engineState = .manualPaused(until: now.addingTimeInterval(600))
        coordinator.manualPauseRemainingSeconds = 600

        let staticChanges = ChangeCounter()
        let headerChanges = ChangeCounter()
        let liveChanges = ChangeCounter()

        withObservationTracking {
            _ = coordinator.timerStatePresentation()
        } onChange: {
            staticChanges.increment()
        }

        withObservationTracking {
            _ = coordinator.headerBadgeText(now: now)
        } onChange: {
            headerChanges.increment()
        }

        withObservationTracking {
            _ = coordinator.timerLiveReadout(now: now)
        } onChange: {
            liveChanges.increment()
        }

        coordinator.manualPauseRemainingSeconds = 599

        XCTAssertEqual(staticChanges.count, 0)
        XCTAssertEqual(headerChanges.count, 1)
        XCTAssertEqual(liveChanges.count, 1)
        XCTAssertEqual(coordinator.headerBadgeText(now: now), "Paused · 09:59")
        XCTAssertEqual(coordinator.timerLiveReadout(now: now).primaryReadout, "09:59")
    }
}
