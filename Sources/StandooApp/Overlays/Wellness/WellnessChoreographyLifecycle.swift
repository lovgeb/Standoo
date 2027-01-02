import StandooCore
import SwiftUI

/// Coordinate space name for `WellnessStageHostView` interactive hit-region reporting.
let wellnessStageCoordinateSpaceName = "WellnessStage"

/// Reports tight visual orb or banner frames from inside choreography views to `WellnessStageHostView`.
struct WellnessInteractiveBoundsKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Shared playback, audio, hover, and bounds configuration across all four wellness choreography views.
struct WellnessChoreographyConfiguration {
    var forPreview: Bool
    var isPlaying: Bool
    var pauseAnimations: Bool
    var scale: CGFloat
    var isHoveringExternal: Bool
    var sound: SoundChoice
    var playsAudio: Bool
    var soundVolume: Double
    var interactiveBoundsID: String?
    var managesAutoDismissExternally: Bool
    var exitRequested: Bool

    init(
        forPreview: Bool = false,
        isPlaying: Bool = true,
        pauseAnimations: Bool = false,
        scale: CGFloat = 1.0,
        isHoveringExternal: Bool = false,
        sound: SoundChoice = .softChime,
        playsAudio: Bool = true,
        soundVolume: Double = 0.65,
        interactiveBoundsID: String? = nil,
        managesAutoDismissExternally: Bool = false,
        exitRequested: Bool = false
    ) {
        self.forPreview = forPreview
        self.isPlaying = isPlaying
        self.pauseAnimations = pauseAnimations
        self.scale = scale
        self.isHoveringExternal = isHoveringExternal
        self.sound = sound
        self.playsAudio = playsAudio
        self.soundVolume = soundVolume
        self.interactiveBoundsID = interactiveBoundsID
        self.managesAutoDismissExternally = managesAutoDismissExternally
        self.exitRequested = exitRequested
    }

    static func preview(
        isPlaying: Bool = true,
        scale: CGFloat = 1.0,
        sound: SoundChoice = .softChime
    ) -> WellnessChoreographyConfiguration {
        WellnessChoreographyConfiguration(
            forPreview: true,
            isPlaying: isPlaying,
            scale: scale,
            sound: sound,
            playsAudio: false
        )
    }

    func effectivePlaying(previewActive: Bool) -> Bool {
        forPreview ? (isPlaying && previewActive) : true
    }

    @MainActor
    func effectiveReduceMotion(motionPolicy: MotionPolicy = .shared) -> Bool {
        forPreview
            ? motionPolicy.shouldReduceMotion(pauseAnimations: false)
            : motionPolicy.shouldReduceMotion(pauseAnimations: pauseAnimations)
    }

    func isHovered(local: Bool) -> Bool {
        isHoveringExternal || local
    }

    func withScale(_ scale: CGFloat) -> WellnessChoreographyConfiguration {
        var copy = self
        copy.scale = scale
        return copy
    }
}

/// Configuration for the shared wellness choreography playback lifecycle modifier.
struct WellnessChoreographyLifecycleConfig {
    let choreography: WellnessChoreographyConfiguration
    let reduceMotionFallbackSeconds: Double?

    init(
        choreography: WellnessChoreographyConfiguration,
        reduceMotionFallbackSeconds: Double? = nil
    ) {
        self.choreography = choreography
        self.reduceMotionFallbackSeconds = reduceMotionFallbackSeconds
    }
}

/// Consolidates `effectivePlaying`, `effectiveReduceMotion`, `.onAppear`, `.onDisappear`,
/// `.onChange` hooks, and `startIfNeeded()` dispatch across all four wellness choreography views.
struct WellnessChoreographyLifecycleModifier: ViewModifier {
    let config: WellnessChoreographyLifecycleConfig
    @Binding var sequenceTask: Task<Void, Never>?
    let onReset: @MainActor () -> Void
    let onApplyReduceMotionState: @MainActor () -> Void
    let onApplyStaticPreviewRest: @MainActor () -> Void
    let onRunChoreographyLoop: @MainActor () async -> Void
    let onReduceMotionFallbackFinish: @MainActor () async -> Void
    let onExternalExitRequested: @MainActor () -> Void

    private let motionPolicy = MotionPolicy.shared
    @Environment(\.previewAnimationActive) private var previewActive

    private var effectivePlaying: Bool {
        config.choreography.effectivePlaying(previewActive: previewActive)
    }

    private var effectiveReduceMotion: Bool {
        config.choreography.effectiveReduceMotion(motionPolicy: motionPolicy)
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                startIfNeeded()
            }
            .onDisappear {
                sequenceTask?.cancel()
                sequenceTask = nil
            }
            .onChange(of: effectivePlaying) { _, active in
                if active {
                    startIfNeeded()
                } else {
                    sequenceTask?.cancel()
                    sequenceTask = nil
                    onApplyStaticPreviewRest()
                }
            }
            .onChange(of: effectiveReduceMotion) { _, _ in
                if effectivePlaying {
                    startIfNeeded()
                }
            }
            .onChange(of: config.choreography.exitRequested) { _, requested in
                if requested {
                    onExternalExitRequested()
                }
            }
    }

    private func startIfNeeded() {
        sequenceTask?.cancel()
        sequenceTask = nil
        onReset()

        let choreography = config.choreography
        if effectiveReduceMotion {
            onApplyReduceMotionState()
            if !choreography.forPreview {
                if choreography.playsAudio && choreography.sound != .none {
                    SoundEngine.shared.play(
                        choreography.sound,
                        volume: choreography.soundVolume,
                        isWellnessCue: true,
                        syncDelay: 0.0
                    )
                }
                if !choreography.managesAutoDismissExternally, let fallbackSeconds = config.reduceMotionFallbackSeconds {
                    sequenceTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: UInt64(fallbackSeconds * 1_000_000_000))
                        guard !Task.isCancelled else { return }
                        await onReduceMotionFallbackFinish()
                    }
                }
            }
            return
        }

        if choreography.forPreview && !effectivePlaying {
            onApplyStaticPreviewRest()
            return
        }

        sequenceTask = Task { @MainActor in
            await onRunChoreographyLoop()
        }
    }
}

/// Shared frosted caption chip rendered beneath Blink, Posture, and Stand-Up orbs.
/// Marked decorative so VoiceOver reads the orb button once without duplicate caption text.
struct WellnessOrbCaptionChip: View {
    let text: String
    let textOpacity: Double
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let isTextShown: Bool
    let isChipVisible: Bool
    let isOffsetRevealed: Bool
    var maxWidth: CGFloat?
    var alignment: HorizontalAlignment = .center

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        StaggerTextEffect(
            text: text,
            font: DesignTokens.Typography.caption,
            color: DesignTokens.frostedChipInk(for: colorScheme).opacity(max(0.92, textOpacity)),
            isShown: isTextShown,
            alignment: alignment
        )
        .frame(maxWidth: maxWidth)
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .frostedCaptionChip(showsDropShadow: true)
        .opacity(isChipVisible ? 1.0 : 0.0)
        .offset(y: isOffsetRevealed ? 0 : 6)
        .decorativeAccessibilityHidden()
    }
}

/// Shared exit cancellation helper guarding `isExiting`, cancelling `sequenceTask`,
/// running the async `performExit` closure on `@MainActor`, and invoking completion.
enum WellnessChoreographyExitCoordinator {
    @MainActor
    static func triggerExit(
        isExiting: Binding<Bool>,
        sequenceTask: Binding<Task<Void, Never>?>,
        performExit: @escaping @MainActor () async -> Void,
        onComplete: @escaping @MainActor () -> Void
    ) {
        guard !isExiting.wrappedValue else { return }
        isExiting.wrappedValue = true
        sequenceTask.wrappedValue?.cancel()
        sequenceTask.wrappedValue = nil
        Task { @MainActor in
            await performExit()
            onComplete()
        }
    }
}

/// Shared orb entrance and post-hold exit-gate helpers for Blink, Posture, and Stand-Up overlays.
enum WellnessOrbEntranceHelper {
    @MainActor
    static func performEntrance(
        initialSettleNanoseconds: UInt64,
        capsuleDelayNanoseconds: UInt64 = 0,
        rippleDelaySeconds: TimeInterval,
        showOuter: @MainActor () -> Void,
        onRipple: @MainActor () -> Void,
        showInner: @MainActor () -> Void
    ) async -> Bool {
        if initialSettleNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: initialSettleNanoseconds)
            guard !Task.isCancelled else { return false }
        }

        if capsuleDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: capsuleDelayNanoseconds)
            guard !Task.isCancelled else { return false }
        }

        withAnimation(MotionTokens.blinkPostureCapsuleEnter) {
            showOuter()
        }

        let clampedRippleDelay = max(0.0, rippleDelaySeconds)
        try? await Task.sleep(nanoseconds: UInt64(clampedRippleDelay * 1_000_000_000))
        guard !Task.isCancelled else { return false }
        onRipple()

        let innerDelay = max(0.0, 0.35 - MotionTokens.t75Response05)
        try? await Task.sleep(nanoseconds: UInt64(innerDelay * 1_000_000_000))
        guard !Task.isCancelled else { return false }
        withAnimation(MotionTokens.blinkPostureInnerOvershoot) {
            showInner()
        }
        return true
    }

    /// Evaluates whether a live orb should rest after its choreography hold instead of exiting.
    static func shouldRestAfterHold(
        config: WellnessChoreographyConfiguration,
        isHovered: Bool,
        holdsForCheckOff: Bool = false
    ) -> Bool {
        !config.forPreview && (config.managesAutoDismissExternally || isHovered || holdsForCheckOff)
    }
}

/// Shared two-phase orb exit helper (`50ms` inner hide, `600ms` capsule collapse).
enum WellnessOrbExitHelper {
    @MainActor
    static func performOrbExit(
        reduceMotion: Bool,
        hideInner: () -> Void,
        hideOuter: () -> Void
    ) async {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.18)) {
                hideInner()
                hideOuter()
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
            return
        }

        withAnimation(MotionTokens.blinkPostureCapsuleEnter) {
            hideInner()
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        guard !Task.isCancelled else { return }
        withAnimation(MotionTokens.blinkPostureCapsuleExit) {
            hideOuter()
        }
        try? await Task.sleep(nanoseconds: 600_000_000)
    }
}

extension View {
    @ViewBuilder
    func reportWellnessInteractiveBounds(id: String?) -> some View {
        if let id {
            self.background {
                GeometryReader { geo in
                    Color.clear.preference(
                        key: WellnessInteractiveBoundsKey.self,
                        value: [id: geo.frame(in: .named(wellnessStageCoordinateSpaceName))]
                    )
                }
            }
        } else {
            self
        }
    }

    func wellnessChoreographyLifecycle(
        config: WellnessChoreographyLifecycleConfig,
        sequenceTask: Binding<Task<Void, Never>?>,
        onReset: @escaping @MainActor () -> Void = {},
        onApplyReduceMotionState: @escaping @MainActor () -> Void,
        onApplyStaticPreviewRest: @escaping @MainActor () -> Void,
        onRunChoreographyLoop: @escaping @MainActor () async -> Void,
        onReduceMotionFallbackFinish: @escaping @MainActor () async -> Void = {},
        onExternalExitRequested: @escaping @MainActor () -> Void
    ) -> some View {
        modifier(
            WellnessChoreographyLifecycleModifier(
                config: config,
                sequenceTask: sequenceTask,
                onReset: onReset,
                onApplyReduceMotionState: onApplyReduceMotionState,
                onApplyStaticPreviewRest: onApplyStaticPreviewRest,
                onRunChoreographyLoop: onRunChoreographyLoop,
                onReduceMotionFallbackFinish: onReduceMotionFallbackFinish,
                onExternalExitRequested: onExternalExitRequested
            )
        )
    }

    /// Unifies local + external hover-exit handling via `.onChange(of: isHovered)`
    /// so clearing either `isHoveringExternal` or `isHoveringLocal` resumes exit cleanly.
    func wellnessHoverRestExit(
        isHovered: Bool,
        canExitOnHoverEnd: Bool,
        isResting: Binding<Bool>,
        onExit: @escaping @MainActor () -> Void
    ) -> some View {
        self.onChange(of: isHovered) { _, hovering in
            if !hovering && isResting.wrappedValue && canExitOnHoverEnd {
                isResting.wrappedValue = false
                onExit()
            }
        }
    }
}
