import StandooCore
import SwiftUI

/// Exact LookAway v2.5.2 Blink choreography (REA doc 03):
/// - `120 × 60 pt` optical glass pill capsule (`scaleEffect 0.0001 -> 1.0`)
/// - Outer-corner hinge eyelids (`20 × 8 pt`, pivot `(0.85, 0.5)`, open `±30°` -> closed `0°`)
/// - Double blink (`0.125s / 0.1s easeIn`) followed by high-bounce smile arc (`spring(0.4, 0.4)`)
/// - Audio-visual phase-locked cue at `t = 0.65s` and full Reduce Motion fallback.
struct BlinkChoreographyView: View {
    var config: WellnessChoreographyConfiguration = WellnessChoreographyConfiguration(sound: .waterDrop)
    var message: String?
    var onFinished: (() -> Void)?

    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.previewAnimationActive) private var previewActive

    @State private var showCapsule: Bool = false
    @State private var showFace: Bool = false
    @State private var blinkEyes: Bool = false
    @State private var showSmile: Bool = false
    @State private var isResting: Bool = false
    @State private var isExiting: Bool = false
    @State private var rippleTrigger: Int = 0
    @State private var isHoveringLocal: Bool = false
    @State private var sequenceTask: Task<Void, Never>?

    private var effectivePlaying: Bool {
        config.effectivePlaying(previewActive: previewActive)
    }

    private var effectiveReduceMotion: Bool {
        config.effectiveReduceMotion(motionPolicy: motionPolicy)
    }

    private var isHovered: Bool {
        config.isHovered(local: isHoveringLocal)
    }

    var body: some View {
        let baseW: CGFloat = 120
        let baseH: CGFloat = 60
        let accessibilityValue = (message?.isEmpty == false ? message : nil) ?? "Blink gently to refresh your eyes"

        VStack(spacing: 18 * config.scale) {
            ZStack {
                GlassOrbView(
                    size: CGSize(width: baseW, height: baseH),
                    cornerRadius: 30,
                    wobbles: WellnessOrbWobblePolicy.shouldWobbleChoreographyOrb(
                        reduceMotion: effectiveReduceMotion,
                        isVisible: showCapsule,
                        isPlaying: effectivePlaying
                    ),
                    isExpanded: showCapsule,
                    isInteractive: true,
                    topGlowColor: DesignTokens.accentOrchid,
                    bottomGlowColor: DesignTokens.accentWarmAmber,
                    showAmbientLight: showCapsule,
                    rippleTrigger: rippleTrigger,
                    onTap: config.forPreview ? nil : { triggerExit() },
                    accessibilityLabel: "Blink reminder",
                    accessibilityValue: accessibilityValue,
                    accessibilityHint: "Activate to dismiss reminder.",
                    isAccessibilityHidden: config.forPreview,
                    content: {
                        ZStack {
                            // High-contrast dark scrim matching StandUpChoreographyView & CustomReminderFoldView
                            Capsule(style: .continuous)
                                .fill(
                                    DesignTokens.wellnessScrim(
                                        highContrast: a11y.isIncreaseContrastEnabled || a11y.isReduceTransparencyEnabled
                                    )
                                )
                                .padding(2)
                                .opacity(showCapsule ? 1.0 : 0.0)

                            // Eyes + Smile stage
                            ZStack {
                                HStack(spacing: 0) {
                                    BlinkEyeView(isClosed: blinkEyes)
                                        .offset(x: -16)
                                    BlinkEyeView(isClosed: blinkEyes)
                                        .scaleEffect(x: -1, y: 1, anchor: .center)
                                        .offset(x: 16)
                                }
                                .opacity(showSmile ? 0.0 : 1.0)
                                .animation(
                                    effectiveReduceMotion ? nil : MotionTokens.blinkEyelidFadeOut,
                                    value: showSmile
                                )

                                BlinkSmileArcShape()
                                    .stroke(
                                        Color.white,
                                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                                    )
                                    .frame(width: 34, height: 18)
                                    .offset(y: showSmile ? -2.0 : 8.0)
                                    .scaleEffect(showSmile ? 1.0 : 0.45)
                                    .opacity(showSmile ? 1.0 : 0.0)
                                    .animation(
                                        effectiveReduceMotion ? .easeOut(duration: 0.2) : MotionTokens.blinkSmileBounce,
                                        value: showSmile
                                    )
                            }
                            .padding(12)
                            .scaleEffect(showFace ? 1.0 : 0.0001)
                            .opacity(showFace ? 1.0 : 0.0)
                            .decorativeAccessibilityHidden()
                        }
                    }
                )
                .scaleEffect(showCapsule ? 1.0 : 0.0001)
                .shadow(
                    color: .black.opacity(showCapsule ? 0.25 : 0.0),
                    radius: 28,
                    x: 0,
                    y: 10
                )
            }
            .frame(width: baseW, height: baseH)
            .scaleEffect(config.scale)
            .reportWellnessInteractiveBounds(id: config.interactiveBoundsID)
            .onHover { hovering in
                isHoveringLocal = hovering
            }
            .wellnessHoverRestExit(
                isHovered: isHovered,
                canExitOnHoverEnd: !config.forPreview && !config.managesAutoDismissExternally,
                isResting: $isResting,
                onExit: triggerExit
            )

            if let message, !message.isEmpty, !config.forPreview {
                WellnessOrbCaptionChip(
                    text: message,
                    textOpacity: 0.92,
                    horizontalPadding: 12,
                    verticalPadding: 5,
                    isTextShown: showFace,
                    isChipVisible: showCapsule,
                    isOffsetRevealed: showFace,
                    maxWidth: 320,
                    alignment: .center
                )
            }
        }
        .padding(config.forPreview ? 8 : 60 * config.scale)
        .wellnessChoreographyLifecycle(
            config: WellnessChoreographyLifecycleConfig(
                choreography: config,
                reduceMotionFallbackSeconds: 2.6
            ),
            sequenceTask: $sequenceTask,
            onReset: {
                isExiting = false
            },
            onApplyReduceMotionState: {
                showCapsule = true
                showFace = true
                blinkEyes = false
                showSmile = true
            },
            onApplyStaticPreviewRest: applyStaticPreviewRest,
            onRunChoreographyLoop: runChoreographyLoop,
            onReduceMotionFallbackFinish: {
                onFinished?()
            },
            onExternalExitRequested: triggerExit
        )
    }

    private func applyStaticPreviewRest() {
        showCapsule = true
        showFace = true
        blinkEyes = false
        showSmile = false
        isResting = false
    }

    private func runChoreographyLoop() async {
        var isFirstCycle = true
        repeat {
            // Keep capsule & eyes softly present on preview loop turnaround so it never flashes an empty dark frame.
            blinkEyes = false
            isResting = false
            if isFirstCycle || !config.forPreview {
                showSmile = false
                showFace = false
                showCapsule = false

                let entered = await WellnessOrbEntranceHelper.performEntrance(
                    initialSettleNanoseconds: 120_000_000,
                    capsuleDelayNanoseconds: 10_000_000,
                    rippleDelaySeconds: MotionTokens.t75Response05 - 0.01,
                    showOuter: { showCapsule = true },
                    onRipple: { rippleTrigger &+= 1 },
                    showInner: { showFace = true }
                )
                guard entered else { return }
                isFirstCycle = false
            } else {
                withAnimation(MotionTokens.blinkEyelidFadeOut) {
                    showSmile = false
                    showFace = true
                    showCapsule = true
                }
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard !Task.isCancelled else { return }
                rippleTrigger &+= 1
            }

            // t = 0.56s: first blink close (easeIn 0.125s)
            try? await Task.sleep(nanoseconds: 210_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkEyelidCloseOpen) {
                blinkEyes = true
            }

            // t = 0.65s: audio-visual phase lock
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled else { return }
            if config.playsAudio && !config.forPreview && config.sound != .none {
                SoundEngine.shared.play(config.sound, volume: config.soundVolume, isWellnessCue: true, syncDelay: 0.0)
            }

            // t = 0.675s: first blink open
            try? await Task.sleep(nanoseconds: 25_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkEyelidCloseOpen) {
                blinkEyes = false
            }

            // t = 0.80s: mid pulse
            try? await Task.sleep(nanoseconds: 125_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkEyelidMidHold) {
                blinkEyes = true
            }

            // t = 0.925s: open
            try? await Task.sleep(nanoseconds: 125_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkEyelidCloseOpen) {
                blinkEyes = false
            }

            // t = 1.05s: second blink close
            try? await Task.sleep(nanoseconds: 125_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkEyelidCloseOpen) {
                blinkEyes = true
            }

            // t = 1.175s: second blink open
            try? await Task.sleep(nanoseconds: 125_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkEyelidCloseOpen) {
                blinkEyes = false
            }

            // t = 1.30s: high-bounce smile arc
            try? await Task.sleep(nanoseconds: 125_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkSmileBounce) {
                showSmile = true
            }

            // t = 2.25s: hold / exit gate
            try? await Task.sleep(nanoseconds: 950_000_000)
            guard !Task.isCancelled else { return }

            if WellnessOrbEntranceHelper.shouldRestAfterHold(config: config, isHovered: isHovered) {
                isResting = true
                return
            }

            if config.forPreview {
                // Smooth turnaround without collapsing the capsule to an empty dark frame.
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(MotionTokens.blinkEyelidFadeOut) {
                    showSmile = false
                    blinkEyes = false
                }
                try? await Task.sleep(nanoseconds: 350_000_000)
                continue
            }

            await performExit()
            guard !Task.isCancelled else { return }

            onFinished?()
            return
        } while config.forPreview && effectivePlaying && !Task.isCancelled
    }

    private func triggerExit() {
        WellnessChoreographyExitCoordinator.triggerExit(
            isExiting: $isExiting,
            sequenceTask: $sequenceTask,
            performExit: { await performExit() },
            onComplete: {
                if !config.forPreview {
                    onFinished?()
                }
            }
        )
    }

    private func performExit() async {
        await WellnessOrbExitHelper.performOrbExit(
            reduceMotion: effectiveReduceMotion,
            hideInner: { showFace = false },
            hideOuter: { showCapsule = false }
        )
    }
}

/// Calm almond-pill eyelids that blink cleanly to a horizontal line without squinting chevron wedges.
private struct BlinkEyeView: View {
    let isClosed: Bool

    var body: some View {
        ZStack {
            Capsule(style: .continuous)
                .fill(Color.white)
                .frame(width: isClosed ? 20 : 12, height: isClosed ? 4.5 : 18)
                .scaleEffect(x: 1.0, y: isClosed ? 0.85 : 1.0)
        }
        .frame(width: 24, height: 26)
    }
}

/// Soft smiling eye arc matching `eye-smile` template proportions (`28 × 16 pt`).
private struct BlinkSmileArcShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let start = CGPoint(x: rect.minX + 2, y: rect.maxY - 3)
        let end = CGPoint(x: rect.maxX - 2, y: rect.maxY - 3)
        let control = CGPoint(x: rect.midX, y: rect.minY + 1)
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        return path
    }
}
