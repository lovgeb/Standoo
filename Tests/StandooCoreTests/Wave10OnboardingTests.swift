import Foundation
import XCTest

@testable import StandooCore

final class Wave10OnboardingTests: XCTestCase {
    func testWellnessPresetSubtitleIncludesStandUpCadenceMatchingApply() {
        var settings = AppSettings.default
        BreakPreset.wellness.apply(to: &settings)

        XCTAssertEqual(settings.workIntervalMinutes, 25)
        XCTAssertEqual(settings.shortBreakSeconds, 45)
        XCTAssertTrue(settings.longBreakEnabled)
        XCTAssertEqual(settings.longBreakEveryNBreaks, 2)
        XCTAssertEqual(settings.longBreakSeconds, 300)
        XCTAssertTrue(settings.standBreakEnabled)
        XCTAssertEqual(settings.standBreakEveryNBreaks, 4)
        XCTAssertEqual(settings.standBreakSeconds, 180)
        XCTAssertTrue(BreakPreset.wellness.subtitle.contains("3m stand every 4"))
    }

    func testOnboardingSkipActionStates() {
        let untouchedFirstRun = OnboardingSkipAction.resolve(isReopenedFromSettings: false, hasEdits: false)
        XCTAssertEqual(untouchedFirstRun, .startWithDefaults)
        XCTAssertEqual(untouchedFirstRun.buttonTitle, "Start with Defaults")
        XCTAssertTrue(untouchedFirstRun.shouldResetToDefaults)

        let editedFirstRun = OnboardingSkipAction.resolve(isReopenedFromSettings: false, hasEdits: true)
        XCTAssertEqual(editedFirstRun, .applyAndFinish)
        XCTAssertEqual(editedFirstRun.buttonTitle, "Apply & Finish")
        XCTAssertFalse(editedFirstRun.shouldResetToDefaults)

        let reopenedUntouched = OnboardingSkipAction.resolve(isReopenedFromSettings: true, hasEdits: false)
        XCTAssertEqual(reopenedUntouched, .saveAndClose)
        XCTAssertEqual(reopenedUntouched.buttonTitle, "Save & Close")
        XCTAssertFalse(reopenedUntouched.shouldResetToDefaults)

        let reopenedEdited = OnboardingSkipAction.resolve(isReopenedFromSettings: true, hasEdits: true)
        XCTAssertEqual(reopenedEdited, .saveAndClose)
        XCTAssertEqual(reopenedEdited.buttonTitle, "Save & Close")
        XCTAssertFalse(reopenedEdited.shouldResetToDefaults)
    }

    func testSuppressAutomaticBreaksKeepsCountdownLiveWithoutTriggeringOverlays() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 1
        settings.showPreBreakWarning = true
        settings.preBreakWarningSeconds = 30
        settings.officeHours.isEnabled = false
        settings.plannedBreaks = []

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = BreakSchedulerEngine(settings: settings, calendar: .current, now: start)
        engine.suppressAutomaticBreaks = true

        // Tick 2 seconds: menu bar countdown advances live (60 -> 58).
        let earlyEffects = engine.tick(now: start.addingTimeInterval(2), snapshot: ActivitySnapshot())
        XCTAssertEqual(engine.secondsUntilNextBreak, 58)
        XCTAssertEqual(engine.state, .running)
        XCTAssertFalse(
            earlyEffects.contains { effect in
                if case .startBreakOverlay = effect { return true }
                if case .showPreBreakHUD = effect { return true }
                if case .showWellnessReminders = effect { return true }
                return false
            }
        )

        // Advance past the 60s work interval while onboarding is still open: holds at 1s and never fires a break overlay.
        let lateEffects = engine.tick(now: start.addingTimeInterval(62), snapshot: ActivitySnapshot())
        XCTAssertEqual(engine.secondsUntilNextBreak, 1)
        XCTAssertEqual(engine.state, .running)
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertFalse(
            lateEffects.contains { effect in
                if case .startBreakOverlay = effect { return true }
                if case .showPreBreakHUD = effect { return true }
                return false
            }
        )

        // Explicit Step 5 preview break still starts and ticks cleanly while suppressed.
        let previewEffects = engine.startCustomBreak(seconds: 8, message: "Preview", now: start.addingTimeInterval(63), isPreview: true)
        XCTAssertTrue(engine.isOnBreak)
        XCTAssertTrue(
            previewEffects.contains { effect in
                if case .startBreakOverlay(let session) = effect { return session.isPreview }
                return false
            }
        )

        let previewEndEffects = engine.tick(now: start.addingTimeInterval(72), snapshot: ActivitySnapshot())
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertTrue(
            previewEndEffects.contains { effect in
                if case .endBreakOverlay = effect { return true }
                return false
            }
        )

        // Once onboarding closes, automatic breaks resume normally.
        engine.suppressAutomaticBreaks = false
        let resumedEffects = engine.tick(now: start.addingTimeInterval(75), snapshot: ActivitySnapshot())
        XCTAssertTrue(engine.isOnBreak)
        XCTAssertTrue(
            resumedEffects.contains { effect in
                if case .startBreakOverlay = effect { return true }
                return false
            }
        )
    }
}
