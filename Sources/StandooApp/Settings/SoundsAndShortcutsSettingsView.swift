import StandooCore
import SwiftUI

struct SoundsAndShortcutsSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SettingsPageContainer(tab: .soundsAndShortcuts) {
            // Sound Effects
            SettingsSectionCard(
                "Sound Effects & Volume",
                footer: "Standoo synthesizes calm harmonic tones on demand at 48 kHz and powers down the audio engine 2 seconds after playback."
            ) {
                soundPickerRow(
                    title: "Pre-break chime",
                    icon: "bell.badge",
                    color: DesignTokens.accentIndigo,
                    selection: $coordinator.settings.preBreakSound
                )
                SettingsRowDivider()
                soundPickerRow(
                    title: "Break start sound",
                    icon: "play.circle",
                    color: DesignTokens.accentTeal,
                    selection: $coordinator.settings.breakStartSound
                )
                SettingsRowDivider()
                soundPickerRow(
                    title: "Break end sound",
                    icon: "checkmark.circle",
                    color: DesignTokens.accentMint,
                    selection: $coordinator.settings.breakEndSound
                )
                SettingsRowDivider()

                // LookAway 1/128 (0.0078125) step precision volume slider
                SettingsRow(title: "Master Volume", subtitle: "Fine-tuned in 1/128 increments.") {
                    HStack(spacing: 10) {
                        Image(systemName: volumeSymbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DesignTokens.accentWarmAmber)
                            .frame(width: 20)
                        Slider(value: $coordinator.settings.soundVolume, in: 0.0...1.0, step: 0.0078125)
                            .frame(width: 220)
                            .tint(DesignTokens.accentTeal)
                        Text("\(Int(round(coordinator.settings.soundVolume * 100)))%")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                }

                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Mute wellness cues during screen recording",
                    subtitle: "Automatically silences non-critical chimes while recording or sharing your screen.",
                    icon: "waveform.slash",
                    iconColor: DesignTokens.accentCoral,
                    isOn: $coordinator.settings.wellness.muteDuringScreenRecording
                )
            }

            // Phase-Locked Cue Audition Bar
            SettingsSectionCard("Audition Wellness Acoustic Cues") {
                HStack(spacing: 10) {
                    cueButton(label: "Blink", icon: "eye", color: DesignTokens.accentTeal, cue: .blink)
                    cueButton(label: "Posture", icon: "figure.seated.side", color: DesignTokens.accentOrchid, cue: .posture)
                    cueButton(label: "Stand-Up", icon: "figure.stand", color: DesignTokens.accentWarmAmber, cue: .standUp)
                    cueButton(label: "Unfold", icon: "sparkles", color: DesignTokens.accentIndigo, cue: .customUnfold)
                    cueButton(label: "Checked", icon: "checkmark.circle.fill", color: DesignTokens.accentMint, cue: .reminderTicked)
                }
                .padding(.vertical, 10)
            }

            // Global Keyboard Shortcuts
            SettingsSectionCard(
                "Global Keyboard Shortcuts",
                footer: "Standoo's own shortcuts never trigger the typing-hold Smart Pause check."
            ) {
                hotKeyRow(title: "Toggle Quick Look Popover", icon: "menubar.arrow.up.rectangle", binding: $coordinator.settings.hotKeys.toggleQuickLook)
                SettingsRowDivider()
                hotKeyRow(title: "Start Next Break", icon: "eye", binding: $coordinator.settings.hotKeys.startNextBreak)
                SettingsRowDivider()
                hotKeyRow(title: "Start Custom Break (2m)", icon: "timer", binding: $coordinator.settings.hotKeys.startCustomBreak)
                SettingsRowDivider()
                hotKeyRow(title: "Pause / Resume Standoo", icon: "pause.circle", binding: $coordinator.settings.hotKeys.togglePause)
                SettingsRowDivider()
                hotKeyRow(title: "Restart Session Cycle", icon: "arrow.counterclockwise", binding: $coordinator.settings.hotKeys.restartCycle)
            }
        }
    }

    private var volumeSymbol: String {
        let v = coordinator.settings.soundVolume
        if v <= 0.01 { return "speaker.slash.fill" }
        if v < 0.34 { return "speaker.wave.1.fill" }
        if v < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func soundPickerRow(title: String, icon: String, color: Color, selection: Binding<SoundChoice>) -> some View {
        SettingsRow(title: title, icon: icon, iconColor: color) {
            HStack(spacing: 8) {
                Picker("", selection: selection) {
                    ForEach(SoundChoice.allCases) { sound in
                        Text(sound.displayName).tag(sound)
                    }
                }
                .labelsHidden()
                .frame(width: 158)

                Button {
                    SoundEngine.shared.play(selection.wrappedValue, volume: coordinator.settings.soundVolume)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(color)
                        .frame(width: 28, height: 24)
                        .background(Capsule(style: .continuous).fill(color.opacity(0.14)))
                }
                .buttonStyle(.pressShrink(scale: 0.90, reduceMotion: a11y.isReduceMotionEnabled))
                .disabled(selection.wrappedValue == .none)
                .opacity(selection.wrappedValue == .none ? 0.35 : 1.0)
            }
        }
    }

    private func cueButton(label: String, icon: String, color: Color, cue: AcousticCue) -> some View {
        Button {
            SoundEngine.shared.playCue(cue, volume: coordinator.settings.soundVolume, respectsSyncDelay: false)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
                Text(label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(color.opacity(colorScheme == .dark ? 0.14 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(color.opacity(0.24), lineWidth: 0.75)
            )
        }
        .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
    }

    private func hotKeyRow(title: String, icon: String, binding: Binding<HotKeyBinding>) -> some View {
        SettingsRow(title: title, icon: icon, iconColor: DesignTokens.accentTeal) {
            HStack(spacing: 12) {
                Text(binding.wrappedValue.displayLabel)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(binding.wrappedValue.isEnabled ? .primary : .secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.90))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.08), radius: 2, x: 0, y: 1)

                Toggle("", isOn: binding.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(DesignTokens.accentTeal)
            }
        }
    }
}
