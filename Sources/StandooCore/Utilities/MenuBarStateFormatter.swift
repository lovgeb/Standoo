import Foundation

public struct PreBreakCapabilities: Equatable {
    public let canPostponeToday: Bool
    public let postponesRemainingToday: Int
    public let canAdvanceSkipToday: Bool
    public let advanceSkipsRemainingToday: Int

    public init(
        canPostponeToday: Bool,
        postponesRemainingToday: Int,
        canAdvanceSkipToday: Bool,
        advanceSkipsRemainingToday: Int
    ) {
        self.canPostponeToday = canPostponeToday
        self.postponesRemainingToday = max(0, postponesRemainingToday)
        self.canAdvanceSkipToday = canAdvanceSkipToday
        self.advanceSkipsRemainingToday = max(0, advanceSkipsRemainingToday)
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
        case .running, .preBreakWarning, .holdingForInput, .onBreak:
            return TimeFormatting.formatCompactMenuBar(secondsUntilNextBreak)
        case .manualPaused:
            if let remaining = manualPauseRemainingSeconds(state: state, now: now), remaining > 0 {
                return "Paused \(TimeFormatting.formatCompactMenuBar(remaining))"
            }
            return "Paused"
        case .smartPaused:
            return "Smart"
        case .idleAway:
            return "Away"
        case .stopped, .outsideOfficeHours:
            return includeOffLabel ? "Off" : ""
        }
    }
}
