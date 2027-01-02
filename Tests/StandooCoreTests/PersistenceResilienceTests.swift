import XCTest

@testable import StandooCore

final class PersistenceResilienceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StandooPersistenceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    func testLegacySettingsJSONWithoutSchemaVersionOrNewKeysDecodesWithDefaults() throws {
        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0.05)
        let legacyJSON = """
            {"hasCompletedOnboarding":true,"workIntervalMinutes":35,"wellness":{"displayDurationSeconds":9}}
            """
        try Data(legacyJSON.utf8).write(to: store.fileURL)

        let loaded = store.load()
        XCTAssertEqual(loaded.schemaVersion, AppSettings.currentSchemaVersion)
        XCTAssertTrue(loaded.hasCompletedOnboarding)
        XCTAssertEqual(loaded.workIntervalMinutes, 35)
        XCTAssertEqual(loaded.wellness.displayDurationSeconds, 9)
        XCTAssertEqual(loaded.shortBreakSeconds, AppSettings.default.shortBreakSeconds)
        XCTAssertEqual(loaded.hotKeys, AppSettings.default.hotKeys)
        XCTAssertEqual(loaded.officeHours, AppSettings.default.officeHours)
    }

    func testCorruptSettingsJSONCreatesBackupAndReturnsDefault() throws {
        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0.05)
        try Data("{ not valid json".utf8).write(to: store.fileURL)

        let loaded = store.load()
        XCTAssertEqual(loaded, AppSettings.default)

        let contents = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertTrue(contents.contains { $0.hasPrefix("settings-") && $0.hasSuffix(".corrupt") })
    }

    func testPartialDailyStatsJSONRestoresDateKeyAndCorruptFileCreatesBackup() throws {
        let store = StatsStore(baseDirectory: tempDir)
        try FileManager.default.createDirectory(at: store.statsDirectory, withIntermediateDirectories: true)

        // Partial payload missing schemaVersion and dateKey
        let partialURL = store.statsDirectory.appendingPathComponent("2026-12-29.json")
        try Data(#"{"totalActiveSeconds":1500,"completedBreaks":4}"#.utf8).write(to: partialURL)

        let partial = store.loadDay(dateKey: "2026-12-29")
        XCTAssertEqual(partial.dateKey, "2026-12-29")
        XCTAssertEqual(partial.schemaVersion, DailyStats.currentSchemaVersion)
        XCTAssertEqual(partial.totalActiveSeconds, 1500)
        XCTAssertEqual(partial.completedBreaks, 4)
        XCTAssertEqual(partial.skippedBreaks, 0)

        // Corrupt daily stats file
        let corruptURL = store.statsDirectory.appendingPathComponent("2026-12-30.json")
        try Data("corrupt-payload".utf8).write(to: corruptURL)

        let fallback = store.loadDay(dateKey: "2026-12-30")
        XCTAssertEqual(fallback.dateKey, "2026-12-30")
        XCTAssertEqual(fallback.totalActiveSeconds, 0)

        let files = try FileManager.default.contentsOfDirectory(atPath: store.statsDirectory.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("2026-12-30-") && $0.hasSuffix(".corrupt") })
    }

    func testSettingsStoreDebouncedCoalescingCompactJSONAndFlush() throws {
        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0.25)

        // Burst of 50 rapid edits -> flush writes only latest snapshot
        for i in 1...50 {
            var s = AppSettings.default
            s.workIntervalMinutes = 10 + i
            store.save(s)
        }
        store.flush()

        let raw = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertFalse(raw.contains("\n"), "Expected compact JSON without newlines")

        let reloaded = SettingsStore(baseDirectory: tempDir).load()
        XCTAssertEqual(reloaded.workIntervalMinutes, 60)
        XCTAssertEqual(reloaded.schemaVersion, AppSettings.currentSchemaVersion)
    }

    func testStatsStoreAsyncWriteCompactISO8601AndFlush() throws {
        let store = StatsStore(baseDirectory: tempDir)
        let now = Date(timeIntervalSince1970: 1_767_100_000)
        var stats = DailyStats(dateKey: "2026-12-30", totalActiveSeconds: 1800, completedBreaks: 2)
        stats.breakHistory.append(
            BreakEventRecord(timestamp: now, kindKey: "short", title: "Eye Break", durationSeconds: 20, outcome: .completed)
        )

        store.save(stats)
        // Synchronous cache update immediately visible
        XCTAssertEqual(store.loadDay(dateKey: "2026-12-30").totalActiveSeconds, 1800)

        store.flush()
        let fileURL = store.statsDirectory.appendingPathComponent("2026-12-30.json")
        let raw = try String(contentsOf: fileURL, encoding: .utf8)
        XCTAssertFalse(raw.contains("\n"), "Expected compact JSON without newlines")

        let freshStore = StatsStore(baseDirectory: tempDir)
        let loaded = freshStore.loadDay(dateKey: "2026-12-30")
        XCTAssertEqual(loaded.totalActiveSeconds, 1800)
        XCTAssertEqual(loaded.completedBreaks, 2)
        XCTAssertEqual(loaded.breakHistory.count, 1)
    }

    func testDailyStatsHasActivityCoversEachFieldIndividually() {
        XCTAssertFalse(DailyStats(dateKey: "2026-12-30").hasActivity)
        XCTAssertTrue(DailyStats(dateKey: "2026-12-30", totalActiveSeconds: 1).hasActivity)
        XCTAssertTrue(DailyStats(dateKey: "2026-12-30", currentSessionSeconds: 1).hasActivity)
        XCTAssertTrue(DailyStats(dateKey: "2026-12-30", completedSessionLengths: [60]).hasActivity)
        XCTAssertTrue(DailyStats(dateKey: "2026-12-30", completedBreaks: 1).hasActivity)
        XCTAssertTrue(DailyStats(dateKey: "2026-12-30", skippedBreaks: 1).hasActivity)
        XCTAssertTrue(DailyStats(dateKey: "2026-12-30", advanceSkipsUsed: 1).hasActivity)
        XCTAssertTrue(DailyStats(dateKey: "2026-12-30", postponesUsed: 1).hasActivity)
    }

    func testSettingsStoreCollisionSuffixedBackupsAndDirectoryRecreationRetry() throws {
        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0)
        let fixedNow = Date(timeIntervalSince1970: 1_767_100_000)

        var s1 = AppSettings.default
        s1.workIntervalMinutes = 25
        _ = store.saveSync(s1)

        // Two resets at the exact same timestamp produce collision-suffixed backups (-1).
        let reset1 = try store.resetToDefaults(now: fixedNow)
        let reset2 = try store.resetToDefaults(now: fixedNow)
        let backup1 = try XCTUnwrap(reset1.backupURL)
        let backup2 = try XCTUnwrap(reset2.backupURL)
        XCTAssertNotEqual(backup1.lastPathComponent, backup2.lastPathComponent)
        XCTAssertTrue(backup2.lastPathComponent.hasSuffix("-1.json"))

        // Removing base directory after initial write triggers directory-recreation retry.
        try FileManager.default.removeItem(at: tempDir)
        let retryResult = store.saveSync(s1)
        if case .failure(let error) = retryResult {
            XCTFail("Expected directory-recreation retry to succeed, got \(error)")
        }
        XCTAssertEqual(store.load().workIntervalMinutes, 25)
    }
}
