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

    @State private var breatheScale: CGFloat = 0.92

    var body: some View {
        GeometryReader { geo in
            ZStack {
                switch settings.breakScreenStyle {
                case .cover:
                    coverBackdrop
                    Color.black.opacity(0.28)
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
                Color(red: 0.05, green: 0.09, blue: 0.13)
                    .opacity(max(0.2, min(0.85, 1.0 - settings.blurIntensity * 0.45)))
            }
        case .wallpaper:
            if let wp = capturedDesktopImage ?? wallpaperImage {
                Image(nsImage: wp)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: CGFloat(12 + settings.blurIntensity * 32))
                    .overlay(Color.black.opacity(0.32))
            } else {
                AnimatedBackgroundView(preset: .aurora)
            }
        case .animated(let preset):
            AnimatedBackgroundView(preset: preset)
        case .customImage(let path):
            if let img = NSImage(contentsOfFile: path) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: CGFloat(settings.blurIntensity * 18))
                    .overlay(Color.black.opacity(0.32))
            } else {
                AnimatedBackgroundView(preset: .oceanDrift)
            }
        }
    }

    @ViewBuilder
    private func splitScreenLayout(size: CGSize) -> some View {
        let bandHeight = min(max(size.height * 0.46, 320), 460)
        let halfShift = isSplitOpen ? bandHeight * 0.5 : 0

        ZStack {
            // Middle textured band revealed when the desktop slides apart
            SplitTextureSurfaceView(texture: settings.splitTexture)
                .frame(width: size.width, height: size.height)

            overlayContent(isCompact: true)
                .frame(maxWidth: 760, maxHeight: bandHeight - 24)
                .opacity(isSplitOpen ? 1.0 : 0.0)
                .animation(.easeOut(duration: 0.35).delay(isSplitOpen ? 0.18 : 0), value: isSplitOpen)

            // Top curtain half
            splitCurtainHalf(size: size, isTop: true)
                .offset(y: -halfShift)
                .shadow(color: .black.opacity(isSplitOpen ? 0.45 : 0), radius: 22, y: 10)

            // Bottom curtain half
            splitCurtainHalf(size: size, isTop: false)
                .offset(y: halfShift)
                .shadow(color: .black.opacity(isSplitOpen ? 0.45 : 0), radius: 22, y: -10)
        }
        .animation(.spring(response: 0.65, dampingFraction: 0.86), value: isSplitOpen)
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
                        .font(.system(size: isCompact ? 34 : 44, weight: .light))
                        .foregroundStyle(.white.opacity(0.85))
                    Text(TimeFormatting.formatCountdown(session.remainingSeconds))
                        .font(.system(size: isCompact ? 52 : 68, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.92))
                    Text(session.title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                }
            } else {
                EmptyView()
            }
        } else {
            VStack(spacing: isCompact ? 16 : 26) {
                // Header clock pill
                if settings.showClockDuringBreak {
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        Text(ctx.date, style: .time)
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.70))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(.white.opacity(0.10)))
                    }
                }

                // Icon + breathing ring + title
                ZStack {
                    if settings.showBreathingRing {
                        Circle()
                            .stroke(DesignTokens.accentMint.opacity(0.25), lineWidth: 2)
                            .frame(width: isCompact ? 76 : 112, height: isCompact ? 76 : 112)
                            .scaleEffect(breatheScale)
                        Circle()
                            .fill(DesignTokens.accentTeal.opacity(0.14))
                            .frame(width: isCompact ? 62 : 90, height: isCompact ? 62 : 90)
                            .scaleEffect(2.0 - breatheScale)
                    }
                    Image(systemName: session.kind.symbolName)
                        .font(.system(size: isCompact ? 32 : 44, weight: .light))
                        .foregroundStyle(DesignTokens.accentMint)
                }

                VStack(spacing: 8) {
                    if session.isPreview {
                        Text("PREVIEW MODE")
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(1.6)
                            .foregroundStyle(DesignTokens.accentAmber)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(DesignTokens.accentAmber.opacity(0.18)))
                    } else if session.isTriggeredByURL && session.isCustom {
                        Label("Triggered via URL", systemImage: "link")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(.white.opacity(0.12)))
                    }
                    Text(session.title)
                        .font(.system(size: isCompact ? 32 : 44, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    if settings.showMotivationalMessage {
                        Text(session.subtitle)
                            .font(.system(size: isCompact ? 16 : 20, weight: .regular))
                            .foregroundStyle(.white.opacity(0.80))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 600)
                    }
                }

                // Countdown & progress bar
                VStack(spacing: 12) {
                    Text(TimeFormatting.formatCountdown(session.remainingSeconds))
                        .font(.system(size: isCompact ? 56 : 78, weight: .thin, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)

                    ProgressView(value: session.progress)
                        .progressViewStyle(.linear)
                        .tint(DesignTokens.accentMint)
                        .frame(width: isCompact ? 260 : 320)
                }

                // Action controls respecting SkipDifficulty
                HStack(spacing: 12) {
                    if session.isPreview || session.isCustom {
                        actionButton(title: "End Break", icon: "checkmark.circle.fill", primary: true, action: onEndEarly)
                    } else if session.canEndEarly {
                        actionButton(title: "End Break", icon: "checkmark.circle", primary: true, action: onEndEarly)
                    } else if settings.skipDifficulty == .hardcore {
                        Label("Break Locked", systemImage: "lock.fill")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.70))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(.white.opacity(0.10)))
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
                            .font(.system(size: 13, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(.white.opacity(0.10)))
                    }

                    if !session.isPreview {
                        Button(action: onLockScreen) {
                            Image(systemName: "lock.display")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(10)
                                .background(Circle().fill(.white.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .help("Lock Mac Screen")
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
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(primary ? Color.black.opacity(0.88) : .white.opacity(0.92))
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(
                Capsule().fill(primary ? DesignTokens.accentMint : Color.white.opacity(0.16))
            )
            .overlay(
                Capsule().strokeBorder(Color.white.opacity(primary ? 0.0 : 0.22), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
