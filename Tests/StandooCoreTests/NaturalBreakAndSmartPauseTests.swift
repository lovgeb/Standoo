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
        XCTAssertEqual(res.cooldownRemaining, 50)  // 60 - (40 - 30) = 50s, not 120s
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

    func testPerProcessMicAttributionAndExcludedBackgroundMeetingApps() {
        var settings = AppSettings.default
        settings.pauseDuringMeetings = true
        settings.excludedMeetingBundleIDs = ["com.hnc.Discord"]
        let evaluator = SmartPauseEvaluator()

        // Excluded background app capturing mic while another app is frontmost -> must NOT pause
        let bgExcluded = ActivitySnapshot(
            isMicActive: true,
            activeMicUIDs: ["BuiltInMic"],
            activeMicProcessBundleIDs: ["com.hnc.Discord"],
            hasUnattributedMicProcess: false,
            frontmostAppBundleID: "com.apple.dt.Xcode"
        )
        XCTAssertTrue(evaluator.activeReasons(for: bgExcluded, settings: settings).isEmpty)

        // Concurrent excluded + non-excluded mic capture -> MUST pause
        let concurrent = ActivitySnapshot(
            isMicActive: true,
            activeMicUIDs: ["BuiltInMic"],
            activeMicProcessBundleIDs: ["com.hnc.Discord", "us.zoom.xos"],
            hasUnattributedMicProcess: false,
            frontmostAppBundleID: "com.apple.dt.Xcode"
        )
        XCTAssertEqual(evaluator.activeReasons(for: concurrent, settings: settings), [.meeting])

        // Non-excluded mic capture while excluded app is frontmost -> MUST pause
        let frontExcludedOtherCapturing = ActivitySnapshot(
            isMicActive: true,
            activeMicUIDs: ["BuiltInMic"],
            activeMicProcessBundleIDs: ["us.zoom.xos"],
            hasUnattributedMicProcess: false,
            frontmostAppBundleID: "com.hnc.Discord"
        )
        XCTAssertEqual(evaluator.activeReasons(for: frontExcludedOtherCapturing, settings: settings), [.meeting])

        // Unattributed mic process falls back to frontmost exclusion
        let unattributed = ActivitySnapshot(
            isMicActive: true,
            activeMicUIDs: ["BuiltInMic"],
            activeMicProcessBundleIDs: [],
            hasUnattributedMicProcess: true,
            frontmostAppBundleID: "com.apple.dt.Xcode"
        )
        XCTAssertEqual(evaluator.activeReasons(for: unattributed, settings: settings), [.meeting])

        // macOS 14.0-14.1 fallback (no process attribution) pauses unless frontmost is excluded
        let legacyFallback = ActivitySnapshot(
            isMicActive: true,
            activeMicUIDs: ["BuiltInMic"],
            frontmostAppBundleID: "com.apple.dt.Xcode"
        )
        XCTAssertEqual(evaluator.activeReasons(for: legacyFallback, settings: settings), [.meeting])
    }

    func testProcessBundleResolverDwellTrackerAndRecorderOverlayClassifier() {
        let resolver = ProcessBundleResolver()
        let pidMap: [Int32: String] = [100: "com.google.Chrome", 200: "com.apple.Safari"]
        let running: Set<String> = ["com.google.Chrome", "com.apple.Safari"]

        // Helper PID walks parent chain (102 -> 101 -> 100) and caches result
        let parents: [Int32: Int32] = [102: 101, 101: 100]
        let resolved = resolver.resolveBundleID(
            for: 102,
            processBundleID: nil,
            pidToBundleID: pidMap,
            runningBundleIDs: running,
            parentPIDProvider: { parents[$0] }
        )
        XCTAssertEqual(resolved, "com.google.Chrome")
        XCTAssertEqual(resolver.cachedEntryCount, 1)

        // Dead PID eviction removes exited helper PIDs
        resolver.evictDeadPIDs(isAlive: { $0 != 102 }, runningBundleIDs: running)
        XCTAssertEqual(resolver.cachedEntryCount, 0)

        // WebKit path resolves to running Safari
        let webkitResolved = resolver.resolveBundleID(
            for: 300,
            processBundleID: nil,
            pidToBundleID: pidMap,
            runningBundleIDs: running,
            processPathProvider: { _ in "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.GPU.xpc" }
        )
        XCTAssertEqual(webkitResolved, "com.apple.Safari")

        // Dwell tracker suppresses transient <1.5s capture and confirms sustained capture
        var dwell = ScreenCaptureDwellTracker(dwellSeconds: 1.5)
        let t0 = Date(timeIntervalSince1970: 10_000)
        XCTAssertTrue(dwell.update(detectedBundleIDs: ["us.zoom.xos"], now: t0).isEmpty)
        XCTAssertTrue(dwell.update(detectedBundleIDs: ["us.zoom.xos"], now: t0.addingTimeInterval(1.0)).isEmpty)
        XCTAssertEqual(dwell.update(detectedBundleIDs: ["us.zoom.xos"], now: t0.addingTimeInterval(1.6)), ["us.zoom.xos"])
        XCTAssertTrue(dwell.update(detectedBundleIDs: [], now: t0.addingTimeInterval(2.0)).isEmpty)

        // Overlay classifier distinguishes QuickTime/conferencing idle windows from active capture HUDs
        let screens = [RecorderOverlayClassifier.ScreenSize(width: 1920, height: 1080)]
        XCTAssertFalse(
            RecorderOverlayClassifier.isActiveCaptureOverlay(
                category: .quickTimePlayer, layer: 0, width: 1280, height: 720, screenSizes: screens
            ))
        XCTAssertTrue(
            RecorderOverlayClassifier.isActiveCaptureOverlay(
                category: .quickTimePlayer, layer: 3, width: 280, height: 48, screenSizes: screens
            ))
        XCTAssertFalse(
            RecorderOverlayClassifier.isActiveCaptureOverlay(
                category: .conferencingApp, layer: 0, width: 1200, height: 800, screenSizes: screens
            ))
        XCTAssertTrue(
            RecorderOverlayClassifier.isActiveCaptureOverlay(
                category: .conferencingApp, layer: 3, width: 320, height: 44, screenSizes: screens
            ))
        XCTAssertNil(
            RecorderOverlayClassifier.primaryActiveRecorder(
                activeBundleIDs: ["com.obsproject.obs-studio"],
                excludedBundleIDs: ["com.obsproject.obs-studio"]
            ))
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

    func testSmartPauseGuardsAndCachesExclusionSetsAcrossSteadyStateTicks() {
        var settings = AppSettings.default
        settings.pauseDuringMeetings = true
        settings.pauseOnCameraOnly = true
        settings.pauseDuringScreenRecording = true
        settings.excludedMeetingBundleIDs = ["com.tinyspeck.slackmacgap", "com.hnc.Discord"]
        settings.ignoredMicUIDs = ["virtual-loopback"]
        settings.excludedRecordingBundleIDs = ["pl.maketheweb.cleanshotx"]

        let evaluator = SmartPauseEvaluator()

        // Steady-state ticks with no mic, camera, or screen recorder active must build ZERO exclusion sets.
        let idleSnap = ActivitySnapshot(frontmostAppBundleID: "com.apple.dt.Xcode")
        for _ in 0..<100 {
            XCTAssertTrue(evaluator.activeReasons(for: idleSnap, settings: settings).isEmpty)
        }
        XCTAssertEqual(evaluator.exclusionSetRebuildCount, 0)

        // Activating mic builds excludedMeetingSet and ignoredMicSet once, then reuses cached sets.
        let micSnap = ActivitySnapshot(
            isMicActive: true,
            activeMicUIDs: ["BuiltInMic"],
            frontmostAppBundleID: "com.apple.dt.Xcode"
        )
        for _ in 0..<20 {
            XCTAssertEqual(evaluator.activeReasons(for: micSnap, settings: settings), [.meeting])
        }
        XCTAssertEqual(evaluator.exclusionSetRebuildCount, 2)

        // Activating recorder builds excludedRecordingSet once, then reuses it.
        let recorderSnap = ActivitySnapshot(
            screenRecordingAppName: "OBS",
            screenRecordingBundleID: "com.obsproject.obs-studio",
            activeScreenRecorderBundleIDs: ["com.obsproject.obs-studio"]
        )
        for _ in 0..<20 {
            XCTAssertEqual(evaluator.activeReasons(for: recorderSnap, settings: settings), [.screenRecording])
        }
        XCTAssertEqual(evaluator.exclusionSetRebuildCount, 3)

        // Mutating excludedMeetingBundleIDs invalidates cache and immediately reflects the new rule.
        settings.excludedMeetingBundleIDs.append("com.apple.dt.Xcode")
        XCTAssertTrue(evaluator.activeReasons(for: micSnap, settings: settings).isEmpty)
        XCTAssertEqual(evaluator.exclusionSetRebuildCount, 4)

        // Mutating ignoredMicUIDs invalidates cache immediately.
        settings.excludedMeetingBundleIDs.removeLast()
        settings.ignoredMicUIDs.append("BuiltInMic")
        XCTAssertTrue(evaluator.activeReasons(for: micSnap, settings: settings).isEmpty)
        XCTAssertEqual(evaluator.exclusionSetRebuildCount, 6)

        // Mutating excludedRecordingBundleIDs invalidates cache immediately.
        settings.excludedRecordingBundleIDs.append("com.obsproject.obs-studio")
        XCTAssertTrue(evaluator.activeReasons(for: recorderSnap, settings: settings).isEmpty)
        XCTAssertEqual(evaluator.exclusionSetRebuildCount, 7)
    }

    func testAudioDeviceCacheControllerNonBlockingDeduplicationAndZeroDeviceStability() {
        let controller = AudioDeviceCacheController<String>()

        // Cold cache: returns empty immediately and requests a single async refresh.
        let first = controller.readCachedOrRequestRefresh()
        XCTAssertEqual(first.devices, [])
        XCTAssertTrue(first.shouldScheduleRefresh)

        // Second concurrent read while refresh is scheduled must not schedule another refresh.
        let second = controller.readCachedOrRequestRefresh()
        XCTAssertEqual(second.devices, [])
        XCTAssertFalse(second.shouldScheduleRefresh)

        // Worker begins refresh and populates zero-device cache without publishing unchanged empty list.
        controller.beginRefresh()
        XCTAssertFalse(controller.updateDevices([]))

        // Subsequent reads on a populated zero-device machine must not re-schedule refresh.
        let afterZero = controller.readCachedOrRequestRefresh()
        XCTAssertEqual(afterZero.devices, [])
        XCTAssertFalse(afterZero.shouldScheduleRefresh)

        // Device arrival updates cache and signals change; duplicate list does not re-publish.
        XCTAssertTrue(controller.updateDevices(["BuiltInMic", "StudioMic"]))
        XCTAssertEqual(controller.latestDevices(), ["BuiltInMic", "StudioMic"])
        XCTAssertFalse(controller.updateDevices(["BuiltInMic", "StudioMic"]))
    }

    func testKeepAwakePresentationAndFullscreenAppTriggersAndExclusions() {
        let evaluator = SmartPauseEvaluator()
        var settings = AppSettings.default
        settings.pauseDuringKeepAwake = true
        settings.pauseDuringPresentations = true
        settings.pauseDuringFullscreenApps = false
        settings.pauseDuringFullscreenGames = true

        // Keep-awake utility (GUI + CLI) triggers .keepAwake
        let keepAwakeSnap = ActivitySnapshot(
            activeKeepAwakeIdentifiers: ["com.if.Amphetamine", "cli:caffeinate"],
            activeKeepAwakeNames: ["com.if.Amphetamine": "Amphetamine", "cli:caffeinate": "caffeinate"]
        )
        XCTAssertEqual(evaluator.activeReasons(for: keepAwakeSnap, settings: settings), [.keepAwake])

        // Excluding both identifiers suppresses .keepAwake
        settings.excludedKeepAwakeIdentifiers = ["com.if.Amphetamine", "cli:caffeinate"]
        XCTAssertTrue(evaluator.activeReasons(for: keepAwakeSnap, settings: settings).isEmpty)

        // Presentation fullscreen triggers .presentation
        let presentationSnap = ActivitySnapshot(
            frontmostAppBundleID: "com.apple.iWork.Keynote",
            frontmostAppName: "Keynote",
            isFrontmostFullscreen: true,
            isPresentationActive: true
        )
        XCTAssertEqual(evaluator.activeReasons(for: presentationSnap, settings: settings), [.presentation])

        // Generic fullscreen app does NOT pause when pauseDuringFullscreenApps is false
        let genericFullscreenSnap = ActivitySnapshot(
            frontmostAppBundleID: "com.apple.dt.Xcode",
            frontmostAppName: "Xcode",
            isFrontmostFullscreen: true
        )
        XCTAssertTrue(evaluator.activeReasons(for: genericFullscreenSnap, settings: settings).isEmpty)

        // Enabling pauseDuringFullscreenApps triggers .fullscreenApp for generic fullscreen apps
        settings.pauseDuringFullscreenApps = true
        XCTAssertEqual(evaluator.activeReasons(for: genericFullscreenSnap, settings: settings), [.fullscreenApp])
        // Presentation takes precedence so .fullscreenApp does not duplicate .presentation
        XCTAssertEqual(evaluator.activeReasons(for: presentationSnap, settings: settings), [.presentation])

        // shouldProbeFullscreen honors presentation and generic fullscreen settings
        var probeSettings = AppSettings.default
        probeSettings.pauseDuringVideo = false
        probeSettings.pauseDuringFullscreenGames = false
        probeSettings.pauseDuringPresentations = true
        probeSettings.pauseDuringFullscreenApps = false
        XCTAssertTrue(
            SmartPauseEvaluator.shouldProbeFullscreen(
                frontmostBundleID: "com.apple.iWork.Keynote",
                settings: probeSettings
            )
        )
        XCTAssertFalse(
            SmartPauseEvaluator.shouldProbeFullscreen(
                frontmostBundleID: "com.apple.dt.Xcode",
                settings: probeSettings
            )
        )
        probeSettings.pauseDuringFullscreenApps = true
        XCTAssertTrue(
            SmartPauseEvaluator.shouldProbeFullscreen(
                frontmostBundleID: "com.apple.dt.Xcode",
                settings: probeSettings
            )
        )
    }

    func testSmartPauseAttributionsAndOverrideCurrentReasons() {
        let evaluator = SmartPauseEvaluator()
        var settings = AppSettings.default
        settings.pauseDuringMeetings = true
        settings.pauseDuringKeepAwake = true
        settings.pauseDuringCalendarEvents = true
        settings.smartPauseCooldownSeconds = 60

        let snap = ActivitySnapshot(
            isMicActive: true,
            activeMicUIDs: ["LoopbackMic"],
            activeMicNamesByUID: ["LoopbackMic": "BlackHole 2ch"],
            activeKeepAwakeIdentifiers: ["com.if.Amphetamine"],
            activeKeepAwakeNames: ["com.if.Amphetamine": "Amphetamine"],
            isInCalendarMeeting: true,
            activeCalendarEventTitle: "Architecture Review"
        )

        let attributions = evaluator.activeAttributions(for: snap, settings: settings)
        XCTAssertEqual(attributions.map(\.reason), [.meeting, .keepAwake, .calendarEvent])
        XCTAssertEqual(attributions[0].detail, "BlackHole 2ch")
        XCTAssertEqual(attributions[0].exclusionAction, .ignoreMicrophone(uid: "LoopbackMic", displayName: "BlackHole 2ch"))
        XCTAssertEqual(attributions[1].detail, "Amphetamine")
        XCTAssertEqual(attributions[1].exclusionAction, .excludeKeepAwake(identifier: "com.if.Amphetamine", displayName: "Amphetamine"))
        XCTAssertEqual(attributions[2].detail, "Architecture Review")
        XCTAssertNil(attributions[2].exclusionAction)

        let t0 = Date(timeIntervalSince1970: 1000)
        let paused = evaluator.evaluateWithCooldown(now: t0, snapshot: snap, settings: settings)
        XCTAssertFalse(paused.reasons.isEmpty)

        // Override suppresses currently active reasons immediately without cooldown
        evaluator.overrideCurrentReasons()
        let afterOverride = evaluator.evaluateWithCooldown(now: t0.addingTimeInterval(1), snapshot: snap, settings: settings)
        XCTAssertTrue(afterOverride.reasons.isEmpty)
        XCTAssertNil(afterOverride.cooldownRemaining)
        XCTAssertTrue(evaluator.lastActiveAttributions.isEmpty)

        // A newly appearing reason (e.g., presentation) still pauses even while previous reasons are overridden
        var newSnap = snap
        newSnap.isPresentationActive = true
        newSnap.frontmostAppName = "Keynote"
        let withNewReason = evaluator.evaluateWithCooldown(now: t0.addingTimeInterval(2), snapshot: newSnap, settings: settings)
        XCTAssertEqual(withNewReason.reasons, [.presentation])
    }
}
