import AppIntents
import Foundation
import StandooCore

struct StartNextBreakIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Next Break"
    static var description = IntentDescription("Immediately begins your next scheduled Standoo break.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppCoordinator.shared.startNextBreakNow()
        return .result(dialog: "Starting your next break.")
    }
}

struct StartLongBreakIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Long Break"
    static var description = IntentDescription("Starts a full long break regardless of cycle position.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppCoordinator.shared.startLongBreakNow()
        return .result(dialog: "Starting a long break.")
    }
}

struct StartStandBreakIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Stand Break"
    static var description = IntentDescription("Starts a stand-up and stretch break right now.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppCoordinator.shared.startStandBreakNow()
        return .result(dialog: "Time to stand up and stretch.")
    }
}

struct StartCustomBreakIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Custom Break"
    static var description = IntentDescription("Starts a custom break for the specified duration in seconds.")

    @Parameter(title: "Duration (seconds)", default: 120)
    var seconds: Int

    @Parameter(title: "Message")
    var message: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let clampedSeconds = URLCommandParser.clamp(seconds, to: URLCommandParser.customBreakSecondsRange)
        let sanitizedMessage = message.flatMap { URLCommandParser.sanitizeMessage($0) }
        AppCoordinator.shared.startCustomBreak(seconds: clampedSeconds, message: sanitizedMessage)
        return .result(dialog: "Started a \(TimeFormatting.formatDurationSummary(clampedSeconds)) break.")
    }
}

struct PauseStandooIntent: AppIntent {
    static var title: LocalizedStringResource = "Pause Standoo"
    static var description = IntentDescription("Pauses break reminders indefinitely or for a set number of minutes.")

    @Parameter(title: "Minutes (optional)")
    var minutes: Int?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let mins = minutes, mins > 0 {
            let clampedSeconds = URLCommandParser.clampMinutesToSeconds(mins, range: URLCommandParser.pauseSecondsRange)
            AppCoordinator.shared.pauseManual(for: clampedSeconds)
            return .result(dialog: "Paused Standoo for \(clampedSeconds / 60) minutes.")
        }
        AppCoordinator.shared.pauseManual(for: nil)
        return .result(dialog: "Paused Standoo.")
    }
}

struct ResumeStandooIntent: AppIntent {
    static var title: LocalizedStringResource = "Resume Standoo"
    static var description = IntentDescription("Resumes Standoo break reminders.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppCoordinator.shared.resumeManual()
        return .result(dialog: "Standoo is active again.")
    }
}

struct PostponeBreakIntent: AppIntent {
    static var title: LocalizedStringResource = "Postpone Break"
    static var description = IntentDescription("Postpones the upcoming break by the specified number of minutes.")

    @Parameter(title: "Minutes", default: 5)
    var minutes: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let clampedSeconds = URLCommandParser.clampMinutesToSeconds(minutes, range: URLCommandParser.postponeSecondsRange)
        AppCoordinator.shared.postponeBreak(by: clampedSeconds)
        return .result(dialog: "Postponed your next break by \(clampedSeconds / 60) minutes.")
    }
}

struct SkipNextBreakIntent: AppIntent {
    static var title: LocalizedStringResource = "Skip Next Break"
    static var description = IntentDescription("Skips the current or upcoming break if allowed by your rules.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppCoordinator.shared.skipOrAdvanceSkip()
        return .result(dialog: "Break skip requested.")
    }
}

struct RestartStandooIntent: AppIntent {
    static var title: LocalizedStringResource = "Restart Standoo Cycle"
    static var description = IntentDescription("Resets your active work session and break cycle.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppCoordinator.shared.restartCycle()
        return .result(dialog: "Restarted your Standoo focus session.")
    }
}

struct GetScreenScoreIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Screen Score"
    static var description = IntentDescription("Checks today's Screen Score and break summary.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let score = AppCoordinator.shared.currentScore
        let completed = AppCoordinator.shared.todayStats.completedBreaks
        guard score.hasActivity else {
            return .result(dialog: "No Screen Score data yet today (\(score.gradeLabel)) with \(completed) breaks taken.")
        }
        return .result(dialog: "Your Screen Score today is \(score.totalScore)/100 (\(score.gradeLabel)) with \(completed) breaks taken.")
    }
}

struct StandooFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "Pause Standoo During Focus"
    static var description: IntentDescription? = IntentDescription("Automatically pauses Standoo reminders while this Focus mode is active.")

    @Parameter(title: "Pause Break Reminders", default: false)
    var shouldPause: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "Standoo",
            subtitle: shouldPause ? "Pause reminders during this Focus" : "Keep reminders active"
        )
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppCoordinator.shared.setFocusFilterPaused(shouldPause)
        return .result()
    }
}

struct StandooAppShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartNextBreakIntent(),
            phrases: [
                "Take a break in \(.applicationName)",
                "Start next break in \(.applicationName)"
            ],
            shortTitle: "Start Break",
            systemImageName: "eye"
        )
        AppShortcut(
            intent: StartStandBreakIntent(),
            phrases: [
                "Start a stand break in \(.applicationName)",
                "Stand up with \(.applicationName)"
            ],
            shortTitle: "Stand Break",
            systemImageName: "figure.stand"
        )
        AppShortcut(
            intent: PauseStandooIntent(),
            phrases: [
                "Pause \(.applicationName)",
                "Pause reminders in \(.applicationName)"
            ],
            shortTitle: "Pause",
            systemImageName: "pause.circle"
        )
        AppShortcut(
            intent: ResumeStandooIntent(),
            phrases: [
                "Resume \(.applicationName)",
                "Resume reminders in \(.applicationName)"
            ],
            shortTitle: "Resume",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: GetScreenScoreIntent(),
            phrases: [
                "Check my screen score in \(.applicationName)",
                "What is my \(.applicationName) score"
            ],
            shortTitle: "Screen Score",
            systemImageName: "gauge.with.dots.needle.67percent"
        )
    }
}
