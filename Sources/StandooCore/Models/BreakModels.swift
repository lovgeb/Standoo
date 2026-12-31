import Foundation

public enum BreakKind: Codable, Equatable {
    case short
    case long
    case standUp
    case custom(message: String?)
    case planned(id: UUID, name: String, icon: String)

    public var displayTitle: String {
        switch self {
        case .short: return "Eye Break"
        case .long: return "Long Break"
        case .standUp: return "Stand & Stretch"
        case .custom: return "Custom Break"
        case .planned(_, let name, _): return name
        }
    }

    public var symbolName: String {
        switch self {
        case .short: return "eye"
        case .long: return "leaf.fill"
        case .standUp: return "figure.stand"
        case .custom: return "sparkles"
        case .planned(_, _, let icon): return icon
        }
    }

    public var kindKey: String {
        switch self {
        case .short: return "short"
        case .long: return "long"
        case .standUp: return "standUp"
        case .custom: return "custom"
        case .planned: return "planned"
        }
    }

    public var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }

    public var isPlanned: Bool {
        if case .planned = self { return true }
        return false
    }
}

public struct ActiveBreakSession: Equatable {
    public var id: UUID
    public var kind: BreakKind
    public var title: String
    public var subtitle: String
    public var startedAt: Date
    public var totalDuration: Int
    public var remainingSeconds: Int
    public var isCustom: Bool
    public var canSkip: Bool
    public var skipUnlockRemaining: Int
    public var canEndEarly: Bool
    public var canPostpone: Bool
    public var savedWorkSecondsBeforeCustom: Int?
    public var isPreview: Bool
    public var isTriggeredByURL: Bool

    public init(
        id: UUID = UUID(),
        kind: BreakKind,
        title: String,
        subtitle: String,
        startedAt: Date,
        totalDuration: Int,
        remainingSeconds: Int,
        isCustom: Bool = false,
        canSkip: Bool = true,
        skipUnlockRemaining: Int = 0,
        canEndEarly: Bool = false,
        canPostpone: Bool = false,
        savedWorkSecondsBeforeCustom: Int? = nil,
        isPreview: Bool = false,
        isTriggeredByURL: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.startedAt = startedAt
        self.totalDuration = max(1, totalDuration)
        self.remainingSeconds = max(0, remainingSeconds)
        self.isCustom = isCustom
        self.canSkip = canSkip
        self.skipUnlockRemaining = max(0, skipUnlockRemaining)
        self.canEndEarly = canEndEarly
        self.canPostpone = canPostpone
        self.savedWorkSecondsBeforeCustom = savedWorkSecondsBeforeCustom
        self.isPreview = isPreview
        self.isTriggeredByURL = isTriggeredByURL
    }

    public var progress: Double {
        let elapsed = Double(totalDuration - remainingSeconds)
        return min(1.0, max(0.0, elapsed / Double(max(1, totalDuration))))
    }
}

public enum EngineState: Equatable {
    case stopped
    case running
    case preBreakWarning(nextKind: BreakKind, secondsRemaining: Int)
    case holdingForInput(nextKind: BreakKind)
    case onBreak(ActiveBreakSession)
    case smartPaused(reasons: Set<SmartPauseReason>, cooldownRemaining: Int?)
    case manualPaused(until: Date?)
    case idleAway(since: Date)
    case outsideOfficeHours

    public var statusLabel: String {
        switch self {
        case .stopped: return "Stopped"
        case .running: return "Focusing"
        case .preBreakWarning(let next, _): return "\(next.displayTitle) Soon"
        case .holdingForInput: return "Waiting for Pause"
        case .onBreak(let session): return session.title
        case .smartPaused(let reasons, let cooldown):
            if let cooldown, cooldown > 0 {
                return "Resuming in \(cooldown)s"
            }
            if let first = reasons.sorted(by: { $0.rawValue < $1.rawValue }).first {
                return first.displayName
            }
            return "Smart Paused"
        case .manualPaused: return "Paused"
        case .idleAway: return "Away"
        case .outsideOfficeHours: return "Off Hours"
        }
    }
}

public struct PlannedBreak: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var icon: String
    public var hour: Int
    public var minute: Int
    public var durationSeconds: Int
    public var weekdays: Set<Int> // 1=Sun...7=Sat
    public var isEnabled: Bool
    public var message: String

    public init(
        id: UUID = UUID(),
        name: String,
        icon: String = "cup.and.saucer.fill",
        hour: Int,
        minute: Int,
        durationSeconds: Int,
        weekdays: Set<Int> = [2, 3, 4, 5, 6],
        isEnabled: Bool = false,
        message: String = ""
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.hour = hour
        self.minute = minute
        self.durationSeconds = durationSeconds
        self.weekdays = weekdays
        self.isEnabled = isEnabled
        self.message = message
    }

    public var formattedTime: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public static let defaultSamples: [PlannedBreak] = [
        PlannedBreak(
            name: "Lunch Break",
            icon: "fork.knife",
            hour: 12,
            minute: 30,
            durationSeconds: 1800,
            weekdays: [2, 3, 4, 5, 6],
            isEnabled: false,
            message: "Step away for lunch and give your eyes a full reset."
        ),
        PlannedBreak(
            name: "Afternoon Walk",
            icon: "figure.walk",
            hour: 16,
            minute: 0,
            durationSeconds: 600,
            weekdays: [2, 3, 4, 5, 6],
            isEnabled: false,
            message: "Take a 10-minute walk and look toward the horizon."
        ),
        PlannedBreak(
            name: "End of Day",
            icon: "sunset.fill",
            hour: 18,
            minute: 30,
            durationSeconds: 300,
            weekdays: [2, 3, 4, 5, 6],
            isEnabled: false,
            message: "Wrap up your tasks and transition out of work mode."
        )
    ]
}

public enum WellnessReminderKind: String, Codable, Equatable {
    case blink
    case posture
    case standUp
    case custom

    public var defaultTitle: String {
        switch self {
        case .blink: return "Blink Reminder"
        case .posture: return "Posture Check"
        case .standUp: return "Stand Up Nudge"
        case .custom: return "Wellness Reminder"
        }
    }

    public var defaultSymbolName: String {
        switch self {
        case .blink: return "eye"
        case .posture: return "figure.seated.side"
        case .standUp: return "figure.stand"
        case .custom: return "sparkles"
        }
    }
}

public struct CustomWellnessReminder: Codable, Equatable, Identifiable {
    public var id: UUID
    public var title: String
    public var message: String
    public var symbolName: String
    public var intervalMinutes: Int
    public var size: ReminderSize
    public var position: ReminderPosition
    public var sound: SoundChoice
    public var staysUntilCheckedOff: Bool
    public var isEnabled: Bool

    public var displayTitle: String {
        title.isEmpty ? WellnessReminderKind.custom.defaultTitle : title
    }

    public init(
        id: UUID = UUID(),
        title: String,
        message: String,
        symbolName: String = "drop.fill",
        intervalMinutes: Int = 45,
        size: ReminderSize = .medium,
        position: ReminderPosition = .topCenter,
        sound: SoundChoice = .waterDrop,
        staysUntilCheckedOff: Bool = false,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.symbolName = symbolName
        self.intervalMinutes = max(1, intervalMinutes)
        self.size = size
        self.position = position
        self.sound = sound
        self.staysUntilCheckedOff = staysUntilCheckedOff
        self.isEnabled = isEnabled
    }

    public func toDueReminder(sourceId: String, triggeredAt: Date) -> DueWellnessReminder {
        DueWellnessReminder(
            sourceId: sourceId,
            kind: .custom,
            title: displayTitle,
            message: message,
            symbolName: symbolName,
            sound: sound,
            size: size,
            position: position,
            staysUntilCheckedOff: staysUntilCheckedOff,
            triggeredAt: triggeredAt
        )
    }
}

public struct DueWellnessReminder: Equatable, Identifiable {
    public var id: UUID
    public var sourceId: String
    public var kind: WellnessReminderKind
    public var title: String
    public var message: String
    public var symbolName: String
    public var sound: SoundChoice
    public var size: ReminderSize
    public var position: ReminderPosition
    public var staysUntilCheckedOff: Bool
    public var triggeredAt: Date

    public init(
        id: UUID = UUID(),
        sourceId: String,
        kind: WellnessReminderKind,
        title: String,
        message: String,
        symbolName: String,
        sound: SoundChoice,
        size: ReminderSize,
        position: ReminderPosition,
        staysUntilCheckedOff: Bool,
        triggeredAt: Date
    ) {
        self.id = id
        self.sourceId = sourceId
        self.kind = kind
        self.title = title
        self.message = message
        self.symbolName = symbolName
        self.sound = sound
        self.size = size
        self.position = position
        self.staysUntilCheckedOff = staysUntilCheckedOff
        self.triggeredAt = triggeredAt
    }
}

public enum NaturalBreakAction: String, Codable, Equatable {
    case restartedSession
    case resumedSession
}

public struct NaturalBreakDecision: Equatable {
    public var id: UUID
    public var action: NaturalBreakAction
    public var idleDurationSeconds: Int
    public var priorElapsedWorkSeconds: Int
    public var wasScreenLocked: Bool
    public var decidedAt: Date

    public init(
        id: UUID = UUID(),
        action: NaturalBreakAction,
        idleDurationSeconds: Int,
        priorElapsedWorkSeconds: Int,
        wasScreenLocked: Bool,
        decidedAt: Date
    ) {
        self.id = id
        self.action = action
        self.idleDurationSeconds = idleDurationSeconds
        self.priorElapsedWorkSeconds = priorElapsedWorkSeconds
        self.wasScreenLocked = wasScreenLocked
        self.decidedAt = decidedAt
    }

    public var headline: String {
        switch action {
        case .restartedSession: return "Session restarted"
        case .resumedSession: return "Session resumed"
        }
    }

    public var undoLabel: String {
        switch action {
        case .restartedSession: return "Resume instead"
        case .resumedSession: return "Restart instead"
        }
    }
}

public struct DeferredPlannedBreakInfo: Equatable {
    public var plannedBreak: PlannedBreak
    public var reasons: Set<SmartPauseReason>
    public var remainingSeconds: Int
    public var cooldownRemaining: Int?

    public init(
        plannedBreak: PlannedBreak,
        reasons: Set<SmartPauseReason>,
        remainingSeconds: Int,
        cooldownRemaining: Int? = nil
    ) {
        self.plannedBreak = plannedBreak
        self.reasons = reasons
        self.remainingSeconds = remainingSeconds
        self.cooldownRemaining = cooldownRemaining
    }
}

public enum EngineEffect: Equatable {
    case showPreBreakHUD(nextKind: BreakKind, secondsRemaining: Int, visibleSeconds: Int)
    case hidePreBreakHUD
    case updateCursorCountdown(secondsRemaining: Int?)
    case startBreakOverlay(ActiveBreakSession)
    case updateBreakOverlay(ActiveBreakSession)
    case endBreakOverlay(completed: Bool, kind: BreakKind)
    case playSound(SoundChoice)
    case triggerAutomation(AutomationTrigger, kind: BreakKind, durationSeconds: Int)
    case showWellnessReminders([DueWellnessReminder])
    case showNaturalBreakToast(NaturalBreakDecision)
    case showOvertimeNudge(overtimeSeconds: Int)
    case lockScreen
    case statsUpdated
}
