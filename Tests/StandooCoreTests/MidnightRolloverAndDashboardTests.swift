import XCTest

@testable import StandooCore

final class MidnightRolloverAndDashboardTests: XCTestCase {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }()

    private func utcDate(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0, second: Int = 0) -> Date {
        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        return calendar.date(from: comps)!
    }

    func testTickAcrossMidnightEmitsDayRolledOverWithBufferedStats() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-midnight-rollover-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = StatsStore(baseDirectory: tempDir)
        let beforeMidnight = utcDate(year: 2026, month: 12, day: 30, hour: 23, minute: 59, second: 50)
        let engine = BreakSchedulerEngine(settings: .default, calendar: calendar, now: beforeMidnight)
        let snapshot = ActivitySnapshot(idleSeconds: 0, isScreenLocked: false)

        // Accumulate 8 ticks (< 15 dirty-tick flush threshold) on Dec 30.
        var dirtyTicks = 0
        for step in 1...8 {
            let t = beforeMidnight.addingTimeInterval(TimeInterval(step))
            let effects = engine.tick(now: t, snapshot: snapshot)
            if effects.contains(.statsUpdated) {
                dirtyTicks += 1
            }
        }
        XCTAssertEqual(dirtyTicks, 8)
        XCTAssertEqual(engine.dailyStats.dateKey, "2026-12-30")
        XCTAssertEqual(engine.dailyStats.totalActiveSeconds, 8)

        // Cross midnight into Dec 31.
        let afterMidnight = utcDate(year: 2026, month: 12, day: 31, hour: 0, minute: 0, second: 2)
        let rolloverEffects = engine.tick(now: afterMidnight, snapshot: snapshot)

        var capturedPrevious: DailyStats?
        var capturedNewKey: String?
        for effect in rolloverEffects {
            if case .dayRolledOver(let previous, let newKey) = effect {
                capturedPrevious = previous
                capturedNewKey = newKey
            }
        }

        let previous = try XCTUnwrap(capturedPrevious, "Expected .dayRolledOver effect across midnight")
        XCTAssertEqual(previous.dateKey, "2026-12-30")
        XCTAssertEqual(previous.totalActiveSeconds, 8)
        XCTAssertEqual(capturedNewKey, "2026-12-31")
        XCTAssertEqual(engine.dailyStats.dateKey, "2026-12-31")

        // Persisting the rolled-over snapshot preserves yesterday's buffered ticks.
        store.save(previous)
        store.flush()
        let reloadedYesterday = StatsStore(baseDirectory: tempDir).loadDay(dateKey: "2026-12-30")
        XCTAssertEqual(reloadedYesterday.totalActiveSeconds, 8)
    }

    func testBreakActionsAcrossMidnightEmitDayRolledOver() {
        let day1 = utcDate(year: 2026, month: 12, day: 30, hour: 23, minute: 59, second: 55)
        let day2 = utcDate(year: 2026, month: 12, day: 31, hour: 0, minute: 0, second: 5)

        // postponeBreak across midnight
        let engine1 = BreakSchedulerEngine(
            settings: .default,
            initialStats: DailyStats(dateKey: "2026-12-30", totalActiveSeconds: 120),
            calendar: calendar,
            now: day1
        )
        let postponeEffects = engine1.postponeBreak(by: 60, now: day2)
        XCTAssertTrue(
            postponeEffects.contains { effect in
                if case .dayRolledOver(let prev, let newKey) = effect {
                    return prev.dateKey == "2026-12-30" && prev.totalActiveSeconds == 120 && newKey == "2026-12-31"
                }
                return false
            }
        )

        // advanceSkipNextBreak across midnight
        let engine2 = BreakSchedulerEngine(
            settings: .default,
            initialStats: DailyStats(dateKey: "2026-12-30", totalActiveSeconds: 240),
            calendar: calendar,
            now: day1
        )
        let advanceEffects = engine2.advanceSkipNextBreak(now: day2)
        XCTAssertTrue(
            advanceEffects.contains { effect in
                if case .dayRolledOver(let prev, let newKey) = effect {
                    return prev.dateKey == "2026-12-30" && prev.totalActiveSeconds == 240 && newKey == "2026-12-31"
                }
                return false
            }
        )
    }

    func testSevenDayWindowMergerShiftsNonDestructivelyAtMidnight() {
        let cached: [DailyStats] = [
            DailyStats(dateKey: "2026-12-24", totalActiveSeconds: 100),
            DailyStats(dateKey: "2026-12-25", totalActiveSeconds: 200),
            DailyStats(dateKey: "2026-12-26", totalActiveSeconds: 300),
            DailyStats(dateKey: "2026-12-27", totalActiveSeconds: 400),
            DailyStats(dateKey: "2026-12-28", totalActiveSeconds: 500),
            DailyStats(dateKey: "2026-12-29", totalActiveSeconds: 600),
            DailyStats(dateKey: "2026-12-30", totalActiveSeconds: 700)
        ]
        let newToday = DailyStats(dateKey: "2026-12-31", totalActiveSeconds: 5)

        let shifted = SevenDayWindowMerger.merging(cachedRecentStats: cached, todayStats: newToday)
        XCTAssertEqual(shifted.count, 7)
        XCTAssertEqual(shifted.first?.dateKey, "2026-12-25")
        XCTAssertEqual(shifted[5].dateKey, "2026-12-30")
        XCTAssertEqual(shifted[5].totalActiveSeconds, 700, "Yesterday's stats must be preserved")
        XCTAssertEqual(shifted[6].dateKey, "2026-12-31")
        XCTAssertEqual(shifted[6].totalActiveSeconds, 5)
    }

    func testDailyScoreEntryHasActivityHandlesActiveZeroScoreAndInactiveDays() {
        // Active day with extreme penalties resulting in calculated score 0
        let activeZeroDay = DailyStats(
            dateKey: "2026-12-29",
            totalActiveSeconds: 10_000,
            skippedBreaks: 10,
            completedSessionLengths: [10_000]
        )
        let activeZeroBreakdown = ScreenScoreCalculator.calculate(stats: activeZeroDay, targetIntervalMinutes: 20)
        XCTAssertTrue(activeZeroBreakdown.hasActivity)
        XCTAssertEqual(activeZeroBreakdown.totalScore, 0)

        let inactiveDay = DailyStats(dateKey: "2026-12-28")
        let todayDay = DailyStats(dateKey: "2026-12-30", totalActiveSeconds: 600, currentSessionSeconds: 600)
        let todayBreakdown = ScreenScoreCalculator.calculate(stats: todayDay, targetIntervalMinutes: 20)

        let cache = SevenDayScoreCache()
        let entries = cache.scores(
            recentStats: [inactiveDay, activeZeroDay, todayDay],
            todayDateKey: "2026-12-30",
            todayScore: todayBreakdown.totalScore,
            todayHasActivity: todayBreakdown.hasActivity,
            targetIntervalMinutes: 20
        )

        XCTAssertEqual(entries.count, 3)
        XCTAssertFalse(entries[0].hasActivity)
        XCTAssertEqual(entries[0].totalScore, 0)
        XCTAssertTrue(entries[1].hasActivity, "Active day with score 0 must still report hasActivity == true")
        XCTAssertEqual(entries[1].totalScore, 0)
        XCTAssertTrue(entries[2].hasActivity)
    }

    func testWeeklyStatsSummaryComputesAverageScoreScreenTimeAndBreaks() {
        let stats: [DailyStats] = [
            DailyStats(dateKey: "2026-12-24", totalActiveSeconds: 1800, completedBreaks: 2),
            DailyStats(dateKey: "2026-12-25"),
            DailyStats(dateKey: "2026-12-26", totalActiveSeconds: 3600, completedBreaks: 4)
        ]
        let entries: [DailyScoreEntry] = [
            DailyScoreEntry(dateKey: "2026-12-24", totalScore: 90, hasActivity: true),
            DailyScoreEntry(dateKey: "2026-12-25", totalScore: 0, hasActivity: false),
            DailyScoreEntry(dateKey: "2026-12-26", totalScore: 80, hasActivity: true)
        ]

        let summary = WeeklyStatsSummary(recentStats: stats, scoreEntries: entries)
        XCTAssertEqual(summary.activeDaysCount, 2)
        XCTAssertEqual(summary.averageScore, 85)
        XCTAssertEqual(summary.totalActiveSeconds, 5400)
        XCTAssertEqual(summary.totalCompletedBreaks, 6)

        let emptySummary = WeeklyStatsSummary(
            recentStats: [DailyStats(dateKey: "2026-12-25")],
            scoreEntries: [DailyScoreEntry(dateKey: "2026-12-25", totalScore: 0, hasActivity: false)]
        )
        XCTAssertEqual(emptySummary.activeDaysCount, 0)
        XCTAssertNil(emptySummary.averageScore)
        XCTAssertEqual(emptySummary.totalActiveSeconds, 0)
        XCTAssertEqual(emptySummary.totalCompletedBreaks, 0)
    }
}
