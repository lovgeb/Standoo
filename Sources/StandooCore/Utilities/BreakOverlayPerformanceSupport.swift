import Foundation

/// Pure-Foundation gating helpers for Break Screen settings preview animations.
public enum PreviewAnimationGatePolicy {
    /// Determines whether the Cover Screen mode card preview should animate.
    public static func shouldAnimateCoverMode(
        isSelected: Bool,
        pauseAnimations: Bool,
        reduceMotion: Bool
    ) -> Bool {
        isSelected && !pauseAnimations && !reduceMotion
    }

    /// Determines whether a preset thumbnail card in the Break Screen gallery should animate.
    public static func shouldAnimateThumbnail(
        isSelected: Bool,
        previewActive: Bool,
        pauseAnimations: Bool,
        reduceMotion: Bool
    ) -> Bool {
        !pauseAnimations && (isSelected || previewActive) && !reduceMotion
    }
}

/// Pure-Foundation visibility & pause policy for `VisibilityPausingMTKView`.
public enum MetalViewPausePolicy {
    /// Returns `true` only when the Metal view is attached to a visible, unoccluded,
    /// non-miniaturized window and neither the view nor any ancestor is hidden.
    public static func isViewVisible(
        hasWindow: Bool,
        windowIsVisible: Bool,
        windowIsOccluded: Bool,
        windowIsMiniaturized: Bool,
        isHiddenOrHasHiddenAncestor: Bool
    ) -> Bool {
        hasWindow
            && windowIsVisible
            && !windowIsOccluded
            && !windowIsMiniaturized
            && !isHiddenOrHasHiddenAncestor
    }

    /// Returns `true` when rendering should actively tick frames.
    public static func shouldRenderActiveFrames(isVisible: Bool, shouldAnimate: Bool) -> Bool {
        isVisible && shouldAnimate
    }
}

/// Coalesces high-frequency pointer hover events into a single monotonic hide deadline
/// so Break Overlay controls avoid cancelling and reallocating Tasks at 60-120 Hz.
public struct HoverHideDeadlineCoalescer: Sendable, Equatable {
    private static let deadlineEpsilon: TimeInterval = 0.001

    public private(set) var deadline: TimeInterval?
    public private(set) var isTaskActive: Bool

    public init() {
        self.deadline = nil
        self.isTaskActive = false
    }

    /// Records pointer or control activity at monotonic timestamp `now` with `delay` seconds.
    /// Returns `true` only when the caller needs to spawn a new hide sleep task.
    @discardableResult
    public mutating func recordActivity(now: TimeInterval, delay: TimeInterval) -> Bool {
        let clampedDelay = max(0, delay)
        let candidate = now + clampedDelay
        if let existing = deadline {
            deadline = max(existing, candidate)
        } else {
            deadline = candidate
        }
        if isTaskActive {
            return false
        }
        isTaskActive = true
        return true
    }

    /// Checks whether the hide task should continue sleeping at monotonic timestamp `now`.
    /// Returns the remaining sleep duration in seconds, or `nil` when the deadline has elapsed
    /// (clearing internal state so the caller can dim controls).
    public mutating func nextSleepInterval(now: TimeInterval) -> TimeInterval? {
        guard let target = deadline else {
            isTaskActive = false
            return nil
        }
        let remaining = target - now
        if remaining > Self.deadlineEpsilon {
            return remaining
        }
        deadline = nil
        isTaskActive = false
        return nil
    }

    /// Cancels any pending hide deadline and marks the task inactive.
    public mutating func cancel() {
        deadline = nil
        isTaskActive = false
    }
}
