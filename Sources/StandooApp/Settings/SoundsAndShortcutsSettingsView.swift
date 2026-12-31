import AppKit
import Carbon
import StandooCore
import SwiftUI

struct SoundsAndShortcutsSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @StateObject private var recorder = NativeShortcutRecorder()
    @State private var validationErrors: [HotKeySlot: String] = [:]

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

            Section {
                Text(
                    "Click any shortcut to record a new key combination (Esc cancels). "
                        + "Standoo's own global shortcuts never trigger the typing-hold Smart Pause check."
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(HotKeySlot.allCases) { slot in
                    hotKeyRow(for: slot)
                }

                HStack {
                    Spacer()
                    Button("Reset All Defaults") {
                        stopRecording()
                        validationErrors.removeAll()
                        coordinator.settings.hotKeys = .default
                    }
                    .controlSize(.small)
                }
            } header: {
                Text("Global Keyboard Shortcuts")
            }
        }
        .formStyle(.grouped)
        .onDisappear {
            stopRecording()
        }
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

    private func hotKeyRow(for slot: HotKeySlot) -> some View {
        let binding = coordinator.settings.hotKeys[slot]
        let isRecording = recorder.activeSlot == slot
        let status = coordinator.hotKeyStatuses[HotKeyAction(slot: slot)]
        let validationError = validationErrors[slot]

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(slot.displayName)
                if case .conflict(let osStatus) = status {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(DesignTokens.accentAmber)
                        .help("Global shortcut conflict (OSStatus \(osStatus)). This chord is already claimed by macOS or another app.")
                }
                Spacer()

                Button {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording(for: slot)
                    }
                } label: {
                    Text(pillTitle(binding: binding, isRecording: isRecording))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(isRecording ? DesignTokens.accentTeal : (binding.isAssigned ? .primary : .secondary))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .frame(minWidth: 112)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isRecording ? DesignTokens.accentTeal.opacity(0.16) : Color.primary.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(isRecording ? DesignTokens.accentTeal : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(isRecording ? "Press a modifier + key chord, or Esc to cancel" : "Click to record a new shortcut")

                Button("Clear") {
                    if isRecording { stopRecording() }
                    validationErrors[slot] = nil
                    coordinator.settings.hotKeys[slot] = .unassigned
                }
                .controlSize(.small)
                .disabled(!binding.isAssigned)

                Button("Reset") {
                    if isRecording { stopRecording() }
                    validationErrors[slot] = nil
                    coordinator.settings.hotKeys[slot] = slot.defaultBinding
                }
                .controlSize(.small)
                .disabled(binding == slot.defaultBinding)

                HiddenLabelToggle("Enable \(slot.displayName)", isOn: Binding(
                    get: { coordinator.settings.hotKeys[slot].isEnabled },
                    set: { enabled in
                        coordinator.settings.hotKeys[slot].isEnabled = enabled
                    }
                ))
                .disabled(!binding.isAssigned)
            }

            if let validationError {
                Text(validationError)
                    .font(.caption)
                    .foregroundStyle(DesignTokens.accentCoral)
            } else if case .conflict(let osStatus) = status {
                Text("Could not register shortcut (OSStatus \(osStatus)) — already in use by macOS or another app. Click the shortcut to record a different chord.")
                    .font(.caption)
                    .foregroundStyle(DesignTokens.accentAmber)
            }
        }
        .padding(.vertical, 2)
    }

    private func pillTitle(binding: HotKeyBinding, isRecording: Bool) -> String {
        if isRecording {
            return "Press Shortcut…"
        }
        if binding.isAssigned {
            return binding.displayLabel
        }
        return "Record…"
    }

    private func startRecording(for slot: HotKeySlot) {
        validationErrors[slot] = nil
        coordinator.setHotKeysSuspended(true)
        recorder.beginRecording(slot: slot) { keyCode, carbonModifiers in
            let validation = ShortcutValidator.validate(
                keyCode: keyCode,
                modifiers: carbonModifiers,
                for: slot,
                in: coordinator.settings.hotKeys
            )
            switch validation {
            case .success:
                let label = CarbonKeyLabelFormatter.format(keyCode: keyCode, modifiers: carbonModifiers)
                validationErrors[slot] = nil
                coordinator.settings.hotKeys[slot] = HotKeyBinding(
                    keyCode: keyCode,
                    modifiers: carbonModifiers,
                    displayLabel: label,
                    isEnabled: true
                )
            case .failure(let error):
                validationErrors[slot] = error.message
            }
            stopRecording()
        } onCancel: {
            stopRecording()
        }
    }

    private func stopRecording() {
        recorder.stop()
        coordinator.setHotKeysSuspended(false)
    }
}

@MainActor
private final class NativeShortcutRecorder: ObservableObject {
    @Published var activeSlot: HotKeySlot?
    private var monitor: Any?

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func beginRecording(
        slot: HotKeySlot,
        onCapture: @escaping (UInt32, UInt32) -> Void,
        onCancel: @escaping () -> Void
    ) {
        stop()
        activeSlot = slot
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard self?.activeSlot == slot else { return event }
            if event.isARepeat { return nil }

            let keyCode = UInt32(event.keyCode)
            // Escape (keyCode 53) cancels recording without modifying the stored binding.
            if keyCode == 53 {
                DispatchQueue.main.async {
                    onCancel()
                }
                return nil
            }

            let modifiers = Self.carbonModifiers(from: event.modifierFlags)
            DispatchQueue.main.async {
                onCapture(keyCode, modifiers)
            }
            return nil
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        activeSlot = nil
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        let relevant = flags.intersection(.deviceIndependentFlagsMask)
        var mask: UInt32 = 0
        if relevant.contains(.command) { mask |= ShortcutValidator.cmdKeyMask }
        if relevant.contains(.shift) { mask |= ShortcutValidator.shiftKeyMask }
        if relevant.contains(.option) { mask |= ShortcutValidator.optionKeyMask }
        if relevant.contains(.control) { mask |= ShortcutValidator.controlKeyMask }
        return mask
    }
}

private enum CarbonKeyLabelFormatter {
    static func format(keyCode: UInt32, modifiers: UInt32) -> String {
        let modSymbols = ShortcutValidator.modifierSymbols(for: modifiers)
        let keyLabel = specialKeyLabel(for: keyCode)
            ?? translateKeyCode(keyCode)
            ?? "Key\(keyCode)"
        return modSymbols + keyLabel
    }

    private static func translateKeyCode(_ keyCode: UInt32) -> String? {
        guard let inputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let layoutDataRef = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let layoutData = unsafeBitCast(layoutDataRef, to: CFData.self)
        guard let layoutPtr = CFDataGetBytePtr(layoutData) else { return nil }
        let keyboardLayout = UnsafeRawPointer(layoutPtr).assumingMemoryBound(to: UCKeyboardLayout.self)

        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var actualLength: Int = 0
        let status = UCKeyTranslate(
            keyboardLayout,
            UInt16(keyCode),
            UInt16(kUCKeyActionDisplay),
            0,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask),
            &deadKeyState,
            chars.count,
            &actualLength,
            &chars
        )
        guard status == 0, actualLength > 0 else { return nil }
        let raw = String(utf16CodeUnits: chars, count: actualLength).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return raw.uppercased()
    }

    private static func specialKeyLabel(for keyCode: UInt32) -> String? {
        switch keyCode {
        case 36: return "↩"
        case 48: return "⇥"
        case 49: return "Space"
        case 51: return "⌫"
        case 53: return "⎋"
        case 76: return "⌤"
        case 115: return "↖"
        case 116: return "⇞"
        case 117: return "⌦"
        case 119: return "↘"
        case 121: return "⇟"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        case 105: return "F13"
        case 107: return "F14"
        case 113: return "F15"
        case 106: return "F16"
        case 64: return "F17"
        case 79: return "F18"
        case 80: return "F19"
        case 90: return "F20"
        default: return nil
        }
    }
}
