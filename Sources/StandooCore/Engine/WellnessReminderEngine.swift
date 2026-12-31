import Foundation

public final class WellnessReminderEngine {
    private var elapsedBySourceID: [String: Int] = [:]
    private var pendingCheckOffIDs: Set<String> = []
    private var coalescingBuffer: [DueWellnessReminder] = []
    private var coalescingWindowRemaining: Int = 0
    private var deferredForBreakBuffer: [DueWellnessReminder] = []
    private var lastShownAt: Date?
    private var standUpPromptIndex: Int = 0
    private var blinkPromptIndex: Int = 0
    private var posturePromptIndex: Int = 0

    public static let blinkSourceID = "builtin.blink"
    public static let postureSourceID = "builtin.posture"
    public static let standUpSourceID = "builtin.standup"
    public static let coalescingWindowSeconds = 10

    public static let standUpPrompts: [StandUpErgonomicPrompt] = [
        StandUpErgonomicPrompt(
            id: "standup.shoulders",
            headline: "Stand & Roll",
            instruction: "Rise up, roll your shoulders back 5 times, and lift your sternum gently.",
            symbolName: "figure.stand",
            durationSeconds: 30
        ),
        StandUpErgonomicPrompt(
            id: "standup.calves",
            headline: "Ankle & Calf Rise",
            instruction: "Stand tall behind your chair and complete 10 slow calf raises to restore circulation.",
            symbolName: "figure.walk",
            durationSeconds: 30
        ),
        StandUpErgonomicPrompt(
            id: "standup.horizon",
            headline: "Horizon Reset",
            instruction: "Step away from the desk, stand near a window, and let your eyes relax on the distance.",
            symbolName: "eye",
            durationSeconds: 25
        ),
        StandUpErgonomicPrompt(
            id: "standup.wrists",
            headline: "Forearm Release",
            instruction: "Stand up, shake out both hands, and gently stretch each wrist backward for 10 seconds.",
            symbolName: "hand.raised",
            durationSeconds: 30
        ),
        StandUpErgonomicPrompt(
            id: "standup.hips",
            headline: "Hip Flexor Open",
            instruction: "Rise and step one foot back for a light hip-opener stretch, switching sides after 15 seconds.",
            symbolName: "figure.cooldown",
            durationSeconds: 35
        ),
        StandUpErgonomicPrompt(
            id: "standup.hydrate",
            headline: "Hydration Stand",
            instruction: "Stand up for a moment, take two deep breaths, and grab a quick sip of water.",
            symbolName: "drop.fill",
            durationSeconds: 30
        )
    ]

    public static let blinkPrompts: [String] = [
        "Blink slowly three times and soften your gaze.",
        "Close your eyes gently for one slow exhale.",
        "Double-blink smoothly to refresh your tear film."
    ]

    public static let posturePrompts: [String] = [
        "Drop your shoulders, lengthen your neck, unclench your jaw.",
        "Plant both feet flat and draw your ears softly above your shoulders.",
        "Open your chest slightly and let your elbows rest at your sides."
    ]

    public init() {}

    /// Same-period staggering rule from LookAway v2.5.2 (`0x1005db514`):
    /// offsets a wellness reminder by `-8s` when its interval matches the screen break interval.
    public static func staggeredIntervalSeconds(
        reminderIntervalSeconds: Int,
        breakIntervalSeconds: Int,
        avoidanceSeconds: Int = ReminderGathering.preBreakAvoidanceSeconds
    ) -> Int {
        let safeReminder = max(1, reminderIntervalSeconds)
        let safeAvoidance = max(0, avoidanceSeconds)
        guard safeReminder == breakIntervalSeconds, safeReminder > safeAvoidance else {
            return safeReminder
        }
        return safeReminder - safeAvoidance
    }

    public var pendingCheckOffCount: Int {
        pendingCheckOffIDs.count
    }

    public func isCheckOffPending(sourceId: String) -> Bool {
        pendingCheckOffIDs.contains(sourceId)
    }

    public var hasDeferredRemindersForBreak: Bool {
        !deferredForBreakBuffer.isEmpty
    }

    public func resetAll() {
        elapsedBySourceID.removeAll()
        coalescingBuffer.removeAll()
        coalescingWindowRemaining = 0
        deferredForBreakBuffer.removeAll()
        lastShownAt = nil
    }

    public func handleBreakCompleted(resetTimersAfterBreak: Bool) {
        if resetTimersAfterBreak {
            elapsedBySourceID.removeAll()
            coalescingBuffer.removeAll()
            coalescingWindowRemaining = 0
            deferredForBreakBuffer.removeAll()
        }
    }

    public func acknowledgeCheckOff(sourceId: String) {
        pendingCheckOffIDs.remove(sourceId)
    }

    public func recordReminderShown(at date: Date) {
        lastShownAt = date
    }

    public func shouldThrottleRecentReminder(at date: Date) -> Bool {
        guard let lastShownAt else { return false }
        let delta = date.timeIntervalSince(lastShownAt)
        return delta >= 0 && delta < ReminderGathering.recentLookbackSeconds
    }

    public func nextStandUpPrompt() -> StandUpErgonomicPrompt {
        let prompt = Self.standUpPrompts[standUpPromptIndex % Self.standUpPrompts.count]
        standUpPromptIndex = (standUpPromptIndex + 1) % Self.standUpPrompts.count
        return prompt
    }

    private func nextBlinkCue() -> String {
        let cue = Self.blinkPrompts[blinkPromptIndex % Self.blinkPrompts.count]
        blinkPromptIndex = (blinkPromptIndex + 1) % Self.blinkPrompts.count
        return cue
    }

    private func nextPostureCue() -> String {
        let cue = Self.posturePrompts[posturePromptIndex % Self.posturePrompts.count]
        posturePromptIndex = (posturePromptIndex + 1) % Self.posturePrompts.count
        return cue
    }

    public func remainingSeconds(for sourceId: String, intervalMinutes: Int) -> Int {
        let target = max(60, intervalMinutes * 60)
        return max(0, target - (elapsedBySourceID[sourceId] ?? 0))
    }

    /// Returns enabled reminders falling due within `withinSeconds`, sorted by soonest first.
    public func upcomingReminders(
        config: WellnessConfig,
        withinSeconds: Int = ReminderGathering.longLookaheadSeconds
    ) -> [ReminderGathering.Upcoming] {
        var list: [ReminderGathering.Upcoming] = []
        let limit = max(0, withinSeconds)

        func consider(id: String, kind: WellnessReminderKind, intervalMinutes: Int, enabled: Bool) {
            guard enabled else { return }
            let target = max(60, intervalMinutes * 60)
            let dueIn = max(0, target - (elapsedBySourceID[id] ?? 0))
            if dueIn <= limit {
                list.append(ReminderGathering.Upcoming(sourceId: id, kind: kind, dueInSeconds: dueIn, intervalSeconds: target))
            }
        }

        consider(id: Self.blinkSourceID, kind: .blink, intervalMinutes: config.blink.intervalMinutes, enabled: config.blink.isEnabled)
        consider(id: Self.postureSourceID, kind: .posture, intervalMinutes: config.posture.intervalMinutes, enabled: config.posture.isEnabled)
        consider(id: Self.standUpSourceID, kind: .standUp, intervalMinutes: config.standUp.intervalMinutes, enabled: config.standUp.isEnabled)
        for custom in config.customReminders.prefix(WellnessConfig.maxCustomReminders) where custom.isEnabled {
            consider(id: "custom.\(custom.id.uuidString)", kind: .custom, intervalMinutes: custom.intervalMinutes, enabled: true)
        }

        return list.sorted { $0.dueInSeconds < $1.dueInSeconds }
    }

    /// Evaluates idle/sleep return against LookAway's 1-hour session reset rule (`0x1005cf164`).
    public func handleReturnFromAway(
        awayDurationSeconds: TimeInterval,
        config: WellnessConfig,
        now: Date
    ) -> ReminderReturnPlan.Outcome {
        if awayDurationSeconds >= ReminderGathering.sessionResetThresholdSeconds {
            resetAll()
            return .resetSession
        }

        var overdue: [ReminderReturnPlan.Overdue] = []
        let awayInt = max(0, Int(awayDurationSeconds.rounded()))

        func evaluate(id: String, kind: WellnessReminderKind, intervalMinutes: Int, enabled: Bool) {
            guard enabled else { return }
            let target = max(60, intervalMinutes * 60)
            let total = (elapsedBySourceID[id] ?? 0) + awayInt
            if total >= target {
                overdue.append(
                    ReminderReturnPlan.Overdue(
                        sourceId: id,
                        kind: kind,
                        overdueSeconds: total - target,
                        intervalSeconds: target
                    )
                )
            }
        }

        evaluate(id: Self.blinkSourceID, kind: .blink, intervalMinutes: config.blink.intervalMinutes, enabled: config.blink.isEnabled)
        evaluate(id: Self.postureSourceID, kind: .posture, intervalMinutes: config.posture.intervalMinutes, enabled: config.posture.isEnabled)
        evaluate(id: Self.standUpSourceID, kind: .standUp, intervalMinutes: config.standUp.intervalMinutes, enabled: config.standUp.isEnabled)
        for custom in config.customReminders.prefix(WellnessConfig.maxCustomReminders) where custom.isEnabled {
            evaluate(id: "custom.\(custom.id.uuidString)", kind: .custom, intervalMinutes: custom.intervalMinutes, enabled: true)
        }

        let outcome = ReminderReturnPlan.plan(awayDurationSeconds: awayDurationSeconds, overdue: overdue)
        if case .nextTurn = outcome {
            for item in overdue {
                elapsedBySourceID[item.sourceId] = 0
            }
        }
        return outcome
    }

    /// Backward-compatible 4-argument tick (without pre-break avoidance countdown).
    public func tick(
        now: Date,
        elapsedSeconds: Int,
        config: WellnessConfig,
        isSuppressed: Bool
    ) -> [DueWellnessReminder] {
        tick(now: now, elapsedSeconds: elapsedSeconds, config: config, isSuppressed: isSuppressed, secondsUntilNextBreak: nil)
    }

    /// Enhanced tick supporting `-8s` pre-break wellness avoidance, smart gathering/deduplication,
    /// symmetric co-placement slots, and rotating ergonomic prompts.
    public func tick(
        now: Date,
        elapsedSeconds: Int,
        config: WellnessConfig,
        isSuppressed: Bool,
        secondsUntilNextBreak: Int?
    ) -> [DueWellnessReminder] {
        guard !isSuppressed, elapsedSeconds > 0 else { return [] }

        let avoidance = max(0, config.preBreakAvoidanceSeconds)
        let shouldDeferForBreak = avoidance > 0 && (secondsUntilNextBreak.map { $0 >= 0 && $0 <= avoidance } ?? false)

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
                        triggeredAt: now,
                        ergonomicCue: nextBlinkCue()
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
                        triggeredAt: now,
                        ergonomicCue: nextPostureCue()
                    )
                )
            }
        }

        if config.standUp.isEnabled {
            if advance(id: Self.standUpSourceID, by: elapsedSeconds, intervalMinutes: config.standUp.intervalMinutes) {
                let prompt = nextStandUpPrompt()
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
                        triggeredAt: now,
                        ergonomicCue: "\(prompt.headline): \(prompt.instruction)"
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
            if shouldDeferForBreak {
                if !newlyDue.isEmpty {
                    deferredForBreakBuffer = ReminderGathering.deduplicate(deferredForBreakBuffer + newlyDue)
                }
                return []
            }
            if !deferredForBreakBuffer.isEmpty || !newlyDue.isEmpty {
                let combined = deferredForBreakBuffer + newlyDue
                deferredForBreakBuffer.removeAll()
                return finalizeBatch(combined, now: now)
            }
            return []
        }

        // LookAway 2.5 coalescing: group reminders falling due within a short window into one batch.
        if !newlyDue.isEmpty {
            coalescingBuffer = ReminderGathering.deduplicate(coalescingBuffer + newlyDue)
            if coalescingWindowRemaining <= 0 {
                if hasAnotherReminderSoon(config: config, withinSeconds: Self.coalescingWindowSeconds) {
                    coalescingWindowRemaining = Self.coalescingWindowSeconds
                    return []
                } else {
                    let ready = coalescingBuffer
                    coalescingBuffer.removeAll()
                    return holdOrEmit(ready, deferForBreak: shouldDeferForBreak, now: now)
                }
            }
        }

        if !coalescingBuffer.isEmpty {
            coalescingWindowRemaining -= elapsedSeconds
            if coalescingWindowRemaining <= 0 {
                let ready = coalescingBuffer
                coalescingBuffer.removeAll()
                coalescingWindowRemaining = 0
                return holdOrEmit(ready, deferForBreak: shouldDeferForBreak, now: now)
            }
            return []
        }

        if !shouldDeferForBreak && !deferredForBreakBuffer.isEmpty {
            let ready = deferredForBreakBuffer
            deferredForBreakBuffer.removeAll()
            return finalizeBatch(ready, now: now)
        }

        return []
    }

    private func holdOrEmit(_ batch: [DueWellnessReminder], deferForBreak: Bool, now: Date) -> [DueWellnessReminder] {
        if deferForBreak {
            deferredForBreakBuffer = ReminderGathering.deduplicate(deferredForBreakBuffer + batch)
            return []
        }
        let combined = deferredForBreakBuffer + batch
        deferredForBreakBuffer.removeAll()
        return finalizeBatch(combined, now: now)
    }

    private func finalizeBatch(_ reminders: [DueWellnessReminder], now: Date) -> [DueWellnessReminder] {
        let deduped = ReminderGathering.deduplicate(reminders)
        guard !deduped.isEmpty else { return [] }
        let slots = ReminderGathering.computeParkedSlots(for: deduped)
        let slotted = zip(deduped, slots).map { reminder, slot -> DueWellnessReminder in
            var copy = reminder
            copy.parkedSlot = slot.parkedSlot
            copy.isSteppedAside = slot.isSteppedAside
            return copy
        }
        lastShownAt = now
        return slotted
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
