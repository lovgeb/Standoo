import Dispatch
import XCTest

@testable import StandooCore

final class WellnessAudioCoreTests: XCTestCase {
    private var baseDate: Date!

    override func setUp() {
        super.setUp()
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = 31
        comps.hour = 10
        comps.minute = 0
        comps.second = 0
        baseDate = Calendar(identifier: .gregorian).date(from: comps)!
    }

    // MARK: - Pre-Break -8s Avoidance

    func testPreBreakAvoidanceDefersWithinEightSecondsAndReleasesWhenPostponed() {
        var config = WellnessConfig.default
        config.blink.intervalMinutes = 1
        config.posture.isEnabled = false
        config.standUp.isEnabled = false
        config.combineDueReminders = false

        let engine = WellnessReminderEngine()

        // Advance to 59s elapsed (not yet due)
        XCTAssertTrue(engine.tick(now: baseDate, elapsedSeconds: 59, config: config, isSuppressed: false, secondsUntilNextBreak: 15).isEmpty)

        // Becomes due while only 8s remain before a screen break -> must defer!
        let deferredAt8 = engine.tick(now: baseDate.addingTimeInterval(1), elapsedSeconds: 1, config: config, isSuppressed: false, secondsUntilNextBreak: 8)
        XCTAssertTrue(deferredAt8.isEmpty)
        XCTAssertTrue(engine.hasDeferredRemindersForBreak)

        // Still within 8s window (5s left, 0s left) -> remains deferred
        XCTAssertTrue(
            engine.tick(now: baseDate.addingTimeInterval(4), elapsedSeconds: 3, config: config, isSuppressed: false, secondsUntilNextBreak: 5).isEmpty
        )
        XCTAssertTrue(
            engine.tick(now: baseDate.addingTimeInterval(9), elapsedSeconds: 5, config: config, isSuppressed: false, secondsUntilNextBreak: 0).isEmpty
        )
        XCTAssertTrue(engine.hasDeferredRemindersForBreak)

        // User postpones break so 300s remain -> deferred reminder releases cleanly!
        let released = engine.tick(now: baseDate.addingTimeInterval(10), elapsedSeconds: 1, config: config, isSuppressed: false, secondsUntilNextBreak: 300)
        XCTAssertEqual(released.count, 1)
        XCTAssertEqual(released.first?.kind, .blink)
        XCTAssertFalse(engine.hasDeferredRemindersForBreak)
    }

    func testPreBreakAvoidanceAllowsEmissionAtNineSeconds() {
        var config = WellnessConfig.default
        config.blink.intervalMinutes = 1
        config.posture.isEnabled = false
        config.standUp.isEnabled = false

        let engine = WellnessReminderEngine()
        let due = engine.tick(now: baseDate, elapsedSeconds: 60, config: config, isSuppressed: false, secondsUntilNextBreak: 9)
        XCTAssertEqual(due.count, 1)
        XCTAssertEqual(due.first?.kind, .blink)
        XCTAssertFalse(engine.hasDeferredRemindersForBreak)
    }

    func testPreBreakAvoidanceCanBeDisabledWithZero() {
        var config = WellnessConfig.default
        config.blink.intervalMinutes = 1
        config.posture.isEnabled = false
        config.standUp.isEnabled = false
        config.preBreakAvoidanceSeconds = 0

        let engine = WellnessReminderEngine()
        let due = engine.tick(now: baseDate, elapsedSeconds: 60, config: config, isSuppressed: false, secondsUntilNextBreak: 2)
        XCTAssertEqual(due.count, 1)
    }

    func testDeferredReminderClearsOnResetAndPersistsWithoutReset() {
        var config = WellnessConfig.default
        config.blink.intervalMinutes = 1
        config.posture.isEnabled = false
        config.standUp.isEnabled = false
        config.combineDueReminders = false

        // Case 1: resetTimersAfterBreak == true clears deferred reminder
        let e1 = WellnessReminderEngine()
        XCTAssertTrue(e1.tick(now: baseDate, elapsedSeconds: 60, config: config, isSuppressed: false, secondsUntilNextBreak: 3).isEmpty)
        XCTAssertTrue(e1.hasDeferredRemindersForBreak)
        e1.handleBreakCompleted(resetTimersAfterBreak: true)
        XCTAssertFalse(e1.hasDeferredRemindersForBreak)
        XCTAssertTrue(e1.tick(now: baseDate.addingTimeInterval(30), elapsedSeconds: 1, config: config, isSuppressed: false, secondsUntilNextBreak: 600).isEmpty)

        // Case 2: resetTimersAfterBreak == false retains deferred reminder for next tick
        let e2 = WellnessReminderEngine()
        XCTAssertTrue(e2.tick(now: baseDate, elapsedSeconds: 60, config: config, isSuppressed: false, secondsUntilNextBreak: 3).isEmpty)
        e2.handleBreakCompleted(resetTimersAfterBreak: false)
        XCTAssertTrue(e2.hasDeferredRemindersForBreak)
        let delivered = e2.tick(now: baseDate.addingTimeInterval(30), elapsedSeconds: 1, config: config, isSuppressed: false, secondsUntilNextBreak: 600)
        XCTAssertEqual(delivered.count, 1)
        XCTAssertEqual(delivered.first?.kind, .blink)
    }

    func testBreakSchedulerEngineSuppressesWellnessInsideEightSecondWindow() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 1
        settings.wellness.blink.isEnabled = true
        settings.wellness.blink.intervalMinutes = 1
        settings.wellness.posture.isEnabled = false
        settings.wellness.standUp.isEnabled = false
        settings.wellness.preBreakAvoidanceSeconds = 8

        let engine = BreakSchedulerEngine(settings: settings, calendar: Calendar(identifier: .gregorian), now: baseDate)
        var t = baseDate!
        var sawWellnessEffect = false
        var sawBreakOverlay = false

        for _ in 0..<60 {
            t = t.addingTimeInterval(1)
            let effects = engine.tick(now: t, snapshot: ActivitySnapshot())
            for effect in effects {
                if case .showWellnessReminders = effect { sawWellnessEffect = true }
                if case .startBreakOverlay = effect { sawBreakOverlay = true }
            }
        }

        XCTAssertTrue(sawBreakOverlay)
        XCTAssertFalse(sawWellnessEffect, "Wellness reminder due at break boundary must be deferred by -8s avoidance")
        XCTAssertTrue(engine.wellnessEngine.hasDeferredRemindersForBreak)
    }

    func testSamePeriodStaggeringMatchesLookAwayOffset() {
        XCTAssertEqual(WellnessReminderEngine.staggeredIntervalSeconds(reminderIntervalSeconds: 1200, breakIntervalSeconds: 1200), 1192)
        XCTAssertEqual(WellnessReminderEngine.staggeredIntervalSeconds(reminderIntervalSeconds: 600, breakIntervalSeconds: 1200), 600)
        XCTAssertEqual(WellnessReminderEngine.staggeredIntervalSeconds(reminderIntervalSeconds: 1200, breakIntervalSeconds: 1200, avoidanceSeconds: 0), 1200)
    }

    // MARK: - Smart Gathering & Co-Placement

    func testReminderDeduplicationKeepsLatestAndPreservesOrder() {
        let r1 = DueWellnessReminder(
            sourceId: "a", kind: .blink, title: "Old A", message: "1", symbolName: "eye",
            sound: .none, size: .small, position: .topCenter, staysUntilCheckedOff: false, triggeredAt: baseDate
        )
        let r2 = DueWellnessReminder(
            sourceId: "b", kind: .posture, title: "B", message: "2", symbolName: "figure.seated.side",
            sound: .none, size: .medium, position: .topCenter, staysUntilCheckedOff: false, triggeredAt: baseDate
        )
        let r3 = DueWellnessReminder(
            sourceId: "a", kind: .blink, title: "New A", message: "3", symbolName: "eye",
            sound: .none, size: .small, position: .topCenter, staysUntilCheckedOff: false,
            triggeredAt: baseDate.addingTimeInterval(2)
        )

        let deduped = ReminderGathering.deduplicate([r1, r2, r3])
        XCTAssertEqual(deduped.count, 2)
        XCTAssertEqual(deduped[0].title, "New A")
        XCTAssertEqual(deduped[1].title, "B")
    }

    func testSymmetricParkedSlotsAndStepAside() {
        let r1 = DueWellnessReminder(
            sourceId: "s1", kind: .blink, title: "1", message: "", symbolName: "eye",
            sound: .none, size: .small, position: .topCenter, staysUntilCheckedOff: false, triggeredAt: baseDate
        )
        let r2 = DueWellnessReminder(
            sourceId: "s2", kind: .posture, title: "2", message: "", symbolName: "figure.seated.side",
            sound: .none, size: .medium, position: .topCenter, staysUntilCheckedOff: false, triggeredAt: baseDate
        )
        let r3 = DueWellnessReminder(
            sourceId: "s3", kind: .standUp, title: "3", message: "", symbolName: "figure.stand",
            sound: .none, size: .medium, position: .topCenter, staysUntilCheckedOff: false, triggeredAt: baseDate
        )

        let one = ReminderGathering.computeParkedSlots(for: [r1])
        XCTAssertEqual(one.map(\.parkedSlot), [0.0])

        let two = ReminderGathering.computeParkedSlots(for: [r1, r2], activeSourceID: "s1")
        XCTAssertEqual(two.map(\.parkedSlot), [-0.5, 0.5])
        XCTAssertEqual(two.map(\.isSteppedAside), [false, true])

        let three = ReminderGathering.computeParkedSlots(for: [r1, r2, r3])
        XCTAssertEqual(three.map(\.parkedSlot), [-1.0, 0.0, 1.0])
        XCTAssertEqual(three.map(\.isSteppedAside), [false, false, false])
    }

    func testCoalescingWindowGathersStaggeredRemindersWithSlots() {
        var config = WellnessConfig.default
        config.blink.intervalMinutes = 1
        config.posture.intervalMinutes = 1
        config.standUp.isEnabled = false
        config.combineDueReminders = true

        let engine = WellnessReminderEngine()
        // Advance blink & posture identically: at 60s both fire together into one slotted batch.
        let batch = engine.tick(now: baseDate, elapsedSeconds: 60, config: config, isSuppressed: false)
        XCTAssertEqual(batch.count, 2)
        XCTAssertEqual(batch.map(\.parkedSlot), [-0.5, 0.5])
        XCTAssertEqual(batch[0].syncDelaySeconds, 0.65, accuracy: 0.0001)
        XCTAssertEqual(batch[1].syncDelaySeconds, 0.85, accuracy: 0.0001)
    }

    func testUpcomingLookaheadAndRecentThrottle() {
        var config = WellnessConfig.default
        config.blink.intervalMinutes = 1
        config.posture.intervalMinutes = 5
        config.standUp.intervalMinutes = 15

        let engine = WellnessReminderEngine()
        let shortList = engine.upcomingReminders(config: config, withinSeconds: ReminderGathering.shortLookaheadSeconds)
        XCTAssertEqual(shortList.map(\.kind), [.blink])

        let longList = engine.upcomingReminders(config: config, withinSeconds: ReminderGathering.longLookaheadSeconds)
        XCTAssertEqual(longList.map(\.kind), [.blink, .posture])

        engine.recordReminderShown(at: baseDate)
        XCTAssertTrue(engine.shouldThrottleRecentReminder(at: baseDate.addingTimeInterval(7.9)))
        XCTAssertFalse(engine.shouldThrottleRecentReminder(at: baseDate.addingTimeInterval(8.0)))
    }

    func testReturnFromAwayPlansResetShowNowAndNextTurn() {
        var config = WellnessConfig.default
        config.blink.intervalMinutes = 1
        config.posture.isEnabled = false
        config.standUp.isEnabled = false

        let engine = WellnessReminderEngine()
        _ = engine.tick(now: baseDate, elapsedSeconds: 50, config: config, isSuppressed: false)

        // Short away (30s) -> overdue blink should showNow
        let shortOutcome = engine.handleReturnFromAway(awayDurationSeconds: 30, config: config, now: baseDate.addingTimeInterval(30))
        if case .showNow(let items) = shortOutcome {
            XCTAssertEqual(items.map(\.kind), [.blink])
        } else {
            XCTFail("Expected showNow, got \(shortOutcome)")
        }

        // Medium away (900s, < 3600s) -> nextTurn and elapsed reset
        let midOutcome = engine.handleReturnFromAway(awayDurationSeconds: 900, config: config, now: baseDate.addingTimeInterval(900))
        if case .nextTurn(let items) = midOutcome {
            XCTAssertEqual(items.map(\.kind), [.blink])
            XCTAssertEqual(engine.remainingSeconds(for: WellnessReminderEngine.blinkSourceID, intervalMinutes: 1), 60)
        } else {
            XCTFail("Expected nextTurn, got \(midOutcome)")
        }

        // Long away (>= 3600s) -> resetSession
        let longOutcome = engine.handleReturnFromAway(awayDurationSeconds: 3600, config: config, now: baseDate.addingTimeInterval(3600))
        XCTAssertEqual(longOutcome, .resetSession)
    }

    // MARK: - Stand-Up Ergonomic Prompts & Custom Check-Off

    func testStandUpPromptsRotateAndPopulateErgonomicCue() {
        var config = WellnessConfig.default
        config.blink.isEnabled = false
        config.posture.isEnabled = false
        config.standUp.isEnabled = true
        config.standUp.intervalMinutes = 1

        let engine = WellnessReminderEngine()
        let firstDue = engine.tick(now: baseDate, elapsedSeconds: 60, config: config, isSuppressed: false)
        let secondDue = engine.tick(now: baseDate.addingTimeInterval(60), elapsedSeconds: 60, config: config, isSuppressed: false)

        XCTAssertEqual(firstDue.first?.kind, .standUp)
        XCTAssertEqual(firstDue.first?.syncDelaySeconds ?? 0, 0.80, accuracy: 0.0001)
        XCTAssertNotNil(firstDue.first?.ergonomicCue)
        XCTAssertNotEqual(firstDue.first?.ergonomicCue, secondDue.first?.ergonomicCue)

        // Direct rotation cycles smoothly through all prompts
        var seenIDs: Set<String> = []
        for _ in 0..<WellnessReminderEngine.standUpPrompts.count {
            seenIDs.insert(engine.nextStandUpPrompt().id)
        }
        XCTAssertEqual(seenIDs.count, WellnessReminderEngine.standUpPrompts.count)
    }

    func testCustomReminderCheckOffTracking() {
        let custom = CustomWellnessReminder(title: "Drink Water", message: "Sip water", intervalMinutes: 1, staysUntilCheckedOff: true)
        var config = WellnessConfig.default
        config.blink.isEnabled = false
        config.posture.isEnabled = false
        config.standUp.isEnabled = false
        config.customReminders = [custom]

        let engine = WellnessReminderEngine()
        let sid = "custom.\(custom.id.uuidString)"
        let due = engine.tick(now: baseDate, elapsedSeconds: 60, config: config, isSuppressed: false)
        XCTAssertEqual(due.count, 1)
        XCTAssertEqual(due.first?.syncDelaySeconds ?? 0, 0.545, accuracy: 0.0001)
        XCTAssertTrue(engine.isCheckOffPending(sourceId: sid))
        XCTAssertEqual(engine.pendingCheckOffCount, 1)

        engine.acknowledgeCheckOff(sourceId: sid)
        XCTAssertFalse(engine.isCheckOffPending(sourceId: sid))
        XCTAssertEqual(engine.pendingCheckOffCount, 0)
    }

    // MARK: - Backward-Compatible Codable Decoding

    func testLegacyWellnessConfigDecodingUsesDefaultsForNewFields() throws {
        let legacyJSON = Data(
            """
            {
              "blink": {
                "isEnabled": true,
                "intervalMinutes": 10,
                "size": "small",
                "position": "topCenter",
                "sound": "waterDrop",
                "message": "Blink now"
              },
              "posture": {
                "isEnabled": false,
                "intervalMinutes": 30,
                "size": "large",
                "position": "bottomRight",
                "sound": "woodTap",
                "message": "Sit tall"
              },
              "standUp": {
                "isEnabled": true,
                "intervalMinutes": 40,
                "size": "medium",
                "position": "center",
                "sound": "softChime",
                "message": "Stand up"
              },
              "customReminders": [
                {
                  "title": "Hydrate"
                }
              ],
              "resetTimersAfterBreak": true,
              "combineDueReminders": false,
              "rippleScreenOnReminder": false,
              "displayDurationSeconds": 9
            }
            """.utf8)

        let decoded = try JSONDecoder().decode(WellnessConfig.self, from: legacyJSON)
        XCTAssertEqual(decoded.blink.intervalMinutes, 10)
        XCTAssertEqual(decoded.posture.isEnabled, false)
        XCTAssertEqual(decoded.posture.position, .bottomRight)
        XCTAssertEqual(decoded.resetTimersAfterBreak, true)
        XCTAssertEqual(decoded.combineDueReminders, false)
        XCTAssertEqual(decoded.displayDurationSeconds, 9)
        // New fields fall back safely to defaults
        XCTAssertEqual(decoded.muteDuringScreenRecording, true)
        XCTAssertEqual(decoded.preBreakAvoidanceSeconds, 8)
        // Partial custom reminder decodes with safe defaults
        XCTAssertEqual(decoded.customReminders.count, 1)
        XCTAssertEqual(decoded.customReminders[0].title, "Hydrate")
        XCTAssertEqual(decoded.customReminders[0].intervalMinutes, 45)
        XCTAssertEqual(decoded.customReminders[0].position, .topCenter)
        XCTAssertEqual(decoded.customReminders[0].isEnabled, true)
    }

    func testPartialBuiltInWellnessConfigDecoding() throws {
        let partial = Data(
            """
            { "isEnabled": false }
            """.utf8)
        let decoded = try JSONDecoder().decode(BuiltInWellnessConfig.self, from: partial)
        XCTAssertFalse(decoded.isEnabled)
        XCTAssertEqual(decoded.intervalMinutes, 15)
        XCTAssertEqual(decoded.size, .medium)
        XCTAssertEqual(decoded.position, .topCenter)
    }

    func testWellnessConfigRoundTripPreservesNewFields() throws {
        var config = WellnessConfig.default
        config.muteDuringScreenRecording = false
        config.preBreakAvoidanceSeconds = 12
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(WellnessConfig.self, from: data)
        XCTAssertEqual(decoded.muteDuringScreenRecording, false)
        XCTAssertEqual(decoded.preBreakAvoidanceSeconds, 12)
        XCTAssertEqual(decoded, config)
    }

    func testBreakSchedulerEngineDoesNotEmitDuplicateWellnessPlaySound() {
        var settings = AppSettings.default
        settings.workIntervalMinutes = 10
        settings.showPreBreakWarning = true
        settings.preBreakWarningSeconds = 10
        settings.preBreakSound = .softChime
        settings.wellness.blink.isEnabled = true
        settings.wellness.blink.intervalMinutes = 1
        settings.wellness.blink.sound = .waterDrop
        settings.wellness.posture.isEnabled = false
        settings.wellness.standUp.isEnabled = false
        settings.wellness.preBreakAvoidanceSeconds = 0

        let engine = BreakSchedulerEngine(settings: settings, calendar: Calendar(identifier: .gregorian), now: baseDate)
        var t = baseDate!
        var wellnessBatchEffects: [[DueWellnessReminder]] = []
        var wellnessTickSounds: [SoundChoice] = []

        // Tick 60 seconds so blink becomes due (still 540s from break -> no pre-break warning)
        for _ in 0..<60 {
            t = t.addingTimeInterval(1)
            let effects = engine.tick(now: t, snapshot: ActivitySnapshot())
            for effect in effects {
                if case .showWellnessReminders(let batch) = effect {
                    wellnessBatchEffects.append(batch)
                }
                if case .playSound(let sound) = effect {
                    wellnessTickSounds.append(sound)
                }
            }
        }

        XCTAssertEqual(wellnessBatchEffects.count, 1)
        XCTAssertEqual(wellnessBatchEffects.first?.first?.sound, .waterDrop)
        XCTAssertTrue(
            wellnessTickSounds.isEmpty,
            "BreakSchedulerEngine must not emit duplicate .playSound for wellness reminders"
        )

        // Advance to pre-break warning window (590s elapsed -> 10s before 600s break)
        var preBreakSounds: [SoundChoice] = []
        for _ in 0..<530 {
            t = t.addingTimeInterval(1)
            let effects = engine.tick(now: t, snapshot: ActivitySnapshot())
            for effect in effects {
                if case .playSound(let sound) = effect {
                    preBreakSounds.append(sound)
                }
            }
        }

        XCTAssertEqual(preBreakSounds, [.softChime], "Pre-break warning .playSound must still be emitted")
    }

    // MARK: - Screen-Capture Audio Gating

    func testActivitySnapshotIsScreenRecordingReflectsBundleIDAndSkippedMonitors() {
        let skippedMonitorSnapshot = ActivitySnapshot(
            idleSeconds: 12,
            isScreenLocked: true,
            isSystemAsleep: false,
            isFocusFilterPaused: false
        )
        XCTAssertFalse(skippedMonitorSnapshot.isScreenRecording)

        let activeBundleSnapshot = ActivitySnapshot(
            screenRecordingBundleID: "com.obsproject.obs-studio"
        )
        XCTAssertTrue(activeBundleSnapshot.isScreenRecording)

        let activeAppNameSnapshot = ActivitySnapshot(
            screenRecordingAppName: "OBS Studio"
        )
        XCTAssertTrue(activeAppNameSnapshot.isScreenRecording)
    }

    func testScreenCaptureMuteGateGatingRules() {
        let gate = ScreenCaptureMuteGate()
        XCTAssertTrue(gate.muteNonCriticalDuringScreenRecording)
        XCTAssertFalse(gate.isScreenCaptureActive)
        XCTAssertFalse(gate.shouldMute(isWellnessCue: true))
        XCTAssertFalse(gate.shouldMute(.waterDrop, isWellnessCue: true))
        XCTAssertTrue(gate.shouldMute(.none, isWellnessCue: false))

        gate.setScreenCaptureActive(true)
        XCTAssertTrue(gate.isScreenCaptureActive)
        XCTAssertTrue(gate.shouldMute(isWellnessCue: true))
        XCTAssertFalse(gate.shouldMute(isWellnessCue: false))
        XCTAssertTrue(gate.shouldMute(.waterDrop, isWellnessCue: true))
        XCTAssertFalse(gate.shouldMute(.softChime, isWellnessCue: false))

        gate.muteNonCriticalDuringScreenRecording = false
        XCTAssertFalse(gate.shouldMute(isWellnessCue: true))
        XCTAssertFalse(gate.shouldMute(.waterDrop, isWellnessCue: true))
        XCTAssertTrue(gate.shouldMute(.none, isWellnessCue: true))

        gate.muteNonCriticalDuringScreenRecording = true
        gate.setScreenCaptureActive(false)
        XCTAssertFalse(gate.isScreenCaptureActive)
        XCTAssertFalse(gate.shouldMute(isWellnessCue: true))
    }

    func testScreenCaptureMuteGateConcurrentReadWriteSafety() {
        let gate = ScreenCaptureMuteGate()
        let writerQueue = DispatchQueue(label: "com.lovgeb.Standoo.tests.captureGate.writer")
        let readerQueue = DispatchQueue(
            label: "com.lovgeb.Standoo.tests.captureGate.reader",
            attributes: .concurrent
        )
        let group = DispatchGroup()

        group.enter()
        writerQueue.async {
            defer { group.leave() }
            for index in 0..<500 {
                gate.setScreenCaptureActive(index.isMultiple(of: 2))
                gate.muteNonCriticalDuringScreenRecording = !index.isMultiple(of: 7)
            }
            gate.setScreenCaptureActive(true)
            gate.muteNonCriticalDuringScreenRecording = true
        }

        for _ in 0..<4 {
            group.enter()
            readerQueue.async {
                defer { group.leave() }
                for _ in 0..<500 {
                    _ = gate.isScreenCaptureActive
                    _ = gate.shouldMute(isWellnessCue: true)
                    XCTAssertFalse(gate.shouldMute(isWellnessCue: false))
                    XCTAssertTrue(gate.shouldMute(.none, isWellnessCue: false))
                }
            }
        }

        XCTAssertEqual(group.wait(timeout: .now() + 5.0), .success)
        XCTAssertTrue(gate.isScreenCaptureActive)
        XCTAssertTrue(gate.shouldMute(isWellnessCue: true))
        XCTAssertFalse(gate.shouldMute(isWellnessCue: false))
    }
}
