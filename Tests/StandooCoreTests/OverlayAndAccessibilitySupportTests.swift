import XCTest
@testable import StandooCore

final class OverlayAndAccessibilitySupportTests: XCTestCase {
    func testPausableDismissTimerPauseResumeAndGracePeriod() {
        var now = Date(timeIntervalSince1970: 1_000)
        let timer = PausableDismissTimer(minimumResumeGraceSeconds: 3.0, nowProvider: { now })

        timer.start(duration: 10.0) {}
        XCTAssertTrue(timer.isActive)
        XCTAssertFalse(timer.isPaused)
        XCTAssertEqual(timer.remainingSeconds(at: now.addingTimeInterval(4.0)), 6.0, accuracy: 0.001)

        // Pause on hover after 4s -> 6s remain regardless of how much time passes while paused.
        now = now.addingTimeInterval(4.0)
        timer.pause(reason: "hover", at: now)
        XCTAssertTrue(timer.isPaused)
        XCTAssertEqual(timer.remainingSeconds(at: now.addingTimeInterval(30.0)), 6.0, accuracy: 0.001)

        // Overlapping keyboard focus reason keeps timer paused until both reasons clear.
        timer.pause(reason: "focus", at: now.addingTimeInterval(5.0))
        XCTAssertNil(timer.resume(reason: "hover", at: now.addingTimeInterval(6.0)))
        XCTAssertTrue(timer.isPaused)

        let resumedDelay = timer.resume(reason: "focus", at: now.addingTimeInterval(7.0))
        XCTAssertEqual(resumedDelay ?? 0, 6.0, accuracy: 0.001)
        XCTAssertFalse(timer.isPaused)

        // Pause when only 1.0s remains -> resuming enforces at least the 3.0s grace period.
        let nearEnd = now.addingTimeInterval(12.0) // 5.0s after resume at +7.0s -> 1.0s remaining
        timer.pause(reason: "hover", at: nearEnd)
        XCTAssertEqual(timer.remainingSeconds(at: nearEnd), 1.0, accuracy: 0.001)

        let graceDelay = timer.resume(reason: "hover", at: nearEnd.addingTimeInterval(2.0))
        XCTAssertEqual(graceDelay ?? 0, 3.0, accuracy: 0.001)

        timer.cancel()
        XCTAssertFalse(timer.isActive)
        XCTAssertFalse(timer.isPaused)
        XCTAssertEqual(timer.remainingSeconds(), 0.0, accuracy: 0.001)
    }

    func testPausableDismissTimerDisabledWhenDurationIsNil() {
        let timer = PausableDismissTimer()
        timer.start(duration: nil) {}
        XCTAssertFalse(timer.isActive)
        XCTAssertEqual(timer.remainingSeconds(), 0.0, accuracy: 0.001)
    }

    func testHotKeysConfigBackwardCompatibleDecoding() throws {
        let legacyJSON = """
        {
          "toggleQuickLook": { "keyCode": 37, "modifiers": 6400, "displayLabel": "⌃⌥⌘L", "isEnabled": false },
          "startNextBreak": { "keyCode": 11, "modifiers": 6400, "displayLabel": "⌃⌥⌘B", "isEnabled": true },
          "startCustomBreak": { "keyCode": 8, "modifiers": 6400, "displayLabel": "⌃⌥⌘C", "isEnabled": true },
          "togglePause": { "keyCode": 35, "modifiers": 6400, "displayLabel": "⌃⌥⌘P", "isEnabled": true },
          "restartCycle": { "keyCode": 15, "modifiers": 6400, "displayLabel": "⌃⌥⌘R", "isEnabled": true }
        }
        """
        let decoded = try JSONDecoder().decode(HotKeysConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertFalse(decoded.toggleQuickLook.isEnabled)
        XCTAssertEqual(decoded.skipOrEndBreak, HotKeysConfig.defaultSkipOrEndBreak)
        XCTAssertEqual(decoded.postponeBreak, HotKeysConfig.defaultPostponeBreak)
        XCTAssertEqual(decoded.focusActiveHUD, HotKeysConfig.defaultFocusActiveHUD)

        let reencoded = try JSONEncoder().encode(decoded)
        let roundTripped = try JSONDecoder().decode(HotKeysConfig.self, from: reencoded)
        XCTAssertEqual(roundTripped, decoded)
    }

    func testAppSettingsAndWellnessConfigBackwardCompatibleDecoding() throws {
        // Simulate a legacy settings.json payload missing the newly introduced timing & hotkey fields.
        let legacyJSON = """
        {
          "workIntervalMinutes": 35,
          "skipDifficulty": "hardcore",
          "preBreakVisibleSeconds": 15,
          "wellness": {
            "displayDurationSeconds": 12
          },
          "hotKeys": {
            "toggleQuickLook": { "keyCode": 37, "modifiers": 6400, "displayLabel": "⌃⌥⌘L", "isEnabled": true }
          }
        }
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.workIntervalMinutes, 35)
        XCTAssertEqual(decoded.skipDifficulty, .hardcore)
        XCTAssertEqual(decoded.preBreakVisibleSeconds, 15)
        XCTAssertTrue(decoded.autoDismissNotifications)
        XCTAssertEqual(decoded.naturalBreakToastDurationSeconds, 8)
        XCTAssertEqual(decoded.overtimeNudgeDurationSeconds, 9)
        XCTAssertEqual(decoded.wellness.displayDurationSeconds, 12)
        XCTAssertTrue(decoded.wellness.autoDismissEnabled)
        XCTAssertEqual(decoded.hotKeys.focusActiveHUD, HotKeysConfig.defaultFocusActiveHUD)
    }

    func testSplitTextureCacheKeyAndSizing() {
        let key1x = SplitTextureCacheKey(
            preset: .leatherDark,
            logicalWidth: 2560.2,
            logicalHeight: 400.4,
            displayScale: 1.0
        )
        let key1xSame = SplitTextureCacheKey(
            preset: .leatherDark,
            logicalWidth: 2559.8,
            logicalHeight: 399.7,
            displayScale: 1.0
        )
        let key2x = SplitTextureCacheKey(
            preset: .leatherDark,
            logicalWidth: 2560,
            logicalHeight: 400,
            displayScale: 2.0
        )
        let keyOtherPreset = SplitTextureCacheKey(
            preset: .brushedMetal,
            logicalWidth: 2560,
            logicalHeight: 400,
            displayScale: 2.0
        )

        XCTAssertNotNil(key1x)
        XCTAssertEqual(key1x, key1xSame)
        XCTAssertEqual(key1x?.cacheIdentifier, key1xSame?.cacheIdentifier)
        XCTAssertNotEqual(key1x, key2x)
        XCTAssertNotEqual(key2x, keyOtherPreset)

        XCTAssertEqual(key2x?.pixelWidth, 5120)
        XCTAssertEqual(key2x?.pixelHeight, 800)
        XCTAssertEqual(key2x?.estimatedByteCost, 5120 * 800 * 4)

        // Zero, negative, and non-finite inputs safely return nil.
        XCTAssertNil(SplitTextureCacheKey(preset: .linen, logicalWidth: 0, logicalHeight: 400, displayScale: 2.0))
        XCTAssertNil(SplitTextureCacheKey(preset: .linen, logicalWidth: 1440, logicalHeight: -10, displayScale: 2.0))
        XCTAssertNil(SplitTextureCacheKey(preset: .linen, logicalWidth: 1440, logicalHeight: 400, displayScale: 0))
        XCTAssertNil(SplitTextureCacheKey(preset: .linen, logicalWidth: .nan, logicalHeight: 400, displayScale: 2.0))

        // Band height clamping [320, 460].
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 0), 320.0, accuracy: 0.001)
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 600), 320.0, accuracy: 0.001)
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 900), 414.0, accuracy: 0.001)
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 1440), 460.0, accuracy: 0.001)
    }

    func testAppSettingsTextScaleClampingAndPersistence() throws {
        XCTAssertEqual(AppSettings.default.textScale, 1.0, accuracy: 0.0001)
        XCTAssertEqual(AppSettings.clampTextScale(0.5), 1.0, accuracy: 0.0001)
        XCTAssertEqual(AppSettings.clampTextScale(1.4), 1.4, accuracy: 0.0001)
        XCTAssertEqual(AppSettings.clampTextScale(3.2), 2.0, accuracy: 0.0001)
        XCTAssertEqual(AppSettings.clampTextScale(.nan), 1.0, accuracy: 0.0001)

        var settings = AppSettings.default
        settings.textScale = 1.6
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertEqual(decoded.textScale, 1.6, accuracy: 0.0001)

        // Legacy payload missing textScale defaults cleanly to 1.0.
        let legacyDecoded = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(legacyDecoded.textScale, 1.0, accuracy: 0.0001)

        // Out-of-range persisted payload is clamped to [1.0, 2.0].
        let outOfRange = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"textScale": 4.5}"#.utf8))
        XCTAssertEqual(outOfRange.textScale, 2.0, accuracy: 0.0001)
    }

    func testPausableDismissTimerRemainingFractionAndStateChangeCallback() {
        var now = Date(timeIntervalSince1970: 5_000)
        let timer = PausableDismissTimer(minimumResumeGraceSeconds: 2.0, nowProvider: { now })
        var stateTransitions = 0
        timer.onStateChange = { stateTransitions += 1 }

        timer.start(duration: 8.0) {}
        XCTAssertEqual(stateTransitions, 1)
        XCTAssertEqual(timer.totalDurationSeconds, 8.0, accuracy: 0.001)
        XCTAssertEqual(timer.remainingFraction(at: now), 1.0, accuracy: 0.001)
        XCTAssertEqual(timer.remainingFraction(at: now.addingTimeInterval(2.0)), 0.75, accuracy: 0.001)

        now = now.addingTimeInterval(4.0)
        timer.pause(reason: "hover", at: now)
        XCTAssertEqual(stateTransitions, 2)
        XCTAssertEqual(timer.remainingFraction(at: now.addingTimeInterval(20.0)), 0.5, accuracy: 0.001)

        _ = timer.resume(reason: "hover", at: now.addingTimeInterval(20.0))
        XCTAssertEqual(stateTransitions, 3)
        XCTAssertEqual(timer.remainingFraction(at: now.addingTimeInterval(22.0)), 0.25, accuracy: 0.001)

        timer.cancel()
        XCTAssertEqual(stateTransitions, 4)
        XCTAssertEqual(timer.remainingFraction(), 0.0, accuracy: 0.001)
    }

    func testBreakEscapeConfirmationStateIsNonExpiringAndDisarmsCleanly() {
        var state = BreakEscapeConfirmationState()
        XCTAssertFalse(state.isArmed)

        // First Escape arms confirmation.
        XCTAssertEqual(state.handleEscapePress(), .armed)
        XCTAssertTrue(state.isArmed)

        // Second Escape confirms skip and resets armed state.
        XCTAssertEqual(state.handleEscapePress(), .confirmedSkip)
        XCTAssertFalse(state.isArmed)

        // Re-arming and calling disarm() cancels confirmation.
        XCTAssertEqual(state.handleEscapePress(), .armed)
        XCTAssertTrue(state.isArmed)
        state.disarm()
        XCTAssertFalse(state.isArmed)
        XCTAssertEqual(state.handleEscapePress(), .armed)
    }

    func testHitTargetGuardrailScannerDetectsViolationsAndPassesStandooApp() throws {
        // Negative fixture: raw xmark outside AccessibleControls.swift
        let rawXmarkFixture = """
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .frame(width: 18, height: 18)
        }
        """
        let rawViolations = HitTargetGuardrailScanner.scan(source: rawXmarkFixture, filePath: "Sources/StandooApp/Overlays/Demo.swift")
        XCTAssertTrue(rawViolations.contains { $0.rule == "raw_xmark_dismiss_button" })
        XCTAssertTrue(rawViolations.contains { $0.rule == "undersized_button_frame" })

        // Negative fixture: undersized minimumHitTarget
        let undersizedHitTargetFixture = """
        Button("Close") {}
            .minimumHitTarget(minSize: 18)
        """
        let minSizeViolations = HitTargetGuardrailScanner.scan(source: undersizedHitTargetFixture, filePath: "Sources/StandooApp/Settings/Demo.swift")
        XCTAssertEqual(minSizeViolations.map(\.rule), ["undersized_hit_target"])

        // Negative fixture: undersized inline stepper icon frame
        let stepperFixture = #"Image(systemName: "minus").font(.system(size: 9)).frame(width: 20, height: 22)"#
        let stepperViolations = HitTargetGuardrailScanner.scan(source: stepperFixture, filePath: "Sources/StandooApp/Settings/Demo.swift")
        XCTAssertEqual(stepperViolations.map(\.rule), ["undersized_button_frame"])

        // Allowed: xmark inside AccessibleControls.swift with >=24pt frame
        let allowedFixture = """
        Image(systemName: "xmark")
            .frame(width: 24, height: 24)
        """
        XCTAssertTrue(
            HitTargetGuardrailScanner.scan(source: allowedFixture, filePath: "Sources/StandooApp/UI/AccessibleControls.swift").isEmpty
        )

        // Scan the real Sources/StandooApp tree and assert zero violations.
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let appSourcesURL = repoRoot.appendingPathComponent("Sources/StandooApp")
        guard let enumerator = FileManager.default.enumerator(
            at: appSourcesURL,
            includingPropertiesForKeys: nil
        ) else {
            XCTFail("Could not enumerate \(appSourcesURL.path)")
            return
        }

        var allViolations: [HitTargetGuardrailScanner.Violation] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            let contents = try String(contentsOf: fileURL, encoding: .utf8)
            allViolations.append(contentsOf: HitTargetGuardrailScanner.scan(source: contents, filePath: fileURL.path))
        }

        XCTAssertTrue(
            allViolations.isEmpty,
            "Found hit-target guardrail violations:\n" + allViolations.map {
                "\($0.filePath):\($0.lineNumber) [\($0.rule)] \($0.snippet)"
            }.joined(separator: "\n")
        )
    }
}
