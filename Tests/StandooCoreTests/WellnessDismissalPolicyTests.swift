import XCTest

@testable import StandooCore

final class WellnessDismissalPolicyTests: XCTestCase {
    func testDismissalPolicyHonorsReducedMotionPauseAnimationsAndAutoDismissSettings() {
        var config = WellnessConfig.default
        config.autoDismissEnabled = true
        config.displayDurationSeconds = 9

        // Normal motion, auto-dismiss enabled
        let standard = WellnessDismissalPolicy.plan(
            staysUntilCheckedOff: false,
            config: config,
            systemReduceMotion: false,
            pauseAnimations: false
        )
        XCTAssertTrue(standard.shouldAutoDismiss)
        XCTAssertEqual(standard.displayDurationSeconds, 9.0, accuracy: 0.001)
        XCTAssertFalse(standard.shouldReduceMotion)

        // Pause Animations still auto-dismisses so overlays never freeze
        let pausedAnimations = WellnessDismissalPolicy.plan(
            staysUntilCheckedOff: false,
            config: config,
            systemReduceMotion: false,
            pauseAnimations: true
        )
        XCTAssertTrue(pausedAnimations.shouldAutoDismiss)
        XCTAssertEqual(pausedAnimations.displayDurationSeconds, 9.0, accuracy: 0.001)
        XCTAssertTrue(pausedAnimations.shouldReduceMotion)

        // System Reduce Motion also auto-dismisses
        let systemReduced = WellnessDismissalPolicy.plan(
            staysUntilCheckedOff: false,
            config: config,
            systemReduceMotion: true,
            pauseAnimations: false
        )
        XCTAssertTrue(systemReduced.shouldAutoDismiss)
        XCTAssertTrue(systemReduced.shouldReduceMotion)

        // Persistent reminder never auto-dismisses
        let persistent = WellnessDismissalPolicy.plan(
            staysUntilCheckedOff: true,
            config: config,
            systemReduceMotion: false,
            pauseAnimations: true
        )
        XCTAssertFalse(persistent.shouldAutoDismiss)
        XCTAssertEqual(persistent.displayDurationSeconds, 0)
        XCTAssertTrue(persistent.shouldReduceMotion)

        // autoDismissEnabled = false disables auto-dismiss
        config.autoDismissEnabled = false
        let manualOnly = WellnessDismissalPolicy.plan(
            staysUntilCheckedOff: false,
            config: config,
            systemReduceMotion: false,
            pauseAnimations: false
        )
        XCTAssertFalse(manualOnly.shouldAutoDismiss)
        XCTAssertEqual(manualOnly.displayDurationSeconds, 0)

        // Duration clamps to at least 1 second
        config.autoDismissEnabled = true
        config.displayDurationSeconds = 0
        let clamped = WellnessDismissalPolicy.plan(
            staysUntilCheckedOff: false,
            config: config,
            systemReduceMotion: false,
            pauseAnimations: false
        )
        XCTAssertEqual(clamped.displayDurationSeconds, 1.0, accuracy: 0.001)
    }

    func testLifecycleStateHoverPauseResumeAndExpiryWhileHovered() {
        let plan = WellnessDismissalPlan(
            shouldAutoDismiss: true,
            displayDurationSeconds: 6.0,
            shouldReduceMotion: false
        )
        var state = WellnessEntryLifecycleState(staysUntilCheckedOff: false, plan: plan)

        // Hover after 2s -> pauses timer with 4s remaining
        XCTAssertEqual(state.handleHoverChanged(true, elapsedSinceSchedule: 2.0), .pauseTimer)
        XCTAssertEqual(state.remainingAutoDismissSeconds, 4.0, accuracy: 0.001)

        // Unhover -> resumes timer with remaining 4s
        XCTAssertEqual(state.handleHoverChanged(false), .resumeTimer(4.0))

        // Hover again and timer expires while hovered -> defers exit until unhover
        XCTAssertEqual(state.handleHoverChanged(true, elapsedSinceSchedule: 1.0), .pauseTimer)
        XCTAssertEqual(state.handleAutoDismissTimerFired(), .none)
        XCTAssertTrue(state.autoDismissExpiredWhileHovered)
        XCTAssertFalse(state.isExiting)

        // Leaving hover triggers immediate exit
        XCTAssertEqual(state.handleHoverChanged(false), .triggerExit)
        XCTAssertTrue(state.isExiting)

        // Subsequent manual dismiss is idempotent
        XCTAssertEqual(state.handleManualDismiss(), .none)
    }

    func testLifecycleStateKeyboardFocusPauseOverlapAndResume() {
        let plan = WellnessDismissalPlan(
            shouldAutoDismiss: true,
            displayDurationSeconds: 6.0,
            shouldReduceMotion: false
        )
        var state = WellnessEntryLifecycleState(staysUntilCheckedOff: false, plan: plan)

        // Keyboard focus after 2s -> pauses timer with 4s remaining
        XCTAssertEqual(state.handleKeyboardFocusChanged(true, elapsedSinceSchedule: 2.0), .pauseTimer)
        XCTAssertTrue(state.isKeyboardFocused)
        XCTAssertTrue(state.isInteractionPaused)
        XCTAssertEqual(state.remainingAutoDismissSeconds, 4.0, accuracy: 0.001)

        // Pointer hover starts while already focused -> stays paused without re-subtracting elapsed time
        XCTAssertEqual(state.handleHoverChanged(true, elapsedSinceSchedule: 1.5), .none)
        XCTAssertEqual(state.remainingAutoDismissSeconds, 4.0, accuracy: 0.001)

        // Keyboard focus ends while still hovered -> stays paused
        XCTAssertEqual(state.handleKeyboardFocusChanged(false), .none)
        XCTAssertFalse(state.isKeyboardFocused)
        XCTAssertTrue(state.isInteractionPaused)

        // Pointer hover ends -> both inactive -> resumes with 4s remaining
        XCTAssertEqual(state.handleHoverChanged(false), .resumeTimer(4.0))
        XCTAssertFalse(state.isInteractionPaused)

        // Focus again and timer expires while focused -> defers exit until focus ends
        XCTAssertEqual(state.handleKeyboardFocusChanged(true, elapsedSinceSchedule: 1.0), .pauseTimer)
        XCTAssertEqual(state.handleAutoDismissTimerFired(), .none)
        XCTAssertTrue(state.autoDismissExpiredWhileHovered)
        XCTAssertFalse(state.isExiting)

        // Releasing focus triggers immediate exit
        XCTAssertEqual(state.handleKeyboardFocusChanged(false), .triggerExit)
        XCTAssertTrue(state.isExiting)
    }

    func testWellnessAudioBatchPolicySelectsAtMostOneAudioSource() {
        let now = Date()
        let blink = DueWellnessReminder(
            sourceId: WellnessReminderEngine.blinkSourceID,
            kind: .blink,
            title: "Blink",
            message: "",
            symbolName: "eye",
            sound: .waterDrop,
            size: .medium,
            position: .topCenter,
            staysUntilCheckedOff: false,
            triggeredAt: now
        )
        let posture = DueWellnessReminder(
            sourceId: WellnessReminderEngine.postureSourceID,
            kind: .posture,
            title: "Posture",
            message: "",
            symbolName: "figure.seated.side",
            sound: .gentlePulse,
            size: .medium,
            position: .topCenter,
            staysUntilCheckedOff: false,
            triggeredAt: now
        )
        let silentBlink = DueWellnessReminder(
            sourceId: WellnessReminderEngine.blinkSourceID,
            kind: .blink,
            title: "Blink",
            message: "",
            symbolName: "eye",
            sound: .none,
            size: .medium,
            position: .topCenter,
            staysUntilCheckedOff: false,
            triggeredAt: now
        )

        XCTAssertEqual(
            WellnessAudioBatchPolicy.selectAudioSourceID(for: [blink, posture], playsAudio: true),
            WellnessReminderEngine.blinkSourceID
        )
        XCTAssertEqual(
            WellnessAudioBatchPolicy.selectAudioSourceID(for: [silentBlink, posture], playsAudio: true),
            WellnessReminderEngine.postureSourceID
        )
        XCTAssertNil(
            WellnessAudioBatchPolicy.selectAudioSourceID(for: [blink, posture], playsAudio: false)
        )
        XCTAssertNil(
            WellnessAudioBatchPolicy.selectAudioSourceID(for: [silentBlink], playsAudio: true)
        )
        XCTAssertNil(
            WellnessAudioBatchPolicy.selectAudioSourceID(for: [], playsAudio: true)
        )
    }

    func testLifecycleStateCheckOffFiresExactlyOnce() {
        let plan = WellnessDismissalPlan(
            shouldAutoDismiss: false,
            displayDurationSeconds: 0,
            shouldReduceMotion: false
        )
        var state = WellnessEntryLifecycleState(staysUntilCheckedOff: true, plan: plan)

        // Timer fired on persistent entry is ignored
        XCTAssertEqual(state.handleAutoDismissTimerFired(), .none)
        XCTAssertFalse(state.isExiting)

        // First check-off acknowledges once and enters exiting state
        XCTAssertEqual(state.handleCheckOff(), .acknowledgeCheckOffOnce)
        XCTAssertTrue(state.hasAcknowledgedCheckOff)
        XCTAssertTrue(state.isExiting)

        // Second check-off is a no-op
        XCTAssertEqual(state.handleCheckOff(), .none)
    }

    func testPresentationPolicyBackdropEdgeGlowAndDockedOffsets() {
        let expanded = WellnessOverlayPresentationPolicy.EntrySnapshot(isDocked: false, isExiting: false)
        let docked = WellnessOverlayPresentationPolicy.EntrySnapshot(isDocked: true, isExiting: false)
        let exiting = WellnessOverlayPresentationPolicy.EntrySnapshot(isDocked: false, isExiting: true)

        XCTAssertFalse(WellnessOverlayPresentationPolicy.shouldShowBackdrop(entries: []))
        XCTAssertFalse(WellnessOverlayPresentationPolicy.shouldShowBackdrop(entries: [docked]))
        XCTAssertFalse(WellnessOverlayPresentationPolicy.shouldShowBackdrop(entries: [exiting]))
        XCTAssertTrue(WellnessOverlayPresentationPolicy.shouldShowBackdrop(entries: [docked, expanded]))

        XCTAssertTrue(
            WellnessOverlayPresentationPolicy.shouldShowEdgeGlow(
                rippleEnabled: true,
                entries: [expanded]
            )
        )
        XCTAssertFalse(
            WellnessOverlayPresentationPolicy.shouldShowEdgeGlow(
                rippleEnabled: false,
                entries: [expanded]
            )
        )
        XCTAssertFalse(
            WellnessOverlayPresentationPolicy.shouldShowEdgeGlow(
                rippleEnabled: true,
                entries: [docked]
            )
        )

        // Docked horizontal offsets remain symmetric around zero for 1, 2, and 3 slots
        let centerOffset = WellnessOverlayPresentationPolicy.dockedHorizontalOffset(parkedSlot: 0)
        XCTAssertEqual(centerOffset, 0, accuracy: 0.0001)

        let leftTwo = WellnessOverlayPresentationPolicy.dockedHorizontalOffset(parkedSlot: -0.5)
        let rightTwo = WellnessOverlayPresentationPolicy.dockedHorizontalOffset(parkedSlot: 0.5)
        XCTAssertEqual(leftTwo, -rightTwo, accuracy: 0.0001)
        XCTAssertGreaterThan(rightTwo, 0)

        let leftThree = WellnessOverlayPresentationPolicy.dockedHorizontalOffset(parkedSlot: -1.0)
        let rightThree = WellnessOverlayPresentationPolicy.dockedHorizontalOffset(parkedSlot: 1.0)
        XCTAssertEqual(leftThree, -rightThree, accuracy: 0.0001)
        XCTAssertEqual(rightThree, rightTwo * 2.0, accuracy: 0.0001)
    }
}
