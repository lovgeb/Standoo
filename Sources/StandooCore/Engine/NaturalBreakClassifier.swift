import Foundation

public enum IdleThresholdEditedField: Equatable, Sendable {
    case idlePause
    case naturalBreak
    case restart
}

public struct NormalizedIdleThresholds: Equatable, Sendable {
    public let idlePauseSeconds: Int
    public let naturalBreakSeconds: Int
    public let restartSeconds: Int

    public init(idlePauseSeconds: Int, naturalBreakSeconds: Int, restartSeconds: Int) {
        self.idlePauseSeconds = idlePauseSeconds
        self.naturalBreakSeconds = naturalBreakSeconds
        self.restartSeconds = restartSeconds
    }
}

public enum NaturalBreakClassifier {
    public static let idlePauseRange: ClosedRange<Int> = 30...300
    public static let naturalBreakRange: ClosedRange<Int> = 60...1800
    public static let restartRange: ClosedRange<Int> = 120...3600

    /// Returns the actual idle duration (in seconds) required to auto-restart a session,
    /// accounting for the 2x `longBreakSeconds` floor when long breaks are enabled.
    public static func effectiveRestartThresholdSeconds(for settings: AppSettings) -> Int {
        if settings.longBreakEnabled {
            return max(settings.naturalBreakRestartThresholdSeconds, settings.longBreakSeconds * 2)
        }
        return settings.naturalBreakRestartThresholdSeconds
    }

    /// Normalizes the three idle thresholds so they remain monotonically ordered:
    /// `idlePauseSeconds <= naturalBreakSeconds <= restartSeconds`, while keeping
    /// `naturalBreakSeconds` and `restartSeconds` aligned to whole minutes for UI steppers.
    public static func normalizeIdleThresholds(
        idlePauseSeconds: Int,
        naturalBreakSeconds: Int,
        restartSeconds: Int,
        edited: IdleThresholdEditedField = .idlePause
    ) -> NormalizedIdleThresholds {
        var idle = min(idlePauseRange.upperBound, max(idlePauseRange.lowerBound, idlePauseSeconds))
        var natural = min(naturalBreakRange.upperBound, max(naturalBreakRange.lowerBound, naturalBreakSeconds))
        var restart = min(restartRange.upperBound, max(restartRange.lowerBound, restartSeconds))

        switch edited {
        case .idlePause:
            let minNatural = ((idle + 59) / 60) * 60
            natural = min(naturalBreakRange.upperBound, max(natural, minNatural))
            restart = min(restartRange.upperBound, max(restart, natural))
        case .naturalBreak:
            idle = max(idlePauseRange.lowerBound, min(idle, natural))
            restart = min(restartRange.upperBound, max(restart, natural))
        case .restart:
            natural = max(naturalBreakRange.lowerBound, min(natural, restart))
            idle = max(idlePauseRange.lowerBound, min(idle, natural))
        }

        return NormalizedIdleThresholds(
            idlePauseSeconds: idle,
            naturalBreakSeconds: natural,
            restartSeconds: restart
        )
    }

    public static func normalizeIdleThresholds(in settings: inout AppSettings, edited: IdleThresholdEditedField) {
        let normalized = normalizeIdleThresholds(
            idlePauseSeconds: settings.idlePauseThresholdSeconds,
            naturalBreakSeconds: settings.naturalBreakIdleThresholdSeconds,
            restartSeconds: settings.naturalBreakRestartThresholdSeconds,
            edited: edited
        )
        settings.idlePauseThresholdSeconds = normalized.idlePauseSeconds
        settings.naturalBreakIdleThresholdSeconds = normalized.naturalBreakSeconds
        settings.naturalBreakRestartThresholdSeconds = normalized.restartSeconds
    }

    /// Classifies an idle return without popping an interrupting modal.
    /// Locks or long absences (>= restart threshold or >= 2x long break) restart the session;
    /// shorter unlocked pauses (e.g. reading without touching input) resume the prior session.
    public static func classify(
        idleDurationSeconds: Int,
        wasScreenLocked: Bool,
        priorElapsedWorkSeconds: Int,
        settings: AppSettings,
        now: Date
    ) -> NaturalBreakDecision {
        let longBreakThreshold = effectiveRestartThresholdSeconds(for: settings)

        let shouldRestart = wasScreenLocked || idleDurationSeconds >= longBreakThreshold
        let action: NaturalBreakAction = shouldRestart ? .restartedSession : .resumedSession

        return NaturalBreakDecision(
            action: action,
            idleDurationSeconds: idleDurationSeconds,
            priorElapsedWorkSeconds: priorElapsedWorkSeconds,
            wasScreenLocked: wasScreenLocked,
            decidedAt: now
        )
    }
}
