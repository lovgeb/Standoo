import Foundation

public final class WellnessReminderEngine {
    public struct BuiltInDescriptor {
        public let sourceId: String
        public let kind: WellnessReminderKind
        public let title: String
        public let symbolName: String
        public let keyPath: KeyPath<WellnessConfig, BuiltInWellnessConfig>
    }

    private var elapsedBySourceID: [String: Int] = [:]
    private var pendingCheckOffIDs: Set<String> = []
    private var coalescingBuffer: [DueWellnessReminder] = []
    private var coalescingWindowRemaining: Int = 0

    public static let blinkSourceID = "builtin.blink"
    public static let postureSourceID = "builtin.posture"
    public static let standUpSourceID = "builtin.standup"
    public static let coalescingWindowSeconds = 10

    public static let builtInDescriptors: [BuiltInDescriptor] = [
        BuiltInDescriptor(
            sourceId: blinkSourceID,
            kind: .blink,
            title: WellnessReminderKind.blink.defaultTitle,
            symbolName: WellnessReminderKind.blink.defaultSymbolName,
            keyPath: \.blink
        ),
        BuiltInDescriptor(
            sourceId: postureSourceID,
            kind: .posture,
            title: WellnessReminderKind.posture.defaultTitle,
            symbolName: WellnessReminderKind.posture.defaultSymbolName,
            keyPath: \.posture
        ),
        BuiltInDescriptor(
            sourceId: standUpSourceID,
            kind: .standUp,
            title: WellnessReminderKind.standUp.defaultTitle,
            symbolName: WellnessReminderKind.standUp.defaultSymbolName,
            keyPath: \.standUp
        )
    ]

    public init() {}

    public func resetAll() {
        elapsedBySourceID.removeAll()
        coalescingBuffer.removeAll()
        coalescingWindowRemaining = 0
    }

    public func handleBreakCompleted(resetTimersAfterBreak: Bool) {
        if resetTimersAfterBreak {
            resetAll()
        }
    }

    public func acknowledgeCheckOff(sourceId: String) {
        pendingCheckOffIDs.remove(sourceId)
    }

    public func remainingSeconds(for sourceId: String, intervalMinutes: Int) -> Int {
        let target = max(60, intervalMinutes * 60)
        return max(0, target - (elapsedBySourceID[sourceId] ?? 0))
    }

    public func tick(
        now: Date,
        elapsedSeconds: Int,
        config: WellnessConfig,
        isSuppressed: Bool
    ) -> [DueWellnessReminder] {
        guard !isSuppressed, elapsedSeconds > 0 else { return [] }

        var newlyDue: [DueWellnessReminder] = []

        for descriptor in Self.builtInDescriptors {
            let builtInConfig = config[keyPath: descriptor.keyPath]
            guard builtInConfig.isEnabled else { continue }
            if advance(id: descriptor.sourceId, by: elapsedSeconds, intervalMinutes: builtInConfig.intervalMinutes) {
                newlyDue.append(
                    DueWellnessReminder(
                        sourceId: descriptor.sourceId,
                        kind: descriptor.kind,
                        title: descriptor.title,
                        message: builtInConfig.message,
                        symbolName: descriptor.symbolName,
                        sound: builtInConfig.sound,
                        size: builtInConfig.size,
                        position: builtInConfig.position,
                        staysUntilCheckedOff: false,
                        triggeredAt: now
                    )
                )
            }
        }

        for custom in config.customReminders.prefix(WellnessConfig.maxCustomReminders) where custom.isEnabled {
            let sid = "custom.\(custom.id.uuidString)"
            if advance(id: sid, by: elapsedSeconds, intervalMinutes: custom.intervalMinutes) {
                if custom.staysUntilCheckedOff {
                    pendingCheckOffIDs.insert(sid)
                }
                newlyDue.append(custom.toDueReminder(sourceId: sid, triggeredAt: now))
            }
        }

        if !config.combineDueReminders {
            return newlyDue
        }

        // LookAway 2.5 coalescing: group reminders falling due within a short window into one batch.
        if !newlyDue.isEmpty {
            coalescingBuffer.append(contentsOf: newlyDue)
            if coalescingWindowRemaining <= 0 {
                // Immediately check if any other enabled reminder is due within the coalescing window.
                if hasAnotherReminderSoon(config: config, withinSeconds: Self.coalescingWindowSeconds) {
                    coalescingWindowRemaining = Self.coalescingWindowSeconds
                    return []
                } else {
                    let batch = coalescingBuffer
                    coalescingBuffer.removeAll()
                    return batch
                }
            }
        }

        if !coalescingBuffer.isEmpty {
            coalescingWindowRemaining -= elapsedSeconds
            if coalescingWindowRemaining <= 0 {
                let batch = coalescingBuffer
                coalescingBuffer.removeAll()
                coalescingWindowRemaining = 0
                return batch
            }
        }

        return []
    }

    private func advance(id: String, by seconds: Int, intervalMinutes: Int) -> Bool {
        let target = max(60, intervalMinutes * 60)
        let next = (elapsedBySourceID[id] ?? 0) + seconds
        if next >= target {
            elapsedBySourceID[id] = 0
            return true
        }
        elapsedBySourceID[id] = next
        return false
    }

    private func hasAnotherReminderSoon(config: WellnessConfig, withinSeconds window: Int) -> Bool {
        func isSoon(id: String, intervalMinutes: Int, enabled: Bool) -> Bool {
            guard enabled else { return false }
            let elapsed = elapsedBySourceID[id] ?? 0
            guard elapsed > 0 else { return false } // skip reminders that just fired
            let remaining = max(60, intervalMinutes * 60) - elapsed
            return remaining > 0 && remaining <= window
        }

        for descriptor in Self.builtInDescriptors {
            let builtInConfig = config[keyPath: descriptor.keyPath]
            if isSoon(id: descriptor.sourceId, intervalMinutes: builtInConfig.intervalMinutes, enabled: builtInConfig.isEnabled) {
                return true
            }
        }
        for custom in config.customReminders.prefix(WellnessConfig.maxCustomReminders) where custom.isEnabled {
            let sid = "custom.\(custom.id.uuidString)"
            if isSoon(id: sid, intervalMinutes: custom.intervalMinutes, enabled: true) { return true }
        }
        return false
    }
}
