import Foundation
import XCTest

@testable import StandooCore

final class Wave4PolicyRefundAndAutomationTests: XCTestCase {
    private var baseDate: Date!
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar = cal
        baseDate = cal.date(from: DateComponents(year: 2026, month: 4, day: 15, hour: 10, minute: 0, second: 0))!
    }

    // MARK: - Solution 1: Hardcore Skip Lock & Per-Break Postpone Cap

    func testHardcoreModeBlocksAdvanceSkipAcrossEngine() {
        var settings = AppSettings.default
        settings.skipDifficulty = .hardcore
        settings.allowAdvanceSkip = true
        settings.dailyAdvanceSkipLimit = 5
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: baseDate)

        var t = baseDate!
        for _ in 0..<120 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.elapsedWorkSeconds, 120)
        XCTAssertFalse(engine.canAdvanceSkipToday)

        let effects = engine.advanceSkipNextBreak(now: t)
        XCTAssertTrue(effects.isEmpty)
        XCTAssertEqual(engine.dailyStats.advanceSkipsUsed, 0)
        XCTAssertEqual(engine.elapsedWorkSeconds, 120)
        XCTAssertEqual(engine.completedBreaksInCycle, 0)
    }

    func testPerBreakPostponeCapInHardcoreAndBalancedModesAndResetOnCycleAndDay() {
        // Hardcore mode allows at most 1 postpone per break cycle even with higher daily limit.
        var hardcoreSettings = AppSettings.default
        hardcoreSettings.skipDifficulty = .hardcore
        hardcoreSettings.dailyPostponeLimit = 5
        hardcoreSettings.shortBreakSeconds = 10
        let hardcoreEngine = BreakSchedulerEngine(settings: hardcoreSettings, calendar: calendar, now: baseDate)

        XCTAssertEqual(hardcoreEngine.maxPostponesPerBreak, 1)
        XCTAssertEqual(hardcoreEngine.postponesRemainingInCurrentCycle, 1)
        XCTAssertTrue(hardcoreEngine.canPostponeCurrentBreak)

        let firstEffects = hardcoreEngine.postponeBreak(by: 300, now: baseDate)
        XCTAssertFalse(firstEffects.isEmpty)
        XCTAssertEqual(hardcoreEngine.dailyStats.postponesUsed, 1)
        XCTAssertEqual(hardcoreEngine.postponesUsedInCurrentCycle, 1)
        XCTAssertEqual(hardcoreEngine.postponesRemainingInCurrentCycle, 0)
        XCTAssertTrue(hardcoreEngine.canPostponeToday)
        XCTAssertFalse(hardcoreEngine.canPostponeCurrentBreak)

        // Second postpone on same break cycle is rejected.
        XCTAssertTrue(hardcoreEngine.postponeBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertEqual(hardcoreEngine.dailyStats.postponesUsed, 1)

        // Completing the break resets postponesUsedInCurrentCycle.
        var t = baseDate!
        _ = hardcoreEngine.startNextBreakNow(now: t)
        for _ in 0..<10 {
            t = t.addingTimeInterval(1)
            _ = hardcoreEngine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertFalse(hardcoreEngine.isOnBreak)
        XCTAssertEqual(hardcoreEngine.postponesUsedInCurrentCycle, 0)
        XCTAssertTrue(hardcoreEngine.canPostponeCurrentBreak)
        XCTAssertFalse(hardcoreEngine.postponeBreak(by: 300, now: t).isEmpty)
        XCTAssertEqual(hardcoreEngine.dailyStats.postponesUsed, 2)

        // Day rollover also resets postponesUsedInCurrentCycle.
        let nextDay = calendar.date(byAdding: .day, value: 1, to: t)!
        hardcoreEngine.syncDayIfNeeded(now: nextDay)
        XCTAssertEqual(hardcoreEngine.postponesUsedInCurrentCycle, 0)
        XCTAssertTrue(hardcoreEngine.canPostponeCurrentBreak)

        // Balanced/Casual mode allows 2 postpones per break cycle.
        var balancedSettings = AppSettings.default
        balancedSettings.skipDifficulty = .balanced
        balancedSettings.dailyPostponeLimit = 5
        balancedSettings.allowAdvanceSkip = true
        let balancedEngine = BreakSchedulerEngine(settings: balancedSettings, calendar: calendar, now: baseDate)

        XCTAssertEqual(balancedEngine.maxPostponesPerBreak, 2)
        XCTAssertFalse(balancedEngine.postponeBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertFalse(balancedEngine.postponeBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertEqual(balancedEngine.postponesUsedInCurrentCycle, 2)
        XCTAssertFalse(balancedEngine.canPostponeCurrentBreak)
        XCTAssertTrue(balancedEngine.postponeBreak(by: 300, now: baseDate).isEmpty)

        // Advance skipping in non-Hardcore mode resets the cycle postpone counter.
        XCTAssertFalse(balancedEngine.advanceSkipNextBreak(now: baseDate).isEmpty)
        XCTAssertEqual(balancedEngine.postponesUsedInCurrentCycle, 0)
        XCTAssertTrue(balancedEngine.canPostponeCurrentBreak)
    }

    func testPostponeActiveBreakEnforcesPerBreakCap() {
        var settings = AppSettings.default
        settings.skipDifficulty = .casual
        settings.dailyPostponeLimit = 5
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: baseDate)

        XCTAssertFalse(engine.postponeBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertFalse(engine.postponeBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertFalse(engine.canPostponeCurrentBreak)

        _ = engine.startNextBreakNow(now: baseDate)
        if case .onBreak(let session) = engine.state {
            XCTAssertFalse(session.canPostpone)
        } else {
            XCTFail("Expected onBreak state")
        }
        XCTAssertTrue(engine.postponeActiveBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertTrue(engine.isOnBreak)
    }

    func testPreBreakCapabilitiesAndFormatterHardcoreAndCycleCapMessaging() {
        let caps = PreBreakCapabilities(
            canPostponeToday: true,
            postponesRemainingToday: 4,
            canAdvanceSkipToday: true,
            advanceSkipsRemainingToday: 3,
            canPostponeCurrentBreak: false,
            postponesRemainingInCurrentCycle: 0,
            maxPostponesPerBreak: 1,
            isAdvanceSkipLockedByHardcore: true
        )
        XCTAssertTrue(caps.canPostponeToday)
        XCTAssertFalse(caps.canPostponeCurrentBreak)
        XCTAssertEqual(caps.postponesRemainingInCurrentCycle, 0)
        XCTAssertEqual(caps.maxPostponesPerBreak, 1)
        XCTAssertFalse(caps.canAdvanceSkipToday)
        XCTAssertTrue(caps.isAdvanceSkipLockedByHardcore)

        let capHelp = MenuBarStateFormatter.postponeHelpText(
            minutes: 5,
            remaining: 4,
            isStateEligible: true,
            remainingInCycle: 0,
            maxPerBreak: 1
        )
        XCTAssertTrue(capHelp.contains("Per-break postpone limit reached"))

        let hardcoreSkipHelp = MenuBarStateFormatter.advanceSkipHelpText(
            remaining: 3,
            isStateEligible: true,
            isHardcoreLocked: true
        )
        XCTAssertTrue(hardcoreSkipHelp.contains("Hardcore"))
    }

    // MARK: - Solution 2: Skip Refund Window & Away Planned Break Credit

    func testRegularSkipRefundedWhenRecoveryBreakCompletesWithinFiveMinutes() {
        var settings = AppSettings.default
        settings.skipDifficulty = .casual
        settings.shortBreakSeconds = 10
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: baseDate)

        // Skip an active break at t = 0
        _ = engine.startNextBreakNow(now: baseDate)
        _ = engine.skipCurrentBreak(now: baseDate)
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 1)
        XCTAssertEqual(engine.screenScore.breakAdherenceScore, 34)  // 40 - 6

        // Complete a recovery break 3 minutes later (180s + 10s = 190s <= 300s)
        var t = baseDate.addingTimeInterval(180)
        _ = engine.startNextBreakNow(now: t)
        for _ in 0..<10 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 0)
        XCTAssertEqual(engine.dailyStats.completedBreaks, 1)
        XCTAssertEqual(engine.screenScore.breakAdherenceScore, 40)
    }

    func testAdvanceSkipRefundedWhenRecoveryBreakCompletesWithinFiveMinutes() {
        var settings = AppSettings.default
        settings.skipDifficulty = .casual
        settings.allowAdvanceSkip = true
        settings.shortBreakSeconds = 10
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: baseDate)

        _ = engine.advanceSkipNextBreak(now: baseDate)
        XCTAssertEqual(engine.dailyStats.advanceSkipsUsed, 1)
        XCTAssertEqual(engine.screenScore.breakAdherenceScore, 36)  // 40 - 4

        // Complete a break 4 minutes later (240s + 10s = 250s <= 300s)
        var t = baseDate.addingTimeInterval(240)
        _ = engine.startNextBreakNow(now: t)
        for _ in 0..<10 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.dailyStats.advanceSkipsUsed, 0)
        XCTAssertEqual(engine.screenScore.breakAdherenceScore, 40)
    }

    func testSkipNotRefundedAfterFiveMinuteWindowExpiresOrOnCustomPreviewCancel() {
        var settings = AppSettings.default
        settings.skipDifficulty = .casual
        settings.shortBreakSeconds = 10
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: baseDate)

        _ = engine.startNextBreakNow(now: baseDate)
        _ = engine.skipCurrentBreak(now: baseDate)
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 1)

        // Cancelling a custom or preview break within 5m must NOT refund.
        let t1 = baseDate.addingTimeInterval(60)
        _ = engine.startCustomBreak(seconds: 30, message: "Stretch", now: t1)
        _ = engine.skipCurrentBreak(now: t1.addingTimeInterval(5))
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 1)

        _ = engine.startCustomBreak(seconds: 8, message: "Preview", now: t1.addingTimeInterval(10), isPreview: true)
        _ = engine.endBreakEarly(now: t1.addingTimeInterval(12))
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 1)

        // Completing a break 6 minutes after skip (360s > 300s) must NOT refund.
        var t = baseDate.addingTimeInterval(360)
        _ = engine.startNextBreakNow(now: t)
        for _ in 0..<10 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 1)
        XCTAssertEqual(engine.screenScore.breakAdherenceScore, 34)
    }

    func testNaturalBreakRestartWithinFiveMinutesRefundsRecentSkip() {
        var settings = AppSettings.default
        settings.skipDifficulty = .casual
        settings.idlePauseThresholdSeconds = 60
        settings.naturalBreakIdleThresholdSeconds = 180
        settings.naturalBreakRestartThresholdSeconds = 300
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: baseDate)

        _ = engine.startNextBreakNow(now: baseDate)
        _ = engine.skipCurrentBreak(now: baseDate)
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 1)

        // Work 120s (2 minutes), then go away/locked for 360s (6 minutes) -> away started at t+120s (<= 300s).
        var t = baseDate!
        for _ in 0..<120 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        // Sleep gap of 360s returns awake at t+360 -> away started at t (120s after skip).
        t = t.addingTimeInterval(360)
        _ = engine.tick(now: t, snapshot: ActivitySnapshot())

        XCTAssertEqual(engine.lastNaturalBreakDecision?.action, .restartedSession)
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 0)
        XCTAssertEqual(engine.screenScore.breakAdherenceScore, 40)
    }

    func testAwayCompletedPlannedBreakCreditsDailyStatsAndHistoryOnce() {
        var settings = AppSettings.default
        let planned = PlannedBreak(
            name: "Midday Lunch",
            icon: "fork.knife",
            hour: 10,
            minute: 10,
            durationSeconds: 300,
            weekdays: [4],  // 2026-04-15 is Wednesday (weekday 4)
            isEnabled: true
        )
        settings.plannedBreaks = [planned]
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: baseDate)

        // User is locked/away across 10:05 -> 10:20 (covers entire 10:10-10:15 planned break).
        let awayTick = baseDate.addingTimeInterval(1200)  // 10:20
        let awayEffects = engine.tick(now: awayTick, snapshot: ActivitySnapshot(isScreenLocked: true))
        XCTAssertTrue(awayEffects.contains(.statsUpdated))
        XCTAssertEqual(engine.dailyStats.completedBreaks, 1)
        XCTAssertEqual(engine.dailyStats.breakHistory.count, 1)
        XCTAssertEqual(engine.dailyStats.breakHistory.first?.title, "Midday Lunch")
        XCTAssertEqual(engine.dailyStats.breakHistory.first?.durationSeconds, 300)
        XCTAssertEqual(engine.dailyStats.breakHistory.first?.outcome, .completed)

        // Returning awake afterwards must not double-credit the planned break.
        let wakeTick = awayTick.addingTimeInterval(60)
        _ = engine.tick(now: wakeTick, snapshot: ActivitySnapshot(isScreenLocked: false))
        XCTAssertEqual(engine.dailyStats.completedBreaks, 1)
        XCTAssertEqual(engine.dailyStats.breakHistory.count, 1)
    }

    // MARK: - Solution 3: URL Parsing, Deduplication & Side-Effect Policy

    func testURLCommandParserSupportsMinutesTogglePauseAndReleaseEndBreak() {
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://pause?minutes=15")!),
            .pause(seconds: 900)
        )
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://pause?seconds=600")!),
            .pause(seconds: 600)
        )
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://postpone?minutes=5")!),
            .postpone(seconds: 300)
        )
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://postpone?seconds=180")!),
            .postpone(seconds: 180)
        )
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://toggle-pause")!),
            .togglePause
        )
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://end-break")!),
            .endBreak
        )
    }

    func testURLCommandDeduplicatorAllowsDistinctSequentialCommandsAndSuppressesDuplicates() {
        var dedup = URLCommandDeduplicator(windowSeconds: 1.0)
        let t0 = baseDate!

        XCTAssertTrue(dedup.shouldAllow(.resume, at: t0))
        // Distinct command 0.2s later is allowed!
        XCTAssertTrue(dedup.shouldAllow(.startNextBreak, at: t0.addingTimeInterval(0.2)))
        // Identical duplicate within window is suppressed.
        XCTAssertFalse(dedup.shouldAllow(.startNextBreak, at: t0.addingTimeInterval(0.5)))
        // Identical command after window expires is allowed again.
        XCTAssertTrue(dedup.shouldAllow(.startNextBreak, at: t0.addingTimeInterval(1.25)))
    }

    func testURLTriggeredSideEffectPolicyInEngine() {
        var settings = AppSettings.default
        settings.lockMacOnBreakStart = true
        let engineAllowed = BreakSchedulerEngine(settings: settings, calendar: calendar, now: baseDate)
        let allowedEffects = engineAllowed.startNextBreakNow(
            now: baseDate,
            isExternalURL: true,
            allowExternalSideEffects: true
        )
        XCTAssertTrue(allowedEffects.contains(.lockScreen))
        XCTAssertTrue(
            allowedEffects.contains { effect in
                if case .triggerAutomation(.breakStart, _, _) = effect { return true }
                return false
            })

        let engineSuppressed = BreakSchedulerEngine(settings: settings, calendar: calendar, now: baseDate)
        let suppressedEffects = engineSuppressed.startNextBreakNow(
            now: baseDate,
            isExternalURL: true,
            allowExternalSideEffects: false
        )
        XCTAssertFalse(suppressedEffects.contains(.lockScreen))
        XCTAssertFalse(
            suppressedEffects.contains { effect in
                if case .triggerAutomation = effect { return true }
                return false
            })
    }
}
