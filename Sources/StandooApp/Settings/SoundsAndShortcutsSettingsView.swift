import AppKit
import Carbon
import Observation
import StandooCore
import SwiftUI

struct SoundsAndShortcutsSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    private let a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var recorder = NativeShortcutRecorder()
    @State private var validationErrors: [HotKeySlot: String] = [:]

    var body: some View {
        SettingsPageContainer(tab: .soundsAndShortcuts) {
            // Sound Effects
            SettingsSectionCard(
                "Sound Effects & Volume",
                footer: "Gentle chimes generated locally on your Mac with minimal battery impact."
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

                SettingsRow(title: "Break Chime Volume", subtitle: "Adjusts volume for break chimes and break previews.") {
                    HStack(spacing: 10) {
                        Image(systemName: volumeSymbol(for: coordinator.settings.soundVolume))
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

            // Wellness Cue Preview Bar
            SettingsSectionCard("Preview Wellness Sounds") {
                SettingsRow(title: "Wellness Volume", subtitle: "Synced with Wellness Reminders audio level.") {
                    HStack(spacing: 10) {
                        Image(systemName: volumeSymbol(for: coordinator.settings.wellness.soundVolume))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DesignTokens.accentOrchid)
                            .frame(width: 20)
                        Slider(value: $coordinator.settings.wellness.soundVolume, in: 0.0...1.0, step: 0.0078125)
                            .frame(width: 220)
                            .tint(DesignTokens.accentOrchid)
                        Text("\(Int(round(coordinator.settings.wellness.soundVolume * 100)))%")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                }
                SettingsRowDivider()
                HStack(spacing: 10) {
                    cueButton(label: "Blink", icon: "eye", color: Color(red: 0.91, green: 0.43, blue: 0.56), cue: .blink)
                    cueButton(label: "Posture", icon: "figure.seated.side", color: DesignTokens.accentOrchid, cue: .posture)
                    cueButton(label: "Stand-Up", icon: "figure.stand", color: DesignTokens.accentWarmAmber, cue: .standUp)
                    cueButton(label: "Unfold", icon: "sparkles", color: DesignTokens.accentIndigo, cue: .customUnfold)
                    cueButton(label: "Checked", icon: "checkmark.circle.fill", color: DesignTokens.accentMint, cue: .reminderTicked)
                }
                .padding(.vertical, 10)

                if coordinator.isScreenCaptureActive && coordinator.settings.wellness.muteDuringScreenRecording {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform.slash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DesignTokens.accentAmber)
                            .decorativeAccessibilityHidden()
                        Text("Screen recording detected — automatic wellness cues are muted, but previews always play.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 8)
                }
            }

            // Global Keyboard Shortcuts
            SettingsSectionCard(
                "Global Keyboard Shortcuts",
                footer: "Click any shortcut to record a new key combination (Esc cancels). "
                    + "Standoo's own global shortcuts never trigger the typing-hold Smart Pause check.",
                headerTrailing: {
                    Button("Reset All Defaults") {
                        stopRecording()
                        validationErrors.removeAll()
                        coordinator.settings.hotKeys = .default
                    }
                    .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(DesignTokens.accentTeal)
                },
                content: {
                    ForEach(Array(HotKeySlot.allCases.enumerated()), id: \.element.id) { idx, slot in
                        if idx > 0 { SettingsRowDivider() }
                        hotKeyRow(for: slot)
                    }
                })
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func volumeSymbol(for value: Double) -> String {
        if value <= 0.01 { return "speaker.slash.fill" }
        if value < 0.34 { return "speaker.wave.1.fill" }
        if value < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func soundPickerRow(title: String, icon: String, color: Color, selection: Binding<SoundChoice>) -> some View {
        SettingsRow(title: title, icon: icon, iconColor: color) {
            HStack(spacing: 8) {
                HiddenLabelPicker(title, selection: selection) {
                    ForEach(SoundChoice.allCases) { sound in
                        Text(sound.displayName).tag(sound)
                    }
                }
                .frame(width: 158)

                AccessibleIconButton(
                    accessibilityLabel: "Preview \(title)",
                    help: "Preview \(title)",
                    minHitTarget: 24
                ) {
                    SoundEngine.shared.play(selection.wrappedValue, volume: coordinator.settings.soundVolume, isPreview: true)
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
            SoundEngine.shared.playCue(cue, volume: coordinator.settings.wellness.soundVolume, respectsSyncDelay: false, isPreview: true)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
                    .decorativeAccessibilityHidden()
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
        .accessibilityLabel("Audition \(label) cue")
    }

    private func slotIcon(for slot: HotKeySlot) -> String {
        switch slot {
        case .toggleQuickLook: return "menubar.arrow.up.rectangle"
        case .startNextBreak: return "eye"
        case .startCustomBreak: return "timer"
        case .togglePause: return "pause.circle"
        case .restartCycle: return "arrow.counterclockwise"
        case .skipOrEndBreak: return "forward.end"
        case .postponeBreak: return "clock.arrow.circlepath"
        case .focusActiveHUD: return "macwindow.on.rectangle"
        }
    }

    private func hotKeyRow(for slot: HotKeySlot) -> some View {
        let binding = coordinator.settings.hotKeys[slot]
        let isRecording = recorder.activeSlot == slot
        let status = coordinator.hotKeyStatuses[HotKeyAction(slot: slot)]
        let validationError = validationErrors[slot]

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                SettingsIconBadge(symbol: slotIcon(for: slot), color: DesignTokens.accentTeal, size: 26, isActive: binding.isEnabled && binding.isAssigned)

                HStack(spacing: 6) {
                    Text(slot.displayName)
                        .font(.system(size: 13, weight: .medium))
                    if case .conflict = status {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(DesignTokens.accentAmber)
                            .help("Shortcut conflict: already claimed by macOS or another app.")
                    }
                }

                Spacer(minLength: 8)

                Button {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording(for: slot)
                    }
                } label: {
                    Text(pillTitle(binding: binding, isRecording: isRecording))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isRecording ? DesignTokens.accentTeal : (binding.isAssigned && binding.isEnabled ? .primary : .secondary))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .frame(minWidth: 112)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    isRecording
                                        ? DesignTokens.accentTeal.opacity(0.16)
                                        : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.90))
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(
                                    isRecording ? DesignTokens.accentTeal : DesignTokens.hairlineBorder(for: colorScheme),
                                    lineWidth: 1
                                )
                        )
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.08), radius: 2, x: 0, y: 1)
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
                .help(isRecording ? "Press a modifier + key chord, or Esc to cancel" : "Click to record a new shortcut")
                .accessibilityLabel("\(slot.displayName) shortcut: \(pillTitle(binding: binding, isRecording: isRecording))")

                ScopedRowActionButton("Clear", accessibilityLabel: "Clear \(slot.displayName) shortcut") {
                    if isRecording { stopRecording() }
                    validationErrors[slot] = nil
                    coordinator.settings.hotKeys[slot] = .unassigned
                }
                .controlSize(.small)
                .minimumHitTarget()
                .disabled(!binding.isAssigned)

                ScopedRowActionButton("Reset", accessibilityLabel: "Reset \(slot.displayName) shortcut") {
                    if isRecording { stopRecording() }
                    validationErrors[slot] = nil
                    coordinator.settings.hotKeys[slot] = slot.defaultBinding
                }
                .controlSize(.small)
                .minimumHitTarget()
                .disabled(binding == slot.defaultBinding)

                HiddenLabelToggle(
                    "Enable \(slot.displayName)",
                    isOn: Binding(
                        get: { coordinator.settings.hotKeys[slot].isEnabled },
                        set: { enabled in
                            coordinator.settings.hotKeys[slot].isEnabled = enabled
                        }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(DesignTokens.accentTeal)
                .disabled(!binding.isAssigned)
            }

            if let validationError {
                InlineValidationMessage(message: validationError)
                    .padding(.leading, 36)
            } else if case .conflict(let osStatus) = status {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Shortcut couldn't be registered because it's already in use by macOS or another app. Click the shortcut to record a different one.")
                        .font(.caption)
                        .foregroundStyle(DesignTokens.accentAmber)
                    TechnicalDetailsDisclosure("System registration error code: OSStatus \(osStatus)")
                }
                .padding(.leading, 36)
            }
        }
        .padding(.vertical, 9)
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
@Observable
private final class NativeShortcutRecorder {
    var activeSlot: HotKeySlot?
    @ObservationIgnored private var monitor: Any?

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
        let keyLabel =
            specialKeyLabel(for: keyCode)
            ?? translateKeyCode(keyCode)
            ?? "Key\(keyCode)"
        return modSymbols + keyLabel
    }

    private static func translateKeyCode(_ keyCode: UInt32) -> String? {
        guard let inputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
            let layoutDataRef = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData)
        else {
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
