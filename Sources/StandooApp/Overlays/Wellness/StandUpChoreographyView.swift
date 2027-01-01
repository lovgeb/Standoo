import StandooCore
import SwiftUI

/// Standoo's signature Ergonomic Stand-Up choreography (surpassing LookAway):
/// - Luminous `136 × 136 pt` optical glass orb with warm sunrise amber -> mint aura
/// - Rising horizon arc with solar node climbing smoothly as cadence advances
/// - Subtle 3-phase ergonomic cadence cue (`Inhale` · `Stand` · `Stretch`)
/// - Optional interactive glass orb check-off (`checkmark`) with crystalline chime
/// - Harmonic Fmaj9 audio resonance phase-locked at `t = 0.80s`.
struct StandUpChoreographyView: View {
    var forPreview: Bool = false
    var isPlaying: Bool = true
    var pauseAnimations: Bool = false
    var scale: CGFloat = 1.0
    var message: String?
    var ergonomicCue: String?
    var showsCheckOff: Bool = false
    var isHoveringExternal: Bool = false
    var sound: SoundChoice = .softChime
    var playsAudio: Bool = true
    var soundVolume: Double = 0.65
    var interactiveBoundsID: String?
    var managesAutoDismissExternally: Bool = false
    var exitRequested: Bool = false
    var onCheckOff: (() -> Void)?
    var onFinished: (() -> Void)?

    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.previewAnimationActive) private var previewActive

    @State private var showOrb: Bool = false
    @State private var showInner: Bool = false
    @State private var horizonProgress: CGFloat = 0.0
    @State private var figureLift: CGFloat = 0.0
    @State private var cadenceIndex: Int = 0
    @State private var wasCheckedOff: Bool = false
    @State private var isResting: Bool = false
    @State private var isExiting: Bool = false
    @State private var rippleTrigger: Int = 0
    @State private var isHoveringLocal: Bool = false
    @State private var sequenceTask: Task<Void, Never>?

    private let cadencePhases = ["Inhale", "Stand", "Stretch"]

    private var effectivePlaying: Bool {
        forPreview ? (isPlaying && previewActive) : true
    }

    private var effectiveReduceMotion: Bool {
        forPreview
            ? motionPolicy.shouldReduceMotion(pauseAnimations: false)
            : motionPolicy.shouldReduceMotion(pauseAnimations: pauseAnimations)
    }

    private var isHovered: Bool {
        isHoveringExternal || isHoveringLocal
    }

    var body: some View {
        let baseSize: CGFloat = 136

        VStack(spacing: 18 * scale) {
            GlassOrbView(
                size: CGSize(width: baseSize, height: baseSize),
                cornerRadius: baseSize * 0.5,
                wobbles: WellnessOrbWobblePolicy.shouldWobbleChoreographyOrb(
                    reduceMotion: effectiveReduceMotion,
                    isVisible: showOrb,
                    isPlaying: effectivePlaying
                ),
                isExpanded: showOrb,
                isInteractive: showsCheckOff,
                topGlowColor: DesignTokens.accentWarmAmber,
                bottomGlowColor: DesignTokens.overlayMint,
                showAmbientLight: showOrb,
                rippleTrigger: rippleTrigger,
                onTap: showsCheckOff ? handleCheckOff : (forPreview ? nil : { triggerExit() }),
                accessibilityLabel: "Stand up reminder. \(ergonomicCue ?? message ?? "Stand tall and stretch.")",
                accessibilityHint: showsCheckOff ? "Activate to mark stand-up reminder as completed." : nil
            ) {
                ZStack {
                    // Subtle sunrise horizon fill backed by WCAG AA dark scrim
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    DesignTokens.accentWarmAmber.opacity(0.20 * Double(horizonProgress)),
                                    DesignTokens.overlayMint.opacity(0.12 * Double(horizonProgress)),
                                    DesignTokens.wellnessScrim(
                                        highContrast: a11y.isIncreaseContrastEnabled || a11y.isReduceTransparencyEnabled
                                    )
                                ],
                                center: UnitPoint(x: 0.5, y: 0.85 - Double(horizonProgress) * 0.3),
                                startRadius: 6,
                                endRadius: 74
                            )
                        )
                        .padding(2)
                        .opacity(showOrb ? 1.0 : 0.0)

                    if wasCheckedOff {
                        Image(systemName: "checkmark")
                            .font(.system(size: OpticalCapabilities.supportsNativeLiquidGlass ? 38 : 34, weight: .bold, design: .rounded))
                            .foregroundStyle(DesignTokens.overlayMint)
                            .decorativeAccessibilityHidden()
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        ZStack {
                            // Rising warm horizon arc
                            RisingHorizonArcView(progress: horizonProgress)
                                .frame(width: 92, height: 92)
                                .decorativeAccessibilityHidden()

                            // Uplifting ergonomic figure rising from seated to standing
                            VStack(spacing: 4) {
                                Image(systemName: "figure.stand")
                                    .font(.system(size: 32, weight: .semibold))
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [Color.white, DesignTokens.overlayMint],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .offset(y: motionPolicy.shouldReduceMotion ? 0 : (1.0 - figureLift) * 10.0)
                                    .scaleEffect(motionPolicy.shouldReduceMotion ? 1.0 : (0.86 + figureLift * 0.14))
                                    .decorativeAccessibilityHidden()

                                // Cadence pill text with high-contrast legibility over dark-backed orb
                                Text(cadencePhases[min(cadenceIndex, cadencePhases.count - 1)])
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .tracking(0.8)
                                    .textCase(.uppercase)
                                    .foregroundStyle(Color.white.opacity(0.96))
                                    .shadow(color: Color.black.opacity(0.45), radius: 4, x: 0, y: 1)
                                    .contentTransition(.opacity)
                                    .decorativeAccessibilityHidden()
                            }
                            .offset(y: -2)
                        }
                        .scaleEffect(showInner ? 1.0 : 0.0001)
                        .opacity(showInner ? 1.0 : 0.0)
                    }
                }
            }
            .scaleEffect(showOrb ? 1.0 : 0.0001)
            .opacity(showOrb ? 1.0 : 0.0)
            .shadow(
                color: .black.opacity(showOrb ? 0.28 : 0.0),
                radius: 30,
                x: 0,
                y: 12
            )
            .frame(width: baseSize, height: baseSize)
            .scaleEffect(scale)
            .reportWellnessInteractiveBounds(id: interactiveBoundsID)
            .onHover { hovering in
                isHoveringLocal = hovering
            }
            .wellnessHoverRestExit(
                isHovered: isHovered,
                canExitOnHoverEnd: !forPreview && !showsCheckOff && !managesAutoDismissExternally,
                isResting: $isResting,
                onExit: triggerExit
            )

            if !forPreview {
                let displayText = ergonomicCue ?? message
                if let displayText, !displayText.isEmpty {
                    WellnessOrbCaptionChip(
                        text: displayText,
                        textOpacity: 0.94,
                        horizontalPadding: 14,
                        verticalPadding: 6,
                        isTextShown: showInner && !wasCheckedOff,
                        isChipVisible: showOrb && !wasCheckedOff,
                        isOffsetRevealed: showInner,
                        maxWidth: 340,
                        alignment: .center
                    )
                }
            }
        }
        .padding(forPreview ? 8 : 60 * scale)
        .wellnessChoreographyLifecycle(
            config: WellnessChoreographyLifecycleConfig(
                forPreview: forPreview,
                isPlaying: isPlaying,
                pauseAnimations: pauseAnimations,
                sound: sound,
                playsAudio: playsAudio,
                soundVolume: soundVolume,
                managesAutoDismissExternally: managesAutoDismissExternally,
                reduceMotionFallbackSeconds: showsCheckOff ? nil : 3.0,
                exitRequested: exitRequested
            ),
            sequenceTask: $sequenceTask,
            onReset: {
                wasCheckedOff = false
                isExiting = false
            },
            onApplyReduceMotionState: {
                showOrb = true
                showInner = true
                horizonProgress = 1.0
                figureLift = 1.0
                cadenceIndex = 2
            },
            onApplyStaticPreviewRest: applyStaticPreviewRest,
            onRunChoreographyLoop: runChoreographyLoop,
            onReduceMotionFallbackFinish: {
                onFinished?()
            },
            onExternalExitRequested: triggerExit
        )
    }

    private func handleCheckOff() {
        guard !wasCheckedOff, !isExiting else { return }
        isExiting = true
        sequenceTask?.cancel()
        sequenceTask = nil
        withAnimation(effectiveReduceMotion ? .easeOut(duration: 0.2) : MotionTokens.customTicked) {
            wasCheckedOff = true
        }
        if playsAudio {
            SoundEngine.shared.playCue(.reminderTicked, volume: soundVolume, respectsSyncDelay: false)
        }
        if !forPreview {
            AccessibilityAnnouncer.shared.announce(
                WellnessAnnouncementFormatter.standUpCheckedOffAnnouncement(),
                priority: .high
            )
        }
        onCheckOff?()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 750_000_000)
            await performExit()
            onFinished?()
        }
    }

    private func applyStaticPreviewRest() {
        showOrb = true
        showInner = true
        horizonProgress = 0.85
        figureLift = 0.85
        cadenceIndex = 1
        isResting = false
    }

    private func runChoreographyLoop() async {
        repeat {
            showOrb = false
            showInner = false
            horizonProgress = 0.0
            figureLift = 0.0
            cadenceIndex = 0
            isResting = false

            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled else { return }

            // t = 0.01s: orb enters
            withAnimation(MotionTokens.blinkPostureCapsuleEnter) {
                showOrb = true
            }

            // t = 0.214s: chromatic dispersion ripple
            try? await Task.sleep(nanoseconds: UInt64(MotionTokens.t75Response05 * 1_000_000_000))
            guard !Task.isCancelled else { return }
            rippleTrigger &+= 1

            // t = 0.35s: figure & horizon appear ("Inhale")
            try? await Task.sleep(nanoseconds: UInt64(max(0.0, 0.35 - MotionTokens.t75Response05) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkPostureInnerOvershoot) {
                showInner = true
                horizonProgress = 0.35
                figureLift = 0.3
            }

            // t = 0.80s: rising warm horizon lift ("Stand") + harmonic audio resonance
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.postureExtension) {
                horizonProgress = 0.82
                figureLift = 0.85
                cadenceIndex = 1
            }
            if playsAudio && !forPreview && sound != .none {
                SoundEngine.shared.play(sound, volume: soundVolume, isWellnessCue: true, syncDelay: 0.0)
            }

            // t = 1.60s: full zenith arc ("Stretch")
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.postureSettle) {
                horizonProgress = 1.0
                figureLift = 1.0
                cadenceIndex = 2
            }

            // t = 2.95s: hold / check-off / exit gate
            try? await Task.sleep(nanoseconds: 1_350_000_000)
            guard !Task.isCancelled else { return }

            if !forPreview && (managesAutoDismissExternally || isHovered || showsCheckOff) {
                isResting = true
                return
            }

            await performExit()
            guard !Task.isCancelled else { return }

            if !forPreview {
                onFinished?()
                return
            }

            try? await Task.sleep(nanoseconds: 1_100_000_000)
        } while forPreview && effectivePlaying && !Task.isCancelled
    }

    private func triggerExit() {
        guard !isExiting else { return }
        isExiting = true
        sequenceTask?.cancel()
        sequenceTask = nil
        Task { @MainActor in
            await performExit()
            if !forPreview {
                onFinished?()
            }
        }
    }

    private func performExit() async {
        await WellnessOrbExitHelper.performOrbExit(
            reduceMotion: effectiveReduceMotion,
            hideInner: { showInner = false },
            hideOuter: { showOrb = false }
        )
    }
}

/// Rising horizon arc with solar bead glowing along the upper curve.
private struct RisingHorizonArcView: View {
    let progress: CGFloat

    var body: some View {
        let clamped = max(0.0, min(1.0, progress))
        ZStack {
            // Subtle full track arc (upper hemisphere)
            Circle()
                .trim(from: 0.55, to: 0.95)
                .stroke(
                    DesignTokens.overlayRingTrack,
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )

            // Active rising warm horizon arc
            Circle()
                .trim(from: 0.55, to: 0.55 + 0.40 * clamped)
                .stroke(
                    LinearGradient(
                        colors: [DesignTokens.overlayAmber, DesignTokens.overlayMint],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                )
                .shadow(color: DesignTokens.accentWarmAmber.opacity(0.55), radius: 6)

            // Sun node riding the tip of the arc
            GeometryReader { geo in
                let r = min(geo.size.width, geo.size.height) * 0.5
                let angle = (0.55 + 0.40 * clamped) * 2.0 * .pi
                let cx = geo.size.width * 0.5 + cos(angle) * r
                let cy = geo.size.height * 0.5 + sin(angle) * r
                Circle()
                    .fill(Color.white)
                    .frame(width: 7, height: 7)
                    .shadow(color: DesignTokens.accentWarmAmber.opacity(0.9), radius: 5)
                    .position(x: cx, y: cy)
                    .opacity(clamped > 0.04 ? 1.0 : 0.0)
            }
        }
    }
}
