import Foundation

public enum NaturalBreakClassifier {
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
        let longBreakThreshold: Int
        if settings.longBreakEnabled {
            longBreakThreshold = max(settings.naturalBreakRestartThresholdSeconds, settings.longBreakSeconds * 2)
        } else {
            longBreakThreshold = settings.naturalBreakRestartThresholdSeconds
        }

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
