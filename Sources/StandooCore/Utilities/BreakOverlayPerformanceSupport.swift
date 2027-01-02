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

/// Pure-Foundation backdrop preloading requirements for a break overlay presentation.
public struct BackdropPreloadRequirements: Equatable, Sendable {
    public let shouldPreloadWallpapers: Bool
    public let shouldPreloadCustomImage: Bool

    public var requiresAnyPreload: Bool {
        shouldPreloadWallpapers || shouldPreloadCustomImage
    }

    public init(shouldPreloadWallpapers: Bool, shouldPreloadCustomImage: Bool) {
        self.shouldPreloadWallpapers = shouldPreloadWallpapers
        self.shouldPreloadCustomImage = shouldPreloadCustomImage
    }
}

/// Pure-Foundation policy determining which backdrop assets the active break screen style actually renders.
public enum BackdropPreloadPolicy {
    public static func requirements(
        for settings: AppSettings,
        screenCaptureAvailable: Bool,
        splitScreenCaptureFailed: Bool = false
    ) -> BackdropPreloadRequirements {
        switch settings.breakScreenStyle {
        case .cover:
            switch settings.coverBackground {
            case .wallpaper:
                return BackdropPreloadRequirements(
                    shouldPreloadWallpapers: true,
                    shouldPreloadCustomImage: false
                )
            case .customImage(let path):
                return BackdropPreloadRequirements(
                    shouldPreloadWallpapers: false,
                    shouldPreloadCustomImage: !path.isEmpty
                )
            case .desktopBlur, .animated:
                return BackdropPreloadRequirements(
                    shouldPreloadWallpapers: false,
                    shouldPreloadCustomImage: false
                )
            }
        case .splitScreen:
            return BackdropPreloadRequirements(
                shouldPreloadWallpapers: !screenCaptureAvailable || splitScreenCaptureFailed,
                shouldPreloadCustomImage: false
            )
        }
    }
}

/// Pure-Foundation pulse animation gate for floating HUD cards (`PreBreakBannerView`, `OvertimeNudgeView`).
public enum HUDPulseAnimationPolicy {
    /// Returns `true` only when the panel is visible and neither Reduce Motion nor `pauseAnimations` is active.
    public static func shouldAnimatePulse(
        isVisible: Bool,
        reduceMotion: Bool,
        pauseAnimations: Bool
    ) -> Bool {
        isVisible && !reduceMotion && !pauseAnimations
    }
}

/// Pure-Foundation focus handoff state machine backing `OverlayFocusCoordinator`.
/// Tracks focused panel identifiers and the previously frontmost app token so display hot-plug
/// handoffs and transient empty-screen transitions preserve prior-app restoration until dismissal.
public struct OverlayFocusHandoffTracker<PanelID: Hashable, AppToken: Equatable> {
    public private(set) var previousFrontmostApp: AppToken?
    public private(set) var activeFocusedPanelIDs: Set<PanelID> = []

    public init() {}

    /// Records the previously frontmost app if none is currently stored and it is not our own app.
    public mutating func recordPreviousFrontmostAppIfNeeded(_ app: AppToken?, isOwnApp: Bool) {
        guard previousFrontmostApp == nil, let app, !isOwnApp else { return }
        previousFrontmostApp = app
    }

    /// Marks `panelID` as actively focused, optionally recording `frontmostApp` if not already tracked.
    public mutating func focus(panelID: PanelID, frontmostApp: AppToken?, isOwnApp: Bool) {
        recordPreviousFrontmostAppIfNeeded(frontmostApp, isOwnApp: isOwnApp)
        activeFocusedPanelIDs.insert(panelID)
    }

    /// Releases focus for `panelID`.
    /// When `restorePreviousApp` is `true` and the last focused panel is removed, clears and returns
    /// the stored `previousFrontmostApp` token so the caller can re-activate it.
    /// When `restorePreviousApp` is `false` (e.g. transiently empty screen list during lid-close),
    /// removes `panelID` while preserving `previousFrontmostApp` until `restorePreviousAppIfIdle()`.
    @discardableResult
    public mutating func release(panelID: PanelID, restorePreviousApp: Bool = true) -> AppToken? {
        let removed = activeFocusedPanelIDs.remove(panelID)
        guard restorePreviousApp, removed != nil, activeFocusedPanelIDs.isEmpty else {
            return nil
        }
        let appToRestore = previousFrontmostApp
        previousFrontmostApp = nil
        return appToRestore
    }

    /// Atomically transfers focus from `oldPanelID` to `newPanelID` without emptying `activeFocusedPanelIDs`,
    /// preserving `previousFrontmostApp` across display hot-plug primary transitions.
    public mutating func transferFocus(
        from oldPanelID: PanelID,
        to newPanelID: PanelID,
        frontmostApp: AppToken?,
        isOwnApp: Bool
    ) {
        recordPreviousFrontmostAppIfNeeded(frontmostApp, isOwnApp: isOwnApp)
        activeFocusedPanelIDs.insert(newPanelID)
        if oldPanelID != newPanelID {
            activeFocusedPanelIDs.remove(oldPanelID)
        }
    }

    /// Restores and clears `previousFrontmostApp` when no panels remain focused.
    @discardableResult
    public mutating func restorePreviousAppIfIdle() -> AppToken? {
        guard activeFocusedPanelIDs.isEmpty else { return nil }
        let appToRestore = previousFrontmostApp
        previousFrontmostApp = nil
        return appToRestore
    }
}
