import Foundation

public struct PreBreakCapabilities: Equatable {
    public let canPostponeToday: Bool
    public let postponesRemainingToday: Int
    public let canPostponeCurrentBreak: Bool
    public let postponesRemainingInCurrentCycle: Int
    public let maxPostponesPerBreak: Int
    public let canAdvanceSkipToday: Bool
    public let advanceSkipsRemainingToday: Int
    public let isAdvanceSkipLockedByHardcore: Bool

    public init(
        canPostponeToday: Bool,
        postponesRemainingToday: Int,
        canAdvanceSkipToday: Bool,
        advanceSkipsRemainingToday: Int,
        canPostponeCurrentBreak: Bool? = nil,
        postponesRemainingInCurrentCycle: Int? = nil,
        maxPostponesPerBreak: Int = 2,
        isAdvanceSkipLockedByHardcore: Bool = false
    ) {
        let clampedDailyPostpones = max(0, postponesRemainingToday)
        let clampedMaxPerBreak = max(0, maxPostponesPerBreak)
        let clampedCyclePostpones = max(0, postponesRemainingInCurrentCycle ?? clampedDailyPostpones)
        self.canPostponeToday = canPostponeToday
        self.postponesRemainingToday = clampedDailyPostpones
        self.canPostponeCurrentBreak = canPostponeCurrentBreak ?? (canPostponeToday && clampedCyclePostpones > 0)
        self.postponesRemainingInCurrentCycle = clampedCyclePostpones
        self.maxPostponesPerBreak = clampedMaxPerBreak
        self.canAdvanceSkipToday = isAdvanceSkipLockedByHardcore ? false : canAdvanceSkipToday
        self.advanceSkipsRemainingToday = max(0, advanceSkipsRemainingToday)
        self.isAdvanceSkipLockedByHardcore = isAdvanceSkipLockedByHardcore
    }
}

public enum MenuBarStateFormatter {
    /// Returns the live remaining seconds of a timed manual pause, if any.
    public static func manualPauseRemainingSeconds(state: EngineState, now: Date = Date()) -> Int? {
        guard case .manualPaused(let until) = state, let until else {
            return nil
        }
        let remaining = Int(ceil(until.timeIntervalSince(now)))
        return max(0, remaining)
    }

    /// Formats the menu bar title for `.iconAndTime`, `.timeOnly`, and `.iconOnly` modes.
    public static func title(
        mode: MenuBarDisplayMode,
        state: EngineState,
        secondsUntilNextBreak: Int,
        now: Date = Date()
    ) -> String {
        switch mode {
        case .iconOnly:
            return ""
        case .iconAndTime:
            let label = stateLabel(
                state: state,
                secondsUntilNextBreak: secondsUntilNextBreak,
                includeOffLabel: false,
                now: now
            )
            return label.isEmpty ? "" : " " + label
        case .timeOnly:
            return stateLabel(
                state: state,
                secondsUntilNextBreak: secondsUntilNextBreak,
                includeOffLabel: true,
                now: now
            )
        }
    }

    /// Shared concise label across menu bar modes.
    public static func stateLabel(
        state: EngineState,
        secondsUntilNextBreak: Int,
        includeOffLabel: Bool,
        now: Date = Date()
    ) -> String {
        switch state {
        case .running, .preBreakWarning:
            return TimeFormatting.formatCompactMenuBar(secondsUntilNextBreak)
        case .holdingForInput:
            return "Hold"
        case .onBreak(let session):
            return "Break \(TimeFormatting.formatCompactMenuBar(session.remainingSeconds))"
        case .manualPaused:
            if let remaining = manualPauseRemainingSeconds(state: state, now: now), remaining > 0 {
                return "Paused \(TimeFormatting.formatCompactMenuBar(remaining))"
            }
            return "Paused"
        case .smartPaused(_, let cooldown):
            if let cooldown, cooldown > 0 {
                return "Resume \(TimeFormatting.formatCompactMenuBar(cooldown))"
            }
            return "Smart Pause"
        case .idleAway:
            return "Away"
        case .outsideOfficeHours:
            return "Off Hours"
        case .stopped:
            return includeOffLabel ? "Off" : ""
        }
    }

    /// Formats a compact daily quota badge (e.g. "3 left").
    public static func quotaBadge(remaining: Int) -> String {
        "\(max(0, remaining)) left"
    }

    /// Formats the context menu title for postponing the upcoming break.
    public static func contextMenuPostponeTitle(minutes: Int = 5, remaining: Int) -> String {
        "Postpone +\(max(1, minutes))m (\(quotaBadge(remaining: remaining)))"
    }

    /// Formats the context menu title for advance-skipping the upcoming break.
    public static func contextMenuAdvanceSkipTitle(
        remaining: Int,
        penalty: Int = ScreenScoreCalculator.advanceSkipPenalty
    ) -> String {
        "Skip Next Break (-\(penalty) Score · \(quotaBadge(remaining: remaining)))"
    }

    /// Formats a tooltip explaining postpone availability, per-break cap, and remaining daily quota.
    public static func postponeHelpText(
        minutes: Int,
        remaining: Int,
        isStateEligible: Bool,
        remainingInCycle: Int? = nil,
        maxPerBreak: Int? = nil
    ) -> String {
        let clampedRemaining = max(0, remaining)
        if !isStateEligible {
            return "Postpone is only available while focus timer is running."
        }
        if clampedRemaining == 0 {
            return "Daily postpone limit reached (0 remaining today)."
        }
        if let remainingInCycle, remainingInCycle <= 0 {
            let cap = max(1, maxPerBreak ?? 2)
            return "Per-break postpone limit reached (max \(cap) per break)."
        }
        let noun = clampedRemaining == 1 ? "postpone" : "postpones"
        return "Postpone next break by \(minutes) minutes (\(clampedRemaining) \(noun) left today)."
    }

    /// Formats a tooltip explaining advance-skip penalty, Hardcore lock, availability, and remaining daily quota.
    public static func advanceSkipHelpText(
        remaining: Int,
        penalty: Int = ScreenScoreCalculator.advanceSkipPenalty,
        isStateEligible: Bool,
        isHardcoreLocked: Bool = false
    ) -> String {
        let clampedRemaining = max(0, remaining)
        if !isStateEligible {
            return "Skip is only available while focus timer is running."
        }
        if isHardcoreLocked {
            return "Skipping is locked in Hardcore mode."
        }
        if clampedRemaining == 0 {
            return "Daily advance-skip limit reached (0 remaining today). Each skip deducts \(penalty) from Screen Score."
        }
        let noun = clampedRemaining == 1 ? "skip" : "skips"
        return "Skip next break (-\(penalty) Screen Score · \(clampedRemaining) \(noun) left today)."
    }
}
