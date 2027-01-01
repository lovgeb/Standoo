import AppKit
import StandooCore
import SwiftUI

/// Exact LookAway v2.5.2 Custom Reminder Fold / Unfold / Hold-Orb choreography (REA doc 04):
/// - Quadratic unfolding (`u = 0.4p + 0.6p^2`) with `softmin_8` height saturation
/// - 5 geometry modifiers: `SoftOpeningMask`, `GradientFace`, `CompanionPlacement`, `SymbolFold`, `FoldedOpening`
/// - Solver-anchored timings: `t99_5 = 0.709525s`, `t95 = 0.453006s`, hold window `2.999525s`, audio at `0.545s`
/// - Hold `2.2s` breathing orb with hover lift (`-5pt`), check-off checkmark (`34pt` macOS 26+ / `30pt` <26),
///   expand-back click behavior, and `-72pt` vertical exit slide.
struct CustomReminderFoldView: View {
    var title: String
    var message: String = ""
    var symbolName: String = "drop.fill"
    var staysUntilCheckedOff: Bool = true
    var forPreview: Bool = false
    var isPlaying: Bool = true
    var scale: CGFloat = 1.0
    var compactSize: CGFloat = 660.0 / 7.0
    var parkSpacing: CGFloat = 12.0
    var parkedSlot: Double = 0.0
    var isSteppedAside: Bool = false
    var isHoveringExternal: Bool = false
    var playsAudio: Bool = true
    var soundVolume: Double = 0.65
    var autoDismissEnabled: Bool = true
    var displayDurationSeconds: Int = 6
    var hold: ReminderHold?
    var heroNamespace: Namespace.ID?
    var heroID: String?
    var onCheckOff: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onCapsuleWidth: ((CGFloat) -> Void)?

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @ObservedObject private var scaleStore = AppTypographyScale.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.previewAnimationActive) private var previewActive
    @Environment(\.appTextScale) private var envTextScale
    @AccessibilityFocusState private var isAccessibilityFocused: Bool

    @State private var unfoldProgress: CGFloat = 0.0
    @State private var compactness: CGFloat = 0.0
    @State private var showText: Bool = false
    @State private var isMinimized: Bool = false
    @State private var isTicked: Bool = false
    @State private var highlightSweep: CGFloat = -0.35
    @State private var hoverOffset: CGFloat = 0.0
    @State private var exitOffset: CGFloat = 0.0
    @State private var breathingScale: CGFloat = 1.0
    @State private var rippleTrigger: Int = 0
    @State private var isHoveringLocal: Bool = false
    @State private var measuredWidth: CGFloat = 320.0
    @State private var sequenceTask: Task<Void, Never>?
    @State private var dismissTimer = PausableDismissTimer()

    /// LookAway reading-speed dynamic hold duration (`capsuleWidth / 66.0 pt/s`).
    static func dynamicHoldDuration(forWidth width: CGFloat) -> TimeInterval {
        max(2.2, min(6.5, Double(width) / 66.0))
    }

    private var effectivePlaying: Bool {
        if forPreview {
            return isPlaying && previewActive
        }
        return isPlaying
    }

    private var isHovered: Bool {
        isHoveringExternal || isHoveringLocal
    }

    private var effectiveTextScale: CGFloat {
        max(1.0, min(2.0, envTextScale ?? scaleStore.textScale))
    }

    private var titlePointSize: CGFloat {
        max(11.0, 13.5 * scale * effectiveTextScale)
    }

    private var messagePointSize: CGFloat {
        max(11.0, 11.0 * scale * effectiveTextScale)
    }

    private var maxAllowedBannerWidth: CGFloat {
        let screenWidth = NSScreen.main?.visibleFrame.width ?? 1440.0
        let scaleAllowance = max(1.0, effectiveTextScale * 0.85)
        return max(280.0 * scale, min(620.0 * scaleAllowance, screenWidth * 0.85))
    }

    private var estimatedTitleWidth: CGFloat {
        let text = title.isEmpty ? "Wellness Reminder" : title
        return (text as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: titlePointSize, weight: .semibold)
        ]).width
    }

    private var estimatedMessageWidth: CGFloat {
        guard !message.isEmpty else { return 0 }
        return (message as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: messagePointSize, weight: .regular)
        ]).width
    }

    private var textAreaMaxWidth: CGFloat {
        let chromeWidth = (36.0 + 12.0 + 32.0 + (staysUntilCheckedOff ? 36.0 : 0.0)) * scale
        return max(120.0 * scale, maxAllowedBannerWidth - chromeWidth)
    }

    private var needsTwoLineMessage: Bool {
        !message.isEmpty && estimatedMessageWidth > textAreaMaxWidth * 0.96
    }

    private var targetBannerWidth: CGFloat {
        let chromeWidth = (36.0 + 12.0 + 32.0 + (staysUntilCheckedOff ? 40.0 : 0.0)) * scale
        let singleLineContent = max(estimatedTitleWidth, estimatedMessageWidth)
        let preferred = singleLineContent + chromeWidth + 16.0 * scale
        return min(maxAllowedBannerWidth, max(280.0 * scale, preferred))
    }

    private var targetBannerHeight: CGFloat {
        let titleFont = NSFont.systemFont(ofSize: titlePointSize, weight: .semibold)
        let messageFont = NSFont.systemFont(ofSize: messagePointSize, weight: .regular)
        let titleLineHeight = ceil(titleFont.ascender - titleFont.descender + titleFont.leading)
        let messageLineHeight = ceil(messageFont.ascender - messageFont.descender + messageFont.leading)
        let verticalPadding = max(24.0, 28.0 * scale)
        if message.isEmpty {
            return max(62.0 * scale, titleLineHeight + verticalPadding + 10.0)
        }
        let messageLines: CGFloat = needsTwoLineMessage ? 2.0 : 1.0
        let contentHeight = titleLineHeight + 4.0 + (messageLineHeight * messageLines) + verticalPadding + 8.0
        let baseline = (needsTwoLineMessage ? 92.0 : 76.0) * scale
        return max(baseline, contentHeight)
    }

    private var currentFoldedSize: CGSize {
        let unfolded = MomentOrchestratorHelpers.unfoldCapsuleSize(
            width: targetBannerWidth,
            height: targetBannerHeight,
            progress: unfoldProgress
        )
        let orbD = min(compactSize * scale * 0.62, targetBannerHeight)
        let c = max(0.0, min(1.0, compactness))
        let w = max(12.0, unfolded.width * (1.0 - c) + orbD * c)
        let h = max(12.0, unfolded.height * (1.0 - c) + orbD * c)
        return CGSize(width: w, height: h)
    }

    private var parkOffsetX: CGFloat {
        CGFloat(parkedSlot) * (compactSize * scale * 0.65 + parkSpacing)
    }

    var body: some View {
        let size = currentFoldedSize
        let faceScale = max(0.0001, 0.55 + 0.45 * (1.0 - compactness))
        let companionYOffset = -4.0 * (size.height / max(1.0, targetBannerHeight)) * compactness
        let checkmarkSize: CGFloat = OpticalCapabilities.supportsNativeLiquidGlass ? 34.0 : 30.0
        let morphCorner = min(size.width, size.height) * 0.5

        ZStack {
            // SoftOpeningMask + Optical Glass capsule
            GlassOrbView(
                size: size,
                cornerRadius: morphCorner,
                wobbles: !a11y.isReduceMotionEnabled && isMinimized && !isTicked,
                isExpanded: !isMinimized,
                isInteractive: true,
                topGlowColor: isTicked ? DesignTokens.accentMint : DesignTokens.accentOrchid,
                bottomGlowColor: isTicked ? DesignTokens.accentTeal : DesignTokens.accentWarmAmber,
                showAmbientLight: unfoldProgress > 0.05,
                rippleTrigger: rippleTrigger,
                onTap: handlePrimaryTap
            ) {
                ZStack {
                    // GradientFace scale-compensated dark backing (darkened to preserve ≥4.5:1 AA contrast over warm lower aura)
                    RoundedRectangle(cornerRadius: morphCorner, style: .continuous)
                        .fill(Color.black.opacity(colorScheme == .dark ? 0.34 : 0.78))
                        .padding(2)
                        .scaleEffect(faceScale)
                        .opacity(unfoldProgress > 0.02 ? 1.0 : 0.0)

                    // Highlight sweep on check-off (`easeOut(0.36, delay: 0.12)`)
                    if isTicked {
                        LinearGradient(
                            colors: [
                                .clear,
                                DesignTokens.accentMint.opacity(0.45),
                                .clear
                            ],
                            startPoint: UnitPoint(x: highlightSweep - 0.25, y: 0.0),
                            endPoint: UnitPoint(x: highlightSweep + 0.25, y: 1.0)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: morphCorner, style: .continuous))
                        .allowsHitTesting(false)
                    }

                    if isTicked {
                        Image(systemName: "checkmark")
                            .scaledFont(size: checkmarkSize * min(1.0, scale), weight: .bold, design: .rounded)
                            .foregroundStyle(DesignTokens.accentMint)
                            .accessibilityHidden(true)
                            .transition(.scale.combined(with: .opacity))
                    } else if isMinimized {
                        // Docked breathing Hold orb
                        Image(systemName: symbolName)
                            .scaledFont(size: 20 * min(1.0, scale), weight: .semibold)
                            .foregroundStyle(DesignTokens.accentMint)
                            .offset(y: companionYOffset)
                            .scaleEffect(breathingScale)
                            .transition(.opacity.combined(with: .scale(scale: 0.75)))
                    } else {
                        // Expanded banner content
                        HStack(spacing: 12 * scale) {
                            // SymbolFold
                            ZStack {
                                Circle()
                                    .fill(DesignTokens.accentTeal.opacity(0.24))
                                    .frame(width: 36 * scale, height: 36 * scale)
                                Image(systemName: symbolName)
                                    .scaledFont(size: 16 * scale, weight: .semibold)
                                    .foregroundStyle(DesignTokens.accentMint)
                            }
                            .scaleEffect(max(0.0001, faceScale))

                            // StaggerTextEffect title & secondary subtitle
                            VStack(alignment: .leading, spacing: 2) {
                                StaggerTextEffect(
                                    text: title.isEmpty ? "Wellness Reminder" : title,
                                    font: DesignTokens.Typography.scaledFont(
                                        size: 13.5 * scale,
                                        weight: .semibold,
                                        design: .rounded,
                                        textScale: effectiveTextScale,
                                        floor: 11.0
                                    ),
                                    color: .white,
                                    isShown: showText
                                )
                                if !message.isEmpty {
                                    Text(message)
                                        .font(
                                            DesignTokens.Typography.scaledFont(
                                                size: 11.0 * scale,
                                                weight: .regular,
                                                design: .default,
                                                textScale: effectiveTextScale,
                                                floor: 11.0
                                            )
                                        )
                                        .foregroundStyle(Color.white.opacity(0.88))
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .opacity(showText ? 1.0 : 0.0)
                                        .offset(y: showText ? 0 : 4)
                                        .animation(
                                            a11y.isReduceMotionEnabled ? .easeOut(duration: 0.2) : MotionTokens.customSecondaryEaseOut,
                                            value: showText
                                        )
                                }
                            }

                            Spacer(minLength: 4)

                            if staysUntilCheckedOff && compactness < 0.35 {
                                AccessibleIconButton(
                                    accessibilityLabel: "Check off reminder",
                                    help: "Check off reminder",
                                    minHitTarget: 24,
                                    action: triggerCheckOff
                                ) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .scaledFont(size: 20 * scale, weight: .semibold)
                                        .foregroundStyle(DesignTokens.accentMint)
                                }
                                .buttonStyle(PressShrinkButtonStyle())
                                .opacity(showText ? 1.0 : 0.0)
                            }
                        }
                        .padding(.horizontal, 16 * scale)
                        .frame(width: targetBannerWidth, height: targetBannerHeight)
                        .opacity(max(0.0, 1.0 - compactness * 1.8))
                        .mask(
                            // SoftOpeningMask edge softening (`w - 4*fade`, `h - 4*fade`)
                            RoundedRectangle(cornerRadius: morphCorner, style: .continuous)
                                .frame(
                                    width: max(8, size.width - 4 * (1.0 - unfoldProgress)),
                                    height: max(8, size.height - 4 * (1.0 - unfoldProgress))
                                )
                        )
                    }
                }
            }
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            measuredWidth = geo.size.width
                            onCapsuleWidth?(geo.size.width)
                        }
                        .onChange(of: geo.size.width) { _, newW in
                            measuredWidth = newW
                            onCapsuleWidth?(newW)
                        }
                }
            )
            .shadow(
                color: .black.opacity(colorScheme == .dark ? 0.40 : 0.15),
                radius: 8,
                x: 0,
                y: 2
            )
            .optionalMatchedGeometry(id: heroID, in: heroNamespace, enabled: !a11y.isReduceMotionEnabled)
        }
        .offset(x: isMinimized ? parkOffsetX : 0, y: exitOffset + hoverOffset + (isSteppedAside ? 18 : 0))
        .opacity(isSteppedAside ? 0.72 : 1.0)
        .scaleEffect(isSteppedAside ? 0.92 : 1.0)
        .animation(
            a11y.isReduceMotionEnabled ? MotionTokens.reduceMotionDock : MotionTokens.customCompactHover,
            value: isSteppedAside
        )
        .accessibilityFocused($isAccessibilityFocused)
        .onHover { hovering in
            isHoveringLocal = hovering
            hold?.setPointerOver(hovering)
            syncTimerPauseState()
            withAnimation(
                a11y.isReduceMotionEnabled ? .easeOut(duration: 0.18) : MotionTokens.customCompactHover
            ) {
                hoverOffset = hovering ? -5.0 : 0.0
            }
        }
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
        .onChange(of: isAccessibilityFocused) { _, focused in
            hold?.setFocused(focused)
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

    private func handlePrimaryTap() {
        if isTicked { return }
        if isMinimized {
            expandFromOrb()
        } else if staysUntilCheckedOff {
            triggerCheckOff()
        } else {
            triggerExit()
        }
    }

    private func expandFromOrb() {
        if playsAudio {
            SoundEngine.shared.playCue(.holdOrbTap, volume: soundVolume, respectsSyncDelay: false)
        }
        hold?.isMinimized = false
        withAnimation(a11y.isReduceMotionEnabled ? MotionTokens.reduceMotionContainer : MotionTokens.customOpen) {
            isMinimized = false
            compactness = 0.0
            breathingScale = 1.0
        }
        withAnimation(a11y.isReduceMotionEnabled ? .easeOut(duration: 0.15) : MotionTokens.customSecondaryEaseOut) {
            showText = true
        }
    }

    private func foldIntoHoldOrb() {
        if playsAudio && !forPreview {
            SoundEngine.shared.playCue(.customFold, volume: soundVolume, respectsSyncDelay: false)
        }
        hold?.isMinimized = true
        withAnimation(a11y.isReduceMotionEnabled ? .easeOut(duration: 0.15) : .easeIn(duration: 0.12)) {
            showText = false
        }
        withAnimation(
            a11y.isReduceMotionEnabled ? MotionTokens.reduceMotionDock : MotionTokens.customCompactHover
        ) {
            compactness = 1.0
            isMinimized = true
        }

        // Exact LookAway Reduce Motion branch: skip infinite 2.2s breathing loop!
        if a11y.isReduceMotionEnabled {
            withAnimation(MotionTokens.reduceMotionHold) {
                breathingScale = 1.0
            }
        } else {
            withAnimation(MotionTokens.customHoldBreathingLoop) {
                breathingScale = 1.08
            }
        }
    }

    private func triggerCheckOff() {
        guard !isTicked else { return }
        sequenceTask?.cancel()
        dismissTimer.cancel()
        if playsAudio {
            SoundEngine.shared.playCue(.reminderTicked, volume: soundVolume, respectsSyncDelay: false)
        }
        withAnimation(a11y.isReduceMotionEnabled ? .easeOut(duration: 0.18) : MotionTokens.customTicked) {
            isTicked = true
            showText = false
            compactness = 0.65
        }
        withAnimation(MotionTokens.customReleaseHighlight) {
            highlightSweep = 1.35
        }
        hold?.release(ticked: true)
        onCheckOff?()

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 720_000_000)
            await performExit()
            if forPreview {
                startIfNeeded()
            } else {
                onDismiss?()
            }
        }
    }

    private func triggerExit() {
        sequenceTask?.cancel()
        dismissTimer.cancel()
        Task { @MainActor in
            await performExit()
            onDismiss?()
        }
    }

    private func performExit() async {
        withAnimation(
            a11y.isReduceMotionEnabled
                ? .easeInOut(duration: 0.25)
                : MotionTokens.customExitSymmetricCurve(duration: 0.5)
        ) {
            exitOffset = -72.0
            unfoldProgress = 0.0
            showText = false
        }
        try? await Task.sleep(nanoseconds: 520_000_000)
    }

    private func applyStaticPreviewRest() {
        unfoldProgress = 1.0
        compactness = 0.0
        showText = true
        isMinimized = false
        isTicked = false
        exitOffset = 0.0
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

    private func scheduleBannerDismissOrFold(duration: TimeInterval) {
        dismissTimer.cancel()
        guard !forPreview else { return }
        if staysUntilCheckedOff {
            dismissTimer.start(duration: max(0.5, duration)) {
                foldIntoHoldOrb()
            }
            syncTimerPauseState()
        } else if autoDismissEnabled {
            dismissTimer.start(duration: max(0.5, duration)) {
                triggerExit()
            }
            syncTimerPauseState()
        }
    }

    private func startIfNeeded() {
        sequenceTask?.cancel()
        dismissTimer.cancel()
        isTicked = false
        highlightSweep = -0.35
        exitOffset = 0.0
        breathingScale = 1.0

        if a11y.isReduceMotionEnabled {
            unfoldProgress = 1.0
            compactness = 0.0
            showText = true
            isMinimized = false
            if playsAudio && !forPreview {
                SoundEngine.shared.playCue(.customUnfold, volume: soundVolume, respectsSyncDelay: false)
            }
            if !staysUntilCheckedOff && !forPreview {
                scheduleBannerDismissOrFold(duration: TimeInterval(max(1, displayDurationSeconds)))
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

    private func runChoreographyLoop() async {
        repeat {
            unfoldProgress = 0.0
            compactness = 0.0
            showText = false
            isMinimized = false
            isTicked = false
            exitOffset = 0.0
            breathingScale = 1.0

            // Pre-ease-in (0.09s)
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled else { return }

            // Solver-anchored unfold (`t99_5 = 0.709525s` with `timingCurve(0.42, 0.0, 1.0, 1.0)`)
            withAnimation(MotionTokens.customHoldCurveFastIn) {
                unfoldProgress = 1.0
            }
            rippleTrigger &+= 1

            // Secondary copy reveal (`easeOut(0.27, delay: 0.09)`)
            withAnimation(MotionTokens.customSecondaryEaseOut) {
                showText = true
            }

            // Phase-locked sound cue at `0.545s`
            try? await Task.sleep(nanoseconds: UInt64(MomentTimingConstants.customSoundDelay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if playsAudio && !forPreview {
                SoundEngine.shared.playCue(.customUnfold, volume: soundVolume, respectsSyncDelay: false)
            }

            // Wait out remainder of total hold anchor (`2.999525s` = `t99_5 + 2.29`)
            if !forPreview {
                let remainingHold: TimeInterval
                if staysUntilCheckedOff {
                    remainingHold = max(1.4, MomentTimingConstants.customTotalHoldAnchor - MomentTimingConstants.customSoundDelay)
                } else {
                    remainingHold = max(1.4, TimeInterval(displayDurationSeconds) - MomentTimingConstants.customSoundDelay)
                }
                scheduleBannerDismissOrFold(duration: remainingHold)
                return
            }

            let previewHold = max(1.2, Self.dynamicHoldDuration(forWidth: measuredWidth) - MomentTimingConstants.customSoundDelay)
            try? await Task.sleep(nanoseconds: UInt64(previewHold * 1_000_000_000))
            guard !Task.isCancelled else { return }

            if staysUntilCheckedOff {
                foldIntoHoldOrb()
                // In preview mode, show breathing orb for 2.2s then cycle cleanly
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                guard !Task.isCancelled else { return }
                expandFromOrb()
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled else { return }
                await performExit()
            } else {
                await performExit()
                guard !Task.isCancelled else { return }
            }

            try? await Task.sleep(nanoseconds: 600_000_000)
        } while forPreview && effectivePlaying && !Task.isCancelled
    }
}

private extension View {
    @ViewBuilder
    func optionalMatchedGeometry(
        id: String?,
        in namespace: Namespace.ID?,
        enabled: Bool
    ) -> some View {
        if enabled, let id, let namespace {
            self.matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}
