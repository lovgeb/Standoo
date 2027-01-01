import XCTest

@testable import StandooCore

final class StatusBarAccessibilityFormatterTests: XCTestCase {
    func testStoppedState() {
        let formatted = StatusBarAccessibilityFormatter.format(state: .stopped, secondsUntilNextBreak: 0)
        XCTAssertEqual(formatted.label, "Standoo")
        XCTAssertEqual(formatted.value, "Stopped")
    }

    func testRunningStateFormatsRemainingDuration() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .running,
            secondsUntilNextBreak: 720
        )
        XCTAssertEqual(value, "Focusing, next break in 12m")
    }

    func testRunningStateClampsNegativeSecondsToZero() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .running,
            secondsUntilNextBreak: -30
        )
        XCTAssertEqual(value, "Focusing, next break in 0s")
    }

    func testPreBreakWarningState() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .preBreakWarning(nextKind: .short, secondsRemaining: 15),
            secondsUntilNextBreak: 15
        )
        XCTAssertEqual(value, "Eye Break starting in 15s")
    }

    func testHoldingForInputState() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .holdingForInput(nextKind: .standUp),
            secondsUntilNextBreak: 0
        )
        XCTAssertEqual(value, "Waiting for pause before Stand & Stretch")
    }

    func testOnBreakState() {
        let session = ActiveBreakSession(
            kind: .long,
            title: "Long Break",
            subtitle: "Rest your eyes",
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            totalDuration: 300,
            remainingSeconds: 180
        )
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .onBreak(session),
            secondsUntilNextBreak: 0
        )
        XCTAssertEqual(value, "Long Break, 3m remaining")
    }

    func testSmartPausedWithCooldown() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .smartPaused(reasons: [.meeting], cooldownRemaining: 45),
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(value, "Smart paused, resuming in 45s")
    }

    func testSmartPausedWithReasonsSortedDeterministically() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .smartPaused(reasons: [.videoPlayback, .meeting], cooldownRemaining: nil),
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(value, "Smart paused: Meeting / Call, Video Playback")
    }

    func testSmartPausedWithoutReasonsOrCooldown() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .smartPaused(reasons: [], cooldownRemaining: nil),
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(value, "Smart paused")
    }

    func testManualPausedWithFutureResumeDate() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let resumeAt = now.addingTimeInterval(1800)
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .manualPaused(until: resumeAt),
            secondsUntilNextBreak: 600,
            now: now
        )
        XCTAssertEqual(value, "Paused, resuming in 30m")
    }

    func testManualPausedIndefinitely() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .manualPaused(until: nil),
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(value, "Paused")
    }

    func testIdleAwayState() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .idleAway(since: Date(timeIntervalSince1970: 1_700_000_000)),
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(value, "Away")
    }

    func testOutsideOfficeHoursState() {
        let value = StatusBarAccessibilityFormatter.accessibilityValue(
            state: .outsideOfficeHours,
            secondsUntilNextBreak: 600
        )
        XCTAssertEqual(value, "Outside office hours")
    }
}
