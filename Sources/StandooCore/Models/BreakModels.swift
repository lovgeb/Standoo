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
    public var suppressExternalSideEffects: Bool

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
        isTriggeredByURL: Bool = false,
        suppressExternalSideEffects: Bool = false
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
        self.suppressExternalSideEffects = suppressExternalSideEffects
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
            let sortedReasons = reasons.sorted { $0.displayName < $1.displayName }
            if let first = sortedReasons.first {
                if sortedReasons.count > 1 {
                    return "\(first.displayName) +\(sortedReasons.count - 1)"
                }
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
    public var weekdays: Set<Int>  // 1=Sun...7=Sat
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

public enum WellnessReminderKind: String, Codable, Equatable, Sendable {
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

    /// Audio-visual phase-lock delay aligned to the visual climax frame (LookAway v2.5.2 `0x10050cc10`).
    public var syncDelaySeconds: Double {
        switch self {
        case .blink: return 0.65
        case .posture: return 0.85
        case .standUp: return 0.80
        case .custom: return 0.545
        }
    }
}

public struct StandUpErgonomicPrompt: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var headline: String
    public var instruction: String
    public var symbolName: String
    public var durationSeconds: Int

    public init(
        id: String,
        headline: String,
        instruction: String,
        symbolName: String,
        durationSeconds: Int = 30
    ) {
        self.id = id
        self.headline = headline
        self.instruction = instruction
        self.symbolName = symbolName
        self.durationSeconds = max(5, durationSeconds)
    }
}

public struct ReminderCoPlacementSlot: Equatable, Sendable {
    public let reminderID: UUID
    public let sourceId: String
    public let slotIndex: Int
    /// Symmetric horizontal parking slot (`index - (count - 1) * 0.5`, e.g. `-0.5, +0.5` or `-1, 0, +1`).
    public let parkedSlot: Double
    /// Normalized offset multiplier derived from `parkedSlot`.
    public let horizontalOffsetFactor: Double
    /// True when another parked pill is currently active/expanded and this pill should step aside.
    public let isSteppedAside: Bool

    public init(
        reminderID: UUID,
        sourceId: String,
        slotIndex: Int,
        parkedSlot: Double,
        horizontalOffsetFactor: Double,
        isSteppedAside: Bool
    ) {
        self.reminderID = reminderID
        self.sourceId = sourceId
        self.slotIndex = slotIndex
        self.parkedSlot = parkedSlot
        self.horizontalOffsetFactor = horizontalOffsetFactor
        self.isSteppedAside = isSteppedAside
    }
}

/// Pure-Foundation gathering, timing, deduplication, and co-placement rules matching LookAway v2.5.2.
public enum ReminderGathering {
    public struct Upcoming: Equatable, Sendable {
        public let sourceId: String
        public let kind: WellnessReminderKind
        public let dueInSeconds: Int
        public let intervalSeconds: Int

        public init(sourceId: String, kind: WellnessReminderKind, dueInSeconds: Int, intervalSeconds: Int) {
            self.sourceId = sourceId
            self.kind = kind
            self.dueInSeconds = max(0, dueInSeconds)
            self.intervalSeconds = max(60, intervalSeconds)
        }
    }

    public static let shortLookaheadSeconds = 60
    public static let longLookaheadSeconds = 600
    public static let preBreakAvoidanceSeconds = 8
    public static let recentLookbackSeconds: TimeInterval = 8.0
    public static let mergeDelaySeconds: TimeInterval = 3.0
    public static let microSpacingSeconds: TimeInterval = 0.1
    public static let autoDismissSeconds: TimeInterval = 3.5
    public static let holdReleaseGateSeconds: TimeInterval = 3.4
    public static let sameHoldMinReplaceSeconds: TimeInterval = 6.5
    public static let heldQueueDelaySeconds: TimeInterval = 5.0
    public static let minimizedDrainIntervalSeconds: TimeInterval = 0.45
    public static let sessionResetThresholdSeconds: TimeInterval = 3600.0
    public static let pairMinimumSpacingPoints: Double = 24.0
    public static let edgeGuardPoints: Double = 8.0

    /// Idempotent merge keeping the latest entry per `sourceId` while preserving first-seen order.
    public static func deduplicate(_ reminders: [DueWellnessReminder]) -> [DueWellnessReminder] {
        var indexBySource: [String: Int] = [:]
        var result: [DueWellnessReminder] = []
        result.reserveCapacity(reminders.count)

        for reminder in reminders {
            if let existingIdx = indexBySource[reminder.sourceId] {
                result[existingIdx] = reminder
            } else {
                indexBySource[reminder.sourceId] = result.count
                result.append(reminder)
            }
        }
        return result
    }

    /// Assigns symmetric horizontal parking slots matching LookAway `0x1005d9cfc` & `0x1005d9730`.
    public static func computeParkedSlots(
        for reminders: [DueWellnessReminder],
        activeSourceID: String? = nil
    ) -> [ReminderCoPlacementSlot] {
        let count = reminders.count
        guard count > 0 else { return [] }
        let center = Double(count - 1) * 0.5
        return reminders.enumerated().map { index, reminder in
            let slot = Double(index) - center
            let steppedAside = activeSourceID.map { $0 != reminder.sourceId } ?? false
            return ReminderCoPlacementSlot(
                reminderID: reminder.id,
                sourceId: reminder.sourceId,
                slotIndex: index,
                parkedSlot: slot,
                horizontalOffsetFactor: slot,
                isSteppedAside: steppedAside
            )
        }
    }
}

/// Plans overdue wellness reminders after returning from idle or system sleep (`0x1005cf164`).
public struct ReminderReturnPlan: Equatable, Sendable {
    public struct Overdue: Equatable, Sendable {
        public let sourceId: String
        public let kind: WellnessReminderKind
        public let overdueSeconds: Int
        public let intervalSeconds: Int

        public init(sourceId: String, kind: WellnessReminderKind, overdueSeconds: Int, intervalSeconds: Int) {
            self.sourceId = sourceId
            self.kind = kind
            self.overdueSeconds = max(0, overdueSeconds)
            self.intervalSeconds = max(60, intervalSeconds)
        }
    }

    public enum Outcome: Equatable, Sendable {
        case resetSession
        case showNow([Overdue])
        case nextTurn([Overdue])
    }

    public static func plan(awayDurationSeconds: TimeInterval, overdue: [Overdue]) -> Outcome {
        if awayDurationSeconds >= ReminderGathering.sessionResetThresholdSeconds {
            return .resetSession
        }
        if overdue.isEmpty {
            return .nextTurn([])
        }
        // Short away (< 10 min): show overdue reminders gracefully; longer away: defer to next turn.
        if awayDurationSeconds < TimeInterval(ReminderGathering.longLookaheadSeconds) {
            return .showNow(overdue)
        }
        return .nextTurn(overdue)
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

    private enum CodingKeys: String, CodingKey {
        case id, title, message, symbolName, intervalMinutes, size, position, sound, staysUntilCheckedOff, isEnabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? WellnessReminderKind.custom.defaultTitle
        self.message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
        self.symbolName = try container.decodeIfPresent(String.self, forKey: .symbolName) ?? "drop.fill"
        self.intervalMinutes = max(1, try container.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 45)
        self.size = try container.decodeIfPresent(ReminderSize.self, forKey: .size) ?? .medium
        self.position = try container.decodeIfPresent(ReminderPosition.self, forKey: .position) ?? .topCenter
        self.sound = try container.decodeIfPresent(SoundChoice.self, forKey: .sound) ?? .waterDrop
        self.staysUntilCheckedOff = try container.decodeIfPresent(Bool.self, forKey: .staysUntilCheckedOff) ?? false
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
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
    public var syncDelaySeconds: Double
    public var parkedSlot: Double
    public var isSteppedAside: Bool
    public var ergonomicCue: String?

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
        triggeredAt: Date,
        syncDelaySeconds: Double? = nil,
        parkedSlot: Double = 0.0,
        isSteppedAside: Bool = false,
        ergonomicCue: String? = nil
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
        self.syncDelaySeconds = syncDelaySeconds ?? kind.syncDelaySeconds
        self.parkedSlot = parkedSlot
        self.isSteppedAside = isSteppedAside
        self.ergonomicCue = ergonomicCue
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
    case updatePreBreakHUD(nextKind: BreakKind, secondsRemaining: Int)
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
    case dayRolledOver(previousDayStats: DailyStats, newDateKey: String)
}
