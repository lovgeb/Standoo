import AppKit
import SwiftUI

/// Exact LookAway v2.5.2 (Build 560) spring physics, easing curves,
/// critically damped bisection solvers, and Standoo ergonomic motion helpers.
enum MotionTokens {
    // MARK: - Spring Specification & CoreAnimation Bridge

    struct SpringSpec: Sendable, Equatable {
        let response: Double
        let dampingFraction: Double
        let blendDuration: Double
        let mass: Double

        init(
            response: Double,
            dampingFraction: Double,
            blendDuration: Double = 0.0,
            mass: Double = 1.0
        ) {
            self.response = response
            self.dampingFraction = dampingFraction
            self.blendDuration = blendDuration
            self.mass = mass
        }

        var swiftUI: Animation {
            .spring(
                response: response,
                dampingFraction: dampingFraction,
                blendDuration: blendDuration
            )
        }
    }

    // MARK: - LookAway v2.5.2 Spring Presets

    enum Specs {
        static let parentBackdropAnchor = SpringSpec(response: 0.55, dampingFraction: 1.0, blendDuration: 0.0)
        static let blinkPostureCapsuleEnter = SpringSpec(response: 0.5, dampingFraction: 1.0, blendDuration: 1.0)
        static let blinkPostureInnerOvershoot = SpringSpec(response: 0.5, dampingFraction: 0.6, blendDuration: 1.0)
        static let blinkSmileBounce = SpringSpec(response: 0.4, dampingFraction: 0.4, blendDuration: 0.0)
        static let blinkPostureCapsuleExit = SpringSpec(response: 0.6, dampingFraction: 1.0, blendDuration: 0.0)
        static let postureExtension = SpringSpec(response: 1.0, dampingFraction: 1.0, blendDuration: 2.0)
        static let postureSettle = SpringSpec(response: 1.0, dampingFraction: 1.0, blendDuration: 1.5)
        static let customOpen = SpringSpec(response: 0.6, dampingFraction: 1.0, blendDuration: 1.0)
        static let customCompactHover = SpringSpec(response: 0.45, dampingFraction: 1.0, blendDuration: 1.0)
        static let customTicked = SpringSpec(response: 0.4, dampingFraction: 1.0, blendDuration: 0.0)
        static let customA11yContainer = SpringSpec(response: 0.35, dampingFraction: 1.0, blendDuration: 0.0)
        static let customLightBounce = SpringSpec(response: 0.5, dampingFraction: 0.75, blendDuration: 0.0)
        static let staggerText = SpringSpec(response: 0.4, dampingFraction: 0.74, blendDuration: 0.0)
        static let editorOption = SpringSpec(response: 0.3, dampingFraction: 1.0, blendDuration: 0.0)
        static let settingsGridAndStep = SpringSpec(response: 0.15, dampingFraction: 0.85, blendDuration: 0.25)
        static let onboardingWelcomeLogo = SpringSpec(response: 0.25, dampingFraction: 1.0, blendDuration: 0.0)
        static let onboardingWelcomeQuick = SpringSpec(response: 0.1, dampingFraction: 1.0, blendDuration: 0.0)
        static let onboardingWelcomeButton = SpringSpec(response: 0.4, dampingFraction: 1.0, blendDuration: 0.0)
    }

    // MARK: - SwiftUI Animation Shorthands

    static let blinkPostureCapsuleEnter = Specs.blinkPostureCapsuleEnter.swiftUI
    static let blinkPostureInnerOvershoot = Specs.blinkPostureInnerOvershoot.swiftUI
    static let blinkSmileBounce = Specs.blinkSmileBounce.swiftUI
    static let blinkPostureCapsuleExit = Specs.blinkPostureCapsuleExit.swiftUI
    static let postureExtension = Specs.postureExtension.swiftUI
    static let postureSettle = Specs.postureSettle.swiftUI
    static let customOpen = Specs.customOpen.swiftUI
    static let customCompactHover = Specs.customCompactHover.swiftUI
    static let customTicked = Specs.customTicked.swiftUI
    static let customA11yContainer = Specs.customA11yContainer.swiftUI
    static let customLightBounce = Specs.customLightBounce.swiftUI
    static let staggerText = Specs.staggerText.swiftUI
    static let editorOption = Specs.editorOption.swiftUI
    static let settingsGridAndStep = Specs.settingsGridAndStep.swiftUI
    static let onboardingWelcomeLogo = Specs.onboardingWelcomeLogo.swiftUI
    static let onboardingWelcomeQuick = Specs.onboardingWelcomeQuick.swiftUI
    static let onboardingWelcomeButton = Specs.onboardingWelcomeButton.swiftUI

    // Semantic aliases for clean call sites
    static let curtainReveal = Specs.parentBackdropAnchor.swiftUI

    // MARK: - Exact LookAway Easing Curves

    static let blinkEyelidCloseOpen = Animation.easeIn(duration: 0.125)
    static let blinkEyelidMidHold = Animation.easeIn(duration: 0.1)
    static let blinkEyelidFadeOut = Animation.easeOut(duration: 0.15)

    static let customSecondaryEaseOut = Animation.easeOut(duration: 0.27).delay(0.09)
    static let customHoldCurveFastIn = Animation.timingCurve(0.42, 0.0, 1.0, 1.0, duration: t995Response06)

    static func customExitSymmetricCurve(duration: Double = 0.5) -> Animation {
        .timingCurve(0.15, 0.5, 0.85, 0.5, duration: max(0.01, duration))
    }

    static let customHoldBreathingLoop = Animation.easeInOut(duration: 2.2).repeatForever(autoreverses: true)
    static let customReleaseHighlight = Animation.easeOut(duration: 0.36).delay(0.12)

    static let momentBackdropFade = Animation.easeInOut(duration: 0.55)
    static let pressShrink = Animation.easeOut(duration: 0.1)
    static let settingsCardHover = Animation.easeOut(duration: 0.125)
    static let editorContentReveal = Animation.easeOut(duration: 0.25).delay(0.08)

    // Reduce Motion fallbacks (REA doc 05)
    static let reduceMotionContainer = Animation.easeInOut(duration: 0.2)
    static let reduceMotionDock = Animation.easeOut(duration: 0.2)
    static let reduceMotionHold = Animation.easeInOut(duration: 0.6)
    static let reduceMotionPreviewList = Animation.easeInOut(duration: 0.3)

    // MARK: - 40-Step Critically Damped Bisection Solver (0x1004d3a9c, 0x1004d3bf4, 0x100685c60)

    /// Solves 1 - (1 + omega * t) * exp(-omega * t) = threshold using 40 bisection iterations.
    static func solveCriticallyDampedTime(
        response: Double,
        threshold: Double,
        upperBound: Double = 1.2
    ) -> Double {
        let clamped = max(0.0, min(0.999999, threshold))
        let w = (2.0 * .pi) / max(0.0001, response)
        var lo = 0.0
        var hi = max(upperBound, 1.0 / w * 12.0)
        for _ in 0..<40 {
            let mid = 0.5 * (lo + hi)
            let y = 1.0 - (1.0 + w * mid) * exp(-w * mid)
            if y < clamped {
                lo = mid
            } else {
                hi = mid
            }
        }
        return hi
    }

    /// Exact pre-solved anchors matching LookAway v2.5.2.
    static let t995Response06: Double = solveCriticallyDampedTime(response: 0.6, threshold: 0.995)   // ~0.709525s
    static let t75Response05: Double = solveCriticallyDampedTime(response: 0.5, threshold: 0.75)     // ~0.214273s

    // MARK: - Custom Reminder Fold & Softmin Math (0x10068b18c)

    /// LogSumExp smooth minimum with k = 8 matching LookAway custom fold clamping.
    static func softmin8(_ x: Double) -> Double {
        -log(exp(-8.0 * x) + exp(-8.0)) / 8.0
    }

    // MARK: - Organic Orb Wobble Constants (__DATA 0x1011515c0..0x101151688)

    static let wobbleDuration: Double = 2.4
    static let wobbleKeyTimes: [Double] = [0.0, 0.28, 0.58, 0.82, 1.0]
    static let wobbleNormalizedOffsets: [CGSize] = [
        CGSize(width: 0.0, height: 0.0),
        CGSize(width: 1.0, height: -1.0),
        CGSize(width: -0.7, height: 0.85),
        CGSize(width: 0.45, height: -0.3),
        CGSize(width: 0.0, height: 0.0)
    ]
    static let wobbleAmplitude: CGFloat = 4.2
    static let wobbleCornerInsetBaseline: CGFloat = 0.9

    // MARK: - Choreography & Orchestration Timing Constants

    static let backdropMountDelay: Double = 0.05
    static let backdropStaggerDelay: Double = 0.02

    static let blinkSoundDelay: Double = 0.65
    static let postureSoundDelay: Double = 0.85
    static let customSoundDelay: Double = 0.545

    static let screenEdgeGlowFadeDuration: Double = 0.15
    static let rippleTriggerDelay: Double = t75Response05
    static let rippleDuration: Double = 1.4

    // MARK: - Standoo Ergonomic Motion Helpers

    static func resolved(
        _ animation: Animation,
        reduceMotion: Bool,
        fallback: Animation? = nil
    ) -> Animation? {
        reduceMotion ? fallback : animation
    }

    static func resolved(
        _ spec: SpringSpec,
        reduceMotion: Bool,
        fallback: Animation? = nil
    ) -> Animation? {
        reduceMotion ? fallback : spec.swiftUI
    }
}

// MARK: - Tactile Press Shrink Button Style (LookAway PressShrinkButtonStyle)

struct PressShrinkButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.92
    var reduceMotion: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? (reduceMotion ? 0.98 : scale) : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(
                reduceMotion ? .easeOut(duration: 0.08) : MotionTokens.pressShrink,
                value: configuration.isPressed
            )
    }
}

extension ButtonStyle where Self == PressShrinkButtonStyle {
    static var pressShrink: PressShrinkButtonStyle { PressShrinkButtonStyle() }

    static func pressShrink(scale: CGFloat, reduceMotion: Bool = false) -> PressShrinkButtonStyle {
        PressShrinkButtonStyle(scale: scale, reduceMotion: reduceMotion)
    }
}
