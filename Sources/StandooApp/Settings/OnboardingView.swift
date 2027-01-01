import AppKit
import StandooCore
import SwiftUI

struct OnboardingView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject var permissions: SystemPermissionsManager
    let onFinish: () -> Void

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @State private var step: Int = 0
    @State private var stepAppeared: Bool = false
    @State private var logoHovered: Bool = false
    @State private var logoBeatPulse: CGFloat = 1.0
    @State private var onboardingTrackIndex: Int = 0
    @State private var riseNoteTrigger: Int = 0
    @State private var isPlayingLogoAudio: Bool = false

    private let totalSteps = 2

    private let builtInPresets: [BreakPreset] = [
        .standooErgonomic,
        .balanced,
        .deepFocus,
        .eyeCare,
        .wellness
    ]

    init(coordinator: AppCoordinator, onFinish: @escaping () -> Void) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self._permissions = ObservedObject(wrappedValue: coordinator.permissions)
        self.onFinish = onFinish
    }

    var body: some View {
        ZStack {
            OnboardingAtmosphericMetalView(palette: .blended, isAnimating: !a11y.isReduceMotionEnabled)
                .ignoresSafeArea()

            RadialGradient(
                colors: [Color.black.opacity(0.20), Color.black.opacity(0.62)],
                center: .center,
                startRadius: 80,
                endRadius: 560
            )
            .ignoresSafeArea()

            SparksBehindEffectView(isHovered: logoHovered)
                .frame(width: 140, height: 140)
                .position(x: 780, y: 40)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)

            SparksBehindEffectView(isHovered: logoHovered)
                .frame(width: 140, height: 140)
                .position(x: 40, y: 540)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                topStepIndicator
                    .padding(.top, 26)
                    .padding(.horizontal, 36)

                ZStack {
                    stepContent
                        .id(step)
                        .transition(
                            a11y.isReduceMotionEnabled
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(x: 24)),
                                    removal: .opacity.combined(with: .offset(x: -24))
                                )
                        )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 38)
                .animation(
                    a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : MotionTokens.onboardingWelcomeButton,
                    value: step
                )

                bottomNavBar
                    .padding(.horizontal, 36)
                    .padding(.bottom, 24)
            }
        }
        .frame(width: 820, height: 580)
        .preferredColorScheme(.dark)
        .onAppear {
            stepAppeared = true
            permissions.refreshSyncStatuses()
        }
        .onDisappear {
            stopOnboardingAudio()
        }
        .onChange(of: step) { _, _ in
            stepAppeared = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                stepAppeared = true
            }
        }
    }

    // MARK: - Top Step Indicator

    private var topStepIndicator: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "eye.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.accentMint)
                    .decorativeAccessibilityHidden()
                Text("STANDOO")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(Color.white.opacity(0.78))
            }

            Spacer()

            if isPlayingLogoAudio {
                Button {
                    stopOnboardingAudio()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "speaker.slash.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text("Mute")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                .accessibilityLabel("Stop welcome sound")
                .padding(.trailing, 8)
            }

            HStack(spacing: 6) {
                ForEach(0..<totalSteps, id: \.self) { idx in
                    Capsule(style: .continuous)
                        .fill(idx == step ? DesignTokens.accentMint : Color.white.opacity(idx < step ? 0.45 : 0.18))
                        .frame(width: idx == step ? 24 : 8, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step + 1) of \(totalSteps)")
            .animation(
                a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : MotionTokens.settingsGridAndStep,
                value: step
            )
        }
    }

    // MARK: - Step Router

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case 0:
            welcomeAndPresetStep
        default:
            smartPauseAndLaunchStep
        }
    }

    // MARK: - Step 0: Welcome & Pick Your Break Rhythm (All 5 Presets)

    private var welcomeAndPresetStep: some View {
        VStack(spacing: 18) {
            HStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    DesignTokens.accentTeal.opacity(logoHovered ? 0.52 : 0.30),
                                    DesignTokens.accentOrchid.opacity(logoHovered ? 0.22 : 0.10),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 8,
                                endRadius: 68
                            )
                        )
                        .frame(width: 112, height: 112)

                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(DesignTokens.standooAuroraGradient)
                        .frame(width: 68, height: 68)
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1.25)
                        )
                        .shadow(color: DesignTokens.accentTeal.opacity(0.45), radius: 18, x: 0, y: 8)
                        .overlay {
                            Image(systemName: "eye.fill")
                                .font(.system(size: 30, weight: .medium))
                                .foregroundStyle(.white)
                                .decorativeAccessibilityHidden()
                        }
                        .scaleEffect(logoBeatPulse)

                    if riseNoteTrigger > 0 {
                        Image(systemName: "music.note")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(DesignTokens.accentNoteGold)
                            .offset(x: 34, y: -30)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.4).combined(with: .opacity).combined(with: .offset(y: 12)),
                                removal: .opacity.combined(with: .offset(y: -18))
                            ))
                            .id(riseNoteTrigger)
                    }
                }
                .contentShape(Circle())
                .onHover { hovering in
                    logoHovered = hovering
                }
                .onTapGesture {
                    triggerOnboardingLogoSound()
                }
                .help("Click to play a gentle welcome chime")
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Play welcome chime")

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        StaggerTextEffect(
                            text: "Protect your focus,",
                            font: .system(size: 28, weight: .semibold, design: .rounded),
                            color: .white,
                            isShown: stepAppeared,
                            staggerStep: 0.03
                        )
                        Text("gently.")
                            .font(DesignTokens.Typography.editorialItalic)
                            .foregroundStyle(DesignTokens.accentMint)
                            .opacity(stepAppeared ? 1.0 : 0.0)
                            .animation(
                                a11y.isReduceMotionEnabled ? .easeOut(duration: 0.2) : MotionTokens.onboardingWelcomeLogo.delay(0.14),
                                value: stepAppeared
                            )
                    }

                    Text("Choose a starting break rhythm below. You can fine-tune every interval and wellness cue later in Settings.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Color.white.opacity(0.76))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(.top, 4)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(builtInPresets) { preset in
                    presetCard(for: preset)
                }
            }
        }
    }

    private func presetCard(for preset: BreakPreset) -> some View {
        let isSelected = coordinator.settings.preset == preset
        let accent = presetAccent(for: preset)
        return Button {
            withAnimation(a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.16) : MotionTokens.settingsGridAndStep) {
                preset.apply(to: &coordinator.settings)
            }
        } label: {
            HStack(spacing: 12) {
                SettingsIconBadge(symbol: presetIcon(for: preset), color: accent, size: 34, isActive: true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.displayName)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(preset.summary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 4)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSelected ? DesignTokens.accentMint : Color.white.opacity(0.32))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? accent.opacity(0.18) : Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isSelected ? accent.opacity(0.68) : Color.white.opacity(0.12),
                        lineWidth: isSelected ? 1.25 : 0.75
                    )
            )
        }
        .buttonStyle(.pressShrink(scale: 0.97, reduceMotion: a11y.isReduceMotionEnabled))
        .accessibilityLabel("\(preset.displayName): \(preset.summary)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Step 1: Smart Pause, Launch at Login & Break Preview

    private var smartPauseAndLaunchStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Stay uninterrupted & ready")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Standoo pauses automatically when you're in flow and runs quietly in your menu bar.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.white.opacity(0.76))
            }

            VStack(spacing: 10) {
                onboardingToggleRow(
                    title: "Pause during meetings & calls",
                    subtitle: "Detects active microphones and cameras in Zoom, Meet, Teams, and FaceTime.",
                    icon: "video.fill",
                    color: DesignTokens.accentIndigo,
                    isOn: $coordinator.settings.pauseDuringMeetings
                )
                onboardingToggleRow(
                    title: "Pause during video & screen recording",
                    subtitle: "Keeps break screens out of movies, presentations, and screen shares.",
                    icon: "play.rectangle.fill",
                    color: DesignTokens.accentOrchid,
                    isOn: Binding(
                        get: { coordinator.settings.pauseDuringVideo && coordinator.settings.pauseDuringScreenRecording },
                        set: { enabled in
                            coordinator.settings.pauseDuringVideo = enabled
                            coordinator.settings.pauseDuringScreenRecording = enabled
                        }
                    )
                )
                onboardingToggleRow(
                    title: "Hold off breaks while typing or dragging",
                    subtitle: "Waits until your hands pause before showing a break screen.",
                    icon: "keyboard",
                    color: DesignTokens.accentTeal,
                    isOn: $coordinator.settings.holdWhileTypingOrDragging
                )

                VStack(alignment: .leading, spacing: 8) {
                    onboardingToggleRow(
                        title: "Launch Standoo at login",
                        subtitle: "Automatically starts quietly in your menu bar when you sign in.",
                        icon: "arrow.up.forward.app",
                        color: DesignTokens.accentMint,
                        isOn: Binding(
                            get: { permissions.launchAtLoginStatus.isEffectivelyEnabled },
                            set: { enabled in
                                coordinator.setLaunchAtLogin(enabled)
                            }
                        )
                    )

                    if let statusMessage = permissions.launchAtLoginMessage {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(DesignTokens.accentAmber)
                                .decorativeAccessibilityHidden()
                            Text(statusMessage)
                                .font(.system(size: 11.5))
                                .foregroundStyle(DesignTokens.accentAmber)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            if permissions.launchAtLoginStatus == .requiresApproval {
                                Button("Open Login Items") {
                                    permissions.openSystemSettings("x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(DesignTokens.accentAmber)
                                .controlSize(.small)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(DesignTokens.accentAmber.opacity(0.14))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(DesignTokens.accentAmber.opacity(0.32), lineWidth: 0.75)
                        )
                    }
                }
            }

            HStack(spacing: 12) {
                Button {
                    coordinator.previewBreakScreen()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .decorativeAccessibilityHidden()
                        Text("Preview Break (8s)")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.12)))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                }
                .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))

                Text("Optional permissions like Calendar or Screen Recording can be enabled anytime in Settings.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.62))
            }
        }
    }

    private func onboardingToggleRow(
        title: String,
        subtitle: String,
        icon: String,
        color: Color,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 12) {
            SettingsIconBadge(symbol: icon, color: color, size: 30, isActive: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.70))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            HiddenLabelToggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(DesignTokens.accentTeal)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
    }

    // MARK: - Bottom Navigation Bar

    private var bottomNavBar: some View {
        HStack(spacing: 12) {
            if step > 0 {
                Button {
                    withAnimation(a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : MotionTokens.onboardingWelcomeButton) {
                        step = max(0, step - 1)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("Back")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(Color.white.opacity(0.84))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
            }

            Button("Start with Defaults") {
                finishOnboarding()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5, weight: .medium, design: .rounded))
            .foregroundStyle(Color.white.opacity(0.68))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            Spacer()

            if step < totalSteps - 1 {
                SettingsPrimaryActionButton(title: "Continue", icon: "arrow.right") {
                    withAnimation(a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : MotionTokens.onboardingWelcomeButton) {
                        step = min(totalSteps - 1, step + 1)
                    }
                }
            } else {
                SettingsPrimaryActionButton(title: "Start Standoo", icon: "checkmark") {
                    finishOnboarding()
                }
            }
        }
    }

    // MARK: - Audio & Helpers

    private func triggerOnboardingLogoSound() {
        onboardingTrackIndex = (onboardingTrackIndex % 4) + 1
        isPlayingLogoAudio = true
        withAnimation(a11y.isReduceMotionEnabled ? .easeOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.65)) {
            riseNoteTrigger += 1
        }
        SoundEngine.shared.playOnboardingTrack(
            onboardingTrackIndex,
            volume: 0.45,
            onBeat: { _ in
                guard !a11y.isReduceMotionEnabled else { return }
                withAnimation(.easeOut(duration: 0.09)) {
                    logoBeatPulse = 1.07
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                    withAnimation(.easeIn(duration: 0.14)) {
                        logoBeatPulse = 1.0
                    }
                }
            },
            onComplete: {
                isPlayingLogoAudio = false
            }
        )
    }

    private func stopOnboardingAudio() {
        SoundEngine.shared.stopAll()
        isPlayingLogoAudio = false
        logoBeatPulse = 1.0
    }

    private func finishOnboarding() {
        stopOnboardingAudio()
        coordinator.completeOnboarding()
        onFinish()
    }

    private func presetIcon(for preset: BreakPreset) -> String {
        switch preset {
        case .standooErgonomic: return "figure.stand"
        case .balanced: return "eye"
        case .deepFocus: return "brain.head.profile"
        case .eyeCare: return "sparkles"
        case .wellness: return "heart.fill"
        case .custom: return "slider.horizontal.3"
        }
    }

    private func presetAccent(for preset: BreakPreset) -> Color {
        switch preset {
        case .standooErgonomic: return DesignTokens.accentIndigo
        case .balanced: return DesignTokens.accentTeal
        case .deepFocus: return DesignTokens.accentAmber
        case .eyeCare: return DesignTokens.accentMint
        case .wellness: return Color(red: 0.91, green: 0.43, blue: 0.56)
        case .custom: return .secondary
        }
    }
}
