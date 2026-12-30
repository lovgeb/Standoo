import XCTest
@testable import StandooCore

final class BreakSchedulerEngineTests: XCTestCase {
    private var baseDate: Date!

    override func setUp() {
        super.setUp()
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = 30
        comps.hour = 10
        comps.minute = 0
        comps.second = 0
        baseDate = Calendar(identifier: .gregorian).date(from: comps)!
    }

    func testShortToStandUpCycleProgression() {
        var settings = AppSettings.default
        BreakPreset.standooErgonomic.apply(to: &settings) // 20m / 20s, Stand every 3rd
        let engine = BreakSchedulerEngine(settings: settings, calendar: Calendar(identifier: .gregorian), now: baseDate)

        XCTAssertEqual(engine.nextBreakKind, .short)
        _ = engine.startNextBreakNow(now: baseDate)
        XCTAssertTrue(engine.isOnBreak)

        // Complete break 1 (short)
        var t = baseDate!
        for _ in 0..<20 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertEqual(engine.dailyStats.shortBreaksCompleted, 1)
        XCTAssertEqual(engine.nextBreakKind, .short)

        // Complete break 2 (short)
        _ = engine.startNextBreakNow(now: t)
        for _ in 0..<20 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.dailyStats.shortBreaksCompleted, 2)
        XCTAssertEqual(engine.nextBreakKind, .standUp)
    }

    func testTypingHoldPreventsBreakInterruption() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 1
        settings.holdWhileTypingOrDragging = true
        let engine = BreakSchedulerEngine(settings: settings, calendar: Calendar(identifier: .gregorian), now: baseDate)

        var t = baseDate!
        for _ in 0..<60 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot(isTyping: true))
        }
        if case .holdingForInput = engine.state {
            // Expected
        } else {
            XCTFail("Expected holdingForInput state while typing, got \(engine.state)")
        }

        t = t.addingTimeInterval(1)
        _ = engine.tick(now: t, snapshot: ActivitySnapshot(isTyping: false))
        XCTAssertTrue(engine.isOnBreak)
    }

    func testSkipDifficultyPolicies() {
        // Hardcore
        var hardcore = AppSettings.default
        hardcore.skipDifficulty = .hardcore
        let eHard = BreakSchedulerEngine(settings: hardcore, now: baseDate)
        _ = eHard.startNextBreakNow(now: baseDate)
        let skipped = eHard.skipCurrentBreak(now: baseDate)
        XCTAssertTrue(skipped.isEmpty)
        XCTAssertTrue(eHard.isOnBreak)

        // Balanced delay unlock
        var balanced = AppSettings.default
        balanced.skipDifficulty = .balanced
        balanced.skipDelaySeconds = 5
        let eBal = BreakSchedulerEngine(settings: balanced, now: baseDate)
        _ = eBal.startNextBreakNow(now: baseDate)
        XCTAssertTrue(eBal.skipCurrentBreak(now: baseDate).isEmpty)

        var t = baseDate!
        for _ in 0..<5 {
            t = t.addingTimeInterval(1)
            _ = eBal.tick(now: t, snapshot: ActivitySnapshot())
        }
        let allowed = eBal.skipCurrentBreak(now: t)
        XCTAssertFalse(allowed.isEmpty)
        XCTAssertFalse(eBal.isOnBreak)
        XCTAssertEqual(eBal.dailyStats.skippedBreaks, 1)
    }

    func testCustomBreakRestoresPriorCountdown() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 20
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        var t = baseDate!
        for _ in 0..<300 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.elapsedWorkSeconds, 300)

        _ = engine.startCustomBreak(seconds: 60, message: "Quick stretch", now: t)
        XCTAssertTrue(engine.isOnBreak)
        // Skipping a custom break restores the exact interval timer.
        _ = engine.skipCurrentBreak(now: t)
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertEqual(engine.elapsedWorkSeconds, 300)
    }

    func testDailyPostponeLimitAndAdvanceSkipPenalty() {
        var settings = AppSettings.default
        settings.dailyPostponeLimit = 2
        settings.allowAdvanceSkip = true
        settings.dailyAdvanceSkipLimit = 1
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        _ = engine.postponeBreak(by: 300, now: baseDate)
        _ = engine.postponeBreak(by: 300, now: baseDate)
        XCTAssertEqual(engine.dailyStats.postponesUsed, 2)
        XCTAssertFalse(engine.canPostponeToday)
        _ = engine.postponeBreak(by: 300, now: baseDate)
        XCTAssertEqual(engine.dailyStats.postponesUsed, 2)

        _ = engine.advanceSkipNextBreak(now: baseDate)
        XCTAssertEqual(engine.dailyStats.advanceSkipsUsed, 1)
        XCTAssertFalse(engine.canAdvanceSkipToday)
        // Score adherence: 40 - 4 (advance skip) - 2 (1 excess postpone) = 34
        XCTAssertEqual(engine.screenScore.breakAdherenceScore, 34)
    }

    func testResumeFromPauseGuaranteesWarningBuffer() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 10
        settings.preBreakWarningSeconds = 60
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        var t = baseDate!
        for _ in 0..<595 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        _ = engine.pauseManual(for: nil, now: t)
        _ = engine.resumeManual(now: t.addingTimeInterval(5))
        XCTAssertGreaterThanOrEqual(engine.secondsUntilNextBreak, 30)
    }
}
