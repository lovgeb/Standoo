import Foundation

public final class WellnessReminderEngine {
    private var elapsedBySourceID: [String: Int] = [:]
    private var pendingCheckOffIDs: Set<String> = []
    private var coalescingBuffer: [DueWellnessReminder] = []
    private var coalescingWindowRemaining: Int = 0

    public static let blinkSourceID = "builtin.blink"
    public static let postureSourceID = "builtin.posture"
    public static let standUpSourceID = "builtin.standup"
    public static let coalescingWindowSeconds = 10

    public init() {}

    public func resetAll() {
        elapsedBySourceID.removeAll()
        coalescingBuffer.removeAll()
        coalescingWindowRemaining = 0
    }

    public func handleBreakCompleted(resetTimersAfterBreak: Bool) {
        if resetTimersAfterBreak {
            elapsedBySourceID.removeAll()
            coalescingBuffer.removeAll()
            coalescingWindowRemaining = 0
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

        if config.blink.isEnabled {
            if advance(id: Self.blinkSourceID, by: elapsedSeconds, intervalMinutes: config.blink.intervalMinutes) {
                newlyDue.append(
                    DueWellnessReminder(
                        sourceId: Self.blinkSourceID,
                        kind: .blink,
                        title: "Blink Reminder",
                        message: config.blink.message,
                        symbolName: "eye",
                        sound: config.blink.sound,
                        size: config.blink.size,
                        position: config.blink.position,
                        staysUntilCheckedOff: false,
                        triggeredAt: now
                    )
                )
            }
        }

        if config.posture.isEnabled {
            if advance(id: Self.postureSourceID, by: elapsedSeconds, intervalMinutes: config.posture.intervalMinutes) {
                newlyDue.append(
                    DueWellnessReminder(
                        sourceId: Self.postureSourceID,
                        kind: .posture,
                        title: "Posture Check",
                        message: config.posture.message,
                        symbolName: "figure.seated.side",
                        sound: config.posture.sound,
                        size: config.posture.size,
                        position: config.posture.position,
                        staysUntilCheckedOff: false,
                        triggeredAt: now
                    )
                )
            }
        }

        if config.standUp.isEnabled {
            if advance(id: Self.standUpSourceID, by: elapsedSeconds, intervalMinutes: config.standUp.intervalMinutes) {
                newlyDue.append(
                    DueWellnessReminder(
                        sourceId: Self.standUpSourceID,
                        kind: .standUp,
                        title: "Stand Up Nudge",
                        message: config.standUp.message,
                        symbolName: "figure.stand",
                        sound: config.standUp.sound,
                        size: config.standUp.size,
                        position: config.standUp.position,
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
                newlyDue.append(
                    DueWellnessReminder(
                        sourceId: sid,
                        kind: .custom,
                        title: custom.title.isEmpty ? "Wellness Reminder" : custom.title,
                        message: custom.message,
                        symbolName: custom.symbolName,
                        sound: custom.sound,
                        size: custom.size,
                        position: custom.position,
                        staysUntilCheckedOff: custom.staysUntilCheckedOff,
                        triggeredAt: now
                    )
                )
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

        if isSoon(id: Self.blinkSourceID, intervalMinutes: config.blink.intervalMinutes, enabled: config.blink.isEnabled) { return true }
        if isSoon(id: Self.postureSourceID, intervalMinutes: config.posture.intervalMinutes, enabled: config.posture.isEnabled) { return true }
        if isSoon(id: Self.standUpSourceID, intervalMinutes: config.standUp.intervalMinutes, enabled: config.standUp.isEnabled) { return true }
        for custom in config.customReminders.prefix(WellnessConfig.maxCustomReminders) where custom.isEnabled {
            let sid = "custom.\(custom.id.uuidString)"
            if isSoon(id: sid, intervalMinutes: custom.intervalMinutes, enabled: true) { return true }
        }
        return false
    }
}
