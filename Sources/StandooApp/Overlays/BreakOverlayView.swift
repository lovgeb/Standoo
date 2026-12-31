import AppKit
import StandooCore
import SwiftUI

struct BreakOverlayView: View {
    @ObservedObject var model: BreakOverlayModel
    let onSkip: () -> Void
    let onEndEarly: () -> Void
    let onPostponeFive: () -> Void
    let onLockScreen: () -> Void

    @State private var breatheScale: CGFloat = 0.92
    @State private var lockBadgePulsing: Bool = false

    private var session: ActiveBreakSession { model.session }
    private var settings: AppSettings { model.settings }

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
        .onChange(of: model.lockFeedbackPulseCount) { _, _ in
            withAnimation(.easeOut(duration: 0.14)) {
                lockBadgePulsing = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                withAnimation(.easeIn(duration: 0.18)) {
                    lockBadgePulsing = false
                }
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
            if let wp = model.capturedDesktopImage ?? model.wallpaperImage {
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
        case .customImage:
            if let img = model.customBackdropImage {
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
        let bandHeight = CGFloat(SplitTextureSizing.bandHeight(for: Double(size.height)))
        let halfShift = model.isSplitOpen ? bandHeight * 0.5 : 0

        ZStack {
            // Solid opaque backing fill prevents transparent edge flashes during spring overshoot.
            SplitTextureSurfaceView.baseColor(for: settings.splitTexture)
                .frame(width: size.width, height: size.height)

            // Constrained center textured band revealed when the desktop slides apart.
            SplitTextureSurfaceView(texture: settings.splitTexture)
                .frame(width: size.width, height: bandHeight)

            overlayContent(isCompact: true)
                .frame(maxWidth: 760, maxHeight: bandHeight - 24)
                .opacity(model.isSplitOpen ? 1.0 : 0.0)
                .animation(.easeOut(duration: 0.35).delay(model.isSplitOpen ? 0.18 : 0), value: model.isSplitOpen)

            // Top curtain half
            splitCurtainHalf(size: size, isTop: true)
                .offset(y: -halfShift)
                .shadow(color: .black.opacity(model.isSplitOpen ? 0.45 : 0), radius: 22, y: 10)

            // Bottom curtain half
            splitCurtainHalf(size: size, isTop: false)
                .offset(y: halfShift)
                .shadow(color: .black.opacity(model.isSplitOpen ? 0.45 : 0), radius: 22, y: -10)
        }
        .animation(.spring(response: 0.65, dampingFraction: 0.86), value: model.isSplitOpen)
    }

    @ViewBuilder
    private func splitCurtainHalf(size: CGSize, isTop: Bool) -> some View {
        let halfH = size.height * 0.5
        let baseView = Group {
            if let img = model.capturedDesktopImage {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
            } else if let wp = model.wallpaperImage {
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
        if !model.isPrimaryScreen {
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
            VStack(spacing: isCompact ? 14 : 24) {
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
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        if session.isPreview || session.isCustom {
                            actionButton(title: "End Break", icon: "checkmark.circle.fill", keyHint: "Esc", primary: true, action: onEndEarly)
                        } else if session.canEndEarly {
                            actionButton(title: "End Break", icon: "checkmark.circle", keyHint: "Esc", primary: true, action: onEndEarly)
                        } else if settings.skipDifficulty == .hardcore {
                            lockBadge(title: "Break Locked", icon: "lock.fill")
                        } else if session.canSkip {
                            actionButton(
                                title: model.escapeConfirmArmed ? "Press Esc Again" : "Skip Break",
                                icon: "forward.fill",
                                keyHint: model.escapeConfirmArmed ? "Esc" : "Esc ×2",
                                primary: model.escapeConfirmArmed,
                                action: onSkip
                            )
                            if model.canPostpone {
                                actionButton(title: "+5m", icon: "clock.arrow.circlepath", keyHint: nil, primary: false, action: onPostponeFive)
                            }
                        } else {
                            lockBadge(title: "Skip in \(session.skipUnlockRemaining)s", icon: "hourglass")
                        }

                        if !session.isPreview {
                            Button(action: onLockScreen) {
                                Image(systemName: "lock.display")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .padding(10)
                                    .background(Circle().fill(.white.opacity(0.14)))
                            }
                            .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
                            .help("Lock Mac Screen")
                            .accessibilityLabel("Lock Mac Screen")
                        }
                    }

                    if model.escapeConfirmArmed {
                        Text("Press Esc again within 1.5s to skip this break")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DesignTokens.accentAmber)
                            .transition(.opacity)
                    }
                }
                .padding(.top, 4)
            }
            .padding(24)
        }
    }

    private func lockBadge(title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 13, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(lockBadgePulsing ? DesignTokens.accentAmber : .white.opacity(0.75))
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(
                Capsule().fill(lockBadgePulsing ? DesignTokens.accentAmber.opacity(0.22) : Color.white.opacity(0.10))
            )
            .overlay(
                Capsule().strokeBorder(
                    lockBadgePulsing ? DesignTokens.accentAmber.opacity(0.85) : Color.clear,
                    lineWidth: 1.5
                )
            )
            .scaleEffect(lockBadgePulsing ? 1.06 : 1.0)
    }

    private func actionButton(
        title: String,
        icon: String,
        keyHint: String?,
        primary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                if let keyHint = keyHint {
                    Text(keyHint)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(primary ? Color.black.opacity(0.16) : Color.white.opacity(0.16))
                        )
                }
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
        .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule()))
    }
}
