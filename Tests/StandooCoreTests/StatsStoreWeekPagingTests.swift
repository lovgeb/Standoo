import XCTest

@testable import StandooCore

final class StatsStoreWeekPagingTests: XCTestCase {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }()

    private func utcDate(year: Int, month: Int, day: Int) -> Date {
        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        return calendar.date(from: comps)!
    }

    func testLoadRecentDaysEndingAtPreviousWeekAndEarliestKey() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-week-paging-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = StatsStore(baseDirectory: tempDir)
        XCTAssertNil(store.earliestRecordedDateKey())

        // Seed 2 days in an earlier week and 1 day in the current week
        let dec18 = DailyStats(dateKey: "2026-12-18", totalActiveSeconds: 3600, completedBreaks: 3, completedSessionLengths: [1200, 1200])
        let dec22 = DailyStats(dateKey: "2026-12-22", totalActiveSeconds: 1800, completedBreaks: 1, completedSessionLengths: [1800])
        let dec30 = DailyStats(dateKey: "2026-12-30", totalActiveSeconds: 2400, completedBreaks: 2, completedSessionLengths: [1200, 1200])

        store.save(dec18)
        store.save(dec22)
        store.save(dec30)
        store.flush()

        XCTAssertEqual(store.earliestRecordedDateKey(), "2026-12-18")

        // Current week ending Dec 30: Dec 24...Dec 30
        let currentEnd = utcDate(year: 2026, month: 12, day: 30)
        let currentWeek = store.loadRecentDays(count: 7, endingAt: currentEnd, calendar: calendar)
        XCTAssertEqual(currentWeek.count, 7)
        XCTAssertEqual(currentWeek.first?.dateKey, "2026-12-24")
        XCTAssertEqual(currentWeek.last?.dateKey, "2026-12-30")
        XCTAssertEqual(currentWeek.last?.totalActiveSeconds, 2400)

        // Previous week ending Dec 23: Dec 17...Dec 23
        let prevEnd = calendar.date(byAdding: .day, value: -7, to: currentEnd)!
        let prevWeek = store.loadRecentDays(count: 7, endingAt: prevEnd, calendar: calendar)
        XCTAssertEqual(prevWeek.count, 7)
        XCTAssertEqual(prevWeek.first?.dateKey, "2026-12-17")
        XCTAssertEqual(prevWeek.last?.dateKey, "2026-12-23")
        XCTAssertEqual(prevWeek[1].dateKey, "2026-12-18")
        XCTAssertEqual(prevWeek[1].totalActiveSeconds, 3600)
        XCTAssertEqual(prevWeek[5].dateKey, "2026-12-22")
        XCTAssertEqual(prevWeek[5].totalActiveSeconds, 1800)

        // Empty day in previous week returns zeroed DailyStats without crashing
        XCTAssertEqual(prevWeek[0].dateKey, "2026-12-17")
        XCTAssertEqual(prevWeek[0].totalActiveSeconds, 0)
        let emptyScore = ScreenScoreCalculator.calculate(stats: prevWeek[0], targetIntervalMinutes: 20)
        XCTAssertFalse(emptyScore.hasActivity)
    }
}
