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

    func testBuiltInDescriptorsAndCustomReminderMapping() {
        XCTAssertEqual(WellnessReminderEngine.builtInDescriptors.map(\.kind), [.blink, .posture, .standUp])
        XCTAssertEqual(WellnessReminderKind.blink.defaultTitle, "Blink Reminder")
        XCTAssertEqual(WellnessReminderKind.posture.defaultTitle, "Posture Check")
        XCTAssertEqual(WellnessReminderKind.standUp.defaultTitle, "Stand Up Nudge")
        XCTAssertEqual(WellnessReminderKind.standUp.defaultSymbolName, "figure.stand")

        let now = Date()
        let emptyTitle = CustomWellnessReminder(title: "", message: "Drink water")
        XCTAssertEqual(emptyTitle.displayTitle, "Wellness Reminder")

        let scheduled = emptyTitle.toDueReminder(sourceId: "custom.\(emptyTitle.id.uuidString)", triggeredAt: now)
        XCTAssertEqual(scheduled.title, "Wellness Reminder")
        XCTAssertEqual(scheduled.kind, .custom)
        XCTAssertEqual(scheduled.sourceId, "custom.\(emptyTitle.id.uuidString)")

        let preview = emptyTitle.toDueReminder(sourceId: "preview.\(emptyTitle.id.uuidString)", triggeredAt: now)
        XCTAssertEqual(preview.sourceId, "preview.\(emptyTitle.id.uuidString)")
        XCTAssertEqual(preview.message, "Drink water")

        // Coalescing lookahead: Blink due at 60s while Posture is 5s away -> holds until Posture is due
        var config = WellnessConfig.default
        config.blink.isEnabled = true
        config.blink.intervalMinutes = 1
        config.posture.isEnabled = true
        config.posture.intervalMinutes = 2
        config.standUp.isEnabled = false
        config.combineDueReminders = true

        let engine = WellnessReminderEngine()
        // Advance both to 55s elapsed
        XCTAssertTrue(engine.tick(now: now, elapsedSeconds: 55, config: config, isSuppressed: false).isEmpty)
        // Blink due at 60s (Posture still 60s away -> emits immediately)
        let blinkOnly = engine.tick(now: now.addingTimeInterval(5), elapsedSeconds: 5, config: config, isSuppressed: false)
        XCTAssertEqual(blinkOnly.map(\.kind), [.blink])
    }
}
