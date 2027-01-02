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

    func testEarliestRecordedDateKeyCachingSaveSkipsEmptyAndForceRescan() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-earliest-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = StatsStore(baseDirectory: tempDir)
        XCTAssertNil(store.earliestRecordedDateKey())
        XCTAssertEqual(store.directoryScanCount, 1)

        // Loading missing days populates empty cached entries; must not affect earliestRecordedDateKey.
        _ = store.loadDay(dateKey: "2026-11-01")
        XCTAssertNil(store.earliestRecordedDateKey())
        XCTAssertEqual(store.directoryScanCount, 1, "Cached earliest date should avoid rescanning disk")

        // Saving an active day updates cached earliest in O(1) without rescanning disk.
        let dec20 = DailyStats(dateKey: "2026-12-20", totalActiveSeconds: 600)
        store.save(dec20)
        XCTAssertEqual(store.earliestRecordedDateKey(), "2026-12-20")
        XCTAssertEqual(store.directoryScanCount, 1)

        let dec10 = DailyStats(dateKey: "2026-12-10", completedBreaks: 1)
        store.save(dec10)
        XCTAssertEqual(store.earliestRecordedDateKey(), "2026-12-10")
        XCTAssertEqual(store.directoryScanCount, 1)

        store.flush()

        // Externally adding an earlier file is picked up on forceRescan: true.
        let externalURL = store.statsDirectory.appendingPathComponent("2026-12-01.json")
        let externalData = try JSONEncoder().encode(DailyStats(dateKey: "2026-12-01", totalActiveSeconds: 120))
        try externalData.write(to: externalURL)

        XCTAssertEqual(store.earliestRecordedDateKey(), "2026-12-10")
        XCTAssertEqual(store.earliestRecordedDateKey(forceRescan: true), "2026-12-01")
        XCTAssertEqual(store.directoryScanCount, 2)
    }

    func testBoundedLRUCacheEvictsOldestEntriesAndReloadsFromDisk() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-lru-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = StatsStore(baseDirectory: tempDir, maxCacheEntries: 60)
        let start = utcDate(year: 2026, month: 1, day: 1)

        // Write 75 days -> cache stays bounded at 60.
        for offset in 0..<75 {
            let date = calendar.date(byAdding: .day, value: offset, to: start)!
            let key = DailyStats.dateKey(for: date, calendar: calendar)
            store.save(DailyStats(dateKey: key, totalActiveSeconds: (offset + 1) * 60))
        }
        store.flush()

        XCTAssertLessThanOrEqual(store.cachedEntryCount, 60)

        // Evicted day 0 must still reload accurately from disk.
        let day0Key = DailyStats.dateKey(for: start, calendar: calendar)
        let reloaded = store.loadDay(dateKey: day0Key)
        XCTAssertEqual(reloaded.totalActiveSeconds, 60)
        XCTAssertLessThanOrEqual(store.cachedEntryCount, 60)
    }

    func testLoadRecentDaysAsyncMatchesSyncAndSeesFreshSavesImmediately() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-async-reads-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = StatsStore(baseDirectory: tempDir)
        let dec28 = DailyStats(dateKey: "2026-12-28", totalActiveSeconds: 1200, completedBreaks: 1)
        let dec30 = DailyStats(dateKey: "2026-12-30", totalActiveSeconds: 2400, completedBreaks: 2)
        store.save(dec28)
        store.save(dec30)
        // Do not call flush() before async read to verify read-after-write consistency.

        let endDate = utcDate(year: 2026, month: 12, day: 30)
        let asyncWeek = await store.loadRecentDaysAsync(count: 7, endingAt: endDate, calendar: calendar)
        let syncWeek = store.loadRecentDays(count: 7, endingAt: endDate, calendar: calendar)

        XCTAssertEqual(asyncWeek, syncWeek)
        XCTAssertEqual(asyncWeek.last?.totalActiveSeconds, 2400)
        let earliest = await store.earliestRecordedDateKeyAsync(forceRescan: false)
        XCTAssertEqual(earliest, "2026-12-28")
    }

    func testEarliestDateKeyBenchmarkWith365FilesUsesO1Cache() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-365-bench-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let seedStore = StatsStore(baseDirectory: tempDir)
        try FileManager.default.createDirectory(at: seedStore.statsDirectory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let start = utcDate(year: 2026, month: 1, day: 1)
        for offset in 0..<365 {
            let date = calendar.date(byAdding: .day, value: offset, to: start)!
            let key = DailyStats.dateKey(for: date, calendar: calendar)
            let stats = DailyStats(dateKey: key, totalActiveSeconds: 1800, completedBreaks: 2)
            let data = try encoder.encode(stats)
            try data.write(to: seedStore.statsDirectory.appendingPathComponent("\(key).json"))
        }

        let coldStore = StatsStore(baseDirectory: tempDir)
        let initialEarliest = await coldStore.earliestRecordedDateKeyAsync(forceRescan: false)
        XCTAssertEqual(initialEarliest, "2026-01-01")
        XCTAssertEqual(coldStore.directoryScanCount, 1)

        // 100 cached calls must perform 0 additional directory scans and run in O(1).
        let cachedStart = Date()
        for _ in 0..<100 {
            XCTAssertEqual(coldStore.earliestRecordedDateKey(), "2026-01-01")
        }
        let cachedElapsed = Date().timeIntervalSince(cachedStart)
        XCTAssertEqual(coldStore.directoryScanCount, 1)
        XCTAssertLessThan(cachedElapsed, 0.1, "100 cached O(1) earliestRecordedDateKey calls should finish well under 100ms")

        // 10 uncached 7-day async loads stay bounded at <= 60 cached entries.
        let endDate = utcDate(year: 2026, month: 12, day: 31)
        for week in 0..<10 {
            let weekEnd = calendar.date(byAdding: .day, value: -(week * 7), to: endDate)!
            let loaded = await coldStore.loadRecentDaysAsync(count: 7, endingAt: weekEnd, calendar: calendar)
            XCTAssertEqual(loaded.count, 7)
        }
        XCTAssertLessThanOrEqual(coldStore.cachedEntryCount, 60)
    }

    func testClearDayClearAllAndExportJSONAndCSV() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-clear-export-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = StatsStore(baseDirectory: tempDir)
        let dec20 = DailyStats(dateKey: "2026-12-20", totalActiveSeconds: 1800, completedBreaks: 2, completedSessionLengths: [900, 900])
        let dec21 = DailyStats(dateKey: "2026-12-21", totalActiveSeconds: 3600, completedBreaks: 4, standBreaksCompleted: 1, completedSessionLengths: [1200])
        store.save(dec20)
        store.save(dec21)
        store.flush()

        // Export JSON
        let jsonURL = tempDir.appendingPathComponent("export.json")
        try store.exportStats(to: jsonURL, format: .json, targetIntervalMinutes: 20)
        let jsonData = try Data(contentsOf: jsonURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decodedDays = try decoder.decode([DailyStats].self, from: jsonData)
        XCTAssertEqual(decodedDays.map(\.dateKey), ["2026-12-20", "2026-12-21"])

        // Export CSV
        let csvURL = tempDir.appendingPathComponent("export.csv")
        try store.exportStats(to: csvURL, format: .csv, targetIntervalMinutes: 20)
        let csvText = try String(contentsOf: csvURL, encoding: .utf8)
        let lines = csvText.split(separator: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].hasPrefix("date,total_active_seconds,completed_breaks"))
        XCTAssertTrue(lines[1].hasPrefix("2026-12-20,1800,2,"))
        XCTAssertTrue(lines[2].hasPrefix("2026-12-21,3600,4,"))

        // Clear single day
        try store.clearDay(dateKey: "2026-12-20")
        XCTAssertEqual(store.loadDay(dateKey: "2026-12-20").totalActiveSeconds, 0)
        XCTAssertEqual(store.earliestRecordedDateKey(), "2026-12-21")

        // Clear all stats
        try store.clearAllStats()
        XCTAssertNil(store.earliestRecordedDateKey())
        XCTAssertEqual(store.loadAllRecordedDays(), [])
    }
}
