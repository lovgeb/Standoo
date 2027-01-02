import StandooCore
import SwiftUI

/// Standoo's signature Ergonomic Stand-Up choreography (surpassing LookAway):
/// - Luminous `136 × 136 pt` optical glass orb with warm sunrise amber -> mint aura
/// - Rising horizon arc with solar node climbing smoothly as cadence advances
/// - Subtle 3-phase ergonomic cadence cue (`Inhale` · `Stand` · `Stretch`)
/// - Optional interactive glass orb check-off (`checkmark`) with crystalline chime
/// - Harmonic Fmaj9 audio resonance phase-locked at `t = 0.80s`.
struct StandUpChoreographyView: View {
    var config: WellnessChoreographyConfiguration = WellnessChoreographyConfiguration(sound: .softChime)
    var message: String?
    var ergonomicCue: String?
    var showsCheckOff: Bool = false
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
        config.effectivePlaying(previewActive: previewActive)
    }

    private var effectiveReduceMotion: Bool {
        config.effectiveReduceMotion(motionPolicy: motionPolicy)
    }

    private var isHovered: Bool {
        config.isHovered(local: isHoveringLocal)
    }

    var body: some View {
        let baseSize: CGFloat = 136
        let accessibilityValue = ergonomicCue ?? message ?? "Stand tall and stretch."

        VStack(spacing: 18 * config.scale) {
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
                onTap: showsCheckOff ? handleCheckOff : (config.forPreview ? nil : { triggerExit() }),
                accessibilityLabel: "Stand up reminder",
                accessibilityValue: accessibilityValue,
                accessibilityHint: showsCheckOff
                    ? "Activate to mark stand-up reminder as completed."
                    : "Activate to dismiss reminder.",
                isAccessibilityHidden: config.forPreview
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
            .scaleEffect(config.scale)
            .reportWellnessInteractiveBounds(id: config.interactiveBoundsID)
            .onHover { hovering in
                isHoveringLocal = hovering
            }
            .wellnessHoverRestExit(
                isHovered: isHovered,
                canExitOnHoverEnd: !config.forPreview && !showsCheckOff && !config.managesAutoDismissExternally,
                isResting: $isResting,
                onExit: triggerExit
            )

            if !config.forPreview {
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
        .padding(config.forPreview ? 8 : 60 * config.scale)
        .wellnessChoreographyLifecycle(
            config: WellnessChoreographyLifecycleConfig(
                choreography: config,
                reduceMotionFallbackSeconds: showsCheckOff ? nil : 3.0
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
        if config.playsAudio {
            SoundEngine.shared.playCue(.reminderTicked, volume: config.soundVolume, respectsSyncDelay: false)
        }
        if !config.forPreview {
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

            let entered = await WellnessOrbEntranceHelper.performEntrance(
                initialSettleNanoseconds: 100_000_000,
                capsuleDelayNanoseconds: 0,
                rippleDelaySeconds: MotionTokens.t75Response05,
                showOuter: { showOrb = true },
                onRipple: { rippleTrigger &+= 1 },
                showInner: {
                    showInner = true
                    horizonProgress = 0.35
                    figureLift = 0.3
                }
            )
            guard entered else { return }

            // t = 0.80s: rising warm horizon lift ("Stand") + harmonic audio resonance
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.postureExtension) {
                horizonProgress = 0.82
                figureLift = 0.85
                cadenceIndex = 1
            }
            if config.playsAudio && !config.forPreview && config.sound != .none {
                SoundEngine.shared.play(config.sound, volume: config.soundVolume, isWellnessCue: true, syncDelay: 0.0)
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

            if WellnessOrbEntranceHelper.shouldRestAfterHold(
                config: config,
                isHovered: isHovered,
                holdsForCheckOff: showsCheckOff
            ) {
                isResting = true
                return
            }

            await performExit()
            guard !Task.isCancelled else { return }

            if !config.forPreview {
                onFinished?()
                return
            }

            try? await Task.sleep(nanoseconds: 1_100_000_000)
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
