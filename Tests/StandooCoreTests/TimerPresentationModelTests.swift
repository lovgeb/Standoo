import XCTest

@testable import StandooCore

final class TimerPresentationModelTests: XCTestCase {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }()

    private func utcDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        return calendar.date(from: comps)!
    }

    func testPostponedBreakRingProgressUsesEffectiveIntervalTargetSeconds() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 20
        let start = utcDate(year: 2026, month: 12, day: 30, hour: 10, minute: 0)
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: start)

        // Work 10 minutes (600s of 1200s)
        var t = start
        for _ in 0..<600 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertEqual(engine.effectiveIntervalTargetSeconds, 1200)
        XCTAssertEqual(engine.secondsUntilNextBreak, 600)

        // Postpone by +15m (900s) -> effective target becomes 2100s, remaining 1500s
        _ = engine.postponeBreak(by: 900, now: t)
        XCTAssertEqual(engine.effectiveIntervalTargetSeconds, 2100)
        XCTAssertEqual(engine.secondsUntilNextBreak, 1500)

        let model = TimerPresentationModel(
            state: engine.state,
            secondsUntilNextBreak: engine.secondsUntilNextBreak,
            effectiveIntervalTargetSeconds: engine.effectiveIntervalTargetSeconds,
            nextBreakKind: engine.nextBreakKind,
            currentSessionSeconds: engine.dailyStats.currentSessionSeconds,
            now: t,
            calendar: calendar
        )

        // Progress is 600 / 2100 ~= 0.2857, never clamped to 0.
        XCTAssertEqual(model.ringProgress, 600.0 / 2100.0, accuracy: 0.001)
        XCTAssertFalse(model.isMutedRing)
        XCTAssertTrue(model.isActivePulse)
        XCTAssertEqual(model.visualTone, .running)
        XCTAssertEqual(model.primaryReadout, "25:00")
        XCTAssertTrue(model.canPostpone)
        XCTAssertTrue(model.canAdvanceSkip)
        XCTAssertTrue(model.canPause)
        XCTAssertFalse(model.showsResume)
        XCTAssertTrue(model.canRestartCycle)
    }

    func testPreBreakWarningAndHoldingForInputStates() {
        let warning = TimerPresentationModel(
            state: .preBreakWarning(nextKind: .standUp, secondsRemaining: 15),
            secondsUntilNextBreak: 15,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .standUp,
            currentSessionSeconds: 1185
        )
        XCTAssertEqual(warning.visualTone, .warning)
        XCTAssertFalse(warning.isMutedRing)
        XCTAssertTrue(warning.isActivePulse)
        XCTAssertEqual(warning.heroTitle, "Stand & Stretch Soon")
        XCTAssertEqual(warning.primaryReadout, "00:15")
        XCTAssertTrue(warning.canPostpone)
        XCTAssertTrue(warning.canAdvanceSkip)
        XCTAssertTrue(warning.canPause)

        let holding = TimerPresentationModel(
            state: .holdingForInput(nextKind: .short),
            secondsUntilNextBreak: 0,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 1210
        )
        XCTAssertEqual(holding.visualTone, .warning)
        XCTAssertFalse(holding.isMutedRing)
        XCTAssertFalse(holding.isActivePulse)
        XCTAssertEqual(holding.subtitle, "Waiting for typing pause")
        XCTAssertTrue(holding.canPostpone)
        XCTAssertTrue(holding.canAdvanceSkip)
        XCTAssertTrue(holding.canPause)
    }

    func testOnBreakUsesActiveBreakSessionProgressAndDisablesWorkControls() {
        let session = ActiveBreakSession(
            kind: .standUp,
            title: "Stand & Stretch",
            subtitle: "Roll your shoulders",
            startedAt: utcDate(year: 2026, month: 12, day: 30, hour: 10, minute: 20),
            totalDuration: 180,
            remainingSeconds: 45
        )
        let model = TimerPresentationModel(
            state: .onBreak(session),
            secondsUntilNextBreak: 45,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 0
        )

        XCTAssertEqual(model.ringProgress, session.progress, accuracy: 0.0001)
        XCTAssertEqual(model.visualTone, .onBreak)
        XCTAssertFalse(model.isMutedRing)
        XCTAssertTrue(model.isActivePulse)
        XCTAssertEqual(model.heroTitle, "Stand & Stretch")
        XCTAssertEqual(model.heroSymbolName, BreakKind.standUp.symbolName)
        XCTAssertEqual(model.primaryReadout, "00:45")
        XCTAssertEqual(model.subtitle, "Roll your shoulders")
        XCTAssertFalse(model.canPostpone)
        XCTAssertFalse(model.canAdvanceSkip)
        XCTAssertFalse(model.canPause)
        XCTAssertFalse(model.showsResume)
        XCTAssertFalse(model.canStartBreakNow)
        XCTAssertFalse(model.canRestartCycle)
    }

    func testManualPausedTimedAndIndefinite() {
        let now = utcDate(year: 2026, month: 12, day: 30, hour: 11, minute: 0)
        let timed = TimerPresentationModel(
            state: .manualPaused(until: now.addingTimeInterval(900)),
            secondsUntilNextBreak: 600,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 600,
            now: now,
            calendar: calendar
        )
        XCTAssertTrue(timed.isMutedRing)
        XCTAssertFalse(timed.isActivePulse)
        XCTAssertEqual(timed.visualTone, .paused)
        XCTAssertEqual(timed.heroTitle, "Manual Pause")
        XCTAssertEqual(timed.headerStatusText, "Paused · 15:00")
        XCTAssertEqual(timed.primaryReadout, "15:00")
        XCTAssertFalse(timed.subtitle.contains("Focused"))
        XCTAssertFalse(timed.canPostpone)
        XCTAssertFalse(timed.canAdvanceSkip)
        XCTAssertFalse(timed.canPause)
        XCTAssertTrue(timed.showsResume)

        let explicitCountdown = TimerPresentationModel(
            state: .manualPaused(until: now.addingTimeInterval(900)),
            secondsUntilNextBreak: 600,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 600,
            manualPauseRemainingSeconds: 425,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(explicitCountdown.headerStatusText, "Paused · 07:05")
        XCTAssertEqual(explicitCountdown.primaryReadout, "07:05")
        XCTAssertEqual(explicitCountdown.subtitle, "Resumes in 7m")

        let zeroRemaining = TimerPresentationModel(
            state: .manualPaused(until: now.addingTimeInterval(900)),
            secondsUntilNextBreak: 600,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 600,
            manualPauseRemainingSeconds: 0,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(zeroRemaining.headerStatusText, "Paused")
        XCTAssertEqual(zeroRemaining.primaryReadout, "Indefinite")
        XCTAssertEqual(zeroRemaining.subtitle, "Resume anytime")

        let indef = TimerPresentationModel(
            state: .manualPaused(until: nil),
            secondsUntilNextBreak: 600,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 600,
            now: now,
            calendar: calendar
        )
        XCTAssertTrue(indef.isMutedRing)
        XCTAssertEqual(indef.headerStatusText, "Paused")
        XCTAssertEqual(indef.heroTitle, "Manual Pause")
        XCTAssertEqual(indef.primaryReadout, "Indefinite")
        XCTAssertEqual(indef.subtitle, "Resume anytime")
        XCTAssertTrue(indef.showsResume)
        let pausedMentions = [indef.headerStatusText, indef.heroTitle, indef.primaryReadout, indef.subtitle]
            .filter { $0.localizedCaseInsensitiveContains("paused") }
            .count
        XCTAssertLessThanOrEqual(pausedMentions, 1)
    }

    func testSmartPausedSurfacesAllReasonsAndCooldownInBanner() {
        let multiReasonState: EngineState = .smartPaused(
            reasons: [.videoPlayback, .meeting, .screenRecording],
            cooldownRemaining: nil
        )
        XCTAssertEqual(multiReasonState.statusLabel, "Meeting / Call +2")

        let model = TimerPresentationModel(
            state: multiReasonState,
            secondsUntilNextBreak: 600,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 600
        )
        XCTAssertTrue(model.isMutedRing)
        XCTAssertEqual(model.visualTone, .smartPaused)
        XCTAssertFalse(model.subtitle.contains("Focused"))
        XCTAssertEqual(model.contextBanner?.title, "Smart Pause (3 active)")
        XCTAssertEqual(model.contextBanner?.detail, "Meeting / Call, Screen Recording, Video Playback")
        XCTAssertFalse(model.canPostpone)
        XCTAssertFalse(model.canAdvanceSkip)
        XCTAssertFalse(model.canPause)
        XCTAssertFalse(model.showsResume)

        let cooldownModel = TimerPresentationModel(
            state: .smartPaused(reasons: [], cooldownRemaining: 42),
            secondsUntilNextBreak: 600,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 600
        )
        XCTAssertEqual(cooldownModel.primaryReadout, "00:42")
        XCTAssertEqual(cooldownModel.contextBanner?.title, "Smart Pause Cooldown")
        XCTAssertEqual(cooldownModel.contextBanner?.detail, "Breaks resume in 42s.")
    }

    func testIdleAwayOutsideOfficeHoursAndStoppedStates() {
        let now = utcDate(year: 2026, month: 12, day: 30, hour: 19, minute: 0)
        let tomorrowNine = utcDate(year: 2026, month: 12, day: 31, hour: 9, minute: 0)

        let away = TimerPresentationModel(
            state: .idleAway(since: now.addingTimeInterval(-300)),
            secondsUntilNextBreak: 600,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 600,
            now: now,
            calendar: calendar
        )
        XCTAssertTrue(away.isMutedRing)
        XCTAssertEqual(away.primaryReadout, "Away")
        XCTAssertEqual(away.subtitle, "Waiting for activity")
        XCTAssertFalse(away.canPostpone)
        XCTAssertFalse(away.canPause)

        let offHours = TimerPresentationModel(
            state: .outsideOfficeHours,
            secondsUntilNextBreak: 1200,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 0,
            nextOfficeHoursResumeDate: tomorrowNine,
            now: now,
            calendar: calendar
        )
        XCTAssertTrue(offHours.isMutedRing)
        XCTAssertEqual(offHours.ringProgress, 0.0)
        XCTAssertEqual(offHours.heroTitle, "Office Hours")
        XCTAssertEqual(offHours.primaryReadout, "Off Hours")
        XCTAssertEqual(offHours.subtitle, "Resumes tomorrow at 09:00")
        XCTAssertNil(offHours.contextBanner)
        XCTAssertFalse(offHours.canPostpone)
        XCTAssertFalse(offHours.canAdvanceSkip)
        XCTAssertFalse(offHours.canPause)

        let offHoursNoSchedule = TimerPresentationModel(
            state: .outsideOfficeHours,
            secondsUntilNextBreak: 1200,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 0,
            nextOfficeHoursResumeDate: nil,
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(offHoursNoSchedule.heroTitle, "Office Hours")
        XCTAssertEqual(offHoursNoSchedule.subtitle, "Outside scheduled hours")
        XCTAssertEqual(offHoursNoSchedule.contextBanner?.title, "Office Hours Paused")
        XCTAssertEqual(offHoursNoSchedule.contextBanner?.detail, "No upcoming office hours scheduled.")

        let stopped = TimerPresentationModel(
            state: .stopped,
            secondsUntilNextBreak: 0,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 0
        )
        XCTAssertTrue(stopped.isMutedRing)
        XCTAssertEqual(stopped.ringProgress, 0.0)
        XCTAssertEqual(stopped.primaryReadout, "Stopped")
        XCTAssertTrue(stopped.showsResume)
        XCTAssertFalse(stopped.canRestartCycle)
        XCTAssertFalse(stopped.canPostpone)
        XCTAssertFalse(stopped.canPause)
    }

    func testMenuBarStateFormatterQuotaAndTooltipHelpers() {
        XCTAssertEqual(MenuBarStateFormatter.quotaBadge(remaining: 3), "3 left")
        XCTAssertEqual(MenuBarStateFormatter.quotaBadge(remaining: -2), "0 left")
        XCTAssertEqual(
            MenuBarStateFormatter.contextMenuPostponeTitle(minutes: 5, remaining: 2),
            "Postpone +5m (2 left)"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.contextMenuAdvanceSkipTitle(remaining: 1),
            "Skip Next Break (-4 Score · 1 left)"
        )

        XCTAssertEqual(
            MenuBarStateFormatter.postponeHelpText(minutes: 5, remaining: 1, isStateEligible: true),
            "Postpone next break by 5 minutes (1 postpone left today)."
        )
        XCTAssertEqual(
            MenuBarStateFormatter.postponeHelpText(minutes: 5, remaining: 0, isStateEligible: true),
            "Daily postpone limit reached (0 remaining today)."
        )
        XCTAssertEqual(
            MenuBarStateFormatter.postponeHelpText(minutes: 5, remaining: 3, isStateEligible: false),
            "Postpone is only available while focus timer is running."
        )

        XCTAssertEqual(
            MenuBarStateFormatter.advanceSkipHelpText(remaining: 2, isStateEligible: true),
            "Skip next break (-4 Screen Score · 2 skips left today)."
        )
        XCTAssertEqual(
            MenuBarStateFormatter.advanceSkipHelpText(remaining: 0, isStateEligible: true),
            "Daily advance-skip limit reached (0 remaining today). Each skip deducts 4 from Screen Score."
        )
        XCTAssertEqual(
            MenuBarStateFormatter.advanceSkipHelpText(remaining: 2, isStateEligible: false),
            "Skip is only available while focus timer is running."
        )
    }

    func testStatePresentationAndLiveReadoutMatchPresentationModelAcrossAllStates() {
        let now = utcDate(year: 2026, month: 12, day: 30, hour: 19, minute: 0)
        let tomorrowNine = utcDate(year: 2026, month: 12, day: 31, hour: 9, minute: 0)
        let activeSession = ActiveBreakSession(
            kind: .standUp,
            title: "Stand & Stretch",
            subtitle: "Roll your shoulders",
            startedAt: now,
            totalDuration: 180,
            remainingSeconds: 60
        )

        struct ParityCase {
            let state: EngineState
            let pauseRemaining: Int?
            let resumeDate: Date?
        }

        let cases: [ParityCase] = [
            ParityCase(state: .running, pauseRemaining: nil, resumeDate: nil),
            ParityCase(state: .preBreakWarning(nextKind: .long, secondsRemaining: 12), pauseRemaining: nil, resumeDate: nil),
            ParityCase(state: .holdingForInput(nextKind: .short), pauseRemaining: nil, resumeDate: nil),
            ParityCase(state: .onBreak(activeSession), pauseRemaining: nil, resumeDate: nil),
            ParityCase(state: .manualPaused(until: now.addingTimeInterval(600)), pauseRemaining: 540, resumeDate: nil),
            ParityCase(state: .manualPaused(until: nil), pauseRemaining: nil, resumeDate: nil),
            ParityCase(state: .smartPaused(reasons: [.meeting, .videoPlayback], cooldownRemaining: nil), pauseRemaining: nil, resumeDate: nil),
            ParityCase(state: .smartPaused(reasons: [.meeting], cooldownRemaining: 30), pauseRemaining: nil, resumeDate: nil),
            ParityCase(state: .idleAway(since: now.addingTimeInterval(-120)), pauseRemaining: nil, resumeDate: nil),
            ParityCase(state: .outsideOfficeHours, pauseRemaining: nil, resumeDate: tomorrowNine),
            ParityCase(state: .outsideOfficeHours, pauseRemaining: nil, resumeDate: nil),
            ParityCase(state: .stopped, pauseRemaining: nil, resumeDate: nil)
        ]

        for testCase in cases {
            let full = TimerPresentationModel(
                state: testCase.state,
                secondsUntilNextBreak: 480,
                effectiveIntervalTargetSeconds: 1200,
                nextBreakKind: .standUp,
                currentSessionSeconds: 720,
                manualPauseRemainingSeconds: testCase.pauseRemaining,
                nextOfficeHoursResumeDate: testCase.resumeDate,
                now: now,
                calendar: calendar
            )
            let stateModel = TimerStatePresentation(
                state: testCase.state,
                nextBreakKind: .standUp,
                nextOfficeHoursResumeDate: testCase.resumeDate
            )
            let readout = TimerLiveReadout(
                state: testCase.state,
                secondsUntilNextBreak: 480,
                effectiveIntervalTargetSeconds: 1200,
                nextBreakKind: .standUp,
                currentSessionSeconds: 720,
                manualPauseRemainingSeconds: testCase.pauseRemaining,
                nextOfficeHoursResumeDate: testCase.resumeDate,
                now: now,
                calendar: calendar
            )

            XCTAssertEqual(stateModel.visualTone, full.visualTone)
            XCTAssertEqual(stateModel.isMutedRing, full.isMutedRing)
            XCTAssertEqual(stateModel.isActivePulse, full.isActivePulse)
            XCTAssertEqual(stateModel.heroSymbolName, full.heroSymbolName)
            XCTAssertEqual(stateModel.heroTitle, full.heroTitle)
            XCTAssertEqual(stateModel.contextBanner, full.contextBanner)
            XCTAssertEqual(stateModel.canPostpone, full.canPostpone)
            XCTAssertEqual(stateModel.canAdvanceSkip, full.canAdvanceSkip)
            XCTAssertEqual(stateModel.canPause, full.canPause)
            XCTAssertEqual(stateModel.showsResume, full.showsResume)
            XCTAssertEqual(stateModel.canStartBreakNow, full.canStartBreakNow)
            XCTAssertEqual(stateModel.canRestartCycle, full.canRestartCycle)

            XCTAssertEqual(readout.ringProgress, full.ringProgress, accuracy: 0.0001)
            XCTAssertEqual(readout.primaryReadout, full.primaryReadout)
            XCTAssertEqual(readout.subtitle, full.subtitle)
            XCTAssertEqual(readout.headerStatusText, full.headerStatusText)
            XCTAssertEqual(readout.heroAccessibilityLabel, full.heroAccessibilityLabel)
            XCTAssertEqual(
                TimerLiveReadout.ringProgress(
                    state: testCase.state,
                    secondsUntilNextBreak: 480,
                    effectiveIntervalTargetSeconds: 1200
                ),
                full.ringProgress,
                accuracy: 0.0001
            )
            XCTAssertEqual(
                TimerLiveReadout.headerStatusText(
                    state: testCase.state,
                    manualPauseRemainingSeconds: testCase.pauseRemaining,
                    now: now
                ),
                full.headerStatusText
            )
        }
    }

    func testMenuBarStateFormatterHoldingForInputShowsHold() {
        let state = EngineState.holdingForInput(nextKind: .short)
        XCTAssertEqual(
            MenuBarStateFormatter.stateLabel(state: state, secondsUntilNextBreak: 120, includeOffLabel: true),
            "Hold"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .iconAndTime, state: state, secondsUntilNextBreak: 120),
            " Hold"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .timeOnly, state: state, secondsUntilNextBreak: 120),
            "Hold"
        )
    }

    func testSmartPausedBannerUsesNamedAttributionsAndPropagatesActions() {
        let attributions: [SmartPauseAttribution] = [
            SmartPauseAttribution(
                reason: .meeting,
                detail: "Zoom",
                exclusionAction: .excludeMeetingApp(bundleID: "us.zoom.xos", displayName: "Zoom")
            ),
            SmartPauseAttribution(
                reason: .calendarEvent,
                detail: "Design Sync",
                exclusionAction: nil
            )
        ]

        let model = TimerPresentationModel(
            state: .smartPaused(reasons: [.meeting, .calendarEvent], cooldownRemaining: nil),
            secondsUntilNextBreak: 600,
            effectiveIntervalTargetSeconds: 1200,
            nextBreakKind: .short,
            currentSessionSeconds: 600,
            smartPauseAttributions: attributions
        )

        XCTAssertEqual(model.contextBanner?.title, "Smart Pause (2 active)")
        XCTAssertEqual(model.contextBanner?.detail, "Meeting / Call: Zoom, Calendar Event: Design Sync")
        XCTAssertEqual(model.contextBanner?.attributions, attributions)
        XCTAssertEqual(attributions[0].exclusionAction?.buttonTitle, "Exclude Zoom")
    }
}
