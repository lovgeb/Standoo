import StandooCore
import SwiftUI

struct SoundsAndShortcutsSettingsView: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        Form {
            Section("Sound Effects") {
                soundPicker(title: "Pre-break chime", selection: $coordinator.settings.preBreakSound)
                soundPicker(title: "Break start sound", selection: $coordinator.settings.breakStartSound)
                soundPicker(title: "Break end sound", selection: $coordinator.settings.breakEndSound)
                HStack {
                    Text("Volume")
                    Slider(value: $coordinator.settings.soundVolume, in: 0.0...1.0)
                    Text("\(Int(coordinator.settings.soundVolume * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 36, alignment: .trailing)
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
                hotKeyRow(title: "Skip / End Current Break", binding: $coordinator.settings.hotKeys.skipOrEndBreak)
                hotKeyRow(title: "Postpone Break (+5m)", binding: $coordinator.settings.hotKeys.postponeBreak)
                hotKeyRow(title: "Focus Active HUD", binding: $coordinator.settings.hotKeys.focusActiveHUD)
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
            Button("Play") {
                SoundEngine.shared.play(selection.wrappedValue, volume: coordinator.settings.soundVolume)
            }
            .controlSize(.small)
            .disabled(selection.wrappedValue == .none)
        }
    }

    private func hotKeyRow(title: String, binding: Binding<HotKeyBinding>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(binding.wrappedValue.displayLabel)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
            Toggle("", isOn: binding.isEnabled)
                .labelsHidden()
        }
    }
}
