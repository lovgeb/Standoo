import XCTest
@testable import StandooCore

final class NaturalBreakAndSmartPauseTests: XCTestCase {
    func testNaturalBreakRestartVsResumeClassification() {
        var settings = AppSettings.default
        settings.naturalBreakIdleThresholdSeconds = 180
        settings.naturalBreakRestartThresholdSeconds = 300
        let now = Date()

        let shortUnlocked = NaturalBreakClassifier.classify(
            idleDurationSeconds: 200,
            wasScreenLocked: false,
            priorElapsedWorkSeconds: 800,
            settings: settings,
            now: now
        )
        XCTAssertEqual(shortUnlocked.action, .resumedSession)

        let locked = NaturalBreakClassifier.classify(
            idleDurationSeconds: 200,
            wasScreenLocked: true,
            priorElapsedWorkSeconds: 800,
            settings: settings,
            now: now
        )
        XCTAssertEqual(locked.action, .restartedSession)

        let longUnlocked = NaturalBreakClassifier.classify(
            idleDurationSeconds: 420,
            wasScreenLocked: false,
            priorElapsedWorkSeconds: 800,
            settings: settings,
            now: now
        )
        XCTAssertEqual(longUnlocked.action, .restartedSession)
    }

    func testSmartPauseDeepFocusModesAndMicExclusion() {
        var settings = AppSettings.default
        settings.ignoredMicUIDs = ["virtual-loopback"]
        settings.deepFocusRules = [
            DeepFocusAppRule(bundleIdentifier: "com.apple.Keynote", appName: "Keynote", triggerMode: .foregroundAndFullscreen),
            DeepFocusAppRule(bundleIdentifier: "com.figma.Desktop", appName: "Figma", triggerMode: .foreground),
            DeepFocusAppRule(bundleIdentifier: "com.obsproject.obs-studio", appName: "OBS", triggerMode: .whenOpen)
        ]
        let evaluator = SmartPauseEvaluator()

        // Ignored mic alone should not trigger meeting pause.
        let ignoredMicSnap = ActivitySnapshot(isMicActive: true, activeMicUIDs: ["virtual-loopback"], isCameraActive: false)
        XCTAssertFalse(evaluator.activeReasons(for: ignoredMicSnap, settings: settings).contains(.meeting))

        // Keynote non-fullscreen shouldn't trigger foregroundAndFullscreen.
        let keynoteWindowed = ActivitySnapshot(frontmostAppBundleID: "com.apple.Keynote", isFrontmostFullscreen: false)
        XCTAssertFalse(evaluator.activeReasons(for: keynoteWindowed, settings: settings).contains(.deepFocusApp))

        // Keynote fullscreen triggers.
        let keynoteFull = ActivitySnapshot(frontmostAppBundleID: "com.apple.Keynote", isFrontmostFullscreen: true)
        XCTAssertTrue(evaluator.activeReasons(for: keynoteFull, settings: settings).contains(.deepFocusApp))

        // OBS open in background triggers whenOpen.
        let obsOpen = ActivitySnapshot(runningAppBundleIDs: ["com.obsproject.obs-studio"])
        XCTAssertTrue(evaluator.activeReasons(for: obsOpen, settings: settings).contains(.deepFocusApp))
    }

    func testOverlappingPauseReasonsDoNotDoubleCountCooldown() {
        var settings = AppSettings.default
        settings.smartPauseCooldownSeconds = 60
        let evaluator = SmartPauseEvaluator()
        let start = Date()

        // Meeting active at t=0
        _ = evaluator.evaluateWithCooldown(now: start, snapshot: ActivitySnapshot(isCameraActive: true), settings: settings)
        // Video overlaps at t=30
        _ = evaluator.evaluateWithCooldown(
            now: start.addingTimeInterval(30),
            snapshot: ActivitySnapshot(isCameraActive: true, isVideoPlayingForeground: true),
            settings: settings
        )
        // Both end at t=40 -> single cooldown of 60s
        let res = evaluator.evaluateWithCooldown(now: start.addingTimeInterval(40), snapshot: ActivitySnapshot(), settings: settings)
        XCTAssertEqual(res.cooldownRemaining, 50) // 60 - (40 - 30) = 50s, not 120s
    }
}
