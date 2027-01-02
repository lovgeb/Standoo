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
    case startStandBreak = 9
    case startLongBreak = 10

    public var slot: HotKeySlot {
        switch self {
        case .toggleQuickLook: return .toggleQuickLook
        case .startNextBreak: return .startNextBreak
        case .startStandBreak: return .startStandBreak
        case .startLongBreak: return .startLongBreak
        case .startCustomBreak: return .startCustomBreak
        case .togglePause: return .togglePause
        case .restartCycle: return .restartCycle
        case .skipOrEndBreak: return .skipOrEndBreak
        case .postponeBreak: return .postponeBreak
        case .focusActiveHUD: return .focusActiveHUD
        }
    }

    public init(slot: HotKeySlot) {
        switch slot {
        case .toggleQuickLook: self = .toggleQuickLook
        case .startNextBreak: self = .startNextBreak
        case .startStandBreak: self = .startStandBreak
        case .startLongBreak: self = .startLongBreak
        case .startCustomBreak: self = .startCustomBreak
        case .togglePause: self = .togglePause
        case .restartCycle: self = .restartCycle
        case .skipOrEndBreak: self = .skipOrEndBreak
        case .postponeBreak: self = .postponeBreak
        case .focusActiveHUD: self = .focusActiveHUD
        }
    }
}

public enum HotKeyRegistrationStatus: Equatable {
    case registered
    case disabled
    case conflict(OSStatus)

    public var isConflict: Bool {
        if case .conflict = self { return true }
        return false
    }
}

public final class GlobalHotKeyManager {
    public static let shared = GlobalHotKeyManager()

    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private var handler: ((HotKeyAction) -> Void)?
    private var lastConfig: HotKeysConfig?
    private var isSuspended: Bool = false

    private static let signature: OSType = 0x5354_4E44  // "STND"

    private init() {
        installEventHandler()
    }

    deinit {
        unregisterAll()
        if let ref = eventHandlerRef {
            RemoveEventHandler(ref)
        }
    }

    @discardableResult
    public func configure(config: HotKeysConfig, onTrigger: @escaping (HotKeyAction) -> Void) -> [HotKeyAction: HotKeyRegistrationStatus] {
        self.handler = onTrigger
        self.lastConfig = config
        if isSuspended {
            unregisterAll()
            return statusSnapshotForSuspended(config: config)
        }
        return applyRegistration(config: config)
    }

    @discardableResult
    public func setSuspended(_ suspended: Bool) -> [HotKeyAction: HotKeyRegistrationStatus] {
        isSuspended = suspended
        if suspended {
            unregisterAll()
            if let config = lastConfig {
                return statusSnapshotForSuspended(config: config)
            }
            return [:]
        } else if let config = lastConfig {
            return applyRegistration(config: config)
        }
        return [:]
    }

    public func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func statusSnapshotForSuspended(config: HotKeysConfig) -> [HotKeyAction: HotKeyRegistrationStatus] {
        var statuses: [HotKeyAction: HotKeyRegistrationStatus] = [:]
        for action in HotKeyAction.allCases {
            let binding = config[action.slot]
            statuses[action] = (binding.isEnabled && binding.isAssigned) ? .registered : .disabled
        }
        return statuses
    }

    private func applyRegistration(config: HotKeysConfig) -> [HotKeyAction: HotKeyRegistrationStatus] {
        unregisterAll()
        var statuses: [HotKeyAction: HotKeyRegistrationStatus] = [:]
        for action in HotKeyAction.allCases {
            statuses[action] = register(action: action, binding: config[action.slot])
        }
        return statuses
    }

    private func register(action: HotKeyAction, binding: HotKeyBinding) -> HotKeyRegistrationStatus {
        guard binding.isEnabled, binding.isAssigned else { return .disabled }
        if ShortcutValidator.isReservedSystemShortcut(keyCode: binding.keyCode, modifiers: binding.modifiers) {
            return .conflict(OSStatus(paramErr))
        }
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
            return .registered
        }
        return .conflict(status)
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
