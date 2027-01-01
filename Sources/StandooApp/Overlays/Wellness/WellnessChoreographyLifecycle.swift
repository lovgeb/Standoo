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

/// Configuration for the shared wellness choreography playback lifecycle modifier.
struct WellnessChoreographyLifecycleConfig {
    let forPreview: Bool
    let isPlaying: Bool
    let pauseAnimations: Bool
    let sound: SoundChoice
    let playsAudio: Bool
    let soundVolume: Double
    let managesAutoDismissExternally: Bool
    let reduceMotionFallbackSeconds: Double?
    let exitRequested: Bool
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
        if config.forPreview {
            return config.isPlaying && previewActive
        }
        return true
    }

    private var effectiveReduceMotion: Bool {
        if config.forPreview {
            return motionPolicy.shouldReduceMotion(pauseAnimations: false)
        }
        return motionPolicy.shouldReduceMotion(pauseAnimations: config.pauseAnimations)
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
            .onChange(of: config.exitRequested) { _, requested in
                if requested {
                    onExternalExitRequested()
                }
            }
    }

    private func startIfNeeded() {
        sequenceTask?.cancel()
        sequenceTask = nil
        onReset()

        if effectiveReduceMotion {
            onApplyReduceMotionState()
            if !config.forPreview {
                if config.playsAudio && config.sound != .none {
                    SoundEngine.shared.play(
                        config.sound,
                        volume: config.soundVolume,
                        isWellnessCue: true,
                        syncDelay: 0.0
                    )
                }
                if !config.managesAutoDismissExternally,
                   let fallbackSeconds = config.reduceMotionFallbackSeconds {
                    sequenceTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: UInt64(fallbackSeconds * 1_000_000_000))
                        guard !Task.isCancelled else { return }
                        await onReduceMotionFallbackFinish()
                    }
                }
            }
            return
        }

        if config.forPreview && !effectivePlaying {
            onApplyStaticPreviewRest()
            return
        }

        sequenceTask = Task { @MainActor in
            await onRunChoreographyLoop()
        }
    }
}

/// Shared frosted caption chip rendered beneath Blink, Posture, and Stand-Up orbs.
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
            self.background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: WellnessInteractiveBoundsKey.self,
                        value: [id: geo.frame(in: .named(wellnessStageCoordinateSpaceName))]
                    )
                }
            )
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
