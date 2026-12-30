import XCTest
@testable import StandooCore

final class WellnessAndURLCommandTests: XCTestCase {
    func testWellnessCoalescingAndResetBehavior() {
        var config = WellnessConfig.default
        config.blink.intervalMinutes = 1
        config.posture.intervalMinutes = 1
        config.standUp.isEnabled = false
        config.combineDueReminders = true

        let engine = WellnessReminderEngine()
        let now = Date()

        // Both Blink & Posture fall due at 60s -> combined in one batch.
        let due = engine.tick(now: now, elapsedSeconds: 60, config: config, isSuppressed: false)
        XCTAssertEqual(due.count, 2)
        XCTAssertTrue(due.contains { $0.kind == .blink })
        XCTAssertTrue(due.contains { $0.kind == .posture })

        // Advance 30s, then complete break with resetTimersAfterBreak=false -> timer stays at 30s elapsed.
        _ = engine.tick(now: now.addingTimeInterval(30), elapsedSeconds: 30, config: config, isSuppressed: false)
        engine.handleBreakCompleted(resetTimersAfterBreak: false)
        XCTAssertEqual(engine.remainingSeconds(for: WellnessReminderEngine.blinkSourceID, intervalMinutes: 1), 30)

        // With resetTimersAfterBreak=true -> timer resets to 60s remaining.
        engine.handleBreakCompleted(resetTimersAfterBreak: true)
        XCTAssertEqual(engine.remainingSeconds(for: WellnessReminderEngine.blinkSourceID, intervalMinutes: 1), 60)
    }

    func testURLCommandParser() {
        XCTAssertEqual(URLCommandParser.parse(URL(string: "standoo://start-break")!), .startNextBreak)
        XCTAssertEqual(URLCommandParser.parse(URL(string: "standoo://start-stand-break")!), .startStandBreak)
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://start-custom-break?seconds=180&message=Stretch")!),
            .startCustomBreak(seconds: 180, message: "Stretch")
        )
        XCTAssertEqual(URLCommandParser.parse(URL(string: "standoo://pause?seconds=600")!), .pause(seconds: 600))
        XCTAssertEqual(URLCommandParser.parse(URL(string: "standoo://pause")!), .pause(seconds: nil))
        XCTAssertEqual(URLCommandParser.parse(URL(string: "standoo://postpone?seconds=300")!), .postpone(seconds: 300))
        XCTAssertEqual(URLCommandParser.parse(URL(string: "standoo://settings?tab=stats")!), .openSettings(tab: "stats"))
        XCTAssertEqual(URLCommandParser.parse(URL(string: "standoo://quicklook")!), .toggleQuickLook)
        XCTAssertNil(URLCommandParser.parse(URL(string: "https://example.com/start-break")!))
    }
}
