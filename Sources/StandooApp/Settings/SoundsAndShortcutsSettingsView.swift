import StandooCore
import SwiftUI

struct SoundsAndShortcutsSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator

    @ScaledMetric(relativeTo: .caption) private var volumeLabelMinWidth: CGFloat = 36

    var body: some View {
        Form {
            Section("Sound Effects") {
                soundPicker(title: "Pre-break chime", selection: $coordinator.settings.preBreakSound)
                soundPicker(title: "Break start sound", selection: $coordinator.settings.breakStartSound)
                soundPicker(title: "Break end sound", selection: $coordinator.settings.breakEndSound)
                HStack {
                    Text("Volume")
                    Slider(value: $coordinator.settings.soundVolume, in: 0.0...1.0) {
                        Text("Sound volume")
                    }
                    .accessibilityLabel("Sound volume")
                    .accessibilityValue("\(Int(coordinator.settings.soundVolume * 100)) percent")
                    Text("\(Int(coordinator.settings.soundVolume * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(minWidth: volumeLabelMinWidth, alignment: .trailing)
                        .decorativeAccessibilityHidden()
                }
            }

            Section("Global Keyboard Shortcuts") {
                Text("Standoo's own global shortcuts never trigger the typing-hold Smart Pause check.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                hotKeyRow(title: "Toggle Quick Look Popover", binding: $coordinator.settings.hotKeys.toggleQuickLook)
                hotKeyRow(title: "Start Next Break", binding: $coordinator.settings.hotKeys.startNextBreak)
                hotKeyRow(title: "Start Custom Break (2m)", binding: $coordinator.settings.hotKeys.startCustomBreak)
                hotKeyRow(title: "Pause / Resume Standoo", binding: $coordinator.settings.hotKeys.togglePause)
                hotKeyRow(title: "Restart Session Cycle", binding: $coordinator.settings.hotKeys.restartCycle)
            }
        }
        .formStyle(.grouped)
    }

    private func soundPicker(title: String, selection: Binding<SoundChoice>) -> some View {
        HStack {
            Picker(title, selection: selection) {
                ForEach(SoundChoice.allCases) { sound in
                    Text(sound.displayName).tag(sound)
                }
            }
            ScopedRowActionButton("Play", accessibilityLabel: "Play \(title)") {
                SoundEngine.shared.play(selection.wrappedValue, volume: coordinator.settings.soundVolume)
            }
            .controlSize(.small)
            .minimumHitTarget()
            .disabled(selection.wrappedValue == .none)
        }
    }

    private func hotKeyRow(title: String, binding: Binding<HotKeyBinding>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(binding.wrappedValue.displayLabel)
                .font(DesignTokens.Typography.shortcutBadge)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
            HiddenLabelToggle("Enable \(title) shortcut", isOn: binding.isEnabled)
        }
    }
}
