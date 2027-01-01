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
    var scale: CGFloat = 1.0
    var message: String?
    var ergonomicCue: String?
    var showsCheckOff: Bool = false
    var isHoveringExternal: Bool = false
    var playsAudio: Bool = true
    var soundVolume: Double = 0.65
    var autoDismissEnabled: Bool = true
    var displayDurationSeconds: Int = 6
    var onCheckOff: (() -> Void)?
    var onFinished: (() -> Void)?

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.previewAnimationActive) private var previewActive
    @AccessibilityFocusState private var isAccessibilityFocused: Bool

    @State private var showOrb: Bool = false
    @State private var showInner: Bool = false
    @State private var horizonProgress: CGFloat = 0.0
    @State private var figureLift: CGFloat = 0.0
    @State private var cadenceIndex: Int = 0
    @State private var wasCheckedOff: Bool = false
    @State private var rippleTrigger: Int = 0
    @State private var isHoveringLocal: Bool = false
    @State private var sequenceTask: Task<Void, Never>?
    @State private var dismissTimer = PausableDismissTimer()

    private let cadencePhases = ["Inhale", "Stand", "Stretch"]

    private var effectivePlaying: Bool {
        if forPreview {
            return isPlaying && previewActive
        }
        return isPlaying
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
                wobbles: !a11y.isReduceMotionEnabled && showOrb,
                isExpanded: showOrb,
                isInteractive: true,
                topGlowColor: DesignTokens.accentWarmAmber,
                bottomGlowColor: DesignTokens.accentMint,
                showAmbientLight: showOrb,
                rippleTrigger: rippleTrigger,
                onTap: showsCheckOff ? handleCheckOff : ((!forPreview && !autoDismissEnabled) ? triggerExit : nil)
            ) {
                ZStack {
                    // Subtle sunrise horizon fill
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    DesignTokens.accentWarmAmber.opacity(0.24 * Double(horizonProgress)),
                                    DesignTokens.accentMint.opacity(0.14 * Double(horizonProgress)),
                                    Color.black.opacity(colorScheme == .dark ? 0.22 : 0.72)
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
                            .scaledFont(size: OpticalCapabilities.supportsNativeLiquidGlass ? 38 : 34, weight: .bold, design: .rounded)
                            .foregroundStyle(DesignTokens.accentMint)
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        ZStack {
                            // Rising warm horizon arc
                            RisingHorizonArcView(progress: horizonProgress)
                                .frame(width: 92, height: 92)

                            // Uplifting ergonomic figure rising from seated to standing
                            VStack(spacing: 4) {
                                Image(systemName: "figure.stand")
                                    .scaledFont(size: 32, weight: .semibold)
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [Color.white, DesignTokens.accentMint],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .offset(y: (1.0 - figureLift) * 10.0)
                                    .scaleEffect(0.86 + figureLift * 0.14)

                                // Cadence pill text with high-contrast legibility over bright mint orb
                                Text(cadencePhases[min(cadenceIndex, cadencePhases.count - 1)])
                                    .scaledFont(size: 11, weight: .bold, design: .rounded)
                                    .tracking(0.8)
                                    .textCase(.uppercase)
                                    .foregroundStyle(Color.white.opacity(0.96))
                                    .shadow(color: Color.black.opacity(0.45), radius: 4, x: 0, y: 1)
                                    .contentTransition(.opacity)
                            }
                            .offset(y: -2)
                        }
                        .scaleEffect(showInner ? 1.0 : 0.0001)
                        .opacity(showInner ? 1.0 : 0.0)
                    }
                }
            }
            .scaleEffect(showOrb ? 1.0 : 0.0001)
            .shadow(
                color: .black.opacity(showOrb ? 0.28 : 0.0),
                radius: 30,
                x: 0,
                y: 12
            )
            .frame(width: baseSize, height: baseSize)
            .scaleEffect(scale)
            .onHover { hovering in
                isHoveringLocal = hovering
                syncTimerPauseState()
            }

            if !forPreview {
                let displayText = ergonomicCue ?? message
                if let displayText, !displayText.isEmpty {
                    StaggerTextEffect(
                        text: displayText,
                        font: DesignTokens.Typography.caption,
                        color: Color.white.opacity(0.94),
                        isShown: showInner && !wasCheckedOff
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .frostedCaptionChip(showsDropShadow: true)
                    .opacity(showOrb && !wasCheckedOff ? 1.0 : 0.0)
                    .offset(y: showInner ? 0 : 6)
                }
            }
        }
        .padding(forPreview ? 8 : 60 * scale)
        .accessibilityFocused($isAccessibilityFocused)
        .onAppear {
            startIfNeeded()
        }
        .onDisappear {
            sequenceTask?.cancel()
            sequenceTask = nil
            dismissTimer.cancel()
        }
        .onChange(of: isHoveringExternal) { _, _ in
            syncTimerPauseState()
        }
        .onChange(of: isAccessibilityFocused) { _, _ in
            syncTimerPauseState()
        }
        .onChange(of: effectivePlaying) { _, active in
            if active {
                startIfNeeded()
            } else {
                sequenceTask?.cancel()
                sequenceTask = nil
                dismissTimer.cancel()
                applyStaticPreviewRest()
            }
        }
        .onChange(of: a11y.isReduceMotionEnabled) { _, _ in
            if effectivePlaying {
                startIfNeeded()
            }
        }
    }

    private func handleCheckOff() {
        guard !wasCheckedOff else { return }
        sequenceTask?.cancel()
        dismissTimer.cancel()
        withAnimation(a11y.isReduceMotionEnabled ? .easeOut(duration: 0.2) : MotionTokens.customTicked) {
            wasCheckedOff = true
        }
        if playsAudio {
            SoundEngine.shared.playCue(.reminderTicked, volume: soundVolume, respectsSyncDelay: false)
        }
        onCheckOff?()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 750_000_000)
            await performExit()
            onFinished?()
        }
    }

    private func startIfNeeded() {
        sequenceTask?.cancel()
        dismissTimer.cancel()
        wasCheckedOff = false
        if a11y.isReduceMotionEnabled {
            showOrb = true
            showInner = true
            horizonProgress = 1.0
            figureLift = 1.0
            cadenceIndex = 2
            if !forPreview {
                if playsAudio {
                    SoundEngine.shared.playCue(.standUp, volume: soundVolume, respectsSyncDelay: false)
                }
                if !showsCheckOff {
                    scheduleAutoDismissIfEnabled(duration: TimeInterval(max(1, displayDurationSeconds)))
                }
            }
            return
        }

        if !effectivePlaying {
            applyStaticPreviewRest()
            return
        }

        sequenceTask = Task { @MainActor in
            await runChoreographyLoop()
        }
    }

    private func applyStaticPreviewRest() {
        showOrb = true
        showInner = true
        horizonProgress = 0.85
        figureLift = 0.85
        cadenceIndex = 1
    }

    private func syncTimerPauseState() {
        if isHovered {
            dismissTimer.pause(reason: "hover")
        } else {
            dismissTimer.resume(reason: "hover")
        }
        if isAccessibilityFocused {
            dismissTimer.pause(reason: "focus")
        } else {
            dismissTimer.resume(reason: "focus")
        }
    }

    private func scheduleAutoDismissIfEnabled(duration: TimeInterval) {
        dismissTimer.cancel()
        guard autoDismissEnabled, !showsCheckOff else { return }
        dismissTimer.start(duration: max(0.5, duration)) {
            triggerExit()
        }
        syncTimerPauseState()
    }

    private func runChoreographyLoop() async {
        repeat {
            showOrb = false
            showInner = false
            horizonProgress = 0.0
            figureLift = 0.0
            cadenceIndex = 0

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
            if playsAudio && !forPreview {
                SoundEngine.shared.playCue(.standUp, volume: soundVolume, respectsSyncDelay: false)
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
            if !forPreview {
                if !showsCheckOff {
                    let remainingHold = max(1.35, TimeInterval(displayDurationSeconds) - 1.60)
                    scheduleAutoDismissIfEnabled(duration: remainingHold)
                }
                return
            }

            try? await Task.sleep(nanoseconds: 1_350_000_000)
            guard !Task.isCancelled else { return }

            await performExit()
            guard !Task.isCancelled else { return }

            try? await Task.sleep(nanoseconds: 1_100_000_000)
        } while forPreview && effectivePlaying && !Task.isCancelled
    }

    private func triggerExit() {
        dismissTimer.cancel()
        Task { @MainActor in
            await performExit()
            if !forPreview {
                onFinished?()
            }
        }
    }

    private func performExit() async {
        withAnimation(MotionTokens.blinkPostureCapsuleEnter) {
            showInner = false
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        guard !Task.isCancelled else { return }
        withAnimation(MotionTokens.blinkPostureCapsuleExit) {
            showOrb = false
        }
        try? await Task.sleep(nanoseconds: 600_000_000)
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
                    Color.white.opacity(0.14),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )

            // Active rising warm horizon arc
            Circle()
                .trim(from: 0.55, to: 0.55 + 0.40 * clamped)
                .stroke(
                    LinearGradient(
                        colors: [DesignTokens.accentWarmAmber, DesignTokens.accentMint],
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
