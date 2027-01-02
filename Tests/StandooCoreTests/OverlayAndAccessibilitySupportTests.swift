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
        let nearEnd = now.addingTimeInterval(12.0)  // 5.0s after resume at +7.0s -> 1.0s remaining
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
        XCTAssertEqual(timer.progressSnapshot(), .inactive)
    }

    func testPausableDismissTimerProgressSnapshotAndStateChangeCallbacks() {
        var now = Date(timeIntervalSince1970: 2_000)
        let timer = PausableDismissTimer(minimumResumeGraceSeconds: 3.0, nowProvider: { now })
        var snapshots: [PausableDismissProgressSnapshot] = []
        timer.onStateChange = { snapshots.append($0) }

        timer.start(duration: 10.0) {}
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertTrue(snapshots[0].isActive)
        XCTAssertFalse(snapshots[0].isPaused)
        XCTAssertEqual(snapshots[0].totalDuration, 10.0, accuracy: 0.001)
        XCTAssertEqual(snapshots[0].fractionRemaining(at: now), 1.0, accuracy: 0.001)
        XCTAssertEqual(snapshots[0].fractionRemaining(at: now.addingTimeInterval(4.0)), 0.6, accuracy: 0.001)

        // Pause at +4s -> freezes at 6.0s remaining (0.6 fraction) regardless of later timestamps.
        now = now.addingTimeInterval(4.0)
        timer.pause(reason: "hover", at: now)
        XCTAssertEqual(snapshots.count, 2)
        XCTAssertTrue(snapshots[1].isPaused)
        XCTAssertNil(snapshots[1].deadline)
        XCTAssertEqual(snapshots[1].fractionRemaining(at: now.addingTimeInterval(25.0)), 0.6, accuracy: 0.001)

        // Resume at +10s -> resumes with 6.0s remaining from new timestamp.
        now = now.addingTimeInterval(6.0)
        _ = timer.resume(reason: "hover", at: now)
        XCTAssertEqual(snapshots.count, 3)
        XCTAssertFalse(snapshots[2].isPaused)
        XCTAssertNotNil(snapshots[2].deadline)
        XCTAssertEqual(snapshots[2].fractionRemaining(at: now), 0.6, accuracy: 0.001)

        // Pause when only 1.0s remains -> resume expands remaining time to 3.0s grace period (0.3 fraction).
        now = now.addingTimeInterval(5.0)
        timer.pause(reason: "focus", at: now)
        XCTAssertEqual(snapshots.last?.remainingSeconds ?? -1, 1.0, accuracy: 0.001)
        XCTAssertEqual(snapshots.last?.fractionRemaining(at: now.addingTimeInterval(10.0)) ?? -1, 0.1, accuracy: 0.001)

        now = now.addingTimeInterval(2.0)
        _ = timer.resume(reason: "focus", at: now)
        XCTAssertEqual(snapshots.last?.remainingSeconds ?? -1, 3.0, accuracy: 0.001)
        XCTAssertEqual(snapshots.last?.fractionRemaining(at: now) ?? -1, 0.3, accuracy: 0.001)
        XCTAssertEqual(snapshots.last?.fractionRemaining(at: now.addingTimeInterval(1.5)) ?? -1, 0.15, accuracy: 0.001)

        timer.cancel()
        XCTAssertEqual(snapshots.last, .inactive)
    }

    func testFloatingHUDSlotLayoutTopRightStackingAndReflow() {
        let overtime = FloatingHUDSlotLayout.TopRightSlotItem(contentHeight: 64, shadowPadding: 18)
        let naturalBreak = FloatingHUDSlotLayout.TopRightSlotItem(contentHeight: 68, shadowPadding: 18)

        // Single card at top-right on 1000pt tall visibleFrame.
        let single = FloatingHUDSlotLayout.topRightOriginY(visibleMaxY: 1000, items: [overtime])
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single[0], 1000 - 16 - 64 - 18, accuracy: 0.001)

        // Concurrent overtime + natural break toast stack downward with an exact 10pt gap.
        let stacked = FloatingHUDSlotLayout.topRightOriginY(visibleMaxY: 1000, items: [overtime, naturalBreak])
        XCTAssertEqual(stacked.count, 2)
        XCTAssertEqual(stacked[0], 902.0, accuracy: 0.001)
        XCTAssertEqual(stacked[1], 1000 - 16 - 64 - 10 - 68 - 18, accuracy: 0.001)

        // Visible bottom edge of card 0 minus visible top edge of card 1 equals 10pt gap.
        let card0VisibleBottom = stacked[0] + overtime.shadowPadding
        let card1VisibleTop = stacked[1] + naturalBreak.shadowPadding + naturalBreak.contentHeight
        XCTAssertEqual(card0VisibleBottom - card1VisibleTop, 10.0, accuracy: 0.001)

        // Dismissing card 0 reflows card 1 up to the top slot.
        let reflowed = FloatingHUDSlotLayout.topRightOriginY(visibleMaxY: 1000, items: [naturalBreak])
        XCTAssertEqual(reflowed[0], 1000 - 16 - 68 - 18, accuracy: 0.001)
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

        // Band height clamping [380, 500] at 50% of container height.
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 0), 380.0, accuracy: 0.001)
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 600), 380.0, accuracy: 0.001)
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 800), 400.0, accuracy: 0.001)
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 900), 450.0, accuracy: 0.001)
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 982), 491.0, accuracy: 0.001)
        XCTAssertEqual(SplitTextureSizing.bandHeight(for: 1440), 500.0, accuracy: 0.001)
    }

    func testMotionPolicyStateCombinesSystemReduceMotionAndPauseAnimations() {
        XCTAssertFalse(MotionPolicyState(systemReduceMotion: false, pauseAnimations: false).shouldReduceMotion)
        XCTAssertTrue(MotionPolicyState(systemReduceMotion: true, pauseAnimations: false).shouldReduceMotion)
        XCTAssertTrue(MotionPolicyState(systemReduceMotion: false, pauseAnimations: true).shouldReduceMotion)
        XCTAssertTrue(MotionPolicyState(systemReduceMotion: true, pauseAnimations: true).shouldReduceMotion)
        XCTAssertTrue(
            MotionPolicyState(systemReduceMotion: false, pauseAnimations: false)
                .resolvedShouldReduceMotion(environmentReduceMotion: true)
        )
        XCTAssertTrue(
            MotionPolicyState(systemReduceMotion: false, pauseAnimations: false)
                .resolvedShouldReduceMotion(pauseAnimationsOverride: true)
        )
        XCTAssertFalse(
            MotionPolicyState(systemReduceMotion: false, pauseAnimations: false)
                .resolvedShouldReduceMotion(environmentReduceMotion: false, pauseAnimationsOverride: false)
        )
        XCTAssertTrue(
            MotionPolicyState(systemReduceMotion: true, pauseAnimations: false)
                .resolvedShouldReduceMotion(environmentReduceMotion: false, pauseAnimationsOverride: false)
        )
    }

    func testWellnessPlaybackModeSeparatesLiveAutoDismissFromPreviewRest() {
        XCTAssertEqual(
            WellnessPlaybackMode.resolve(forPreview: false, shouldReduceMotion: true, autoDismissDuration: 2.6),
            .staticLiveAutoDismiss(duration: 2.6)
        )
        XCTAssertEqual(
            WellnessPlaybackMode.resolve(forPreview: true, shouldReduceMotion: true, autoDismissDuration: 2.6),
            .staticPreviewRest
        )
        XCTAssertEqual(
            WellnessPlaybackMode.resolve(forPreview: false, shouldReduceMotion: false, autoDismissDuration: 2.6),
            .animatedLive
        )
        XCTAssertEqual(
            WellnessPlaybackMode.resolve(forPreview: true, shouldReduceMotion: false, autoDismissDuration: 2.6),
            .animatedPreview
        )
        XCTAssertEqual(
            WellnessPlaybackMode.resolve(forPreview: false, shouldReduceMotion: true, autoDismissDuration: 0.0),
            .staticLiveAutoDismiss(duration: 1.0)
        )
    }

    func testWellnessAnnouncementFormatterIncludesErgonomicCueAndStateChanges() {
        let postureAnnouncement = WellnessAnnouncementFormatter.arrivalAnnouncement(
            title: "Posture",
            message: "Lift your crown",
            ergonomicCue: "Relax shoulders and lengthen spine"
        )
        XCTAssertTrue(postureAnnouncement.contains("Posture"))
        XCTAssertTrue(postureAnnouncement.contains("Lift your crown"))
        XCTAssertTrue(postureAnnouncement.contains("Relax shoulders and lengthen spine"))

        XCTAssertEqual(
            WellnessAnnouncementFormatter.arrivalAnnouncement(title: "Blink", message: "", ergonomicCue: nil),
            "Blink reminder."
        )

        let standUpDone = WellnessAnnouncementFormatter.standUpCheckedOffAnnouncement()
        XCTAssertTrue(standUpDone.lowercased().contains("completed"))

        let folded = WellnessAnnouncementFormatter.customReminderStateAnnouncement(title: "Drink Water", isExpanded: false)
        let expanded = WellnessAnnouncementFormatter.customReminderStateAnnouncement(title: "Drink Water", isExpanded: true)
        XCTAssertNotEqual(folded, expanded)
        XCTAssertTrue(folded.contains("Drink Water"))
        XCTAssertTrue(expanded.contains("Drink Water"))

        let customDone = WellnessAnnouncementFormatter.customReminderCheckedOffAnnouncement(title: "Drink Water")
        XCTAssertTrue(customDone.lowercased().contains("done"))

        let persistentAnnouncement = WellnessAnnouncementFormatter.arrivalAnnouncement(
            title: "Drink Water",
            message: "Hydrate now",
            interactiveHint: WellnessAnnouncementFormatter.persistentReminderInteractiveHint
        )
        XCTAssertTrue(persistentAnnouncement.lowercased().contains("focus overlay shortcut"))
        XCTAssertFalse(persistentAnnouncement.lowercased().contains("escape"))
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
        timer.onStateChange = { _ in stateTransitions += 1 }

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
        let repoRoot =
            testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let appSourcesURL = repoRoot.appendingPathComponent("Sources/StandooApp")
        guard
            let enumerator = FileManager.default.enumerator(
                at: appSourcesURL,
                includingPropertiesForKeys: nil
            )
        else {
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
            "Found hit-target guardrail violations:\n"
                + allViolations.map {
                    "\($0.filePath):\($0.lineNumber) [\($0.rule)] \($0.snippet)"
                }.joined(separator: "\n")
        )
    }
}
