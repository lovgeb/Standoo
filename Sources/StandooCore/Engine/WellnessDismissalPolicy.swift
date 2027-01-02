import Foundation

/// Resolved auto-dismiss and reduced-motion plan for a single live wellness overlay entry.
public struct WellnessDismissalPlan: Equatable, Sendable {
    public let shouldAutoDismiss: Bool
    public let displayDurationSeconds: TimeInterval
    public let shouldReduceMotion: Bool

    public init(
        shouldAutoDismiss: Bool,
        displayDurationSeconds: TimeInterval,
        shouldReduceMotion: Bool
    ) {
        self.shouldAutoDismiss = shouldAutoDismiss
        self.displayDurationSeconds = displayDurationSeconds
        self.shouldReduceMotion = shouldReduceMotion
    }
}

/// Pure Foundation policy computing reduced-motion and auto-dismiss timing for live wellness overlays.
public enum WellnessDismissalPolicy {
    /// Resolves effective reduced motion from macOS Reduce Motion and Standoo's Pause Animations preference.
    public static func shouldReduceMotion(
        systemReduceMotion: Bool,
        pauseAnimations: Bool
    ) -> Bool {
        systemReduceMotion || pauseAnimations
    }

    /// Computes whether a live wellness entry should auto-dismiss and for how long,
    /// honoring `WellnessConfig.autoDismissEnabled`, `WellnessConfig.displayDurationSeconds`,
    /// and persistent check-off semantics.
    public static func plan(
        staysUntilCheckedOff: Bool,
        config: WellnessConfig,
        systemReduceMotion: Bool,
        pauseAnimations: Bool
    ) -> WellnessDismissalPlan {
        let reducedMotion = shouldReduceMotion(
            systemReduceMotion: systemReduceMotion,
            pauseAnimations: pauseAnimations
        )
        guard !staysUntilCheckedOff, config.autoDismissEnabled else {
            return WellnessDismissalPlan(
                shouldAutoDismiss: false,
                displayDurationSeconds: 0,
                shouldReduceMotion: reducedMotion
            )
        }
        let duration = TimeInterval(max(1, config.displayDurationSeconds))
        return WellnessDismissalPlan(
            shouldAutoDismiss: true,
            displayDurationSeconds: duration,
            shouldReduceMotion: reducedMotion
        )
    }
}

/// Side-effect action emitted by `WellnessEntryLifecycleState` transitions.
public enum WellnessDismissalAction: Equatable, Sendable {
    case none
    case pauseTimer
    case resumeTimer(TimeInterval)
    case triggerExit
    case acknowledgeCheckOffOnce
}

/// Pure state machine governing a live wellness overlay entry's hover-pause, keyboard-focus pause,
/// auto-dismiss, manual dismissal, docking, and single-fire check-off transitions.
public struct WellnessEntryLifecycleState: Equatable, Sendable {
    public let staysUntilCheckedOff: Bool
    public let shouldAutoDismiss: Bool
    public private(set) var remainingAutoDismissSeconds: TimeInterval
    public private(set) var isHovered: Bool = false
    public private(set) var isKeyboardFocused: Bool = false
    public private(set) var isDocked: Bool = false
    public private(set) var isExiting: Bool = false
    public private(set) var hasAcknowledgedCheckOff: Bool = false
    public private(set) var autoDismissExpiredWhileHovered: Bool = false

    public var isInteractionPaused: Bool {
        isHovered || isKeyboardFocused
    }

    public init(
        staysUntilCheckedOff: Bool,
        plan: WellnessDismissalPlan
    ) {
        self.staysUntilCheckedOff = staysUntilCheckedOff
        self.shouldAutoDismiss = plan.shouldAutoDismiss
        self.remainingAutoDismissSeconds = plan.displayDurationSeconds
    }

    public mutating func setDocked(_ docked: Bool) {
        isDocked = docked
    }

    public mutating func handleHoverChanged(
        _ hovering: Bool,
        elapsedSinceSchedule: TimeInterval = 0
    ) -> WellnessDismissalAction {
        guard isHovered != hovering else { return .none }
        let wasPaused = isInteractionPaused
        isHovered = hovering
        return handleInteractionPauseTransition(
            wasPaused: wasPaused,
            elapsedSinceSchedule: elapsedSinceSchedule
        )
    }

    public mutating func handleKeyboardFocusChanged(
        _ focused: Bool,
        elapsedSinceSchedule: TimeInterval = 0
    ) -> WellnessDismissalAction {
        guard isKeyboardFocused != focused else { return .none }
        let wasPaused = isInteractionPaused
        isKeyboardFocused = focused
        return handleInteractionPauseTransition(
            wasPaused: wasPaused,
            elapsedSinceSchedule: elapsedSinceSchedule
        )
    }

    private mutating func handleInteractionPauseTransition(
        wasPaused: Bool,
        elapsedSinceSchedule: TimeInterval
    ) -> WellnessDismissalAction {
        guard !isExiting else { return .none }
        let isPausedNow = isInteractionPaused
        guard wasPaused != isPausedNow else { return .none }

        if isPausedNow {
            if shouldAutoDismiss {
                remainingAutoDismissSeconds = max(0, remainingAutoDismissSeconds - max(0, elapsedSinceSchedule))
                return .pauseTimer
            }
            return .none
        }

        // Both pointer hover and keyboard focus have ended.
        if autoDismissExpiredWhileHovered {
            autoDismissExpiredWhileHovered = false
            isExiting = true
            return .triggerExit
        }
        if shouldAutoDismiss {
            if remainingAutoDismissSeconds <= 0.01 {
                isExiting = true
                return .triggerExit
            }
            return .resumeTimer(remainingAutoDismissSeconds)
        }
        return .none
    }

    public mutating func handleAutoDismissTimerFired() -> WellnessDismissalAction {
        guard shouldAutoDismiss, !isExiting, !staysUntilCheckedOff else {
            return .none
        }
        remainingAutoDismissSeconds = 0
        if isInteractionPaused {
            autoDismissExpiredWhileHovered = true
            return .none
        }
        isExiting = true
        return .triggerExit
    }

    public mutating func handleManualDismiss() -> WellnessDismissalAction {
        guard !isExiting else { return .none }
        isExiting = true
        autoDismissExpiredWhileHovered = false
        return .triggerExit
    }

    public mutating func handleCheckOff() -> WellnessDismissalAction {
        guard !hasAcknowledgedCheckOff else { return .none }
        hasAcknowledgedCheckOff = true
        isExiting = true
        autoDismissExpiredWhileHovered = false
        return .acknowledgeCheckOffOnce
    }
}

/// Pure policy ensuring at most one chime sound plays per combined wellness reminder batch.
public enum WellnessAudioBatchPolicy {
    public static func selectAudioSourceID(
        for reminders: [DueWellnessReminder],
        playsAudio: Bool
    ) -> String? {
        guard playsAudio else { return nil }
        return reminders.first(where: { $0.sound != .none })?.sourceId
    }
}

/// Pure presentation calculations shared between `WellnessOverlayController` and unit tests.
public enum WellnessOverlayPresentationPolicy {
    public struct EntrySnapshot: Equatable, Sendable {
        public let isDocked: Bool
        public let isExiting: Bool

        public init(isDocked: Bool, isExiting: Bool) {
            self.isDocked = isDocked
            self.isExiting = isExiting
        }
    }

    /// Backdrop dims the desktop only while at least one entry is expanded and not yet exiting.
    public static func shouldShowBackdrop(entries: [EntrySnapshot]) -> Bool {
        entries.contains { !$0.isDocked && !$0.isExiting }
    }

    /// Edge glow renders only when enabled in settings and at least one entry is expanded.
    public static func shouldShowEdgeGlow(
        rippleEnabled: Bool,
        entries: [EntrySnapshot]
    ) -> Bool {
        rippleEnabled && shouldShowBackdrop(entries: entries)
    }

    /// Computes layout-space horizontal offset for symmetrically parked docked Hold orbs.
    public static func dockedHorizontalOffset(
        parkedSlot: Double,
        compactSize: Double = 660.0 / 7.0,
        scale: Double = 1.0,
        parkSpacing: Double = 12.0
    ) -> Double {
        parkedSlot * (compactSize * scale * 0.65 + parkSpacing)
    }
}
