import Foundation

public enum AutomationTrigger: String, Codable, CaseIterable, Identifiable {
    case breakStart
    case breakEnd
    case longBreakStart
    case longBreakEnd
    case standBreakStart
    case standBreakEnd

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .breakStart: return "Any Break Starts"
        case .breakEnd: return "Any Break Ends"
        case .longBreakStart: return "Long Break Starts"
        case .longBreakEnd: return "Long Break Ends"
        case .standBreakStart: return "Stand-Up Break Starts"
        case .standBreakEnd: return "Stand-Up Break Ends"
        }
    }
}

public enum AutomationKind: String, Codable, CaseIterable, Identifiable {
    case shortcut
    case appleScript
    case shellScript

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .shortcut: return "Apple Shortcut"
        case .appleScript: return "AppleScript"
        case .shellScript: return "Shell Script"
        }
    }
}

public struct AutomationRule: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var trigger: AutomationTrigger
    public var kind: AutomationKind
    public var payload: String
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        trigger: AutomationTrigger,
        kind: AutomationKind,
        payload: String,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.trigger = trigger
        self.kind = kind
        self.payload = payload
        self.isEnabled = isEnabled
    }
}
