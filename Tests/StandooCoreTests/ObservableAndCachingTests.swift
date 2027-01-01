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
}
