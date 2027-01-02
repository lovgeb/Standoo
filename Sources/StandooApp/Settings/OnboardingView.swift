import AppKit
import CoreGraphics
import StandooCore
import SwiftUI

struct OnboardingView: View {
    @Bindable var coordinator: AppCoordinator
    let permissions: SystemPermissionsManager
    let onFinish: () -> Void

    private let motionPolicy = MotionPolicy.shared
    private let isReturningUser: Bool
    @AccessibilityFocusState private var isStepHeadingFocused: Bool
    @State private var initialSettings: AppSettings
    @State private var step: Int = 0
    @State private var stepAppeared: Bool = false
    @State private var logoHovered: Bool = false
    @State private var logoBeatPulse: CGFloat = 1.0
    @State private var onboardingTrackIndex: Int = 0
    @State private var logoPlaybackSequence: Int = 0
    @State private var riseNoteTrigger: Int = 0
    @State private var isLogoAudioMuted: Bool = false
    @State private var isPlayingLogoAudio: Bool = false
    @State private var focusedWellnessDemo: Int = 0  // 0=Blink, 1=Posture, 2=Stand-Up
    @State private var requestedCalendarInOnboarding: Bool = false

    private let totalSteps = 6

    private let builtInPresets: [BreakPreset] = [
        .standooErgonomic,
        .balanced,
        .deepFocus,
        .eyeCare,
        .wellness
    ]

    init(coordinator: AppCoordinator, reopenedFromSettings: Bool = false, onFinish: @escaping () -> Void) {
        self._coordinator = Bindable(wrappedValue: coordinator)
        self.permissions = coordinator.permissions
        self.isReturningUser = reopenedFromSettings || coordinator.settings.hasCompletedOnboarding
        self._initialSettings = State(initialValue: coordinator.settings)
        self.onFinish = onFinish
    }

    var body: some View {
        ZStack {
            // Full-bleed LookAway onboardingPS 4-octave FBM/tanh/TPDF atmospheric Metal shader
            OnboardingAtmosphericMetalView(palette: .blended, isAnimating: !motionPolicy.shouldReduceMotion)
                .ignoresSafeArea()

            // Subtle dark vignette for crisp foreground legibility
            RadialGradient(
                colors: [Color.black.opacity(0.18), Color.black.opacity(0.58)],
                center: .center,
                startRadius: 80,
                endRadius: 560
            )
            .ignoresSafeArea()

            // Symmetrical corner ambient sparks (LookAway SparksBehindEffect)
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
                // Top minimal progress capsule bar
                topStepIndicator
                    .padding(.top, 28)
                    .padding(.horizontal, 36)

                // Main choreographed step stage
                ZStack {
                    stepContent
                        .id(step)
                        .transition(
                            motionPolicy.shouldReduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(x: 26)).combined(with: .scale(scale: 0.98)),
                                    removal: .opacity.combined(with: .offset(x: -26))
                                )
                        )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 40)
                .animation(
                    motionPolicy.shouldReduceMotion ? nil : MotionTokens.onboardingWelcomeButton,
                    value: step
                )

                // Bottom navigation bar
                bottomNavBar
                    .padding(.horizontal, 36)
                    .padding(.bottom, 26)
            }
        }
        .frame(width: 820, height: 580)
        .preferredColorScheme(.dark)
        .onAppear {
            stepAppeared = true
            isStepHeadingFocused = true
            permissions.refreshAll(browserPreferences: coordinator.settings.browserTracking)
        }
        .onChange(of: step) { _, newStep in
            if newStep != 0 {
                SoundEngine.shared.stopAll()
                isPlayingLogoAudio = false
            }
            stepAppeared = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                stepAppeared = true
                isStepHeadingFocused = true
            }
        }
        .onChange(of: permissions.calendarState) { _, newState in
            if requestedCalendarInOnboarding && newState == .granted {
                coordinator.settings.pauseDuringCalendarEvents = true
            }
        }
        .onDisappear {
            SoundEngine.shared.stopAll()
            isPlayingLogoAudio = false
        }
    }

    // MARK: - Top Step Indicator

    private var topStepIndicator: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "eye.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.accentMint)
                Text("STANDOO")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(Color.white.opacity(0.75))
            }

            Spacer()

            onboardingMotionToggle

            HStack(spacing: 6) {
                ForEach(0..<totalSteps, id: \.self) { idx in
                    Capsule(style: .continuous)
                        .fill(idx == step ? DesignTokens.accentMint : Color.white.opacity(idx < step ? 0.45 : 0.18))
                        .frame(width: idx == step ? 22 : 7, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step + 1) of \(totalSteps)")
            .animation(
                motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep,
                value: step
            )
        }
    }

    private var onboardingMotionToggle: some View {
        let pausedBySystem = motionPolicy.systemReduceMotion
        let isPaused = pausedBySystem || coordinator.settings.pauseAnimations
        let a11yLabel: String =
            pausedBySystem
            ? "Animations paused by macOS Reduce Motion"
            : (isPaused ? "Resume animations" : "Pause animations")
        let helpText: String =
            pausedBySystem
            ? "Motion is paused because macOS Reduce Motion is enabled in System Settings."
            : (isPaused ? "Resume onboarding and break animations" : "Pause onboarding and break animations")
        let buttonTitle: String =
            pausedBySystem
            ? "Reduced Motion"
            : (isPaused ? "Resume Motion" : "Pause Motion")

        return AccessibleIconButton(
            accessibilityLabel: a11yLabel,
            help: helpText,
            minHitTarget: 24
        ) {
            guard !pausedBySystem else { return }
            coordinator.settings.pauseAnimations.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isPaused ? "play.circle.fill" : "pause.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isPaused ? DesignTokens.overlayMint : Color.white.opacity(0.90))
                    .decorativeAccessibilityHidden()
                Text(buttonTitle)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.90))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background {
                Capsule(style: .continuous).fill(Color.white.opacity(0.12))
            }
            .overlay {
                Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
            }
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 12))
        .disabled(pausedBySystem)
        .opacity(pausedBySystem ? 0.72 : 1.0)
        .padding(.trailing, 10)
    }

    // MARK: - Step Router

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case 0: welcomeStep
        case 1: rhythmStep
        case 2: wellnessDemoStep
        case 3: breakStyleStep
        case 4: smartPauseStep
        default: readyStep
        }
    }

    // MARK: - Step 0: Welcome (with Logo hover music-note + onboarding track beats)

    private var welcomeStep: some View {
        VStack(spacing: 22) {
            Button {
                triggerOnboardingLogoEasterEgg()
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    DesignTokens.accentTeal.opacity(logoHovered ? 0.55 : 0.32),
                                    DesignTokens.accentOrchid.opacity(logoHovered ? 0.25 : 0.10),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 96
                            )
                        )
                        .frame(width: 170, height: 170)

                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(DesignTokens.standooAuroraGradient)
                        .frame(width: 92, height: 92)
                        .overlay {
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1.5)
                        }
                        .shadow(color: DesignTokens.accentTeal.opacity(0.5), radius: 24, x: 0, y: 10)
                        .overlay {
                            Image(systemName: "eye.fill")
                                .font(.system(size: 42, weight: .medium))
                                .foregroundStyle(.white)
                                .decorativeAccessibilityHidden()
                        }
                        .scaleEffect(logoBeatPulse)

                    // Rising music note easter egg (LookAway OnboardingWelcomeView #FFDC98)
                    if riseNoteTrigger > 0 {
                        Image(systemName: "music.note")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(DesignTokens.accentNoteGold)
                            .offset(x: 48, y: -42)
                            .decorativeAccessibilityHidden()
                            .transition(
                                .asymmetric(
                                    insertion: .scale(scale: 0.4).combined(with: .opacity).combined(with: .offset(y: 16)),
                                    removal: .opacity.combined(with: .offset(y: -26))
                                )
                            )
                            .id(riseNoteTrigger)
                    }
                }
                .contentShape(Circle())
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 28))
            .onHover { hovering in
                logoHovered = hovering
            }
            .accessibilityLabel("Play welcome chime")

            if isPlayingLogoAudio || isLogoAudioMuted {
                Button {
                    isLogoAudioMuted.toggle()
                    if isLogoAudioMuted {
                        SoundEngine.shared.stopAll()
                        isPlayingLogoAudio = false
                    }
                } label: {
                    Label(isLogoAudioMuted ? "Unmute chime" : "Mute chime", systemImage: isLogoAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.84))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background {
                            Capsule(style: .continuous).fill(Color.white.opacity(0.10))
                        }
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 12))
                .accessibilityLabel(isLogoAudioMuted ? "Unmute onboarding chime" : "Mute onboarding chime")
            }

            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    StaggerTextEffect(
                        text: "Protect your focus,",
                        font: .system(size: 32, weight: .semibold, design: .rounded),
                        color: .white,
                        isShown: stepAppeared,
                        staggerStep: 0.035
                    )
                    Text("gently.")
                        .font(DesignTokens.Typography.editorialItalic)
                        .foregroundStyle(DesignTokens.overlayMint)
                        .opacity(stepAppeared ? 1.0 : 0.0)
                        .offset(y: stepAppeared ? 0 : 12)
                        .animation(
                            motionPolicy.shouldReduceMotion ? nil : MotionTokens.onboardingWelcomeLogo.delay(0.18),
                            value: stepAppeared
                        )
                }
                .accessibilityFocused($isStepHeadingFocused)

                Text("Built around the 20-20-20 eye rule and mindful stand-up resets — with peripheral glass cues that never steal your flow.")
                    .font(.system(size: 14.5))
                    .foregroundStyle(Color.white.opacity(0.78))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
            }

            HStack(spacing: 10) {
                featureChip(icon: "eye", label: "20-20-20 Rule")
                featureChip(icon: "figure.stand", label: "Stand-Up Resets")
                featureChip(icon: "brain.head.profile", label: "Smart Pause")
                featureChip(icon: "lock.shield", label: "100% Local")
            }
            .padding(.top, 6)
        }
    }

    // MARK: - Step 1: Ergonomic Rhythm

    private var rhythmStep: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                StaggerTextEffect(
                    text: "Choose your daily rhythm",
                    font: .system(size: 28, weight: .semibold, design: .rounded),
                    color: .white,
                    isShown: stepAppeared,
                    staggerStep: 0.025
                )
                .accessibilityFocused($isStepHeadingFocused)
                Text("You can fine-tune every interval and stand-up cadence later in Settings.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.white.opacity(0.72))
            }

            VStack(spacing: 12) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach([BreakPreset.standooErgonomic, .balanced, .deepFocus, .eyeCare]) { preset in
                        onboardingPresetCard(preset)
                    }
                }
                onboardingPresetCard(.wellness)
                    .frame(maxWidth: 324)
            }
            .frame(maxWidth: 660)
        }
    }

    private func onboardingPresetCard(_ preset: BreakPreset) -> some View {
        let selected = coordinator.settings.preset == preset
        return Button {
            withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                var copy = coordinator.settings
                preset.apply(to: &copy)
                coordinator.settings = copy
            }
            SoundEngine.shared.playCue(.holdOrbTap, volume: 0.45, respectsSyncDelay: false)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(preset.displayName)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    if preset == .standooErgonomic {
                        Text("Recommended")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(DesignTokens.accentMint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background {
                                Capsule().fill(DesignTokens.accentMint.opacity(0.18))
                            }
                    }
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(selected ? DesignTokens.accentMint : Color.white.opacity(0.32))
                }
                Text(preset.subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(selected ? DesignTokens.accentTeal.opacity(0.24) : Color.white.opacity(0.08))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? DesignTokens.accentMint : Color.white.opacity(0.16), lineWidth: selected ? 1.5 : 1)
            }
        }
        .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: motionPolicy.shouldReduceMotion))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Step 2: Live Interactive Wellness Demo (Fanned LookAway Cards)

    private var wellnessDemoStep: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                StaggerTextEffect(
                    text: "Feel your gentle cues",
                    font: .system(size: 28, weight: .semibold, design: .rounded),
                    color: .white,
                    isShown: stepAppeared,
                    staggerStep: 0.025
                )
                .accessibilityFocused($isStepHeadingFocused)
                Text("Select any card to focus it, toggle it on or off, and hear its gentle sound cue.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.white.opacity(0.72))
            }

            ZStack {
                onboardingWellnessCard(
                    index: 0,
                    title: "Blink",
                    subtitle: "Refresh tired eyes gently",
                    accent: DesignTokens.accentMagenta,
                    isEnabled: $coordinator.settings.wellness.blink.isEnabled,
                    cue: .blink
                ) {
                    BlinkChoreographyView(
                        config: .preview(
                            isPlaying: focusedWellnessDemo == 0 && !motionPolicy.shouldReduceMotion,
                            scale: 0.85,
                            sound: .waterDrop
                        )
                    )
                }

                onboardingWellnessCard(
                    index: 1,
                    title: "Posture",
                    subtitle: "Soft lift aligns your spine",
                    accent: DesignTokens.accentTeal,
                    isEnabled: $coordinator.settings.wellness.posture.isEnabled,
                    cue: .posture
                ) {
                    PostureChoreographyView(
                        config: .preview(
                            isPlaying: focusedWellnessDemo == 1 && !motionPolicy.shouldReduceMotion,
                            scale: 0.68,
                            sound: .gentlePulse
                        )
                    )
                }

                onboardingWellnessCard(
                    index: 2,
                    title: "Stand-Up",
                    subtitle: "Warm arc cues a stretch",
                    accent: DesignTokens.accentWarmAmber,
                    isEnabled: $coordinator.settings.wellness.standUp.isEnabled,
                    cue: .standUp
                ) {
                    StandUpChoreographyView(
                        config: .preview(
                            isPlaying: focusedWellnessDemo == 2 && !motionPolicy.shouldReduceMotion,
                            scale: 0.64,
                            sound: .softChime
                        ),
                        showsCheckOff: false
                    )
                }
            }
            .frame(height: 250)

            // Switcher pills
            HStack(spacing: 10) {
                ForEach([(0, "Blink"), (1, "Posture"), (2, "Stand-Up")], id: \.0) { idx, label in
                    let active = focusedWellnessDemo == idx
                    Button {
                        withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.onboardingWelcomeLogo) {
                            focusedWellnessDemo = idx
                        }
                        let cue: AcousticCue = idx == 0 ? .blink : (idx == 1 ? .posture : .standUp)
                        SoundEngine.shared.playCue(cue, volume: 0.55, respectsSyncDelay: false)
                    } label: {
                        Text(label)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(active ? .white : Color.white.opacity(0.76))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background {
                                Capsule().fill(active ? DesignTokens.accentMagenta.opacity(0.30) : Color.white.opacity(0.08))
                            }
                            .overlay {
                                Capsule().strokeBorder(
                                    active ? DesignTokens.accentMagenta : Color.white.opacity(0.18),
                                    lineWidth: active ? 1.5 : 1
                                )
                            }
                    }
                    .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: motionPolicy.shouldReduceMotion))
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
    }

    private func onboardingWellnessCard<Stage: View>(
        index: Int,
        title: String,
        subtitle: String,
        accent: Color,
        isEnabled: Binding<Bool>,
        cue: AcousticCue,
        @ViewBuilder stage: () -> Stage
    ) -> some View {
        let isFocused = focusedWellnessDemo == index
        let delta = index - focusedWellnessDemo
        let offsetX: CGFloat = isFocused ? 0 : (delta < 0 ? -224 : 224)
        let angleDeg: Double = isFocused ? 0 : (delta < 0 ? -4.5 : 4.5)
        let cardScale: CGFloat = isFocused ? 1.0 : 0.82

        return VStack(spacing: 12) {
            Button {
                if !isFocused {
                    withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.onboardingWelcomeLogo) {
                        focusedWellnessDemo = index
                    }
                }
                SoundEngine.shared.playCue(cue, volume: 0.55, respectsSyncDelay: false)
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                    stage()
                        .previewAnimationGate(forPreview: true, forcePlay: isFocused && !motionPolicy.shouldReduceMotion)
                        .allowsHitTesting(false)
                }
                .frame(height: 136)
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 16))
            .accessibilityLabel("\(title) demo, \(subtitle)")
            .accessibilityAddTraits(isFocused ? .isSelected : [])

            if isFocused {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.white.opacity(0.74))
                            .lineLimit(1)
                    }
                    Spacer()
                    HiddenLabelToggle("Enable \(title) reminder", isOn: isEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(accent)
                }
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.white.opacity(0.74))
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .opacity(0.0)
                .accessibilityHidden(true)
            }
        }
        .padding(14)
        .frame(width: 256)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(isFocused ? 0.24 : 0.44))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    isFocused
                        ? AnyShapeStyle(
                            LinearGradient(
                                colors: [accent, DesignTokens.accentOrchid.opacity(0.88)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        : AnyShapeStyle(Color.white.opacity(0.16)),
                    lineWidth: isFocused ? 1.5 : 1
                )
        }
        .shadow(color: isFocused ? accent.opacity(0.28) : .clear, radius: 18, x: 0, y: 6)
        .shadow(color: .black.opacity(isFocused ? 0.42 : 0.24), radius: isFocused ? 22 : 12, x: 0, y: 10)
        .scaleEffect(cardScale)
        .offset(x: offsetX)
        .rotationEffect(.degrees(motionPolicy.shouldReduceMotion ? 0 : angleDeg), anchor: .bottom)
        .opacity(isFocused ? 1.0 : 0.56)
        .zIndex(isFocused ? 2 : 1)
        .animation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.onboardingWelcomeLogo, value: focusedWellnessDemo)
    }

    // MARK: - Step 3: Break Screen Style Picker with Live Preview

    private var breakStyleStep: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                StaggerTextEffect(
                    text: "Pick your break atmosphere",
                    font: .system(size: 28, weight: .semibold, design: .rounded),
                    color: .white,
                    isShown: stepAppeared,
                    staggerStep: 0.025
                )
                .accessibilityFocused($isStepHeadingFocused)
                Text("Switch between full animated backgrounds and tactile Split\u{2011}the\u{2011}Screen textures anytime.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.white.opacity(0.72))
            }

            HStack(spacing: 16) {
                // Cover Card
                let isCover = coordinator.settings.breakScreenStyle == .cover
                VStack(spacing: 10) {
                    Button {
                        withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                            coordinator.settings.breakScreenStyle = .cover
                        }
                    } label: {
                        ZStack {
                            AnimatedBackgroundView(preset: selectedAnimatedPreset, isAnimating: isCover && !motionPolicy.shouldReduceMotion)
                            VStack(spacing: 6) {
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.8), lineWidth: 2)
                                    .frame(width: 40, height: 40)
                                Text("00:20")
                                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .monospacedDigit()
                            }
                        }
                        .frame(height: 152)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 14))
                    .accessibilityLabel("Cover Screen break style")
                    .accessibilityAddTraits(isCover ? .isSelected : [])

                    HStack {
                        Text("Cover Screen")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach([AnimatedBackgroundPreset.aurora, .nebula, .oceanDrift, .warmDusk]) { preset in
                                let active = coordinator.settings.coverBackground == .animated(preset)
                                Button {
                                    coordinator.settings.breakScreenStyle = .cover
                                    coordinator.settings.coverBackground = .animated(preset)
                                } label: {
                                    Circle()
                                        .fill(presetSwatch(preset))
                                        .frame(width: 24, height: 24)
                                        .overlay {
                                            Circle().strokeBorder(active ? .white : .clear, lineWidth: 2)
                                        }
                                }
                                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
                                .accessibilityLabel("\(preset.displayName) animated background")
                                .accessibilityAddTraits(active ? .isSelected : [])
                                .help(preset.displayName)
                            }
                        }
                    }
                }
                .padding(12)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(isCover ? 0.14 : 0.06))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(isCover ? DesignTokens.accentMint : Color.white.opacity(0.16), lineWidth: isCover ? 1.5 : 1)
                }

                // Split Card
                let isSplit = coordinator.settings.breakScreenStyle == .splitScreen
                VStack(spacing: 10) {
                    Button {
                        withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                            coordinator.settings.breakScreenStyle = .splitScreen
                        }
                    } label: {
                        ZStack {
                            SplitTextureSurfaceView(texture: coordinator.settings.splitTexture)
                            VStack(spacing: 0) {
                                Rectangle().fill(Color.black.opacity(0.45)).frame(height: 36)
                                Spacer()
                                Text("00:20")
                                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .monospacedDigit()
                                Spacer()
                                Rectangle().fill(Color.black.opacity(0.45)).frame(height: 36)
                            }
                        }
                        .frame(height: 152)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 14))
                    .accessibilityLabel("Split Screen break style")
                    .accessibilityAddTraits(isSplit ? .isSelected : [])

                    HStack {
                        Text("Split Screen")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach([SplitTexturePreset.cuttingMatGreen, .leatherDark, .linen, .brushedMetal]) { tex in
                                let active = coordinator.settings.splitTexture == tex
                                Button {
                                    coordinator.settings.breakScreenStyle = .splitScreen
                                    coordinator.settings.splitTexture = tex
                                } label: {
                                    Circle()
                                        .fill(textureSwatch(tex))
                                        .frame(width: 24, height: 24)
                                        .overlay {
                                            Circle().strokeBorder(active ? .white : .clear, lineWidth: 2)
                                        }
                                }
                                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
                                .accessibilityLabel("\(tex.displayName) split texture")
                                .accessibilityAddTraits(active ? .isSelected : [])
                                .help(tex.displayName)
                            }
                        }
                    }
                }
                .padding(12)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(isSplit ? 0.14 : 0.06))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(isSplit ? DesignTokens.accentMint : Color.white.opacity(0.16), lineWidth: isSplit ? 1.5 : 1)
                }
            }
            .frame(maxWidth: 680)
        }
    }

}

extension OnboardingView {
    // MARK: - Step 4: Smart Pause & Optional Permissions

    private var smartPauseStep: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                StaggerTextEffect(
                    text: "Smart Pause & Privacy",
                    font: .system(size: 28, weight: .semibold, design: .rounded),
                    color: .white,
                    isShown: stepAppeared,
                    staggerStep: 0.025
                )
                .accessibilityFocused($isStepHeadingFocused)
                Text("Everything runs locally on your Mac. Optional permissions unlock extra polish.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.white.opacity(0.72))
            }

            VStack(spacing: 12) {
                VStack(spacing: 0) {
                    onboardingToggleRow(
                        title: "Launch Standoo at login",
                        subtitle: "Quietly starts in the background when you sign in.",
                        icon: "arrow.up.forward.app",
                        color: DesignTokens.accentMint,
                        isOn: Binding(
                            get: { permissions.launchAtLoginStatus.isEffectivelyEnabled },
                            set: { coordinator.setLaunchAtLogin($0) }
                        )
                    )
                    if let message = permissions.launchAtLoginMessage {
                        HStack(spacing: 8) {
                            Image(
                                systemName: permissions.launchAtLoginStatus == .requiresApproval
                                    ? "exclamationmark.triangle.fill"
                                    : "info.circle"
                            )
                            .font(.system(size: 11.5))
                            .foregroundStyle(DesignTokens.overlayAmber)
                            .decorativeAccessibilityHidden()
                            Text(message)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DesignTokens.overlayAmber)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            if permissions.launchAtLoginStatus == .requiresApproval {
                                Button("Open Login Items") {
                                    permissions.openSystemSettings("x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.overlayAmber.opacity(0.14))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(DesignTokens.overlayAmber.opacity(0.30), lineWidth: 1)
                        }
                        .padding(.bottom, 6)
                    }
                    Divider().overlay(Color.white.opacity(0.10))
                    onboardingToggleRow(
                        title: "Pause during meetings & calls",
                        subtitle: "Detects active mic and camera sessions.",
                        icon: "video.fill",
                        color: DesignTokens.accentIndigo,
                        isOn: $coordinator.settings.pauseDuringMeetings
                    )
                    Divider().overlay(Color.white.opacity(0.10))
                    onboardingToggleRow(
                        title: "Hold off while typing or dragging",
                        subtitle: "Never interrupts mid-sentence or mid-drag.",
                        icon: "keyboard",
                        color: DesignTokens.accentTeal,
                        isOn: $coordinator.settings.holdWhileTypingOrDragging
                    )
                    Divider().overlay(Color.white.opacity(0.10))
                    onboardingToggleRow(
                        title: "Pause during video & screen recording",
                        subtitle: "Keeps overlays and chimes out of recordings.",
                        icon: "record.circle",
                        color: DesignTokens.accentCoral,
                        isOn: $coordinator.settings.pauseDuringScreenRecording
                    )
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.08))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                }

                let calendarGranted = permissions.calendarState == .granted
                let calendarAutoPauseActive = calendarGranted && coordinator.settings.pauseDuringCalendarEvents
                HStack(alignment: .top, spacing: 12) {
                    permissionPillCard(
                        title: "Screen Recording",
                        subtitle: "Live Split curtain (optional)",
                        granted: permissions.screenRecordingGranted,
                        isWarning: false,
                        buttonTitle: permissions.screenRecordingGranted ? "Granted" : "Allow",
                        footerNotice: permissions.screenRecordingGranted ? nil : SystemPermissionsManager.screenRecordingRelaunchShortGuidance,
                        action: { permissions.requestScreenRecordingAccess() }
                    )
                    permissionPillCard(
                        title: "Calendar Access",
                        subtitle: calendarAutoPauseActive ? "Pause on busy events · Auto-pause enabled" : "Pause on busy events (optional)",
                        granted: calendarAutoPauseActive,
                        isWarning: permissions.calendarState == .denied || permissions.calendarState == .restricted,
                        buttonTitle: calendarGranted ? "Enable" : calendarActionLabel,
                        footerNotice: nil,
                        action: {
                            requestedCalendarInOnboarding = true
                            permissions.requestCalendarAccess {
                                coordinator.settings.pauseDuringCalendarEvents = true
                            }
                        }
                    )
                }
            }
            .frame(maxWidth: 620)
        }
    }

    // MARK: - Step 5: Ready!

    private var readyStep: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [DesignTokens.accentMint.opacity(0.45), .clear], center: .center, startRadius: 12, endRadius: 92))
                    .frame(width: 164, height: 164)
                GlassOrbView(
                    size: CGSize(width: 96, height: 96),
                    cornerRadius: 48,
                    wobbles: !motionPolicy.shouldReduceMotion,
                    isExpanded: true,
                    topGlowColor: DesignTokens.overlayMint,
                    bottomGlowColor: DesignTokens.accentTeal,
                    content: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                            .foregroundStyle(DesignTokens.overlayMint)
                    }
                )
            }

            VStack(spacing: 8) {
                StaggerTextEffect(
                    text: "You're ready to go",
                    font: .system(size: 32, weight: .semibold, design: .rounded),
                    color: .white,
                    isShown: stepAppeared,
                    staggerStep: 0.03
                )
                .accessibilityFocused($isStepHeadingFocused)
                Text("Look for the calm eye icon in your menu bar to check your Screen Score, trigger a quick break, or open Settings anytime.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 500)
            }

            HStack(spacing: 10) {
                featureChip(icon: "timer", label: coordinator.settings.preset.displayName)
                featureChip(icon: "rectangle.inset.filled", label: coordinator.settings.breakScreenStyle.displayName)
                featureChip(icon: "figure.stand", label: coordinator.settings.wellness.standUp.isEnabled ? "Stand-Up On" : "Stand-Up Off")
            }

            Button {
                coordinator.previewBreakScreen(mode: coordinator.settings.breakScreenStyle)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 13))
                    Text("Try an 8-second Break Preview")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background {
                    Capsule(style: .continuous).fill(Color.white.opacity(0.14))
                }
                .overlay {
                    Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                }
            }
            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: motionPolicy.shouldReduceMotion))
        }
    }

    // MARK: - Bottom Navigation Bar

    private var bottomNavBar: some View {
        HStack {
            if step > 0 {
                Button {
                    withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.onboardingWelcomeButton) {
                        step -= 1
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("Back")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(Color.white.opacity(0.84))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background {
                        Capsule(style: .continuous).fill(Color.white.opacity(0.10))
                    }
                    .overlay {
                        Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                    }
                }
                .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: motionPolicy.shouldReduceMotion))
            } else {
                Text("Step 1 of \(totalSteps)")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.72))
            }

            Spacer()

            if step < totalSteps - 1 {
                let skipAction = OnboardingSkipAction.resolve(
                    isReopenedFromSettings: isReturningUser,
                    hasEdits: coordinator.settings != initialSettings
                )
                Button {
                    SoundEngine.shared.stopAll()
                    isPlayingLogoAudio = false
                    if skipAction.shouldResetToDefaults {
                        coordinator.settings = AppSettings.default
                    }
                    coordinator.completeOnboarding()
                    onFinish()
                } label: {
                    Text(skipAction.buttonTitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.76))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
                .accessibilityLabel(skipAction.accessibilityLabel)
            }

            Button {
                if step == totalSteps - 1 {
                    SoundEngine.shared.stopAll()
                    isPlayingLogoAudio = false
                    coordinator.completeOnboarding()
                    SoundEngine.shared.playCue(.reminderTicked, volume: 0.55, respectsSyncDelay: false)
                    onFinish()
                } else {
                    withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.onboardingWelcomeButton) {
                        step += 1
                    }
                    SoundEngine.shared.playCue(.holdOrbTap, volume: 0.45, respectsSyncDelay: false)
                }
            } label: {
                HStack(spacing: 7) {
                    Text(step == totalSteps - 1 ? "Start Using Standoo" : (step == 0 ? "Get Started" : "Continue"))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    Image(systemName: step == totalSteps - 1 ? "checkmark" : "arrow.right")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundStyle(DesignTokens.ctaInk)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background {
                    Capsule(style: .continuous)
                        .fill(DesignTokens.ctaTeal)
                        .shadow(color: DesignTokens.accentMint.opacity(0.32), radius: 12, x: 0, y: 4)
                }
            }
            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: motionPolicy.shouldReduceMotion))
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - Helpers

    private func triggerOnboardingLogoEasterEgg() {
        guard !isLogoAudioMuted else { return }
        onboardingTrackIndex = (onboardingTrackIndex % 4) + 1
        logoPlaybackSequence &+= 1
        let sequence = logoPlaybackSequence
        isPlayingLogoAudio = true
        withAnimation(motionPolicy.shouldReduceMotion ? nil : MotionTokens.onboardingWelcomeQuick) {
            riseNoteTrigger &+= 1
        }
        SoundEngine.shared.playOnboardingTrack(
            onboardingTrackIndex,
            volume: 0.45,
            onBeat: { _ in
                guard !motionPolicy.shouldReduceMotion else { return }
                withAnimation(MotionTokens.onboardingWelcomeQuick) {
                    logoBeatPulse = 1.07
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    withAnimation(MotionTokens.onboardingWelcomeLogo) {
                        logoBeatPulse = 1.0
                    }
                }
            },
            onComplete: {
                if logoPlaybackSequence == sequence {
                    isPlayingLogoAudio = false
                }
            }
        )
    }

    private func featureChip(icon: String, label: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DesignTokens.accentMint)
                .decorativeAccessibilityHidden()
            Text(label)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.90))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            Capsule(style: .continuous).fill(Color.white.opacity(0.10))
        }
        .overlay {
            Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
        }
    }

    private func onboardingToggleRow(title: String, subtitle: String, icon: String, color: Color, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            SettingsIconBadge(symbol: icon, color: color, size: 28, isActive: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.66))
            }
            Spacer()
            HiddenLabelToggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(DesignTokens.accentMint)
        }
        .padding(.vertical, 10)
    }

    private func permissionPillCard(
        title: String,
        subtitle: String,
        granted: Bool,
        isWarning: Bool,
        buttonTitle: String,
        footerNotice: String?,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: granted ? "checkmark.circle.fill" : (isWarning ? "exclamationmark.triangle.fill" : "circle.dashed"))
                    .font(.system(size: 16))
                    .foregroundStyle(granted ? DesignTokens.accentMint : (isWarning ? DesignTokens.accentAmber : Color.white.opacity(0.55)))
                    .decorativeAccessibilityHidden()
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.64))
                }
                Spacer()
                if granted {
                    Text("Granted")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(DesignTokens.accentMint)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background {
                            Capsule().fill(DesignTokens.accentMint.opacity(0.16))
                        }
                        .overlay {
                            Capsule().strokeBorder(DesignTokens.accentMint.opacity(0.32), lineWidth: 1)
                        }
                } else {
                    Button(buttonTitle, action: action)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background {
                            Capsule().fill(Color.white.opacity(0.18))
                        }
                        .buttonStyle(.pressShrink(scale: 0.92, reduceMotion: motionPolicy.shouldReduceMotion))
                }
            }
            if let footerNotice {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DesignTokens.overlayAmber)
                        .decorativeAccessibilityHidden()
                    Text(footerNotice)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignTokens.overlayAmber.opacity(0.12))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(DesignTokens.overlayAmber.opacity(0.30), lineWidth: 1)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
        }
    }

    private var calendarActionLabel: String {
        switch permissions.calendarState {
        case .granted: return "Granted"
        case .notDetermined: return "Allow"
        case .denied, .restricted: return "Settings"
        }
    }

    private var selectedAnimatedPreset: AnimatedBackgroundPreset {
        if case .animated(let preset) = coordinator.settings.coverBackground {
            return preset
        }
        return .aurora
    }

    private func presetSwatch(_ preset: AnimatedBackgroundPreset) -> Color {
        switch preset {
        case .aurora: return DesignTokens.accentTeal
        case .vortex: return DesignTokens.accentIndigo
        case .nebula: return DesignTokens.accentOrchid
        case .galaxy: return Color(red: 0.25, green: 0.35, blue: 0.78)
        case .oceanDrift: return Color(red: 0.14, green: 0.58, blue: 0.72)
        case .warmDusk: return DesignTokens.accentWarmAmber
        }
    }

    private func textureSwatch(_ tex: SplitTexturePreset) -> Color {
        switch tex {
        case .cuttingMatGreen: return Color(red: 0.12, green: 0.38, blue: 0.32)
        case .leatherDark: return Color(red: 0.24, green: 0.16, blue: 0.13)
        case .linen: return Color(red: 0.42, green: 0.40, blue: 0.36)
        case .brushedMetal: return Color(red: 0.48, green: 0.52, blue: 0.58)
        default: return DesignTokens.accentTeal
        }
    }
}
