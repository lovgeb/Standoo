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
        BreakPreset.standooErgonomic.apply(to: &settings)  // 20m / 20s, Stand every 3rd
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

    func testWellnessPresetMonotonicCycleProgression() {
        var settings = AppSettings.default
        BreakPreset.wellness.apply(to: &settings)  // Long every 2, Stand-Up every 4
        settings.shortBreakSeconds = 10
        settings.longBreakSeconds = 15
        settings.standBreakSeconds = 15
        let cal = Calendar(identifier: .gregorian)
        let engine = BreakSchedulerEngine(settings: settings, calendar: cal, now: baseDate)

        let expected: [BreakKind] = [.short, .long, .short, .standUp, .short, .long, .short, .standUp]
        var t = baseDate!
        for (idx, expectedKind) in expected.enumerated() {
            XCTAssertEqual(engine.nextBreakKind, expectedKind, "Mismatch at break \(idx + 1)")
            _ = engine.startNextBreakNow(now: t)
            let duration: Int
            if case .onBreak(let session) = engine.state {
                duration = session.totalDuration
            } else {
                XCTFail("Expected onBreak state")
                return
            }
            for _ in 0..<duration {
                t = t.addingTimeInterval(1)
                _ = engine.tick(now: t, snapshot: ActivitySnapshot())
            }
            XCTAssertFalse(engine.isOnBreak)
        }
        XCTAssertEqual(engine.completedBreaksInCycle, 8)

        // Planned and custom breaks must neither advance nor reset completedBreaksInCycle.
        let planned = PlannedBreak(name: "Walk", icon: "figure.walk", hour: 15, minute: 0, durationSeconds: 10, weekdays: [4], isEnabled: true)
        _ = engine.startPlannedBreakNow(planned, remainingSeconds: 10, now: t)
        for _ in 0..<10 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.completedBreaksInCycle, 8)

        _ = engine.startCustomBreak(seconds: 10, message: "Stretch", now: t)
        for _ in 0..<10 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.completedBreaksInCycle, 8)

        // Restart resets completedBreaksInCycle.
        _ = engine.restart(now: t)
        XCTAssertEqual(engine.completedBreaksInCycle, 0)
    }

    func testAtomicPostponeActiveBreak() {
        var settings = AppSettings.default
        BreakPreset.standooErgonomic.apply(to: &settings)  // Stand every 3rd
        settings.skipDifficulty = .casual
        settings.dailyPostponeLimit = 3
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        // Advance to break 3 (.standUp)
        var t = baseDate!
        for _ in 0..<2 {
            _ = engine.startNextBreakNow(now: t)
            for _ in 0..<20 {
                t = t.addingTimeInterval(1)
                _ = engine.tick(now: t, snapshot: ActivitySnapshot())
            }
        }
        XCTAssertEqual(engine.nextBreakKind, .standUp)

        // Work 120s so currentSessionSeconds is non-zero
        for _ in 0..<120 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.dailyStats.currentSessionSeconds, 120)

        // Start .standUp break and postpone it atomically by 5m (300s)
        _ = engine.startNextBreakNow(now: t)
        XCTAssertTrue(engine.isOnBreak)
        if case .onBreak(let session) = engine.state {
            XCTAssertTrue(session.canPostpone)
        } else {
            XCTFail("Expected onBreak state")
        }

        let effects = engine.postponeActiveBreak(by: 300, now: t)
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertEqual(engine.state, .running)
        XCTAssertEqual(engine.dailyStats.postponesUsed, 1)
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 0)
        XCTAssertEqual(engine.nextBreakKind, .standUp)
        XCTAssertEqual(engine.secondsUntilNextBreak, 300)
        XCTAssertEqual(engine.dailyStats.currentSessionSeconds, 120)
        XCTAssertTrue(effects.contains(.endBreakOverlay(completed: false, kind: .standUp)))
        XCTAssertTrue(effects.contains(.statsUpdated))
        // First postpone is grace postpone -> 0 adherence deduction.
        XCTAssertEqual(engine.screenScore.breakAdherenceScore, 40)

        // Second active postpone deducts only 2 points (excess postpone), zero skip penalty.
        _ = engine.startNextBreakNow(now: t)
        _ = engine.postponeActiveBreak(by: 300, now: t)
        XCTAssertEqual(engine.dailyStats.postponesUsed, 2)
        XCTAssertEqual(engine.dailyStats.skippedBreaks, 0)
        XCTAssertEqual(engine.screenScore.breakAdherenceScore, 38)
    }

    func testPostponeActiveBreakRejectsExhaustedQuotaLockedHardcoreAndPlanned() {
        // Exhausted quota
        var quotaSettings = AppSettings.default
        quotaSettings.skipDifficulty = .casual
        quotaSettings.dailyPostponeLimit = 1
        let eQuota = BreakSchedulerEngine(settings: quotaSettings, now: baseDate)
        _ = eQuota.postponeBreak(by: 300, now: baseDate)
        XCTAssertFalse(eQuota.canPostponeToday)
        _ = eQuota.startNextBreakNow(now: baseDate)
        if case .onBreak(let session) = eQuota.state {
            XCTAssertFalse(session.canPostpone)
        }
        XCTAssertTrue(eQuota.postponeActiveBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertTrue(eQuota.isOnBreak)
        XCTAssertEqual(eQuota.dailyStats.skippedBreaks, 0)

        // Hardcore mode
        var hardcore = AppSettings.default
        hardcore.skipDifficulty = .hardcore
        let eHard = BreakSchedulerEngine(settings: hardcore, now: baseDate)
        _ = eHard.startNextBreakNow(now: baseDate)
        XCTAssertTrue(eHard.postponeActiveBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertTrue(eHard.isOnBreak)

        // Balanced with skipUnlockRemaining > 0
        var balanced = AppSettings.default
        balanced.skipDifficulty = .balanced
        balanced.skipDelaySeconds = 5
        let eBal = BreakSchedulerEngine(settings: balanced, now: baseDate)
        _ = eBal.startNextBreakNow(now: baseDate)
        XCTAssertTrue(eBal.postponeActiveBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertTrue(eBal.isOnBreak)

        // Planned break excluded from active postpone
        var casual = AppSettings.default
        casual.skipDifficulty = .casual
        let ePlanned = BreakSchedulerEngine(settings: casual, now: baseDate)
        let lunch = PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 600, weekdays: [4], isEnabled: true)
        _ = ePlanned.startPlannedBreakNow(lunch, remainingSeconds: 600, now: baseDate)
        if case .onBreak(let session) = ePlanned.state {
            XCTAssertFalse(session.canPostpone)
        }
        XCTAssertTrue(ePlanned.postponeActiveBreak(by: 300, now: baseDate).isEmpty)
        XCTAssertTrue(ePlanned.isOnBreak)
    }

    func testAdditiveEarlyPostponeNeverShortensRemainingTime() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 20  // 1200s
        settings.dailyPostponeLimit = 5
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        // Advance 300s -> 900s remaining
        var t = baseDate!
        for _ in 0..<300 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.secondsUntilNextBreak, 900)

        _ = engine.postponeBreak(by: 300, now: t)
        XCTAssertEqual(engine.secondsUntilNextBreak, 1200)

        // Fresh engine with 1100s remaining -> +300s becomes 1400s
        let engine2 = BreakSchedulerEngine(settings: settings, now: baseDate)
        var t2 = baseDate!
        for _ in 0..<100 {
            t2 = t2.addingTimeInterval(1)
            _ = engine2.tick(now: t2, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine2.secondsUntilNextBreak, 1100)
        _ = engine2.postponeBreak(by: 300, now: t2)
        XCTAssertEqual(engine2.secondsUntilNextBreak, 1400)

        // Restart resets postpone extension
        _ = engine2.restart(now: t2)
        XCTAssertEqual(engine2.secondsUntilNextBreak, 1200)
    }

    func testStoppedStateGuardsNonPreviewBreaks() {
        let engine = BreakSchedulerEngine(settings: .default, now: baseDate)
        _ = engine.stop()
        XCTAssertEqual(engine.state, .stopped)

        let planned = PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 600, weekdays: [4], isEnabled: true)
        XCTAssertTrue(engine.startNextBreakNow(now: baseDate).isEmpty)
        XCTAssertEqual(engine.state, .stopped)
        XCTAssertTrue(engine.startLongBreakNow(now: baseDate).isEmpty)
        XCTAssertEqual(engine.state, .stopped)
        XCTAssertTrue(engine.startStandBreakNow(now: baseDate).isEmpty)
        XCTAssertEqual(engine.state, .stopped)
        XCTAssertTrue(engine.startCustomBreak(seconds: 60, message: "Test", now: baseDate, isPreview: false).isEmpty)
        XCTAssertEqual(engine.state, .stopped)
        XCTAssertTrue(engine.startPlannedBreakNow(planned, remainingSeconds: 600, now: baseDate).isEmpty)
        XCTAssertEqual(engine.state, .stopped)

        // Preview breaks still work while stopped
        let previewEffects = engine.startCustomBreak(seconds: 8, message: "Preview", now: baseDate, isPreview: true)
        XCTAssertFalse(previewEffects.isEmpty)
        XCTAssertTrue(engine.isOnBreak)
    }

    func testSmartPauseFreezesSessionTimeAndSkipsPreserveSessionTime() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 1  // 60s
        settings.showOvertimeNudge = true
        settings.overtimeNudgeMinutes = 1  // threshold = 120s
        settings.pauseDuringMeetings = true
        settings.allowAdvanceSkip = true
        settings.skipDifficulty = .casual
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        var t = baseDate!
        // Work 30s focused
        for _ in 0..<30 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot(frontmostAppBundleID: "com.apple.dt.Xcode", frontmostAppName: "Xcode"))
        }
        XCTAssertEqual(engine.dailyStats.totalActiveSeconds, 30)
        XCTAssertEqual(engine.dailyStats.currentSessionSeconds, 30)

        // Spend 200s in a Smart-Paused meeting -> totalActiveSeconds grows, currentSessionSeconds stays 30, no overtime nudge
        var sawOvertimeNudge = false
        for _ in 0..<200 {
            t = t.addingTimeInterval(1)
            let effects = engine.tick(
                now: t,
                snapshot: ActivitySnapshot(
                    isCameraActive: true,
                    frontmostAppBundleID: "us.zoom.xos",
                    frontmostAppName: "Zoom",
                    activeBrowserDomain: "meet.google.com"
                )
            )
            if effects.contains(where: {
                if case .showOvertimeNudge = $0 { return true }
                return false
            }) {
                sawOvertimeNudge = true
            }
        }
        XCTAssertFalse(sawOvertimeNudge)
        XCTAssertEqual(engine.dailyStats.totalActiveSeconds, 230)
        XCTAssertEqual(engine.dailyStats.currentSessionSeconds, 30)
        XCTAssertEqual(engine.dailyStats.appUsageSeconds["us.zoom.xos"], 200)
        XCTAssertEqual(engine.dailyStats.websiteUsageSeconds["meet.google.com"], 200)

        // Advance skip resets elapsedWorkSeconds to 0 but preserves currentSessionSeconds
        _ = engine.advanceSkipNextBreak(now: t)
        XCTAssertEqual(engine.elapsedWorkSeconds, 0)
        XCTAssertEqual(engine.dailyStats.currentSessionSeconds, 30)

        // Skip active break also preserves currentSessionSeconds
        _ = engine.startNextBreakNow(now: t)
        _ = engine.skipCurrentBreak(now: t)
        XCTAssertEqual(engine.elapsedWorkSeconds, 0)
        XCTAssertEqual(engine.dailyStats.currentSessionSeconds, 30)
    }

    func testTemporaryPauseExpiryBufferAndUndoNaturalBreakToggle() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 10
        settings.preBreakWarningSeconds = 60
        settings.naturalBreakIdleThresholdSeconds = 180
        settings.naturalBreakRestartThresholdSeconds = 300
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        var t = baseDate!
        for _ in 0..<595 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        _ = engine.pauseManual(for: 10, now: t)
        t = t.addingTimeInterval(10)
        _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        XCTAssertGreaterThanOrEqual(engine.secondsUntilNextBreak, 30)

        // Sleep 10 minutes with idleStartDate == nil -> triggers NaturalBreakClassifier and restarts session
        let workBeforeSleep = engine.elapsedWorkSeconds
        t = t.addingTimeInterval(600)
        _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        XCTAssertEqual(engine.lastNaturalBreakDecision?.action, .restartedSession)
        XCTAssertEqual(engine.elapsedWorkSeconds, 0)

        // Undo toggles restartedSession -> resumedSession and restores elapsedWorkSeconds
        _ = engine.undoNaturalBreakDecision()
        XCTAssertEqual(engine.lastNaturalBreakDecision?.action, .resumedSession)
        XCTAssertEqual(engine.elapsedWorkSeconds, workBeforeSleep)

        // Undo again toggles resumedSession -> restartedSession
        _ = engine.undoNaturalBreakDecision()
        XCTAssertEqual(engine.lastNaturalBreakDecision?.action, .restartedSession)
        XCTAssertEqual(engine.elapsedWorkSeconds, 0)
    }

    func testNegativeClockJumpIsHandledSafely() {
        let engine = BreakSchedulerEngine(settings: .default, now: baseDate)
        let earlier = baseDate.addingTimeInterval(-300)
        _ = engine.tick(now: earlier, snapshot: ActivitySnapshot())
        XCTAssertEqual(engine.elapsedWorkSeconds, 0)
        XCTAssertEqual(engine.dailyStats.totalActiveSeconds, 0)
    }

    func testExternalURLBreakSuppressesSideEffectsUnlessConfirmed() {
        var settings = AppSettings.default
        settings.lockMacOnBreakStart = true
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        // Unconfirmed external URL break must suppress .triggerAutomation and .lockScreen
        let unconfirmedEffects = engine.startNextBreakNow(
            now: baseDate,
            isExternalURL: true,
            allowExternalSideEffects: false
        )
        XCTAssertTrue(engine.isOnBreak)
        if case .onBreak(let session) = engine.state {
            XCTAssertTrue(session.isTriggeredByURL)
        } else {
            XCTFail("Expected onBreak state")
        }
        XCTAssertFalse(
            unconfirmedEffects.contains { effect in
                if case .triggerAutomation = effect { return true }
                if case .lockScreen = effect { return true }
                return false
            })

        // Confirmed external URL break allows .triggerAutomation and .lockScreen
        let confirmedEngine = BreakSchedulerEngine(settings: settings, now: baseDate)
        let confirmedEffects = confirmedEngine.startNextBreakNow(
            now: baseDate,
            isExternalURL: true,
            allowExternalSideEffects: true
        )
        XCTAssertTrue(
            confirmedEffects.contains { effect in
                if case .triggerAutomation = effect { return true }
                return false
            })
        XCTAssertTrue(confirmedEffects.contains(.lockScreen))

        // Unconfirmed external URL custom break marks session as URL-triggered and suppresses automations
        let customEngine = BreakSchedulerEngine(settings: settings, now: baseDate)
        let customEffects = customEngine.startCustomBreak(
            seconds: 60,
            message: "Stretch",
            now: baseDate,
            isExternalURL: true,
            allowExternalSideEffects: false
        )
        if case .onBreak(let session) = customEngine.state {
            XCTAssertTrue(session.isTriggeredByURL)
            XCTAssertTrue(session.isCustom)
        } else {
            XCTFail("Expected onBreak state for custom break")
        }
        XCTAssertFalse(
            customEffects.contains { effect in
                if case .triggerAutomation = effect { return true }
                if case .lockScreen = effect { return true }
                return false
            })
    }

    func testStandBreakEndAndSymmetricBreakEndAutomations() throws {
        XCTAssertTrue(AutomationTrigger.allCases.contains(.standBreakEnd))
        XCTAssertEqual(AutomationTrigger.standBreakEnd.displayName, "Stand-Up Break Ends")
        let encoded = try JSONEncoder().encode(AutomationTrigger.standBreakEnd)
        let decoded = try JSONDecoder().decode(AutomationTrigger.self, from: encoded)
        XCTAssertEqual(decoded, .standBreakEnd)

        func automationTriggers(in effects: [EngineEffect]) -> [AutomationTrigger] {
            effects.compactMap { effect in
                if case .triggerAutomation(let trigger, _, _) = effect {
                    return trigger
                }
                return nil
            }
        }

        // Complete stand-up break emits .breakEnd and .standBreakEnd
        var settings = AppSettings.default
        settings.standBreakSeconds = 30
        let completeEngine = BreakSchedulerEngine(settings: settings, now: baseDate)
        _ = completeEngine.startStandBreakNow(now: baseDate)
        var t = baseDate!
        var endTriggers: [AutomationTrigger] = []
        for _ in 0..<30 {
            t = t.addingTimeInterval(1)
            endTriggers.append(contentsOf: automationTriggers(in: completeEngine.tick(now: t, snapshot: ActivitySnapshot())))
        }
        XCTAssertEqual(endTriggers, [.breakEnd, .standBreakEnd])

        // Skip, postpone, and stop all emit symmetric break-end automations
        settings.skipDifficulty = .casual
        let skipEngine = BreakSchedulerEngine(settings: settings, now: baseDate)
        _ = skipEngine.startStandBreakNow(now: baseDate)
        XCTAssertEqual(automationTriggers(in: skipEngine.skipCurrentBreak(now: baseDate)), [.breakEnd, .standBreakEnd])

        let postponeEngine = BreakSchedulerEngine(settings: settings, now: baseDate)
        _ = postponeEngine.startStandBreakNow(now: baseDate)
        XCTAssertEqual(automationTriggers(in: postponeEngine.postponeActiveBreak(by: 300, now: baseDate)), [.breakEnd, .standBreakEnd])

        let stopEngine = BreakSchedulerEngine(settings: settings, now: baseDate)
        _ = stopEngine.startLongBreakNow(now: baseDate)
        XCTAssertEqual(automationTriggers(in: stopEngine.stop()), [.breakEnd, .longBreakEnd])

        // Unconfirmed external URL break suppresses break-end automations on complete, skip, postpone, and stop
        let unconfirmedSkip = BreakSchedulerEngine(settings: settings, now: baseDate)
        _ = unconfirmedSkip.startStandBreakNow(now: baseDate, isExternalURL: true, allowExternalSideEffects: false)
        XCTAssertTrue(automationTriggers(in: unconfirmedSkip.skipCurrentBreak(now: baseDate)).isEmpty)

        let unconfirmedPostpone = BreakSchedulerEngine(settings: settings, now: baseDate)
        _ = unconfirmedPostpone.startStandBreakNow(now: baseDate, isExternalURL: true, allowExternalSideEffects: false)
        XCTAssertTrue(automationTriggers(in: unconfirmedPostpone.postponeActiveBreak(by: 300, now: baseDate)).isEmpty)

        let unconfirmedStop = BreakSchedulerEngine(settings: settings, now: baseDate)
        _ = unconfirmedStop.startStandBreakNow(now: baseDate, isExternalURL: true, allowExternalSideEffects: false)
        XCTAssertTrue(automationTriggers(in: unconfirmedStop.stop()).isEmpty)

        let confirmedSkip = BreakSchedulerEngine(settings: settings, now: baseDate)
        _ = confirmedSkip.startStandBreakNow(now: baseDate, isExternalURL: true, allowExternalSideEffects: true)
        XCTAssertEqual(automationTriggers(in: confirmedSkip.skipCurrentBreak(now: baseDate)), [.breakEnd, .standBreakEnd])
    }

    func testPostponeCurrentOrUpcomingBreakAndHardcoreEarlyExit() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 10
        settings.shortBreakSeconds = 20
        settings.allowEndBreakEarly = true
        settings.skipDifficulty = .casual
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        // Postpone upcoming break when running
        let before = engine.secondsUntilNextBreak
        _ = engine.postponeCurrentOrUpcomingBreak(by: 300, now: baseDate)
        XCTAssertEqual(engine.secondsUntilNextBreak, before + 300)

        // Postpone active break when on break (casual)
        _ = engine.startNextBreakNow(now: baseDate)
        XCTAssertTrue(engine.isOnBreak)
        _ = engine.postponeCurrentOrUpcomingBreak(by: 300, now: baseDate)
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertEqual(engine.dailyStats.postponesUsed, 2)

        // Hardcore mode blocks postponeCurrentOrUpcomingBreak and endBreakEarly past 75% progress
        var hardcoreSettings = settings
        hardcoreSettings.skipDifficulty = .hardcore
        let hardcoreEngine = BreakSchedulerEngine(settings: hardcoreSettings, now: baseDate)
        _ = hardcoreEngine.startNextBreakNow(now: baseDate)
        var t = baseDate!
        for _ in 0..<16 {
            t = t.addingTimeInterval(1)
            _ = hardcoreEngine.tick(now: t, snapshot: ActivitySnapshot())
        }
        if case .onBreak(let session) = hardcoreEngine.state {
            XCTAssertFalse(session.canEndEarly)
        } else {
            XCTFail("Expected Hardcore break to still be active")
        }
        XCTAssertTrue(hardcoreEngine.endBreakEarly(now: t).isEmpty)
        XCTAssertTrue(hardcoreEngine.postponeCurrentOrUpcomingBreak(by: 300, now: t).isEmpty)
        XCTAssertTrue(hardcoreEngine.isOnBreak)

        // Custom and preview breaks can still end early in Hardcore mode
        let customHardcore = BreakSchedulerEngine(settings: hardcoreSettings, now: baseDate)
        _ = customHardcore.startCustomBreak(seconds: 30, message: "Water", now: baseDate)
        XCTAssertFalse(customHardcore.endBreakEarly(now: baseDate).isEmpty)
        XCTAssertFalse(customHardcore.isOnBreak)
    }

    func testDefenseInDepthBoundsOverflowSafetyAndSanitization() {
        let engine = BreakSchedulerEngine(settings: .default, now: baseDate)

        // Custom break clamps extreme duration and sanitizes control characters / length
        let rawMsg = "Hi\u{0000}\n" + String(repeating: "x", count: 200)
        _ = engine.startCustomBreak(seconds: 999_999, message: rawMsg, now: baseDate)
        if case .onBreak(let session) = engine.state {
            XCTAssertEqual(session.totalDuration, URLCommandParser.customBreakSecondsRange.upperBound)
            XCTAssertEqual(session.subtitle.count, 140)
            XCTAssertTrue(session.subtitle.hasPrefix("Hi"))
        } else {
            XCTFail("Expected active custom break")
        }
        _ = engine.endBreakEarly(now: baseDate)

        // Repeated extreme postpones never overflow and cap at maxPostponeExtensionSeconds
        var settings = AppSettings.default
        settings.dailyPostponeLimit = 20
        let postponeEngine = BreakSchedulerEngine(settings: settings, now: baseDate)
        for _ in 0..<10 {
            _ = postponeEngine.postponeBreak(by: Int.max, now: baseDate)
        }
        XCTAssertLessThanOrEqual(
            postponeEngine.secondsUntilNextBreak,
            settings.workIntervalMinutes * 60 + BreakSchedulerEngine.maxPostponeExtensionSeconds
        )
    }

    func testEngagementAwareSmartPauseSuppressesSoftIdleAndPreservesHardAway() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 20
        settings.pauseDuringVideo = true
        settings.pauseDuringCalendarEvents = true
        settings.naturalBreakIdleThresholdSeconds = 180
        settings.naturalBreakRestartThresholdSeconds = 300
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        // Work 60s
        var t = baseDate!
        for _ in 0..<60 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.elapsedWorkSeconds, 60)

        // Watch passive video for 360s (idleSeconds rises past 60s and 300s) -> stays .smartPaused, never .idleAway
        for sec in 1...360 {
            t = t.addingTimeInterval(1)
            let snap = ActivitySnapshot(
                idleSeconds: TimeInterval(sec),
                frontmostAppBundleID: "org.videolan.vlc",
                frontmostAppName: "VLC",
                isVideoPlayingForeground: true
            )
            _ = engine.tick(now: t, snapshot: snap)
        }
        if case .smartPaused(let reasons, _) = engine.state {
            XCTAssertTrue(reasons.contains(.videoPlayback))
        } else {
            XCTFail("Expected .smartPaused during passive video, got \(engine.state)")
        }
        XCTAssertEqual(engine.elapsedWorkSeconds, 60)
        XCTAssertEqual(engine.dailyStats.totalActiveSeconds, 420)

        // Return to active input after video -> no Natural Break toast
        t = t.addingTimeInterval(1)
        let returnEffects = engine.tick(now: t, snapshot: ActivitySnapshot(idleSeconds: 0))
        XCTAssertFalse(
            returnEffects.contains {
                if case .showNaturalBreakToast = $0 { return true }
                return false
            })
        XCTAssertNil(engine.lastNaturalBreakDecision)

        // Hard screen lock during video playback DOES enter .idleAway and triggers Natural Break on unlock
        t = t.addingTimeInterval(1)
        _ = engine.tick(
            now: t,
            snapshot: ActivitySnapshot(idleSeconds: 10, isScreenLocked: true, isVideoPlayingForeground: true)
        )
        if case .idleAway = engine.state {
            // Expected hard-away transition
        } else {
            XCTFail("Expected .idleAway during hard lock, got \(engine.state)")
        }
        t = t.addingTimeInterval(360)
        _ = engine.tick(now: t, snapshot: ActivitySnapshot(idleSeconds: 0, isScreenLocked: false))
        XCTAssertEqual(engine.lastNaturalBreakDecision?.action, .restartedSession)
        XCTAssertEqual(engine.elapsedWorkSeconds, 0)

        // Unlocked idle during non-presence Calendar Event DOES enter .idleAway
        for _ in 0..<60 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        t = t.addingTimeInterval(1)
        _ = engine.tick(now: t, snapshot: ActivitySnapshot(idleSeconds: 65, isInCalendarMeeting: true))
        if case .idleAway = engine.state {
            // Expected away transition during non-presence Smart Pause
        } else {
            XCTFail("Expected .idleAway during calendar idle, got \(engine.state)")
        }
    }

    func testPreBreakWarningEmitsShowOnceThenLiveUpdatePreBreakHUDTicks() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 1
        settings.preBreakWarningSeconds = 5
        settings.preBreakVisibleSeconds = 12
        settings.showPreBreakWarning = true
        settings.preBreakSound = .softChime
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        var t = baseDate!
        // Advance 54 seconds (6s remaining -> still running, not yet in preBreakWarning).
        for _ in 0..<54 {
            t = t.addingTimeInterval(1)
            let effects = engine.tick(now: t, snapshot: ActivitySnapshot())
            XCTAssertFalse(
                effects.contains { effect in
                    if case .showPreBreakHUD = effect { return true }
                    if case .updatePreBreakHUD = effect { return true }
                    return false
                })
        }

        // Tick 55: 5s remaining -> emits .showPreBreakHUD + .playSound, not .updatePreBreakHUD.
        t = t.addingTimeInterval(1)
        let firstWarningEffects = engine.tick(now: t, snapshot: ActivitySnapshot())
        XCTAssertTrue(firstWarningEffects.contains(.showPreBreakHUD(nextKind: .short, secondsRemaining: 5, visibleSeconds: 12)))
        XCTAssertTrue(firstWarningEffects.contains(.playSound(.softChime)))
        XCTAssertFalse(
            firstWarningEffects.contains { effect in
                if case .updatePreBreakHUD = effect { return true }
                return false
            })

        // Ticks 56..58: 4s, 3s, 2s remaining -> emits .updatePreBreakHUD without repeating .showPreBreakHUD or sound.
        for expectedRemaining in [4, 3, 2] {
            t = t.addingTimeInterval(1)
            let nextEffects = engine.tick(now: t, snapshot: ActivitySnapshot())
            XCTAssertTrue(nextEffects.contains(.updatePreBreakHUD(nextKind: .short, secondsRemaining: expectedRemaining)))
            XCTAssertFalse(
                nextEffects.contains { effect in
                    if case .showPreBreakHUD = effect { return true }
                    if case .playSound = effect { return true }
                    return false
                })
        }
    }

    func testShouldCheckTypingOrDraggingGating() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 1  // 60s
        settings.holdWhileTypingOrDragging = true
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        // Normal mid-interval work -> false
        XCTAssertFalse(engine.shouldCheckTypingOrDragging(at: baseDate.addingTimeInterval(1)))

        // Advance to 58s elapsed (2s remaining) -> still false on a normal 1s tick
        var t = baseDate!
        for _ in 0..<58 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertFalse(engine.shouldCheckTypingOrDragging(at: t.addingTimeInterval(1)))

        // Delayed tick (3s jump bridging the remaining 2s) -> true
        XCTAssertTrue(engine.shouldCheckTypingOrDragging(at: t.addingTimeInterval(3)))

        // Advance to 59s elapsed (1s remaining) -> true on next tick
        t = t.addingTimeInterval(1)
        _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        XCTAssertTrue(engine.shouldCheckTypingOrDragging(at: t.addingTimeInterval(1)))

        // Enter .holdingForInput -> stays true while holding
        t = t.addingTimeInterval(1)
        _ = engine.tick(now: t, snapshot: ActivitySnapshot(isTyping: true))
        XCTAssertEqual(engine.state, .holdingForInput(nextKind: .short))
        XCTAssertTrue(engine.shouldCheckTypingOrDragging(at: t.addingTimeInterval(1)))

        // Disabled setting -> always false
        engine.settings.holdWhileTypingOrDragging = false
        XCTAssertFalse(engine.shouldCheckTypingOrDragging(at: t.addingTimeInterval(1)))

        // Planned break due -> true even mid-interval
        var plannedSettings = AppSettings.default
        plannedSettings.workIntervalMinutes = 20
        plannedSettings.holdWhileTypingOrDragging = true
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: baseDate.addingTimeInterval(60))
        plannedSettings.plannedBreaks = [
            PlannedBreak(
                name: "Lunch",
                hour: comps.hour ?? 10,
                minute: comps.minute ?? 1,
                durationSeconds: 300,
                isEnabled: true
            )
        ]
        let plannedEngine = BreakSchedulerEngine(settings: plannedSettings, calendar: cal, now: baseDate)
        XCTAssertFalse(plannedEngine.shouldCheckTypingOrDragging(at: baseDate.addingTimeInterval(1)))
        XCTAssertTrue(plannedEngine.shouldCheckTypingOrDragging(at: baseDate.addingTimeInterval(60)))
    }

    func testEngineOverrideSmartPauseResumesRunningImmediately() {
        var settings = AppSettings.default
        settings.pauseDuringKeepAwake = true
        let engine = BreakSchedulerEngine(settings: settings, now: baseDate)

        let snap = ActivitySnapshot(
            activeKeepAwakeIdentifiers: ["com.if.Amphetamine"],
            activeKeepAwakeNames: ["com.if.Amphetamine": "Amphetamine"]
        )
        let t1 = baseDate.addingTimeInterval(1)
        _ = engine.tick(now: t1, snapshot: snap)
        if case .smartPaused(let reasons, _) = engine.state {
            XCTAssertEqual(reasons, [.keepAwake])
        } else {
            XCTFail("Expected .smartPaused state")
        }
        XCTAssertEqual(engine.activeSmartPauseAttributions.first?.detail, "Amphetamine")

        _ = engine.overrideSmartPause(now: t1.addingTimeInterval(1))
        XCTAssertEqual(engine.state, .running)
        XCTAssertTrue(engine.activeSmartPauseAttributions.isEmpty)
    }
}
