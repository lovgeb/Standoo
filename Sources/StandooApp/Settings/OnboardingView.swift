import StandooCore
import SwiftUI

struct OnboardingView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject var permissions: SystemPermissionsManager
    let onFinish: () -> Void
    @State private var step = 0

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
        VStack(spacing: 0) {
            ZStack {
                AnimatedBackgroundView(preset: .aurora)
                    .frame(height: 144)
                VStack(spacing: 8) {
                    Image(systemName: headerIcon)
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(DesignTokens.accentMint)
                    Text(headerTitle)
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                switch step {
                case 0:
                    Text("Standoo gently protects your eyes and posture without breaking your flow.")
                        .font(.headline)
                    Text(
                        "Built around the 20-20-20 rule and regular stand-up resets, it automatically pauses during "
                            + "meetings, video playback, screen recordings, typing, and deep-focus apps."
                    )
                        .foregroundStyle(.secondary)
                case 1:
                    Text("Choose your daily rhythm").font(.headline)
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(builtInPresets) { preset in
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
                                        if coordinator.settings.preset == preset {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(DesignTokens.accentTeal)
                                        }
                                    }
                                    .padding(9)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10).fill(
                                            coordinator.settings.preset == preset
                                                ? DesignTokens.accentTeal.opacity(0.14)
                                                : Color.primary.opacity(0.04)
                                        )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                case 2:
                    Text("Smart Pause & Wellness").font(.headline)
                    Toggle("Pause automatically during meetings & calls", isOn: $coordinator.settings.pauseDuringMeetings)
                    Toggle("Hold off breaks while typing or dragging", isOn: $coordinator.settings.holdWhileTypingOrDragging)
                    Divider().padding(.vertical, 2)
                    Toggle(
                        "Enable Blink reminders (every \(coordinator.settings.wellness.blink.intervalMinutes) min)",
                        isOn: $coordinator.settings.wellness.blink.isEnabled
                    )
                    Toggle(
                        "Enable Posture checks (every \(coordinator.settings.wellness.posture.intervalMinutes) min)",
                        isOn: $coordinator.settings.wellness.posture.isEnabled
                    )
                    Toggle(
                        "Enable Stand-Up nudge every \(coordinator.settings.wellness.standUp.intervalMinutes) min",
                        isOn: $coordinator.settings.wellness.standUp.isEnabled
                    )
                case 3:
                    Text("Startup & Optional Permissions").font(.headline)
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Launch Standoo at login", isOn: Binding(
                            get: { permissions.launchAtLoginStatus.isEffectivelyEnabled },
                            set: { enabled in
                                coordinator.setLaunchAtLogin(enabled)
                            }
                        ))
                        if let message = permissions.launchAtLoginMessage {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(DesignTokens.accentAmber)
                        }
                    }
                    Divider().padding(.vertical, 2)
                    Text("All macOS permissions below are strictly optional — you can continue without enabling any of them.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    optionalPermissionRow(
                        title: "Screen Recording",
                        subtitle: "Slides your live desktop apart in Split the Screen mode.",
                        isGranted: permissions.screenRecordingGranted,
                        isWarning: false,
                        buttonTitle: permissions.screenRecordingGranted ? "Granted" : "Request Access",
                        action: { permissions.requestScreenRecordingAccess() }
                    )
                    optionalPermissionRow(
                        title: "Calendar Access",
                        subtitle: "Pauses breaks automatically during active calendar meetings.",
                        isGranted: permissions.calendarState == .granted,
                        isWarning: permissions.calendarState == .denied || permissions.calendarState == .restricted,
                        buttonTitle: calendarActionLabel,
                        action: { permissions.requestCalendarAccess() }
                    )
                    optionalPermissionRow(
                        title: "Automation",
                        subtitle: "Used for AppleScript break hooks and opt-in browser domain stats.",
                        isGranted: permissions.aggregateAutomationState == .granted,
                        isWarning: permissions.aggregateAutomationState == .denied,
                        buttonTitle: "Open Settings",
                        action: {
                            permissions.openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                        }
                    )
                default:
                    Text("You're all set!").font(.headline)
                    Text("Look for the eye icon in your menu bar to open Quick Look, check your Screen Score, start a custom break, or open Settings anytime.")
                        .foregroundStyle(.secondary)
                    Button("Try an 8-second Break Preview") {
                        coordinator.previewBreakScreen()
                    }
                    .controlSize(.small)
                }
                Spacer()
            }
            .padding(24)

            Divider()
            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<5, id: \.self) { idx in
                        Circle()
                            .fill(idx == step ? DesignTokens.accentTeal : Color.primary.opacity(0.18))
                            .frame(width: 7, height: 7)
                    }
                }
                Spacer()
                if step > 0 {
                    Button("Back") { step -= 1 }
                }
                Button(step == 4 ? "Start Using Standoo" : "Continue") {
                    if step == 4 {
                        coordinator.completeOnboarding()
                        onFinish()
                    } else {
                        step += 1
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.accentTeal)
            }
            .padding(16)
        }
        .frame(width: 640, height: 520)
        .onAppear {
            permissions.refreshAll(browserPreferences: coordinator.settings.browserTracking)
        }
    }

    private func optionalPermissionRow(
        title: String,
        subtitle: String,
        isGranted: Bool,
        isWarning: Bool,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: isGranted ? "checkmark.circle.fill" : (isWarning ? "exclamationmark.triangle.fill" : "circle.dashed"))
                .foregroundStyle(isGranted ? DesignTokens.accentMint : (isWarning ? DesignTokens.accentAmber : .secondary))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.medium))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(buttonTitle, action: action)
                .controlSize(.small)
                .disabled(isGranted && buttonTitle == "Granted")
        }
        .padding(.vertical, 2)
    }

    private var calendarActionLabel: String {
        switch permissions.calendarState {
        case .granted: return "Granted"
        case .notDetermined: return "Grant Access"
        case .denied, .restricted: return "Open Settings"
        }
    }

    private var headerIcon: String {
        switch step {
        case 0: return "eye"
        case 1: return "figure.stand"
        case 2: return "brain.head.profile"
        case 3: return "lock.shield"
        default: return "checkmark.seal.fill"
        }
    }

    private var headerTitle: String {
        switch step {
        case 0: return "Welcome to Standoo"
        case 1: return "Your Healthy Rhythm"
        case 2: return "Smart Timing"
        case 3: return "Startup & Permissions"
        default: return "Ready in the Menu Bar"
        }
    }
}
