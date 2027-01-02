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

struct TogglePauseIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Pause"
    static var description = IntentDescription("Toggles Standoo between paused and active states.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppCoordinator.shared.togglePauseOrResume()
        if case .manualPaused = AppCoordinator.shared.engineState {
            return .result(dialog: "Paused Standoo.")
        }
        return .result(dialog: "Standoo is active again.")
    }
}

struct EndBreakIntent: AppIntent {
    static var title: LocalizedStringResource = "End Break"
    static var description = IntentDescription("Ends the current break early if allowed by your break discipline settings.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppCoordinator.shared.endBreakEarly()
        return .result(dialog: "Requested to end the current break.")
    }
}

struct StandooStatusEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Standoo Status"
    static var defaultQuery = StandooStatusQuery()

    var id: String = "current"

    @Property(title: "State")
    var state: String

    @Property(title: "Seconds Until Next Break")
    var secondsUntilNextBreak: Int

    @Property(title: "Next Break Kind")
    var nextBreakKind: String

    @Property(title: "Screen Score")
    var screenScore: Int

    @Property(title: "Is Paused")
    var isPaused: Bool

    @Property(title: "Is On Break")
    var isOnBreak: Bool

    @Property(title: "Completed Breaks Today")
    var completedBreaksToday: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(state)",
            subtitle: "\(nextBreakKind) · Screen Score \(screenScore)/100"
        )
    }

    init(
        state: String,
        secondsUntilNextBreak: Int,
        nextBreakKind: String,
        screenScore: Int,
        isPaused: Bool,
        isOnBreak: Bool,
        completedBreaksToday: Int
    ) {
        self.state = state
        self.secondsUntilNextBreak = secondsUntilNextBreak
        self.nextBreakKind = nextBreakKind
        self.screenScore = screenScore
        self.isPaused = isPaused
        self.isOnBreak = isOnBreak
        self.completedBreaksToday = completedBreaksToday
    }

    @MainActor
    static func current() -> StandooStatusEntity {
        let coordinator = AppCoordinator.shared
        let isPaused: Bool
        let isOnBreak: Bool
        switch coordinator.engineState {
        case .manualPaused, .smartPaused, .outsideOfficeHours, .stopped:
            isPaused = true
            isOnBreak = false
        case .onBreak:
            isPaused = false
            isOnBreak = true
        case .running, .preBreakWarning, .holdingForInput, .idleAway:
            isPaused = false
            isOnBreak = false
        }
        return StandooStatusEntity(
            state: coordinator.engineState.statusLabel,
            secondsUntilNextBreak: coordinator.secondsUntilNextBreak,
            nextBreakKind: coordinator.nextBreakKind.displayTitle,
            screenScore: coordinator.currentScore.totalScore,
            isPaused: isPaused,
            isOnBreak: isOnBreak,
            completedBreaksToday: coordinator.todayCompletedBreaks
        )
    }
}

struct StandooStatusQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [StandooStatusEntity] {
        guard identifiers.contains("current") else { return [] }
        let status = await StandooStatusEntity.current()
        return [status]
    }

    func suggestedEntities() async throws -> [StandooStatusEntity] {
        let status = await StandooStatusEntity.current()
        return [status]
    }
}

struct GetStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Standoo Status"
    static var description = IntentDescription("Returns Standoo's current state, countdown, next break kind, and Screen Score.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<StandooStatusEntity> & ProvidesDialog {
        let status = StandooStatusEntity.current()
        let countdown = TimeFormatting.formatDurationSummary(status.secondsUntilNextBreak)
        return .result(
            value: status,
            dialog: "Standoo is \(status.state). Next: \(status.nextBreakKind) in \(countdown). Screen Score: \(status.screenScore)/100."
        )
    }
}

struct GetScreenScoreIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Screen Score"
    static var description = IntentDescription("Checks today's Screen Score and break summary.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let score = AppCoordinator.shared.currentScore
        let completed = AppCoordinator.shared.todayStats.completedBreaks
        guard score.hasActivity else {
            return .result(
                value: 0,
                dialog: "No Screen Score data yet today (\(score.gradeLabel)) with \(completed) breaks taken."
            )
        }
        return .result(
            value: score.totalScore,
            dialog: "Your Screen Score today is \(score.totalScore)/100 (\(score.gradeLabel)) with \(completed) breaks taken."
        )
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
