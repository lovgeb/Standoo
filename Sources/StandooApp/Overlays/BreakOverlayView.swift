import AppKit
import StandooCore
import SwiftUI

struct BreakOverlayView: View {
    let session: ActiveBreakSession
    let settings: AppSettings
    let isPrimaryScreen: Bool
    let capturedDesktopImage: NSImage?
    let wallpaperImage: NSImage?
    let isSplitOpen: Bool
    let canPostpone: Bool
    let onSkip: () -> Void
    let onEndEarly: () -> Void
    let onPostponeFive: () -> Void
    let onLockScreen: () -> Void

    @State private var breatheScale: CGFloat = 1.0
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @ObservedObject private var motionPolicy = MotionPolicy.shared

    @ScaledMetric(relativeTo: .largeTitle) private var primaryCountdownSize: CGFloat = 78
    @ScaledMetric(relativeTo: .largeTitle) private var compactCountdownSize: CGFloat = 56
    @ScaledMetric(relativeTo: .largeTitle) private var secondaryCountdownSize: CGFloat = 68
    @ScaledMetric(relativeTo: .largeTitle) private var secondaryCompactCountdownSize: CGFloat = 52
    @ScaledMetric(relativeTo: .title) private var primaryTitleSize: CGFloat = 44
    @ScaledMetric(relativeTo: .title) private var compactTitleSize: CGFloat = 32
    @ScaledMetric(relativeTo: .title) private var primaryIconSize: CGFloat = 44
    @ScaledMetric(relativeTo: .title) private var compactIconSize: CGFloat = 32

    private var reduceMotion: Bool {
        motionPolicy.shouldReduceMotion(
            environmentReduceMotion: envReduceMotion,
            pauseAnimations: settings.pauseAnimations
        )
    }

    private var coverScrimOpacity: Double {
        (reduceTransparency || colorSchemeContrast == .increased)
            ? SemanticColorCatalog.coverScrimHighContrastOpacity
            : SemanticColorCatalog.coverScrimOpacity
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                switch settings.breakScreenStyle {
                case .cover:
                    coverBackdrop
                    DesignTokens.overlayScrimBase.opacity(coverScrimOpacity)
                        .decorativeAccessibilityHidden()
                    overlayContent(isCompact: false)
                case .splitScreen:
                    splitScreenLayout(size: geo.size)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .onAppear {
            updateBreathingAnimation()
        }
        .onChange(of: reduceMotion) { _, _ in
            updateBreathingAnimation()
        }
    }

    private func updateBreathingAnimation() {
        if reduceMotion {
            breatheScale = 1.0
        } else {
            breatheScale = 0.92
            withAnimation(.easeInOut(duration: 3.6).repeatForever(autoreverses: true)) {
                breatheScale = 1.08
            }
        }
    }

    @ViewBuilder
    private var coverBackdrop: some View {
        switch settings.coverBackground {
        case .desktopBlur:
            ZStack {
                VisualEffectBlur(material: .fullScreenUI, blendingMode: .behindWindow, state: .active)
                DesignTokens.overlayScrimBase
                    .opacity(max(0.2, min(0.85, 1.0 - settings.blurIntensity * 0.45)))
            }
            .decorativeAccessibilityHidden()
        case .wallpaper:
            if let wp = capturedDesktopImage ?? wallpaperImage {
                Image(nsImage: wp)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: CGFloat(12 + settings.blurIntensity * 32))
                    .decorativeAccessibilityHidden()
            } else {
                AnimatedBackgroundView(preset: .aurora, isPausedValue: settings.pauseAnimations)
            }
        case .animated(let preset):
            AnimatedBackgroundView(preset: preset, isPausedValue: settings.pauseAnimations)
        case .customImage(let path):
            if let img = NSImage(contentsOfFile: path) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: CGFloat(settings.blurIntensity * 18))
                    .decorativeAccessibilityHidden()
            } else {
                AnimatedBackgroundView(preset: .oceanDrift, isPausedValue: settings.pauseAnimations)
            }
        }
    }

    @ViewBuilder
    private func splitScreenLayout(size: CGSize) -> some View {
        let bandHeight = min(max(size.height * 0.46, 320), 460)
        let halfShift = isSplitOpen ? bandHeight * 0.5 : 0

        if reduceMotion {
            // Cross-fade without sliding curtains when Reduce Motion or Pause Animations is active
            ZStack {
                SplitTextureSurfaceView(texture: settings.splitTexture)
                    .frame(width: size.width, height: size.height)
                    .decorativeAccessibilityHidden()

                DesignTokens.overlayScrimBase
                    .opacity(SemanticColorCatalog.splitScrimOpacity)
                    .decorativeAccessibilityHidden()

                overlayContent(isCompact: true)
                    .frame(maxWidth: 760, maxHeight: min(size.height * 0.85, max(bandHeight, 420)))
                    .opacity(isSplitOpen ? 1.0 : 0.0)
                    .animation(.easeInOut(duration: 0.15), value: isSplitOpen)
            }
        } else {
            ZStack {
                // Middle textured band revealed when the desktop slides apart
                SplitTextureSurfaceView(texture: settings.splitTexture)
                    .frame(width: size.width, height: size.height)
                    .decorativeAccessibilityHidden()

                DesignTokens.overlayScrimBase
                    .opacity(SemanticColorCatalog.splitScrimOpacity)
                    .decorativeAccessibilityHidden()

                overlayContent(isCompact: true)
                    .frame(maxWidth: 760, maxHeight: bandHeight - 24)
                    .opacity(isSplitOpen ? 1.0 : 0.0)
                    .animation(.easeOut(duration: 0.35).delay(isSplitOpen ? 0.18 : 0), value: isSplitOpen)

                // Top curtain half
                splitCurtainHalf(size: size, isTop: true)
                    .offset(y: -halfShift)
                    .shadow(color: .black.opacity(isSplitOpen ? 0.45 : 0), radius: 22, y: 10)
                    .decorativeAccessibilityHidden()

                // Bottom curtain half
                splitCurtainHalf(size: size, isTop: false)
                    .offset(y: halfShift)
                    .shadow(color: .black.opacity(isSplitOpen ? 0.45 : 0), radius: 22, y: -10)
                    .decorativeAccessibilityHidden()
            }
            .animation(.spring(response: 0.65, dampingFraction: 0.86), value: isSplitOpen)
        }
    }

    @ViewBuilder
    private func splitCurtainHalf(size: CGSize, isTop: Bool) -> some View {
        let halfH = size.height * 0.5
        let baseView = Group {
            if let img = capturedDesktopImage {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
            } else if let wp = wallpaperImage {
                Image(nsImage: wp)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 14)
            } else {
                LinearGradient(
                    colors: [Color(red: 0.08, green: 0.11, blue: 0.15), Color(red: 0.05, green: 0.07, blue: 0.10)],
                    startPoint: .top,
                    endPoint: .bottom
                )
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
    }

    @ViewBuilder
    private func overlayContent(isCompact: Bool) -> some View {
        if !isPrimaryScreen {
            if settings.showSecondaryScreenTimer {
                VStack(spacing: 14) {
                    Image(systemName: session.kind.symbolName)
                        .font(DesignTokens.Typography.scaledFont(size: isCompact ? compactIconSize : primaryIconSize, weight: .light))
                        .foregroundStyle(DesignTokens.overlayMint)
                        .decorativeAccessibilityHidden()
                    Text(TimeFormatting.formatCountdown(session.remainingSeconds))
                        .font(DesignTokens.Typography.scaledFont(size: isCompact ? secondaryCompactCountdownSize : secondaryCountdownSize, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text(session.title)
                        .font(DesignTokens.Typography.bodyEmphasis)
                        .foregroundStyle(.white.opacity(0.88))
                }
                .accessibilityElement(children: .combine)
            } else {
                EmptyView()
            }
        } else {
            VStack(spacing: isCompact ? 16 : 24) {
                // Header clock pill
                if settings.showClockDuringBreak {
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        Text(ctx.date, style: .time)
                            .font(DesignTokens.Typography.subheadlineEmphasis)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(DesignTokens.overlayPillScrim))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.30), lineWidth: 1))
                    }
                }

                // Icon + breathing ring + title
                ZStack {
                    if settings.showBreathingRing {
                        Circle()
                            .stroke(DesignTokens.overlayMint.opacity(0.35), lineWidth: 2)
                            .frame(width: isCompact ? 76 : 112, height: isCompact ? 76 : 112)
                            .scaleEffect(reduceMotion ? 1.0 : breatheScale)
                        Circle()
                            .fill(DesignTokens.overlayMint.opacity(0.16))
                            .frame(width: isCompact ? 62 : 90, height: isCompact ? 62 : 90)
                            .scaleEffect(reduceMotion ? 1.0 : (2.0 - breatheScale))
                    }
                    Image(systemName: session.kind.symbolName)
                        .font(DesignTokens.Typography.scaledFont(size: isCompact ? compactIconSize : primaryIconSize, weight: .light))
                        .foregroundStyle(DesignTokens.overlayMint)
                }
                .decorativeAccessibilityHidden()

                VStack(spacing: 8) {
                    if session.isPreview {
                        Text("PREVIEW MODE")
                            .font(DesignTokens.Typography.caption2Emphasis)
                            .tracking(1.6)
                            .foregroundStyle(DesignTokens.overlayAmber)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(DesignTokens.overlayPillScrim))
                            .overlay(Capsule().strokeBorder(DesignTokens.overlayAmber.opacity(0.55), lineWidth: 1))
                    } else if session.isTriggeredByURL && session.isCustom {
                        Label("Triggered via URL", systemImage: "link")
                            .font(DesignTokens.Typography.caption2Emphasis)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(DesignTokens.overlayPillScrim))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.30), lineWidth: 1))
                    }
                    Text(session.title)
                        .font(DesignTokens.Typography.scaledFont(size: isCompact ? compactTitleSize : primaryTitleSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    if settings.showMotivationalMessage {
                        Text(session.subtitle)
                            .font(isCompact ? .body : .title3)
                            .foregroundStyle(.white.opacity(0.88))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 600)
                    }
                }

                // Countdown & progress bar
                VStack(spacing: 12) {
                    Text(TimeFormatting.formatCountdown(session.remainingSeconds))
                        .font(DesignTokens.Typography.scaledFont(size: isCompact ? compactCountdownSize : primaryCountdownSize, weight: .thin, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)

                    ProgressView(value: session.progress)
                        .progressViewStyle(.linear)
                        .tint(DesignTokens.overlayMint)
                        .frame(width: isCompact ? 260 : 320)
                        .accessibilityLabel("Break progress")
                }

                // Action controls respecting SkipDifficulty
                HStack(spacing: 12) {
                    if session.isPreview || session.isCustom {
                        actionButton(title: "End Break", icon: "checkmark.circle.fill", primary: true, action: onEndEarly)
                    } else if session.canEndEarly {
                        actionButton(title: "End Break", icon: "checkmark.circle", primary: true, action: onEndEarly)
                    } else if settings.skipDifficulty == .hardcore {
                        Label("Break Locked", systemImage: "lock.fill")
                            .font(DesignTokens.Typography.subheadlineEmphasis)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(DesignTokens.overlayPillScrim))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    } else if session.canSkip {
                        actionButton(title: "Skip Break", icon: "forward.fill", primary: false, action: onSkip)
                        if !session.kind.isPlanned && settings.dailyPostponeLimit > 0 {
                            actionButton(title: "+5m", icon: "clock.arrow.circlepath", primary: false, action: onPostponeFive)
                                .disabled(!session.canPostpone)
                                .opacity(session.canPostpone ? 1.0 : 0.45)
                                .help(session.canPostpone ? "Postpone break by 5 minutes" : "Daily postpone limit reached")
                        }
                    } else {
                        Label("Skip in \(session.skipUnlockRemaining)s", systemImage: "hourglass")
                            .font(DesignTokens.Typography.subheadlineEmphasis)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(DesignTokens.overlayPillScrim))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    }

                    if !session.isPreview {
                        AccessibleIconButton(
                            accessibilityLabel: "Lock Mac Screen",
                            help: "Lock Mac Screen",
                            minHitTarget: 36,
                            action: onLockScreen
                        ) {
                            Image(systemName: "lock.display")
                                .font(DesignTokens.Typography.calloutEmphasis)
                                .foregroundStyle(.white)
                                .padding(10)
                                .background(Circle().fill(DesignTokens.overlayPillScrim))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                        }
                        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 20))
                    }
                }
                .padding(.top, 4)
            }
            .padding(24)
        }
    }

    private func actionButton(title: String, icon: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(DesignTokens.Typography.captionEmphasis)
                    .decorativeAccessibilityHidden()
                Text(title)
                    .font(DesignTokens.Typography.subheadlineEmphasis)
            }
            .foregroundStyle(primary ? Color.black.opacity(0.92) : .white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(
                Capsule().fill(primary ? DesignTokens.overlayMint : DesignTokens.overlayPillScrim)
            )
            .overlay(
                Capsule().strokeBorder(Color.white.opacity(primary ? 0.0 : 0.55), lineWidth: 1)
            )
            .minimumHitTarget(minSize: 32)
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 18))
    }
}
