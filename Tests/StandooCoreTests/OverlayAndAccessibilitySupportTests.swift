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

    func testMotionPolicyStateCombinesSystemReduceMotionAndPauseAnimations() {
        XCTAssertFalse(MotionPolicyState(systemReduceMotion: false, pauseAnimations: false).shouldReduceMotion)
        XCTAssertTrue(MotionPolicyState(systemReduceMotion: true, pauseAnimations: false).shouldReduceMotion)
        XCTAssertTrue(MotionPolicyState(systemReduceMotion: false, pauseAnimations: true).shouldReduceMotion)
        XCTAssertTrue(MotionPolicyState(systemReduceMotion: true, pauseAnimations: true).shouldReduceMotion)
        XCTAssertTrue(
            MotionPolicyState(systemReduceMotion: false, pauseAnimations: false)
                .resolvedShouldReduceMotion(environmentReduceMotion: true)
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
    }
}
