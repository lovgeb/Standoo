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

    func testExcludedBackgroundMeetingAppDoesNotSuppressHardwareCall() {
        var settings = AppSettings.default
        settings.pauseDuringMeetings = true
        settings.excludedMeetingBundleIDs = ["com.tinyspeck.slackmacgap"]
        let evaluator = SmartPauseEvaluator()

        // Slack runs in background while user is in a Chrome call with active mic.
        let backgroundExcludedSnap = ActivitySnapshot(
            isMicActive: true,
            activeMicUIDs: ["macbook-mic"],
            isCameraActive: false,
            activeMeetingAppName: "Slack",
            activeMeetingBundleID: "com.tinyspeck.slackmacgap",
            frontmostAppBundleID: "com.google.Chrome"
        )
        XCTAssertTrue(evaluator.activeReasons(for: backgroundExcludedSnap, settings: settings).contains(.meeting))

        // When Slack itself is frontmost and excluded, meeting pause is suppressed.
        let frontmostExcludedSnap = ActivitySnapshot(
            isMicActive: true,
            activeMicUIDs: ["macbook-mic"],
            isCameraActive: false,
            activeMeetingAppName: "Slack",
            activeMeetingBundleID: "com.tinyspeck.slackmacgap",
            frontmostAppBundleID: "com.tinyspeck.slackmacgap"
        )
        XCTAssertFalse(evaluator.activeReasons(for: frontmostExcludedSnap, settings: settings).contains(.meeting))
    }

    func testMultipleScreenRecordersRespectPartialExclusions() {
        var settings = AppSettings.default
        settings.pauseDuringScreenRecording = true
        settings.excludedRecordingBundleIDs = ["pl.maketheweb.cleanshotx"]
        let evaluator = SmartPauseEvaluator()

        // Only excluded recorder active -> no pause.
        let onlyExcluded = ActivitySnapshot(
            screenRecordingAppName: "CleanShot X",
            screenRecordingBundleID: "pl.maketheweb.cleanshotx",
            activeScreenRecorderBundleIDs: ["pl.maketheweb.cleanshotx"]
        )
        XCTAssertFalse(evaluator.activeReasons(for: onlyExcluded, settings: settings).contains(.screenRecording))

        // Excluded recorder + active non-excluded recorder -> pauses.
        let mixedRecorders = ActivitySnapshot(
            screenRecordingAppName: "CleanShot X",
            screenRecordingBundleID: "pl.maketheweb.cleanshotx",
            activeScreenRecorderBundleIDs: ["pl.maketheweb.cleanshotx", "com.obsproject.obs-studio"]
        )
        XCTAssertTrue(evaluator.activeReasons(for: mixedRecorders, settings: settings).contains(.screenRecording))

        // Idle menu-bar recorder produces no active recorder signal -> no pause.
        let idleRecorder = ActivitySnapshot(
            runningAppBundleIDs: ["pl.maketheweb.cleanshotx", "com.loom.desktop"],
            activeScreenRecorderBundleIDs: []
        )
        XCTAssertFalse(evaluator.activeReasons(for: idleRecorder, settings: settings).contains(.screenRecording))
    }

    func testVideoPlaybackAndFocusFilterTransitions() {
        var settings = AppSettings.default
        settings.pauseDuringVideo = true
        settings.videoDetectionMode = .foregroundOnly
        let evaluator = SmartPauseEvaluator()

        // Fullscreen browser without active video signal does not pause.
        let silentFullscreenBrowser = ActivitySnapshot(
            frontmostAppBundleID: "com.google.Chrome",
            isFrontmostFullscreen: true,
            isVideoPlayingForeground: false,
            isVideoPlayingBackground: false
        )
        XCTAssertFalse(evaluator.activeReasons(for: silentFullscreenBrowser, settings: settings).contains(.videoPlayback))

        // Active foreground video playback pauses.
        let activeVideo = ActivitySnapshot(
            frontmostAppBundleID: "com.google.Chrome",
            isFrontmostFullscreen: false,
            isVideoPlayingForeground: true
        )
        XCTAssertTrue(evaluator.activeReasons(for: activeVideo, settings: settings).contains(.videoPlayback))

        // Background video only pauses in foregroundAndBackground mode.
        let bgVideo = ActivitySnapshot(isVideoPlayingForeground: false, isVideoPlayingBackground: true)
        XCTAssertFalse(evaluator.activeReasons(for: bgVideo, settings: settings).contains(.videoPlayback))
        settings.videoDetectionMode = .foregroundAndBackground
        XCTAssertTrue(evaluator.activeReasons(for: bgVideo, settings: settings).contains(.videoPlayback))

        // Focus filter pause sets and clears .focusFilter cleanly.
        XCTAssertTrue(evaluator.activeReasons(for: ActivitySnapshot(isFocusFilterPaused: true), settings: settings).contains(.focusFilter))
        XCTAssertFalse(evaluator.activeReasons(for: ActivitySnapshot(isFocusFilterPaused: false), settings: settings).contains(.focusFilter))
    }

    func testShouldProbeFullscreenGating() {
        var settings = AppSettings.default
        settings.pauseDuringVideo = true
        settings.pauseDuringFullscreenGames = true
        settings.deepFocusRules = [
            DeepFocusAppRule(bundleIdentifier: "com.apple.Keynote", appName: "Keynote", triggerMode: .foregroundAndFullscreen),
            DeepFocusAppRule(bundleIdentifier: "com.figma.Desktop", appName: "Figma", triggerMode: .foreground)
        ]

        XCTAssertFalse(SmartPauseEvaluator.shouldProbeFullscreen(frontmostBundleID: nil, settings: settings))
        XCTAssertFalse(SmartPauseEvaluator.shouldProbeFullscreen(frontmostBundleID: "com.apple.finder", settings: settings))
        XCTAssertFalse(SmartPauseEvaluator.shouldProbeFullscreen(frontmostBundleID: "com.figma.Desktop", settings: settings))
        XCTAssertTrue(SmartPauseEvaluator.shouldProbeFullscreen(frontmostBundleID: "com.apple.Safari", settings: settings))
        XCTAssertTrue(SmartPauseEvaluator.shouldProbeFullscreen(frontmostBundleID: "com.valvesoftware.steam.app", settings: settings))
        XCTAssertTrue(SmartPauseEvaluator.shouldProbeFullscreen(frontmostBundleID: "com.apple.Keynote", settings: settings))

        settings.pauseDuringVideo = false
        XCTAssertFalse(SmartPauseEvaluator.shouldProbeFullscreen(frontmostBundleID: "com.apple.Safari", settings: settings))

        settings.pauseDuringFullscreenGames = false
        XCTAssertFalse(SmartPauseEvaluator.shouldProbeFullscreen(frontmostBundleID: "com.valvesoftware.steam.app", settings: settings))
    }

    func testMeetingMonitorStateControllerListenerGatingAndResets() {
        final class MockBackend: MeetingHardwareBackend {
            var audioEnabled = false
            var cameraEnabled = false
            var deviceListEnabled = false
            var refreshCount = 0

            func setAudioMonitoringEnabled(_ enabled: Bool) { audioEnabled = enabled }
            func setCameraMonitoringEnabled(_ enabled: Bool) { cameraEnabled = enabled }
            func setDeviceListObservationEnabled(_ enabled: Bool) { deviceListEnabled = enabled }
            func refreshHardwareState() { refreshCount += 1 }
        }

        let backend = MockBackend()
        let controller = MeetingMonitorStateController(backend: backend)

        // Initially disabled.
        controller.configure(pauseDuringMeetings: false, pauseOnCameraOnly: true)
        XCTAssertFalse(backend.audioEnabled)
        XCTAssertFalse(backend.cameraEnabled)
        XCTAssertFalse(backend.deviceListEnabled)

        // Enable meetings without camera-only.
        controller.configure(pauseDuringMeetings: true, pauseOnCameraOnly: false)
        XCTAssertTrue(backend.audioEnabled)
        XCTAssertFalse(backend.cameraEnabled)
        XCTAssertTrue(backend.deviceListEnabled)

        controller.updateAudioState(activeMicUIDs: ["usb-mic"])
        controller.updateCameraState(isCameraActive: true)
        XCTAssertEqual(controller.currentSnapshot.activeMicUIDs, ["usb-mic"])
        XCTAssertFalse(controller.currentSnapshot.isCameraActive)

        // Enable camera-only monitoring.
        controller.configure(pauseDuringMeetings: true, pauseOnCameraOnly: true)
        XCTAssertTrue(backend.cameraEnabled)
        controller.updateCameraState(isCameraActive: true)
        XCTAssertTrue(controller.currentSnapshot.isCameraActive)

        // Hot-plug/wake triggers refresh when active.
        controller.handleWakeOrHotPlug()
        XCTAssertEqual(backend.refreshCount, 1)

        // Disabling meetings clears cached state and detaches listeners.
        controller.configure(pauseDuringMeetings: false, pauseOnCameraOnly: true)
        XCTAssertFalse(backend.audioEnabled)
        XCTAssertFalse(backend.cameraEnabled)
        XCTAssertFalse(backend.deviceListEnabled)
        XCTAssertEqual(controller.currentSnapshot, MeetingHardwareSnapshot())

        // Settings device list observation keeps device-list listener active independently.
        controller.beginObservingDeviceList()
        XCTAssertTrue(backend.deviceListEnabled)
        controller.handleWakeOrHotPlug()
        XCTAssertEqual(backend.refreshCount, 2)
        controller.endObservingDeviceList()
        XCTAssertFalse(backend.deviceListEnabled)
    }

    func testEffectiveRestartThresholdHonorsLongBreakOverride() {
        var settings = AppSettings.default
        settings.naturalBreakRestartThresholdSeconds = 180
        settings.longBreakEnabled = true
        settings.longBreakSeconds = 300

        XCTAssertEqual(NaturalBreakClassifier.effectiveRestartThresholdSeconds(for: settings), 600)

        settings.longBreakEnabled = false
        XCTAssertEqual(NaturalBreakClassifier.effectiveRestartThresholdSeconds(for: settings), 180)

        settings.longBreakEnabled = true
        settings.longBreakSeconds = 60
        XCTAssertEqual(NaturalBreakClassifier.effectiveRestartThresholdSeconds(for: settings), 180)
    }

    func testNormalizeIdleThresholdsMaintainsMonotonicOrdering() {
        var settings = AppSettings.default
        settings.idlePauseThresholdSeconds = 120
        settings.naturalBreakIdleThresholdSeconds = 180
        settings.naturalBreakRestartThresholdSeconds = 240

        // Raising idle pause to 300 pushes natural break and restart thresholds up to 300
        settings.idlePauseThresholdSeconds = 300
        NaturalBreakClassifier.normalizeIdleThresholds(in: &settings, edited: .idlePause)
        XCTAssertEqual(settings.idlePauseThresholdSeconds, 300)
        XCTAssertEqual(settings.naturalBreakIdleThresholdSeconds, 300)
        XCTAssertEqual(settings.naturalBreakRestartThresholdSeconds, 300)

        // Lowering natural break below idle pause pulls idle pause down
        settings.naturalBreakIdleThresholdSeconds = 120
        NaturalBreakClassifier.normalizeIdleThresholds(in: &settings, edited: .naturalBreak)
        XCTAssertEqual(settings.idlePauseThresholdSeconds, 120)
        XCTAssertEqual(settings.naturalBreakIdleThresholdSeconds, 120)
        XCTAssertEqual(settings.naturalBreakRestartThresholdSeconds, 300)

        // Lowering restart to 120 (min bound) keeps monotonic ordering and clamps out-of-range input
        settings.naturalBreakRestartThresholdSeconds = 90
        NaturalBreakClassifier.normalizeIdleThresholds(in: &settings, edited: .restart)
        XCTAssertEqual(settings.idlePauseThresholdSeconds, 120)
        XCTAssertEqual(settings.naturalBreakIdleThresholdSeconds, 120)
        XCTAssertEqual(settings.naturalBreakRestartThresholdSeconds, 120)
    }
}
