import Carbon
import Foundation
import StandooCore

public enum HotKeyAction: UInt32, CaseIterable {
    case toggleQuickLook = 1
    case startNextBreak = 2
    case startCustomBreak = 3
    case togglePause = 4
    case restartCycle = 5
    case skipOrEndBreak = 6
    case postponeBreak = 7
    case focusActiveHUD = 8
}

public final class GlobalHotKeyManager {
    public static let shared = GlobalHotKeyManager()

    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private var handler: ((HotKeyAction) -> Void)?

    private static let signature: OSType = 0x5354_4E44 // "STND"

    private init() {
        installEventHandler()
    }

    deinit {
        unregisterAll()
        if let ref = eventHandlerRef {
            RemoveEventHandler(ref)
        }
    }

    public func configure(config: HotKeysConfig, onTrigger: @escaping (HotKeyAction) -> Void) {
        self.handler = onTrigger
        unregisterAll()

        register(action: .toggleQuickLook, binding: config.toggleQuickLook)
        register(action: .startNextBreak, binding: config.startNextBreak)
        register(action: .startCustomBreak, binding: config.startCustomBreak)
        register(action: .togglePause, binding: config.togglePause)
        register(action: .restartCycle, binding: config.restartCycle)
        register(action: .skipOrEndBreak, binding: config.skipOrEndBreak)
        register(action: .postponeBreak, binding: config.postponeBreak)
        register(action: .focusActiveHUD, binding: config.focusActiveHUD)
    }

    public func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func register(action: HotKeyAction, binding: HotKeyBinding) {
        guard binding.isEnabled else { return }
        var hotKeyRef: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        let status = RegisterEventHotKey(
            binding.keyCode,
            binding.modifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let ref = hotKeyRef {
            hotKeyRefs[action.rawValue] = ref
        }
    }

    private func installEventHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event = event, let userData = userData else { return noErr }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr, hotKeyID.signature == GlobalHotKeyManager.signature else {
                    return noErr
                }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                if let action = HotKeyAction(rawValue: hotKeyID.id) {
                    DispatchQueue.main.async {
                        IdleAndInputMonitor.shared.markInternalShortcutFired()
                        manager.handler?(action)
                    }
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
        if status != noErr {
            eventHandlerRef = nil
        }
    }
}
