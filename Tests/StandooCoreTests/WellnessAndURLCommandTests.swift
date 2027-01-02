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

    func testURLCommandParserBoundsAndMessageSanitization() {
        // Upper and lower clamping for custom break seconds (10...3600)
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://start-custom-break?seconds=999999999")!),
            .startCustomBreak(seconds: 3600, message: nil)
        )
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://start-custom-break?seconds=1")!),
            .startCustomBreak(seconds: 10, message: nil)
        )

        // Upper and lower clamping for pause seconds (60...28800)
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://pause?seconds=10")!),
            .pause(seconds: 60)
        )
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://pause?seconds=999999")!),
            .pause(seconds: 28800)
        )

        // Upper and lower clamping for postpone seconds (60...3600)
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://postpone?seconds=10")!),
            .postpone(seconds: 60)
        )
        XCTAssertEqual(
            URLCommandParser.parse(URL(string: "standoo://postpone?seconds=999999")!),
            .postpone(seconds: 3600)
        )

        // Control characters stripped and message truncated to 140 characters
        let longRaw = String(repeating: "A", count: 200)
        var components = URLComponents(string: "standoo://start-custom-break")!
        components.queryItems = [
            URLQueryItem(name: "seconds", value: "120"),
            URLQueryItem(name: "message", value: "Hello\u{0000}\u{001B}\n\tWorld " + longRaw)
        ]
        if case .startCustomBreak(let secs, let msg) = URLCommandParser.parse(components.url!) {
            XCTAssertEqual(secs, 120)
            XCTAssertEqual(msg?.count, 140)
            XCTAssertTrue(msg?.hasPrefix("HelloWorld ") ?? false)
        } else {
            XCTFail("Expected startCustomBreak command")
        }

        // Control-only message becomes nil
        var ctrlComponents = URLComponents(string: "standoo://start-custom-break")!
        ctrlComponents.queryItems = [
            URLQueryItem(name: "seconds", value: "60"),
            URLQueryItem(name: "message", value: "\u{0000}\n\r\t ")
        ]
        XCTAssertEqual(
            URLCommandParser.parse(ctrlComponents.url!),
            .startCustomBreak(seconds: 60, message: nil)
        )
    }

    func testAppSettingsBackwardCompatibleDecoding() throws {
        // Legacy JSON payload omitting enableURLSchemeControl and confirmPrivilegedURLActions
        let legacyJSON = Data(
            """
            {
                "workIntervalMinutes": 25,
                "shortBreakSeconds": 30
            }
            """.utf8)

        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        XCTAssertEqual(decoded.workIntervalMinutes, 25)
        XCTAssertEqual(decoded.shortBreakSeconds, 30)
        XCTAssertFalse(decoded.enableURLSchemeControl)
        XCTAssertTrue(decoded.confirmPrivilegedURLActions)
        XCTAssertTrue(decoded.allowURLTriggeredAutomations)
    }

    func testPreviewRoutesAreRejectedByURLCommandParserAndSharedHelpers() {
        let previewURLs = [
            "standoo://preview-wellness?kind=blink",
            "standoo://hide-wellness",
            "standoo://onboarding",
            "standoo://preview-break?mode=split",
            "standoo://hide-break"
        ]
        for raw in previewURLs {
            XCTAssertNil(URLCommandParser.parse(URL(string: raw)!), "Expected nil for preview route \(raw)")
        }

        XCTAssertEqual(URLCommandParser.clamp(5, to: 10...3600), 10)
        XCTAssertEqual(URLCommandParser.clamp(99_999, to: 10...3600), 3600)
        XCTAssertEqual(URLCommandParser.clampMinutesToSeconds(Int.max, range: URLCommandParser.pauseSecondsRange), 28_800)
        XCTAssertEqual(URLCommandParser.clampMinutesToSeconds(Int.min, range: URLCommandParser.postponeSecondsRange), 60)
        XCTAssertEqual(URLCommandParser.clampMinutesToSeconds(5, range: URLCommandParser.postponeSecondsRange), 300)
        XCTAssertNil(URLCommandParser.sanitizeMessage("\u{0000}\n\r\t "))
        XCTAssertEqual(URLCommandParser.sanitizeMessage("  Take a\u{0007} breath\n "), "Take a breath")
    }

    func testReminderPositionCoversAllNineAnchorsAndRoundTripsCodable() throws {
        let expectedOrder: [ReminderPosition] = [
            .topLeft, .topCenter, .topRight,
            .centerLeft, .center, .centerRight,
            .bottomLeft, .bottomCenter, .bottomRight
        ]
        XCTAssertEqual(ReminderPosition.allCases, expectedOrder)
        XCTAssertEqual(Set(ReminderPosition.allCases.map(\.rawValue)).count, 9)

        for position in ReminderPosition.allCases {
            XCTAssertFalse(position.displayName.isEmpty)
            let encoded = try JSONEncoder().encode(position)
            let decoded = try JSONDecoder().decode(ReminderPosition.self, from: encoded)
            XCTAssertEqual(decoded, position)
        }

        // Verify legacy 5 raw values decode unchanged
        let legacyRawValues: [(String, ReminderPosition)] = [
            ("topCenter", .topCenter),
            ("topRight", .topRight),
            ("center", .center),
            ("bottomCenter", .bottomCenter),
            ("bottomRight", .bottomRight)
        ]
        for (raw, expected) in legacyRawValues {
            let decoded = try JSONDecoder().decode(ReminderPosition.self, from: Data("\"\(raw)\"".utf8))
            XCTAssertEqual(decoded, expected)
        }
    }
}
