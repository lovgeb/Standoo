import Foundation

public enum HotKeyValidationError: Error, Equatable {
    case missingModifier
    case reservedSystemShortcut
    case duplicateShortcut(conflictingSlot: HotKeySlot)

    public var message: String {
        switch self {
        case .missingModifier:
            return "Include at least Command (⌘), Option (⌥), or Control (⌃), or use a function key."
        case .reservedSystemShortcut:
            return "This shortcut is reserved by macOS. Choose a different key combination."
        case .duplicateShortcut(let slot):
            return "Already assigned to \"\(slot.displayName)\"."
        }
    }
}

public struct ReservedShortcut: Hashable, Sendable {
    public let keyCode: UInt32
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

public enum ShortcutValidator {
    // Carbon modifier masks matching AppSettings.swift
    public static let cmdKeyMask: UInt32 = 256
    public static let shiftKeyMask: UInt32 = 512
    public static let optionKeyMask: UInt32 = 2048
    public static let controlKeyMask: UInt32 = 4096
    public static let primaryModifierMask: UInt32 = cmdKeyMask | optionKeyMask | controlKeyMask

    /// Standard macOS system chords that should never be hijacked as global hotkeys.
    public static let reservedSystemShortcuts: Set<ReservedShortcut> = [
        ReservedShortcut(keyCode: 12, modifiers: cmdKeyMask),  // ⌘Q (Quit)
        ReservedShortcut(keyCode: 13, modifiers: cmdKeyMask),  // ⌘W (Close Window)
        ReservedShortcut(keyCode: 8, modifiers: cmdKeyMask),  // ⌘C (Copy)
        ReservedShortcut(keyCode: 9, modifiers: cmdKeyMask),  // ⌘V (Paste)
        ReservedShortcut(keyCode: 7, modifiers: cmdKeyMask),  // ⌘X (Cut)
        ReservedShortcut(keyCode: 0, modifiers: cmdKeyMask),  // ⌘A (Select All)
        ReservedShortcut(keyCode: 6, modifiers: cmdKeyMask),  // ⌘Z (Undo)
        ReservedShortcut(keyCode: 4, modifiers: cmdKeyMask),  // ⌘H (Hide)
        ReservedShortcut(keyCode: 46, modifiers: cmdKeyMask),  // ⌘M (Minimize)
        ReservedShortcut(keyCode: 48, modifiers: cmdKeyMask),  // ⌘Tab (App Switcher)
        ReservedShortcut(keyCode: 49, modifiers: cmdKeyMask)  // ⌘Space (Spotlight)
    ]

    /// Carbon virtual key codes for F1 through F20.
    public static let functionKeyCodes: Set<UInt32> = [
        122,  // F1
        120,  // F2
        99,  // F3
        118,  // F4
        96,  // F5
        97,  // F6
        98,  // F7
        100,  // F8
        101,  // F9
        109,  // F10
        103,  // F11
        111,  // F12
        105,  // F13
        107,  // F14
        113,  // F15
        106,  // F16
        64,  // F17
        79,  // F18
        80,  // F19
        90  // F20
    ]

    public static func isFunctionKey(keyCode: UInt32) -> Bool {
        functionKeyCodes.contains(keyCode)
    }

    public static func hasPrimaryModifier(modifiers: UInt32) -> Bool {
        (modifiers & primaryModifierMask) != 0
    }

    public static func isReservedSystemShortcut(keyCode: UInt32, modifiers: UInt32) -> Bool {
        let normalizedModifiers = modifiers & (cmdKeyMask | shiftKeyMask | optionKeyMask | controlKeyMask)
        return reservedSystemShortcuts.contains(
            ReservedShortcut(keyCode: keyCode, modifiers: normalizedModifiers)
        )
    }

    public static func validate(
        keyCode: UInt32,
        modifiers: UInt32,
        for slot: HotKeySlot,
        in config: HotKeysConfig
    ) -> Result<Void, HotKeyValidationError> {
        let normalizedModifiers = modifiers & (cmdKeyMask | shiftKeyMask | optionKeyMask | controlKeyMask)
        if !hasPrimaryModifier(modifiers: normalizedModifiers) && !isFunctionKey(keyCode: keyCode) {
            return .failure(.missingModifier)
        }

        if isReservedSystemShortcut(keyCode: keyCode, modifiers: normalizedModifiers) {
            return .failure(.reservedSystemShortcut)
        }

        for other in HotKeySlot.allCases where other != slot {
            let existing = config[other]
            guard existing.isAssigned else { continue }
            if existing.keyCode == keyCode && existing.modifiers == normalizedModifiers {
                return .failure(.duplicateShortcut(conflictingSlot: other))
            }
        }

        return .success(())
    }

    public static func modifierSymbols(for modifiers: UInt32) -> String {
        var result = ""
        if (modifiers & controlKeyMask) != 0 { result += "⌃" }
        if (modifiers & optionKeyMask) != 0 { result += "⌥" }
        if (modifiers & shiftKeyMask) != 0 { result += "⇧" }
        if (modifiers & cmdKeyMask) != 0 { result += "⌘" }
        return result
    }
}
