import AppKit
import Observation
import StandooCore
import SwiftUI

struct BreakOverlayView: View {
    let model: BreakOverlayModel
    let onSkip: () -> Void
    let onEndEarly: () -> Void
    let onPostponeFive: () -> Void
    let onLockScreen: () -> Void

    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared

    @State private var breathePhase: Bool = false
    @State private var controlsVisibility = OverlayControlsVisibilityModel()

    private var settings: AppSettings { model.settings }

    private var accentColor: Color {
        switch model.kind {
        case .standUp: return DesignTokens.accentIndigo
        case .long: return DesignTokens.overlayMint
        case .planned: return DesignTokens.overlayAmber
        case .short, .custom: return DesignTokens.overlayMint
        }
    }

    private var secondaryAccentColor: Color {
        switch model.kind {
        case .standUp: return DesignTokens.accentOrchid
        case .long: return DesignTokens.accentTeal
        case .planned: return DesignTokens.accentWarmAmber
        case .short, .custom: return DesignTokens.accentTeal
        }
    }

    private var guidedCueText: String {
        switch model.kind {
        case .short:
            return "20-20-20 · Look 20 feet away · Soften your gaze & blink gently"
        case .standUp:
            return "Stand tall · Roll shoulders back · Open chest & hydrate"
        case .long:
            return "Step away from the screen · Deep slow breaths · Reset posture"
        case .planned:
            return "Intentional reset · Enjoy this planned step away"
        case .custom:
            return "Pause gently · Let your eyes and mind unwind"
        }
    }

    private var shouldAnimateMotion: Bool {
        !motionPolicy.shouldReduceMotion && !settings.pauseAnimations
    }

    private var coverScrimOpacity: Double {
        (a11y.isIncreaseContrastEnabled || a11y.isReduceTransparencyEnabled)
            ? SemanticColorCatalog.coverScrimHighContrastOpacity
            : SemanticColorCatalog.coverScrimOpacity
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                switch settings.breakScreenStyle {
                case .cover:
                    coverStage(size: geo.size)
                case .splitScreen:
                    splitScreenLayout(size: geo.size)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    if model.isPrimaryScreen {
                        controlsVisibility.revealTemporarily(delay: 3.0, isPreview: model.isPreview)
                    }
                case .ended:
                    break
                }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onAppear {
            if shouldAnimateMotion {
                withAnimation(.easeInOut(duration: 4.0).repeatForever(autoreverses: true)) {
                    breathePhase = true
                }
            }
            if model.isPrimaryScreen {
                controlsVisibility.revealTemporarily(delay: 3.4, isPreview: model.isPreview)
            }
        }
        .onChange(of: shouldAnimateMotion) { _, canAnimate in
            if !canAnimate {
                breathePhase = false
            }
        }
        .onDisappear {
            controlsVisibility.cancelAutoHide()
        }
        .onChange(of: model.sessionID) { _, _ in
            if model.isPrimaryScreen {
                controlsVisibility.resetForNewSession(initialDelay: 3.4, isPreview: model.isPreview)
            } else {
                controlsVisibility.cancelAutoHide()
            }
        }
    }

    // MARK: - Cover Mode Stage

    @ViewBuilder
    private func coverStage(size: CGSize) -> some View {
        ZStack {
            coverBackdrop
                .scaleEffect(shouldAnimateMotion ? (model.isRevealed ? 1.0 : 1.045) : 1.0)
                .animation(
                    MotionTokens.resolved(MotionTokens.curtainReveal, reduceMotion: !shouldAnimateMotion),
                    value: model.isRevealed
                )

            // Layered optical glass veil & calm radial vignette
            RadialGradient(
                colors: [
                    Color.black.opacity(0.42),
                    Color.black.opacity(0.26),
                    Color.black.opacity(0.50)
                ],
                center: .center,
                startRadius: min(size.width, size.height) * 0.08,
                endRadius: max(size.width, size.height) * 0.72
            )
            .allowsHitTesting(false)

            // Localized soft contrast scrim behind center hero stack (keeps bright Aurora peaks calm)
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.black.opacity(0.38),
                            Color.black.opacity(0.18),
                            .clear
                        ],
                        center: .center,
                        startRadius: 24,
                        endRadius: 340
                    )
                )
                .frame(width: min(size.width * 0.78, 860), height: min(size.height * 0.68, 560))
                .allowsHitTesting(false)

            LinearGradient(
                colors: [
                    Color.white.opacity(0.04),
                    Color.clear,
                    Color.black.opacity(0.24)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            overlayContent(isCompact: false)
                .opacity(model.isRevealed ? 1.0 : 0.0)
                .scaleEffect(shouldAnimateMotion ? (model.isRevealed ? 1.0 : 0.96) : 1.0)
                .offset(y: shouldAnimateMotion ? (model.isRevealed ? 0 : 12) : 0)
                .animation(
                    MotionTokens.resolved(MotionTokens.curtainReveal.delay(0.06), reduceMotion: !shouldAnimateMotion),
                    value: model.isRevealed
                )
        }
    }

    @ViewBuilder
    private var coverBackdrop: some View {
        switch settings.coverBackground {
        case .desktopBlur:
            ZStack {
                if a11y.isReduceTransparencyEnabled {
                    Color(red: 0.06, green: 0.08, blue: 0.12)
                } else {
                    VisualEffectBlur(material: .fullScreenUI, blendingMode: .behindWindow, state: .active)
                    Color(red: 0.04, green: 0.08, blue: 0.13)
                        .opacity(min(0.84, max(0.26, 0.34 + settings.blurIntensity * 0.50)))
                }
                RadialGradient(
                    colors: [accentColor.opacity(0.16), .clear],
                    center: .center,
                    startRadius: 20,
                    endRadius: 560
                )
                .scaleEffect(shouldAnimateMotion ? (breathePhase ? 1.12 : 0.92) : 1.0)
            }
        case .wallpaper:
            let wallpaperImage = model.capturedDesktopImage ?? model.wallpaperImage
            ZStack {
                neutralBackdropScrim
                if let wp = wallpaperImage {
                    Image(nsImage: wp)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: CGFloat(14 + settings.blurIntensity * 34))
                        .overlay(DesignTokens.overlayScrimBase.opacity(coverScrimOpacity))
                        .transition(.opacity)
                }
            }
            .animation(shouldAnimateMotion ? .easeInOut(duration: 0.28) : nil, value: wallpaperImage != nil)
        case .animated(let preset):
            AnimatedBackgroundView(preset: preset, isAnimating: shouldAnimateMotion)
        case .customImage:
            ZStack {
                neutralBackdropScrim
                if let img = model.customBackdropImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: CGFloat(settings.blurIntensity * 22))
                        .overlay(DesignTokens.overlayScrimBase.opacity(coverScrimOpacity))
                        .transition(.opacity)
                }
            }
            .animation(shouldAnimateMotion ? .easeInOut(duration: 0.28) : nil, value: model.customBackdropImage != nil)
        }
    }

    @ViewBuilder
    private var neutralBackdropScrim: some View {
        if a11y.isReduceTransparencyEnabled {
            Color(red: 0.06, green: 0.08, blue: 0.12)
        } else {
            ZStack {
                VisualEffectBlur(material: .fullScreenUI, blendingMode: .behindWindow, state: .active)
                DesignTokens.overlayScrimBase.opacity(max(0.68, coverScrimOpacity))
            }
        }
    }

    // MARK: - Split the Screen Stage

    @ViewBuilder
    private func splitScreenLayout(size: CGSize) -> some View {
        let bandHeight = CGFloat(SplitTextureSizing.bandHeight(for: Double(size.height)))
        let halfShift = model.isSplitOpen ? bandHeight * 0.5 : 0
        let splitAnimation: Animation =
            !shouldAnimateMotion
            ? MotionTokens.reduceMotionContainer
            : .spring(response: 0.68, dampingFraction: 0.84, blendDuration: 0.0)

        ZStack {
            // Solid opaque backing fill prevents transparent edge flashes during spring overshoot.
            SplitTextureSurfaceView.baseColor(for: settings.splitTexture)
                .frame(width: size.width, height: size.height)

            // Tactile textured center band revealed as the desktop parts.
            SplitTextureSurfaceView(texture: settings.splitTexture)
                .frame(width: size.width, height: bandHeight)
                .overlay {
                    RadialGradient(
                        colors: [accentColor.opacity(0.08), Color.black.opacity(0.28)],
                        center: .center,
                        startRadius: 40,
                        endRadius: max(size.width, bandHeight) * 0.65
                    )
                    .allowsHitTesting(false)
                }

            // Soft centered radial scrim behind hero text to calm textured lines under white typography
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.black.opacity(0.24),
                            Color.black.opacity(0.12),
                            .clear
                        ],
                        center: .center,
                        startRadius: 20,
                        endRadius: 360
                    )
                )
                .frame(width: min(size.width * 0.72, 820), height: bandHeight * 0.92)
                .allowsHitTesting(false)

            overlayContent(isCompact: true, availableHeight: bandHeight - 20)
                .frame(maxWidth: 820, maxHeight: bandHeight - 20)
                .opacity(model.isSplitOpen ? 1.0 : 0.0)
                .scaleEffect(shouldAnimateMotion ? (model.isSplitOpen ? 1.0 : 0.96) : 1.0)
                .animation(
                    !shouldAnimateMotion
                        ? .easeInOut(duration: 0.2)
                        : .easeOut(duration: 0.36).delay(model.isSplitOpen ? 0.16 : 0.0),
                    value: model.isSplitOpen
                )

            // Top curtain half with beveled light seam & deep bevel shadow
            splitCurtainHalf(size: size, isTop: true)
                .overlay(alignment: .center) {
                    VStack(spacing: 0) {
                        Spacer()
                        splitSeamEdge(isTop: true)
                        Spacer()
                    }
                    .opacity(model.isSplitOpen ? 1.0 : 0.0)
                    .allowsHitTesting(false)
                }
                .offset(y: -halfShift)
                .shadow(color: .black.opacity(model.isSplitOpen ? 0.65 : 0), radius: 28, x: 0, y: 12)
                .allowsHitTesting(false)

            // Bottom curtain half with beveled light seam & deep bevel shadow
            splitCurtainHalf(size: size, isTop: false)
                .overlay(alignment: .center) {
                    VStack(spacing: 0) {
                        Spacer()
                        splitSeamEdge(isTop: false)
                        Spacer()
                    }
                    .opacity(model.isSplitOpen ? 1.0 : 0.0)
                    .allowsHitTesting(false)
                }
                .offset(y: halfShift)
                .shadow(color: .black.opacity(model.isSplitOpen ? 0.65 : 0), radius: 28, x: 0, y: -12)
                .allowsHitTesting(false)
        }
        .animation(splitAnimation, value: model.isSplitOpen)
    }

    private func splitSeamEdge(isTop: Bool) -> some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.06),
                        Color.white.opacity(0.32),
                        accentColor.opacity(0.28),
                        Color.white.opacity(0.32),
                        Color.white.opacity(0.06)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 1.5)
            .offset(y: isTop ? -0.75 : 0.75)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private func splitCurtainHalf(size: CGSize, isTop: Bool) -> some View {
        let halfH = size.height * 0.5
        let baseView = Group {
            if let img = model.capturedDesktopImage {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .overlay(Color.black.opacity(model.isSplitOpen ? 0.14 : 0.0))
            } else if let wp = model.wallpaperImage {
                ZStack {
                    Image(nsImage: wp)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .blur(radius: 18)
                    Color(red: 0.05, green: 0.08, blue: 0.12).opacity(0.42)
                    LinearGradient(
                        colors: isTop
                            ? [Color.white.opacity(0.04), Color.black.opacity(0.22)]
                            : [Color.black.opacity(0.22), Color.white.opacity(0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .frame(width: size.width, height: size.height)
            } else {
                ZStack {
                    LinearGradient(
                        colors: isTop
                            ? [Color(red: 0.09, green: 0.12, blue: 0.17), Color(red: 0.05, green: 0.07, blue: 0.11)]
                            : [Color(red: 0.05, green: 0.07, blue: 0.11), Color(red: 0.09, green: 0.12, blue: 0.17)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    RadialGradient(
                        colors: [accentColor.opacity(0.10), .clear],
                        center: isTop ? .bottom : .top,
                        startRadius: 20,
                        endRadius: size.width * 0.45
                    )
                }
                .frame(width: size.width, height: size.height)
            }
        }

        baseView
            .frame(width: size.width, height: size.height)
            .mask(
                VStack(spacing: 0) {
                    if isTop {
                        Rectangle().frame(height: halfH)
                        Color.clear.frame(height: halfH)
                    } else {
                        Color.clear.frame(height: halfH)
                        Rectangle().frame(height: halfH)
                    }
                }
            )
            .allowsHitTesting(false)
    }

    // MARK: - Break Overlay Content

    @ViewBuilder
    private func overlayContent(isCompact: Bool, availableHeight: CGFloat? = nil) -> some View {
        if !model.isPrimaryScreen {
            if settings.showSecondaryScreenTimer {
                SecondaryScreenBreakContent(
                    model: model,
                    accentColor: accentColor,
                    secondaryAccentColor: secondaryAccentColor,
                    isCompact: isCompact,
                    shouldAnimateMotion: shouldAnimateMotion
                )
            } else {
                EmptyView()
            }
        } else if isCompact {
            let isTight = (availableHeight ?? 480) < 420
            ViewThatFits(in: .vertical) {
                primaryOverlayStack(isCompact: true, isTight: isTight)
                ScrollView(.vertical, showsIndicators: false) {
                    primaryOverlayStack(isCompact: true, isTight: isTight)
                        .frame(maxWidth: .infinity)
                }
            }
        } else {
            primaryOverlayStack(isCompact: false, isTight: false)
        }
    }

    private func primaryOverlayStack(isCompact: Bool, isTight: Bool) -> some View {
        VStack(spacing: isCompact ? (isTight ? 8 : 10) : 24) {
            headerPillsRow(isCompact: isCompact)

            luminousFocalRing(isCompact: isCompact, isTight: isTight)

            titleAndCueBlock(isCompact: isCompact)

            BreakCountdownProgressBlock(
                model: model,
                accentColor: accentColor,
                secondaryAccentColor: secondaryAccentColor,
                isCompact: isCompact,
                isTight: isTight,
                shouldAnimateMotion: shouldAnimateMotion
            )

            FloatingControlPillView(
                model: model,
                controlsVisibility: controlsVisibility,
                accentColor: accentColor,
                isCompact: isCompact,
                shouldAnimateMotion: shouldAnimateMotion,
                onSkip: onSkip,
                onEndEarly: onEndEarly,
                onPostponeFive: onPostponeFive,
                onLockScreen: onLockScreen
            )
        }
        .padding(.horizontal, isCompact ? 24 : 36)
        .padding(.vertical, isCompact ? 8 : 28)
    }

    @ViewBuilder
    private func headerPillsRow(isCompact: Bool) -> some View {
        HStack(spacing: 10) {
            if settings.showClockDuringBreak {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    HStack(spacing: 6) {
                        Image(systemName: "clock")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .decorativeAccessibilityHidden()
                        Text(ctx.date, style: .time)
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .opticalGlassCapsule(.clear, showsDropShadow: false, showsAmbientGlow: false)
                }
            }

            if model.isPreview {
                Text("PREVIEW MODE")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(DesignTokens.overlayAmber)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background {
                        Capsule(style: .continuous).fill(DesignTokens.overlayScrimBase.opacity(0.75))
                    }
                    .overlay {
                        Capsule(style: .continuous).strokeBorder(DesignTokens.overlayAmber.opacity(0.65), lineWidth: 1)
                    }
            } else if model.isTriggeredByURL && model.isCustom {
                Label("Triggered via URL", systemImage: "link")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background {
                        Capsule(style: .continuous).fill(.white.opacity(0.12))
                    }
            }
        }
    }

    private func luminousFocalRing(isCompact: Bool, isTight: Bool = false) -> some View {
        let outerSize: CGFloat = isCompact ? (isTight ? 68 : 80) : 138
        let coreSize: CGFloat = isCompact ? (isTight ? 50 : 60) : 98
        let breatheScaleOuter: CGFloat = shouldAnimateMotion ? (breathePhase ? 1.12 : 0.92) : 1.0
        let breatheScaleInner: CGFloat = shouldAnimateMotion ? (breathePhase ? 0.92 : 1.08) : 1.0

        return ZStack {
            if settings.showBreathingRing {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [accentColor.opacity(0.28), secondaryAccentColor.opacity(0.10), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: outerSize * 0.85
                        )
                    )
                    .frame(width: outerSize * 1.45, height: outerSize * 1.45)
                    .scaleEffect(breatheScaleOuter)
                    .allowsHitTesting(false)

                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [accentColor.opacity(0.35), secondaryAccentColor.opacity(0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.5
                    )
                    .frame(width: outerSize, height: outerSize)
                    .scaleEffect(breatheScaleOuter)

                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: isCompact ? 2.5 : 3.0)
                    .frame(width: coreSize + 18, height: coreSize + 18)

                LuminousFocalRingProgressArc(
                    model: model,
                    accentColor: accentColor,
                    secondaryAccentColor: secondaryAccentColor,
                    coreSize: coreSize,
                    isCompact: isCompact,
                    shouldAnimateMotion: shouldAnimateMotion
                )

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [accentColor.opacity(0.24), Color.white.opacity(0.05)],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: coreSize * 0.7
                        )
                    )
                    .frame(width: coreSize, height: coreSize)
                    .scaleEffect(breatheScaleInner)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.35), Color.white.opacity(0.06)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                            .scaleEffect(breatheScaleInner)
                    }
            }

            Image(systemName: model.kind.symbolName)
                .font(.system(size: isCompact ? (isTight ? 22 : 26) : 40, weight: .light))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.white, accentColor],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: accentColor.opacity(0.35), radius: 10)
                .decorativeAccessibilityHidden()
        }
        .frame(height: isCompact ? (isTight ? 76 : 90) : 152)
    }

    private func titleAndCueBlock(isCompact: Bool) -> some View {
        VStack(spacing: isCompact ? 6 : 10) {
            if shouldAnimateMotion && model.title.split(separator: " ").count <= 4 {
                StaggerTextEffect(
                    text: model.title,
                    font: .system(size: isCompact ? 28 : 44, weight: .semibold, design: .rounded),
                    color: .white,
                    isShown: settings.breakScreenStyle == .splitScreen ? model.isSplitOpen : model.isRevealed,
                    staggerStep: 0.045,
                    lineLimit: 2
                )
            } else {
                Text(model.title)
                    .font(.system(size: isCompact ? 28 : 44, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            if settings.showMotivationalMessage {
                Text(model.subtitle)
                    .font(.system(size: isCompact ? 14.5 : 19, weight: .regular))
                    .foregroundStyle(.white.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 620)
                    .shadow(color: .black.opacity(0.38), radius: 10, x: 0, y: 2)
            }

            // Translucent frosted glass cue chip (avoids heavy opaque black capsule over aurora/textured mat)
            HStack(spacing: 6) {
                Image(systemName: model.kind == .standUp ? "figure.stand" : "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .decorativeAccessibilityHidden()
                Text(guidedCueText)
                    .font(.system(size: isCompact ? 11.5 : 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background {
                Capsule(style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        Capsule(style: .continuous).fill(Color.black.opacity(0.20))
                    }
            }
            .overlay {
                Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.85)
            }
            .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 3)
            .padding(.top, 2)
        }
    }
}

// MARK: - Isolated 1 Hz Dynamic Leaf Views & Coalesced Hover Visibility State

@MainActor
@Observable
private final class OverlayControlsVisibilityModel {
    private(set) var opacity: Double = 1.0

    @ObservationIgnored private var coalescer = HoverHideDeadlineCoalescer()
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var isAutoHideSuppressed: Bool = false

    func revealTemporarily(delay: Double = 3.0, isPreview: Bool) {
        if opacity != 1.0 {
            opacity = 1.0
        }
        guard !isPreview, !isAutoHideSuppressed else {
            cancelAutoHide()
            return
        }
        let shouldSpawn = coalescer.recordActivity(
            now: ProcessInfo.processInfo.systemUptime,
            delay: delay
        )
        guard shouldSpawn else { return }
        hideTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                let now = ProcessInfo.processInfo.systemUptime
                guard let sleepSeconds = self.coalescer.nextSleepInterval(now: now) else {
                    self.hideTask = nil
                    if !self.isAutoHideSuppressed, self.opacity != SemanticColorCatalog.dimmedControlsOpacity {
                        self.opacity = SemanticColorCatalog.dimmedControlsOpacity
                    }
                    return
                }
                let nanos = UInt64(max(1_000_000, sleepSeconds * 1_000_000_000))
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    func setAutoHideSuppressed(_ suppressed: Bool, resumeDelay: Double? = nil, isPreview: Bool = false) {
        isAutoHideSuppressed = suppressed
        if suppressed {
            cancelAutoHide()
            if opacity != 1.0 {
                opacity = 1.0
            }
        } else if let resumeDelay {
            revealTemporarily(delay: resumeDelay, isPreview: isPreview)
        }
    }

    func resetForNewSession(initialDelay: Double = 3.4, isPreview: Bool) {
        cancelAutoHide()
        isAutoHideSuppressed = false
        revealTemporarily(delay: initialDelay, isPreview: isPreview)
    }

    func cancelAutoHide() {
        hideTask?.cancel()
        hideTask = nil
        coalescer.cancel()
    }
}

private struct LuminousFocalRingProgressArc: View {
    let model: BreakOverlayModel
    let accentColor: Color
    let secondaryAccentColor: Color
    let coreSize: CGFloat
    let isCompact: Bool
    let shouldAnimateMotion: Bool

    var body: some View {
        Circle()
            .trim(from: 0, to: CGFloat(model.progress))
            .stroke(
                LinearGradient(
                    colors: [accentColor, secondaryAccentColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                style: StrokeStyle(lineWidth: isCompact ? 2.8 : 3.4, lineCap: .round)
            )
            .frame(width: coreSize + 18, height: coreSize + 18)
            .rotationEffect(.degrees(-90))
            .shadow(color: accentColor.opacity(0.45), radius: 8)
            .animation(shouldAnimateMotion ? .easeInOut(duration: 0.45) : nil, value: model.progress)
    }
}

private struct BreakCountdownText: View {
    let model: BreakOverlayModel
    let size: CGFloat
    let weight: Font.Weight

    var body: some View {
        let label = TimeFormatting.formatCountdown(model.remainingSeconds)
        Text(label)
            .font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 14, x: 0, y: 4)
            .contentTransition(.identity)
            .animation(nil, value: model.remainingSeconds)
    }
}

private struct BreakCountdownProgressBlock: View {
    let model: BreakOverlayModel
    let accentColor: Color
    let secondaryAccentColor: Color
    let isCompact: Bool
    let isTight: Bool
    let shouldAnimateMotion: Bool

    var body: some View {
        VStack(spacing: isCompact ? (isTight ? 6 : 8) : 14) {
            BreakCountdownText(
                model: model,
                size: isCompact ? (isTight ? 46 : 52) : 82,
                weight: .thin
            )

            // Slender luminous capsule progress track (lifted 0.20 contrast)
            let trackWidth: CGFloat = isCompact ? 260 : 340
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(DesignTokens.overlayRingTrack)
                    .frame(width: trackWidth, height: 5)
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [accentColor, secondaryAccentColor],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(5, trackWidth * CGFloat(model.progress)), height: 5)
                    .shadow(color: accentColor.opacity(0.55), radius: 6)
                    .animation(shouldAnimateMotion ? .easeInOut(duration: 0.45) : nil, value: model.progress)
            }
        }
    }
}

private struct SecondaryScreenBreakContent: View {
    let model: BreakOverlayModel
    let accentColor: Color
    let secondaryAccentColor: Color
    let isCompact: Bool
    let shouldAnimateMotion: Bool

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(DesignTokens.overlayRingTrack, lineWidth: 2.5)
                    .frame(width: isCompact ? 110 : 148, height: isCompact ? 110 : 148)
                Circle()
                    .trim(from: 0, to: CGFloat(model.progress))
                    .stroke(
                        LinearGradient(colors: [accentColor, secondaryAccentColor], startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                    )
                    .frame(width: isCompact ? 110 : 148, height: isCompact ? 110 : 148)
                    .rotationEffect(.degrees(-90))
                    .animation(shouldAnimateMotion ? .easeInOut(duration: 0.45) : nil, value: model.progress)

                Image(systemName: model.kind.symbolName)
                    .font(.system(size: isCompact ? 34 : 44, weight: .light))
                    .foregroundStyle(.white.opacity(0.86))
                    .decorativeAccessibilityHidden()
            }

            BreakCountdownText(model: model, size: isCompact ? 48 : 64, weight: .thin)

            Text(model.title)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.68))
        }
    }
}

// MARK: - Whisper-Quiet Floating Control Pill

private struct FloatingControlPillView: View {
    private enum OverlayControlFocus: Hashable {
        case primaryAction
        case holdToSkip
        case postpone
        case lockScreen
    }

    let model: BreakOverlayModel
    let controlsVisibility: OverlayControlsVisibilityModel
    let accentColor: Color
    let isCompact: Bool
    let shouldAnimateMotion: Bool
    let onSkip: () -> Void
    let onEndEarly: () -> Void
    let onPostponeFive: () -> Void
    let onLockScreen: () -> Void

    @FocusState private var focusedControl: OverlayControlFocus?
    @State private var skipHoldProgress: CGFloat = 0.0
    @State private var isHoldingSkip: Bool = false
    @State private var skipHoldTask: Task<Void, Never>?
    @State private var didTriggerSkipHold: Bool = false
    @State private var lockBadgePulsing: Bool = false

    private var settings: AppSettings { model.settings }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if model.isPreview || model.isCustom {
                    pillActionButton(title: "End Break", icon: "checkmark.circle.fill", keyHint: "Esc", isPrimary: true, action: onEndEarly)
                        .focused($focusedControl, equals: .primaryAction)
                } else if settings.skipDifficulty == .hardcore {
                    lockBadge(title: "Break Locked", icon: "lock.fill")
                } else if model.canEndEarly {
                    pillActionButton(title: "End Break", icon: "checkmark.circle.fill", keyHint: "Esc", isPrimary: true, action: onEndEarly)
                } else if model.canSkip {
                    if settings.skipDifficulty == .balanced {
                        holdToSkipControl
                            .focused($focusedControl, equals: .holdToSkip)
                    } else {
                        pillActionButton(
                            title: model.escapeConfirmArmed ? "Press Esc Again" : "Skip Break",
                            icon: "forward.fill",
                            keyHint: model.escapeConfirmArmed ? "Esc" : "Esc ×2",
                            isPrimary: model.escapeConfirmArmed,
                            action: onSkip
                        )
                        .focused($focusedControl, equals: .primaryAction)
                    }
                    if model.canPostpone {
                        pillActionButton(title: "+5m", icon: "clock.arrow.circlepath", keyHint: nil, isPrimary: false, action: onPostponeFive)
                            .focused($focusedControl, equals: .postpone)
                    }
                } else {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .stroke(DesignTokens.overlayRingTrack, lineWidth: 2)
                                .frame(width: 18, height: 18)
                            Circle()
                                .trim(from: 0, to: CGFloat(unlockProgress))
                                .stroke(accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .frame(width: 18, height: 18)
                                .rotationEffect(.degrees(-90))
                                .animation(shouldAnimateMotion ? .linear(duration: 0.4) : nil, value: model.skipUnlockRemaining)
                        }
                        Text("Skip in \(model.skipUnlockRemaining)s")
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(lockBadgePulsing ? DesignTokens.overlayAmber : .white.opacity(0.92))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .scaleEffect(shouldAnimateMotion && lockBadgePulsing ? 1.05 : 1.0)
                }

                if !model.isPreview {
                    Rectangle()
                        .fill(Color.white.opacity(0.24))
                        .frame(width: 1, height: 20)
                        .padding(.horizontal, 2)

                    Button(action: onLockScreen) {
                        Image(systemName: "lock.display")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 32, height: 32)
                            .background {
                                Circle().fill(Color.white.opacity(0.12))
                            }
                    }
                    .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
                    .focused($focusedControl, equals: .lockScreen)
                    .help("Lock Mac Screen")
                    .accessibilityLabel("Lock Mac Screen")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .opticalGlassCapsule(.clear, interactive: true, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: false)
            .opacity(isHoldingSkip || model.isPreview || focusedControl != nil ? 1.0 : controlsVisibility.opacity)
            .animation(shouldAnimateMotion ? .easeInOut(duration: 0.35) : nil, value: controlsVisibility.opacity)

            Text("Press Esc again within 1.5s to skip this break")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(DesignTokens.overlayAmber)
                .frame(minHeight: 16)
                .opacity(model.escapeConfirmArmed ? 1.0 : 0.0)
                .accessibilityHidden(!model.escapeConfirmArmed)
                .animation(shouldAnimateMotion ? .easeInOut(duration: 0.18) : nil, value: model.escapeConfirmArmed)
        }
        .padding(.top, isCompact ? 2 : 6)
        .onChange(of: focusedControl) { _, newFocus in
            if newFocus != nil {
                controlsVisibility.setAutoHideSuppressed(true)
            } else {
                controlsVisibility.setAutoHideSuppressed(
                    isHoldingSkip,
                    resumeDelay: 2.5,
                    isPreview: model.isPreview
                )
            }
        }
        .onChange(of: model.sessionID) { _, _ in
            skipHoldTask?.cancel()
            skipHoldTask = nil
            isHoldingSkip = false
            didTriggerSkipHold = false
            skipHoldProgress = 0.0
        }
        .onChange(of: model.lockFeedbackPulseCount) { _, _ in
            if shouldAnimateMotion {
                withAnimation(.easeOut(duration: 0.14)) {
                    lockBadgePulsing = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                    withAnimation(.easeIn(duration: 0.18)) {
                        lockBadgePulsing = false
                    }
                }
            } else {
                lockBadgePulsing = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                    lockBadgePulsing = false
                }
            }
        }
        .onDisappear {
            skipHoldTask?.cancel()
            skipHoldTask = nil
        }
    }

    private func lockBadge(title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(lockBadgePulsing ? DesignTokens.overlayAmber : .white.opacity(0.92))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                Capsule(style: .continuous)
                    .fill(lockBadgePulsing ? DesignTokens.overlayAmber.opacity(0.22) : Color.clear)
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(lockBadgePulsing ? DesignTokens.overlayAmber.opacity(0.85) : Color.clear, lineWidth: 1.5)
            }
            .scaleEffect(shouldAnimateMotion && lockBadgePulsing ? 1.06 : 1.0)
    }

    private var unlockProgress: Double {
        let total = Double(max(1, settings.skipDelaySeconds))
        let remaining = Double(model.skipUnlockRemaining)
        return min(1.0, max(0.0, 1.0 - remaining / total))
    }

    private var holdToSkipControl: some View {
        Button(action: onSkip) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(DesignTokens.overlayRingTrack, lineWidth: 2.2)
                        .frame(width: 20, height: 20)
                    Circle()
                        .trim(from: 0, to: skipHoldProgress)
                        .stroke(
                            LinearGradient(colors: [accentColor, .white], startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                        )
                        .frame(width: 20, height: 20)
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "forward.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.95))
                        .decorativeAccessibilityHidden()
                }
                Text(isHoldingSkip ? "Keep holding…" : "Hold to Skip")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.95))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background {
                Capsule(style: .continuous)
                    .fill(
                        isHoldingSkip
                            ? accentColor.opacity(0.24)
                            : (model.escapeConfirmArmed ? DesignTokens.overlayAmber.opacity(0.22) : Color.white.opacity(0.14))
                    )
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(
                        isHoldingSkip
                            ? accentColor.opacity(0.65)
                            : (model.escapeConfirmArmed ? DesignTokens.overlayAmber.opacity(0.85) : Color.white.opacity(0.32)),
                        lineWidth: model.escapeConfirmArmed && !isHoldingSkip ? 1.5 : 1
                    )
            }
            .scaleEffect(shouldAnimateMotion && isHoldingSkip ? 0.96 : 1.0)
            .animation(shouldAnimateMotion ? MotionTokens.pressShrink : nil, value: isHoldingSkip)
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule()))
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    beginSkipHoldIfNeeded()
                }
                .onEnded { _ in
                    cancelSkipHold()
                }
        )
        .accessibilityLabel("Hold to skip break")
        .accessibilityHint("Press Space or Return to skip break, or press and hold with pointer.")
    }

    private func pillActionButton(
        title: String,
        icon: String,
        keyHint: String? = nil,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let primaryInk = Color(red: 0.027, green: 0.102, blue: 0.098)
        return Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .decorativeAccessibilityHidden()
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                if let keyHint {
                    Text(keyHint)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isPrimary ? Color.black.opacity(0.14) : Color.white.opacity(0.16))
                        }
                }
            }
            .foregroundStyle(isPrimary ? primaryInk : .white.opacity(0.95))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background {
                Capsule(style: .continuous)
                    .fill(
                        isPrimary
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [Color(red: 0.56, green: 0.94, blue: 0.85), accentColor],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            : AnyShapeStyle(Color.white.opacity(0.16))
                    )
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(isPrimary ? 0.35 : 0.24), lineWidth: 1)
            }
            .shadow(color: isPrimary ? accentColor.opacity(0.28) : .clear, radius: 8, x: 0, y: 2)
        }
        .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule()))
    }

    private func beginSkipHoldIfNeeded() {
        guard !isHoldingSkip, !didTriggerSkipHold else { return }
        isHoldingSkip = true
        controlsVisibility.setAutoHideSuppressed(true)
        skipHoldTask?.cancel()

        let duration: Double = 0.90
        let tickCount = 30
        let stepInterval = duration / Double(tickCount)

        skipHoldTask = Task { @MainActor in
            for step in 1...tickCount {
                try? await Task.sleep(nanoseconds: UInt64(stepInterval * 1_000_000_000))
                guard !Task.isCancelled else { return }
                skipHoldProgress = CGFloat(step) / CGFloat(tickCount)
            }
            didTriggerSkipHold = true
            isHoldingSkip = false
            onSkip()
        }
    }

    private func cancelSkipHold() {
        skipHoldTask?.cancel()
        skipHoldTask = nil
        isHoldingSkip = false
        guard !didTriggerSkipHold else { return }
        if shouldAnimateMotion {
            withAnimation(MotionTokens.customLightBounce) {
                skipHoldProgress = 0.0
            }
        } else {
            skipHoldProgress = 0.0
        }
        controlsVisibility.setAutoHideSuppressed(
            focusedControl != nil,
            resumeDelay: 2.2,
            isPreview: model.isPreview
        )
    }
}
