import AppKit
import Carbon
import Observation
import StandooCore
import SwiftUI

struct SoundsAndShortcutsSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    private let soundLibrary = CustomSoundLibraryManager.shared
    private let a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(SettingsUndoBuffer.self) private var undoBuffer: SettingsUndoBuffer?
    @State private var recorder = NativeShortcutRecorder()
    @State private var validationErrors: [HotKeySlot: String] = [:]

    private let customBreakDurationOptions: [Int] = [60, 120, 180, 300, 600, 900]
    private let postponeDurationOptions: [Int] = [60, 120, 300, 600, 900]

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

            // Custom Sound Library
            CustomSoundLibrarySection(
                library: soundLibrary,
                previewVolume: coordinator.settings.soundVolume
            )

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
                    cueButton(label: "Blink", icon: "eye", color: DesignTokens.accentMagenta, cue: .blink)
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
                        let previousHotKeys = coordinator.settings.hotKeys
                        coordinator.settings.hotKeys = .default
                        if previousHotKeys != .default {
                            undoBuffer?.register(message: "Reset all shortcuts to defaults") {
                                coordinator.settings.hotKeys = previousHotKeys
                            }
                        }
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
                    SettingsRowDivider()
                    shortcutDurationRow(
                        title: "Custom break shortcut duration",
                        subtitle: "Duration used when triggering Start Custom Break via shortcut.",
                        icon: "timer",
                        color: DesignTokens.accentTeal,
                        options: customBreakDurationOptions,
                        selection: $coordinator.settings.hotKeys.customBreakShortcutSeconds
                    )
                    SettingsRowDivider()
                    shortcutDurationRow(
                        title: "Postpone shortcut duration",
                        subtitle: "Delay added when triggering Postpone Break via shortcut.",
                        icon: "clock.arrow.circlepath",
                        color: DesignTokens.accentIndigo,
                        options: postponeDurationOptions,
                        selection: $coordinator.settings.hotKeys.postponeShortcutSeconds
                    )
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
                SoundChoiceMenuPicker(
                    title: title,
                    selection: selection,
                    library: soundLibrary,
                    minWidth: 168
                )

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
                        .background {
                            Capsule(style: .continuous).fill(color.opacity(0.14))
                        }
                }
                .buttonStyle(.pressShrink(scale: 0.90, reduceMotion: a11y.isReduceMotionEnabled))
                .disabled(selection.wrappedValue == .none)
                .opacity(selection.wrappedValue == .none ? 0.35 : 1.0)
            }
        }
    }

    private func shortcutDurationRow(
        title: String,
        subtitle: String,
        icon: String,
        color: Color,
        options: [Int],
        selection: Binding<Int>
    ) -> some View {
        SettingsRow(title: title, subtitle: subtitle, icon: icon, iconColor: color) {
            HiddenLabelPicker(title, selection: selection) {
                ForEach(options, id: \.self) { seconds in
                    Text(formatDurationMinutes(seconds)).tag(seconds)
                }
            }
            .frame(width: 112)
        }
    }

    private func formatDurationMinutes(_ seconds: Int) -> String {
        let mins = max(1, seconds / 60)
        return "\(mins) min"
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
            .background {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(color.opacity(colorScheme == .dark ? 0.14 : 0.09))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(color.opacity(0.24), lineWidth: 0.75)
            }
        }
        .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
        .accessibilityLabel("Audition \(label) cue")
    }

    private func slotIcon(for slot: HotKeySlot) -> String {
        switch slot {
        case .toggleQuickLook: return "menubar.arrow.up.rectangle"
        case .startNextBreak: return "eye"
        case .startStandBreak: return "figure.stand"
        case .startLongBreak: return "cup.and.saucer"
        case .startCustomBreak: return "timer"
        case .togglePause: return "pause.circle"
        case .restartCycle: return "arrow.counterclockwise"
        case .skipOrEndBreak: return "forward.end"
        case .postponeBreak: return "clock.arrow.circlepath"
        case .focusActiveHUD: return "macwindow.on.rectangle"
        }
    }

    private func slotTitle(for slot: HotKeySlot) -> String {
        switch slot {
        case .startCustomBreak:
            return "\(slot.displayName) (\(formatDurationMinutes(coordinator.settings.hotKeys.customBreakShortcutSeconds)))"
        case .postponeBreak:
            return "\(slot.displayName) (+\(formatDurationMinutes(coordinator.settings.hotKeys.postponeShortcutSeconds)))"
        default:
            return slot.displayName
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
                    Text(slotTitle(for: slot))
                        .font(.system(size: 13, weight: .medium))
                    if case .conflict = status {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(DesignTokens.accentAmber)
                            .help("Shortcut conflict: already claimed by macOS or another app.")
                    }
                }

                Spacer(minLength: 8)

                // Control 1: Recorder pill with inline clear button + compact overflow menu
                HStack(spacing: 4) {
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
                            .frame(minWidth: 116)
                    }
                    .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
                    .help(isRecording ? "Press a modifier + key chord, or Esc to cancel" : "Click to record a new shortcut")
                    .accessibilityLabel("\(slot.displayName) shortcut: \(pillTitle(binding: binding, isRecording: isRecording))")

                    if binding.isAssigned && !isRecording {
                        AccessibleIconButton(
                            accessibilityLabel: "Clear \(slot.displayName) shortcut",
                            help: "Clear shortcut",
                            minHitTarget: 24
                        ) {
                            validationErrors[slot] = nil
                            coordinator.settings.hotKeys[slot] = .unassigned
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
                    }

                    Menu {
                        Button("Clear") {
                            if isRecording { stopRecording() }
                            validationErrors[slot] = nil
                            coordinator.settings.hotKeys[slot] = .unassigned
                        }
                        .disabled(!binding.isAssigned)

                        Button("Reset to Default") {
                            if isRecording { stopRecording() }
                            validationErrors[slot] = nil
                            coordinator.settings.hotKeys[slot] = slot.defaultBinding
                        }
                        .disabled(binding == slot.defaultBinding)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("More actions for \(slot.displayName)")
                }
                .padding(.trailing, 4)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            isRecording
                                ? DesignTokens.accentTeal.opacity(0.16)
                                : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.90))
                        )
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            isRecording ? DesignTokens.accentTeal : DesignTokens.hairlineBorder(for: colorScheme),
                            lineWidth: 1
                        )
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.08), radius: 2, x: 0, y: 1)
                .background {
                    ActivePillAnchorView(isActive: isRecording) { view in
                        recorder.activeControlView = view
                    }
                }

                // Control 2: Enable switch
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
            if recorder.liveModifiers != 0 {
                return "\(ShortcutValidator.modifierSymbols(for: recorder.liveModifiers))…"
            }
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
                stopRecording()
            case .failure(let error):
                validationErrors[slot] = error.message
            }
        } onCancel: {
            stopRecording()
        }
    }

    private func stopRecording() {
        recorder.stop()
        coordinator.setHotKeysSuspended(false)
    }
}

private struct ActivePillAnchorView: NSViewRepresentable {
    let isActive: Bool
    let onAnchorChanged: (NSView?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        if isActive {
            DispatchQueue.main.async { onAnchorChanged(view) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if isActive {
            DispatchQueue.main.async { onAnchorChanged(nsView) }
        }
    }
}

@MainActor
@Observable
private final class NativeShortcutRecorder {
    var activeSlot: HotKeySlot?
    var liveModifiers: UInt32 = 0
    @ObservationIgnored weak var activeControlView: NSView?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var flagsMonitor: Any?
    @ObservationIgnored private var mouseMonitor: Any?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var cancelHandler: (() -> Void)?

    deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func beginRecording(
        slot: HotKeySlot,
        onCapture: @escaping (UInt32, UInt32) -> Void,
        onCancel: @escaping () -> Void
    ) {
        stop()
        activeSlot = slot
        liveModifiers = 0
        cancelHandler = onCancel

        let resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.triggerCancelIfActive()
            }
        }
        let resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.triggerCancelIfActive()
            }
        }
        observers = [resignActiveObserver, resignKeyObserver]

        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self, self.activeSlot == slot else { return event }
            let mods = Self.carbonModifiers(from: event.modifierFlags)
            Task { @MainActor [weak self] in
                guard let self, self.activeSlot == slot else { return }
                self.liveModifiers = mods
            }
            return event
        }

        mouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.activeSlot == slot else { return event }
            if let anchor = self.activeControlView, anchor.window === event.window {
                let pointInAnchor = anchor.convert(event.locationInWindow, from: nil)
                if anchor.bounds.contains(pointInAnchor) {
                    return event
                }
            }
            Task { @MainActor [weak self] in
                self?.triggerCancelIfActive()
            }
            return event
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard self?.activeSlot == slot else { return event }
            if event.isARepeat { return nil }

            let keyCode = UInt32(event.keyCode)
            // Escape (keyCode 53) cancels recording without modifying the stored binding.
            if keyCode == 53 {
                Task { @MainActor [weak self] in
                    self?.triggerCancelIfActive()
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
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
            self.flagsMonitor = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        cancelHandler = nil
        activeControlView = nil
        activeSlot = nil
        liveModifiers = 0
    }

    private func triggerCancelIfActive() {
        guard activeSlot != nil else { return }
        let handler = cancelHandler
        stop()
        handler?()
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
