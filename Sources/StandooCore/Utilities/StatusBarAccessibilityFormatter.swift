import Foundation

/// Pure-Foundation accessibility formatter for the macOS menu bar status item.
public enum StatusBarAccessibilityFormatter {
    public static let accessibilityLabel = "Standoo"

    public static func accessibilityValue(
        state: EngineState,
        secondsUntilNextBreak: Int,
        now: Date = Date()
    ) -> String {
        switch state {
        case .stopped:
            return "Stopped"
        case .running:
            let remaining = TimeFormatting.formatDurationSummary(max(0, secondsUntilNextBreak))
            return "Focusing, next break in \(remaining)"
        case .preBreakWarning(let nextKind, let secondsRemaining):
            let remaining = TimeFormatting.formatDurationSummary(max(0, secondsRemaining))
            return "\(nextKind.displayTitle) starting in \(remaining)"
        case .holdingForInput(let nextKind):
            return "Waiting for pause before \(nextKind.displayTitle)"
        case .onBreak(let session):
            let remaining = TimeFormatting.formatDurationSummary(max(0, session.remainingSeconds))
            return "\(session.title), \(remaining) remaining"
        case .smartPaused(let reasons, let cooldown):
            if let cooldown, cooldown > 0 {
                let remaining = TimeFormatting.formatDurationSummary(cooldown)
                return "Smart paused, resuming in \(remaining)"
            }
            if !reasons.isEmpty {
                let names = reasons.map { $0.displayName }.sorted().joined(separator: ", ")
                return "Smart paused: \(names)"
            }
            return "Smart paused"
        case .manualPaused(let until):
            if let until {
                let remainingSeconds = max(0, Int(until.timeIntervalSince(now).rounded()))
                if remainingSeconds > 0 {
                    let remaining = TimeFormatting.formatDurationSummary(remainingSeconds)
                    return "Paused, resuming in \(remaining)"
                }
            }
            return "Paused"
        case .idleAway:
            return "Away"
        case .outsideOfficeHours:
            return "Outside office hours"
        }
    }

    public static func format(
        state: EngineState,
        secondsUntilNextBreak: Int,
        now: Date = Date()
    ) -> (label: String, value: String) {
        (accessibilityLabel, accessibilityValue(state: state, secondsUntilNextBreak: secondsUntilNextBreak, now: now))
    }
}
