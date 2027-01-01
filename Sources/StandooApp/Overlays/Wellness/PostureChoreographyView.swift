import StandooCore
import SwiftUI

/// Exact LookAway v2.5.2 Posture choreography (REA doc 03) + subtle spine alignment guide:
/// - `120 × 120 pt` glass capsule (`scaleEffect 0.0001 -> 1.0`)
/// - `1.1x` overshoot arrow pop at `t = 0.35s`
/// - `0.85s` 3-state concurrent vertical lift (`expandCapsule`, `moveArrow`, `openArrow`,
///   stem `0 -> 48 pt`, chevron arms `8 -> 32 pt`, `±40°` hinge at `UnitPoint(0.5, 0.1)`)
/// - `1.15s` settle back + synchronized `.posture` audio cue + Reduce Motion fallback.
struct PostureChoreographyView: View {
    var forPreview: Bool = false
    var isPlaying: Bool = true
    var scale: CGFloat = 1.0
    var message: String?
    var isHoveringExternal: Bool = false
    var playsAudio: Bool = true
    var soundVolume: Double = 0.65
    var onFinished: (() -> Void)?

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @ObservedObject private var motionPolicy = MotionPolicy.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.previewAnimationActive) private var previewActive

    @State private var showCapsule: Bool = false
    @State private var showArrow: Bool = false
    @State private var expandCapsule: Bool = false
    @State private var moveArrow: Bool = false
    @State private var openArrow: Bool = false
    @State private var isResting: Bool = false
    @State private var rippleTrigger: Int = 0
    @State private var isHoveringLocal: Bool = false
    @State private var sequenceTask: Task<Void, Never>?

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
        let baseSize: CGFloat = 120
        let dynamicHeight: CGFloat = expandCapsule ? 142 : baseSize

        VStack(spacing: 18 * scale) {
            ZStack(alignment: moveArrow ? .top : .bottom) {
                GlassOrbView(
                    size: CGSize(width: baseSize, height: dynamicHeight),
                    cornerRadius: 60,
                    wobbles: !a11y.isReduceMotionEnabled && showCapsule,
                    isExpanded: showCapsule,
                    isInteractive: true,
                    topGlowColor: DesignTokens.accentTeal,
                    bottomGlowColor: DesignTokens.accentMint,
                    showAmbientLight: showCapsule,
                    rippleTrigger: rippleTrigger,
                    content: {
                        ZStack {
                        RoundedRectangle(cornerRadius: 58, style: .continuous)
                            .fill(Color.black.opacity(colorScheme == .dark ? 0.15 : 0.72))
                            .padding(2)
                            .opacity(showCapsule ? 1.0 : 0.0)

                        // Subtle spine alignment guide (Standoo ergonomic refinement)
                        SpineAlignmentGuide(isAligned: openArrow)
                            .opacity(showArrow ? (openArrow ? 0.52 : 0.22) : 0.0)

                        // Upward elongating chevron & stem arrow (exact LookAway geometry)
                        PostureLiftArrowView(
                            showArrow: showArrow,
                            openArrow: openArrow
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: moveArrow ? .top : .bottom)
                        .padding(.vertical, 24)
                        .scaleEffect(showArrow ? (expandCapsule ? 1.06 : 1.0) : 0.0001)
                        .opacity(showArrow ? 1.0 : 0.0)
                        .decorativeAccessibilityHidden()
                    }
                    }
                )
                .scaleEffect(showCapsule ? 1.0 : 0.0001)
                .opacity(showCapsule ? 1.0 : 0.0)
                .shadow(
                    color: .black.opacity(showCapsule ? 0.25 : 0.0),
                    radius: 30,
                    x: 0,
                    y: 10
                )
            }
            .frame(width: baseSize, height: 146)
            .scaleEffect(scale)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Posture reminder")
            .accessibilityValue(message ?? "Sit tall and relax your shoulders")
            .onHover { hovering in
                isHoveringLocal = hovering
            }

            if let message, !message.isEmpty, !forPreview {
                StaggerTextEffect(
                    text: message,
                    font: DesignTokens.Typography.caption,
                    color: DesignTokens.frostedChipInk(for: colorScheme),
                    isShown: showArrow
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .frostedCaptionChip(showsDropShadow: true)
                .opacity(showCapsule ? 1.0 : 0.0)
                .offset(y: (motionPolicy.shouldReduceMotion || showArrow) ? 0 : 6)
            }
        }
        .padding(forPreview ? 8 : 60 * scale)
        .onAppear {
            startIfNeeded()
        }
        .onDisappear {
            sequenceTask?.cancel()
            sequenceTask = nil
        }
        .onChange(of: isHovered) { _, hovering in
            if !hovering && isResting {
                isResting = false
                triggerExit()
            }
        }
        .onChange(of: effectivePlaying) { _, active in
            if active {
                startIfNeeded()
            } else if forPreview {
                sequenceTask?.cancel()
                sequenceTask = nil
                applyStaticPreviewRest()
            } else {
                startIfNeeded()
            }
        }
        .onChange(of: motionPolicy.shouldReduceMotion) { _, _ in
            startIfNeeded()
        }
    }

    private func startIfNeeded() {
        sequenceTask?.cancel()
        let playbackMode = WellnessPlaybackMode.resolve(
            forPreview: forPreview,
            shouldReduceMotion: motionPolicy.shouldReduceMotion || !effectivePlaying,
            autoDismissDuration: 2.6
        )

        switch playbackMode {
        case .staticPreviewRest:
            applyStaticPreviewRest()
            return
        case .staticLiveAutoDismiss(let duration):
            showCapsule = true
            showArrow = true
            expandCapsule = false
            moveArrow = true
            openArrow = true
            isResting = false
            if playsAudio {
                SoundEngine.shared.playCue(.posture, volume: soundVolume, respectsSyncDelay: false)
            }
            sequenceTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
                guard !Task.isCancelled else { return }
                if isHovered {
                    isResting = true
                    return
                }
                await performExit()
                guard !Task.isCancelled else { return }
                onFinished?()
            }
            return
        case .animatedLive, .animatedPreview:
            sequenceTask = Task { @MainActor in
                await runChoreographyLoop()
            }
        }
    }

    private func applyStaticPreviewRest() {
        showCapsule = true
        showArrow = true
        expandCapsule = false
        moveArrow = true
        openArrow = true
        isResting = false
    }

    private func runChoreographyLoop() async {
        repeat {
            // Reset
            moveArrow = false
            openArrow = false
            expandCapsule = false
            showArrow = false
            showCapsule = false
            isResting = false

            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }

            // t = 0.01s: capsule expand (spring 0.5, 1.0, 1.0)
            try? await Task.sleep(nanoseconds: 10_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkPostureCapsuleEnter) {
                showCapsule = true
            }

            // t = 0.214s: chromatic dispersion ripple
            try? await Task.sleep(nanoseconds: UInt64(max(0.0, MotionTokens.t75Response05 - 0.01) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            rippleTrigger &+= 1

            // t = 0.35s: arrow 1.1x overshoot pop
            try? await Task.sleep(nanoseconds: UInt64(max(0.0, 0.35 - MotionTokens.t75Response05) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.blinkPostureInnerOvershoot) {
                showArrow = true
            }

            // t = 0.85s: 3-state concurrent vertical lift + synchronized audio cue
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.postureExtension) {
                expandCapsule = true
                moveArrow = true
                openArrow = true
            }
            if playsAudio && !forPreview {
                SoundEngine.shared.playCue(.posture, volume: soundVolume, respectsSyncDelay: false)
            }

            // t = 1.15s: capsule settle back keeping extended posture arrow
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(MotionTokens.postureSettle) {
                expandCapsule = false
            }

            // t = 2.25s: hover / exit check
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard !Task.isCancelled else { return }

            if isHovered && !forPreview {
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
        Task { @MainActor in
            await performExit()
            if !forPreview {
                onFinished?()
            }
        }
    }

    private func performExit() async {
        if motionPolicy.shouldReduceMotion {
            withAnimation(.easeOut(duration: 0.18)) {
                showArrow = false
                showCapsule = false
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
            return
        }
        withAnimation(MotionTokens.blinkPostureCapsuleEnter) {
            showArrow = false
            openArrow = false
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        guard !Task.isCancelled else { return }
        withAnimation(MotionTokens.blinkPostureCapsuleExit) {
            showCapsule = false
        }
        try? await Task.sleep(nanoseconds: 600_000_000)
    }
}

/// Exact LookAway upward stretching arrow (`width: 8`, stem `0->48`, arms `8->32`, `±40°`).
private struct PostureLiftArrowView: View {
    let showArrow: Bool
    let openArrow: Bool

    var body: some View {
        ZStack(alignment: .top) {
            // Central stem (kept visible at rest so the icon always reads as an upward arrow)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.white)
                .frame(width: 8, height: openArrow ? 48 : 30)

            // Left chevron arm (flares from subtle ±28° resting chevron to ±40° on lift)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.white)
                .frame(width: 8, height: showArrow ? (openArrow ? 32 : 22) : 14)
                .rotationEffect(
                    .degrees(openArrow ? 40.0 : 28.0),
                    anchor: UnitPoint(x: 0.5, y: 0.1)
                )

            // Right chevron arm
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.white)
                .frame(width: 8, height: showArrow ? (openArrow ? 32 : 22) : 14)
                .rotationEffect(
                    .degrees(openArrow ? -40.0 : -28.0),
                    anchor: UnitPoint(x: 0.5, y: 0.1)
                )
        }
        .frame(width: 56, height: 56, alignment: .top)
    }
}

/// Delicate spine alignment guideline giving instant visual intuition for upright posture.
private struct SpineAlignmentGuide: View {
    let isAligned: Bool

    var body: some View {
        VStack(spacing: 7) {
            ForEach(0..<4, id: \.self) { index in
                Circle()
                    .fill(index == 0 ? DesignTokens.accentMint : Color.white.opacity(0.6))
                    .frame(width: index == 0 ? 4 : 2.5, height: index == 0 ? 4 : 2.5)
            }
        }
        .offset(y: isAligned ? 0 : 10)
        .scaleEffect(y: isAligned ? 1.0 : 0.72)
        .allowsHitTesting(false)
    }
}
