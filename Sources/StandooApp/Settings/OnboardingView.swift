import StandooCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var coordinator: AppCoordinator
    let onFinish: () -> Void
    @State private var step = 0

    @ScaledMetric(relativeTo: .largeTitle) private var headerIconSize: CGFloat = 40

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                AnimatedBackgroundView(
                    preset: .aurora,
                    isPaused: $coordinator.settings.pauseAnimations,
                    showsPauseControl: true
                )
                .frame(minHeight: 150, maxHeight: 170)

                VStack(spacing: 8) {
                    Image(systemName: headerIcon)
                        .font(DesignTokens.Typography.scaledFont(size: headerIconSize, weight: .light))
                        .foregroundStyle(DesignTokens.overlayMint)
                        .decorativeAccessibilityHidden()
                    Text(headerTitle)
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, 16)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch step {
                    case 0:
                        Text("Standoo gently protects your eyes and posture without breaking your flow.")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text("Built around the 20-20-20 rule and regular stand-up resets, it automatically pauses during meetings, video playback, screen recordings, typing, and deep-focus apps.")
                            .foregroundStyle(.secondary)
                    case 1:
                        Text("Choose your daily rhythm")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        ForEach([BreakPreset.standooErgonomic, .balanced, .deepFocus, .eyeCare]) { preset in
                            let isSelected = (coordinator.settings.preset == preset)
                            Button {
                                var copy = coordinator.settings
                                preset.apply(to: &copy)
                                coordinator.settings = copy
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(preset.displayName).font(.body.weight(.semibold))
                                        Text(preset.subtitle).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(DesignTokens.textTeal)
                                            .decorativeAccessibilityHidden()
                                    }
                                }
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isSelected ? DesignTokens.textTeal.opacity(0.14) : Color.primary.opacity(0.04))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? DesignTokens.textTeal : DesignTokens.controlTrack.opacity(0.35),
                                            lineWidth: isSelected ? 1.5 : 1
                                        )
                                )
                            }
                            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 10))
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(preset.displayName), \(preset.subtitle)")
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityValue(isSelected ? "Selected" : "Not selected")
                        }
                    case 2:
                        Text("Smart Pause & Wellness")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Toggle("Pause automatically during meetings & calls", isOn: $coordinator.settings.pauseDuringMeetings)
                        Toggle("Hold off breaks while typing or dragging", isOn: $coordinator.settings.holdWhileTypingOrDragging)
                        Toggle("Enable Blink & Posture reminders", isOn: $coordinator.settings.wellness.blink.isEnabled)
                        Toggle("Enable Stand-Up nudge every 45 min", isOn: $coordinator.settings.wellness.standUp.isEnabled)
                    default:
                        Text("You're all set!")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text("Look for the eye icon in your menu bar to open Quick Look, check your Screen Score, start a custom break, or open Settings anytime.")
                            .foregroundStyle(.secondary)
                        Button("Try an 8-second Break Preview") {
                            coordinator.previewBreakScreen()
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }

            Divider()
            HStack {
                AccessibleStepIndicator(currentStep: step + 1, totalSteps: 4)
                Spacer()
                if step > 0 {
                    Button("Back") { step -= 1 }
                }
                Button(step == 3 ? "Start Using Standoo" : "Continue") {
                    if step == 3 {
                        coordinator.settings.hasCompletedOnboarding = true
                        onFinish()
                    } else {
                        step += 1
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.ctaTeal)
            }
            .padding(16)
        }
        .frame(minWidth: 640, minHeight: 480)
    }

    private var headerIcon: String {
        switch step {
        case 0: return "eye"
        case 1: return "figure.stand"
        case 2: return "brain.head.profile"
        default: return "checkmark.seal.fill"
        }
    }

    private var headerTitle: String {
        switch step {
        case 0: return "Welcome to Standoo"
        case 1: return "Your Healthy Rhythm"
        case 2: return "Smart Timing"
        default: return "Ready in the Menu Bar"
        }
    }
}
