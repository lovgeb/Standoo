import Foundation

/// Low-frequency timer presentation state derived only from engine state, upcoming break kind,
/// and scheduled office-hours resume date (free of 1 Hz timer counters).
public struct TimerStatePresentation: Equatable {
    public let visualTone: TimerPresentationModel.VisualTone
    public let isMutedRing: Bool
    public let isActivePulse: Bool
    public let heroSymbolName: String
    public let heroTitle: String
    public let contextBanner: TimerPresentationModel.ContextBanner?

    // Shared action-eligibility flags for Quick Look & right-click context menu.
    public let canPostpone: Bool
    public let canAdvanceSkip: Bool
    public let canPause: Bool
    public let showsResume: Bool
    public let canStartBreakNow: Bool
    public let canRestartCycle: Bool

    public init(
        state: EngineState,
        nextBreakKind: BreakKind,
        nextOfficeHoursResumeDate: Date? = nil,
        smartPauseAttributions: [SmartPauseAttribution] = []
    ) {
        switch state {
        case .running:
            self.visualTone = .running
            self.isMutedRing = false
            self.isActivePulse = true
            self.heroSymbolName = nextBreakKind.symbolName
            self.heroTitle = nextBreakKind.displayTitle
            self.contextBanner = nil
            self.canPostpone = true
            self.canAdvanceSkip = true
            self.canPause = true
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .preBreakWarning(let nextKind, _):
            self.visualTone = .warning
            self.isMutedRing = false
            self.isActivePulse = true
            self.heroSymbolName = nextKind.symbolName
            self.heroTitle = "\(nextKind.displayTitle) Soon"
            self.contextBanner = nil
            self.canPostpone = true
            self.canAdvanceSkip = true
            self.canPause = true
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .holdingForInput(let nextKind):
            self.visualTone = .warning
            self.isMutedRing = false
            self.isActivePulse = false
            self.heroSymbolName = nextKind.symbolName
            self.heroTitle = nextKind.displayTitle
            self.contextBanner = nil
            self.canPostpone = true
            self.canAdvanceSkip = true
            self.canPause = true
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .onBreak(let session):
            self.visualTone = .onBreak
            self.isMutedRing = false
            self.isActivePulse = true
            self.heroSymbolName = session.kind.symbolName
            self.heroTitle = session.title
            self.contextBanner = nil
            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = false
            self.canStartBreakNow = false
            self.canRestartCycle = false

        case .manualPaused:
            self.visualTone = .paused
            self.isMutedRing = true
            self.isActivePulse = false
            self.heroSymbolName = "pause.circle"
            self.heroTitle = "Manual Pause"
            self.contextBanner = nil
            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = true
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .smartPaused(let reasons, let cooldown):
            let effectiveAttributions: [SmartPauseAttribution]
            if !smartPauseAttributions.isEmpty {
                effectiveAttributions = smartPauseAttributions
            } else {
                effectiveAttributions =
                    reasons
                    .sorted { $0.displayName < $1.displayName }
                    .map { SmartPauseAttribution(reason: $0) }
            }
            let sortedNames = effectiveAttributions.map(\.formattedLabel)
            self.visualTone = .smartPaused
            self.isMutedRing = true
            self.isActivePulse = false
            self.heroSymbolName = "moon.zzz"
            self.heroTitle = "Smart Paused"

            if let cooldown, cooldown > 0 {
                let detail: String
                if sortedNames.isEmpty {
                    detail = "Breaks resume in \(TimeFormatting.formatDurationSummary(cooldown))."
                } else {
                    detail = "\(sortedNames.joined(separator: ", ")) · resuming in \(TimeFormatting.formatDurationSummary(cooldown))."
                }
                self.contextBanner = TimerPresentationModel.ContextBanner(
                    symbolName: "moon.zzz.fill",
                    title: "Smart Pause Cooldown",
                    detail: detail,
                    tone: .smartPaused,
                    attributions: effectiveAttributions
                )
            } else if !sortedNames.isEmpty {
                let joined = sortedNames.joined(separator: ", ")
                self.contextBanner = TimerPresentationModel.ContextBanner(
                    symbolName: "moon.zzz.fill",
                    title: sortedNames.count == 1 ? "Smart Pause Active" : "Smart Pause (\(sortedNames.count) active)",
                    detail: joined,
                    tone: .smartPaused,
                    attributions: effectiveAttributions
                )
            } else {
                self.contextBanner = TimerPresentationModel.ContextBanner(
                    symbolName: "moon.zzz.fill",
                    title: "Smart Pause Active",
                    detail: "Breaks are paused automatically.",
                    tone: .smartPaused,
                    attributions: []
                )
            }

            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .idleAway:
            self.visualTone = .muted
            self.isMutedRing = true
            self.isActivePulse = false
            self.heroSymbolName = "eye.circle"
            self.heroTitle = "Away"
            self.contextBanner = nil
            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .outsideOfficeHours:
            self.visualTone = .muted
            self.isMutedRing = true
            self.isActivePulse = false
            self.heroSymbolName = "clock.badge.xmark"
            self.heroTitle = "Office Hours"
            if nextOfficeHoursResumeDate != nil {
                self.contextBanner = nil
            } else {
                self.contextBanner = TimerPresentationModel.ContextBanner(
                    symbolName: "clock.badge.xmark",
                    title: "Office Hours Paused",
                    detail: "No upcoming office hours scheduled.",
                    tone: .muted
                )
            }
            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .stopped:
            self.visualTone = .muted
            self.isMutedRing = true
            self.isActivePulse = false
            self.heroSymbolName = "eye.slash"
            self.heroTitle = "Stopped"
            self.contextBanner = nil
            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = true
            self.canStartBreakNow = true
            self.canRestartCycle = false
        }
    }
}

/// High-frequency 1 Hz readout fields isolated for leaf SwiftUI timer views.
public struct TimerLiveReadout: Equatable {
    public let ringProgress: Double
    public let primaryReadout: String
    public let subtitle: String
    public let headerStatusText: String
    public let heroAccessibilityLabel: String

    public init(
        state: EngineState,
        secondsUntilNextBreak: Int,
        effectiveIntervalTargetSeconds: Int,
        nextBreakKind: BreakKind,
        currentSessionSeconds: Int,
        manualPauseRemainingSeconds: Int? = nil,
        nextOfficeHoursResumeDate: Date? = nil,
        smartPauseAttributions: [SmartPauseAttribution] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let clampedRemaining = max(0, secondsUntilNextBreak)
        let clampedSession = max(0, currentSessionSeconds)
        self.ringProgress = Self.ringProgress(
            state: state,
            secondsUntilNextBreak: secondsUntilNextBreak,
            effectiveIntervalTargetSeconds: effectiveIntervalTargetSeconds
        )
        self.headerStatusText = Self.headerStatusText(
            state: state,
            manualPauseRemainingSeconds: manualPauseRemainingSeconds,
            now: now
        )

        switch state {
        case .running:
            self.primaryReadout = TimeFormatting.formatCountdown(clampedRemaining)
            self.subtitle = "Focused \(TimeFormatting.formatDurationSummary(clampedSession))"
            self.heroAccessibilityLabel =
                "Next break: \(nextBreakKind.displayTitle) in \(TimeFormatting.formatDurationSummary(clampedRemaining)), "
                + "focused \(TimeFormatting.formatDurationSummary(clampedSession))"

        case .preBreakWarning(let nextKind, let warningRemaining):
            let rem = max(0, warningRemaining)
            self.primaryReadout = TimeFormatting.formatCountdown(rem)
            self.subtitle = "Focused \(TimeFormatting.formatDurationSummary(clampedSession))"
            self.heroAccessibilityLabel =
                "\(nextKind.displayTitle) starting in \(TimeFormatting.formatDurationSummary(rem)), "
                + "focused \(TimeFormatting.formatDurationSummary(clampedSession))"

        case .holdingForInput(let nextKind):
            self.primaryReadout = TimeFormatting.formatCountdown(clampedRemaining)
            self.subtitle = "Waiting for typing pause"
            self.heroAccessibilityLabel = "Waiting for pause before \(nextKind.displayTitle)"

        case .onBreak(let session):
            self.primaryReadout = TimeFormatting.formatCountdown(session.remainingSeconds)
            self.subtitle = session.subtitle.isEmpty ? "Break in progress" : session.subtitle
            self.heroAccessibilityLabel =
                "\(session.title) in progress, \(TimeFormatting.formatDurationSummary(session.remainingSeconds)) remaining"

        case .manualPaused:
            let remainingPause =
                manualPauseRemainingSeconds ?? MenuBarStateFormatter.manualPauseRemainingSeconds(state: state, now: now)
            if let remainingPause, remainingPause > 0 {
                self.primaryReadout = TimeFormatting.formatCountdown(remainingPause)
                self.subtitle = "Resumes in \(TimeFormatting.formatDurationSummary(remainingPause))"
                self.heroAccessibilityLabel =
                    "Paused, resuming in \(TimeFormatting.formatDurationSummary(remainingPause))"
            } else {
                self.primaryReadout = "Indefinite"
                self.subtitle = "Resume anytime"
                self.heroAccessibilityLabel = "Breaks paused indefinitely"
            }

        case .smartPaused(let reasons, let cooldown):
            let effectiveAttributions: [SmartPauseAttribution]
            if !smartPauseAttributions.isEmpty {
                effectiveAttributions = smartPauseAttributions
            } else {
                effectiveAttributions =
                    reasons
                    .sorted { $0.displayName < $1.displayName }
                    .map { SmartPauseAttribution(reason: $0) }
            }
            let sortedNames = effectiveAttributions.map(\.formattedLabel)
            if let cooldown, cooldown > 0 {
                self.primaryReadout = TimeFormatting.formatCountdown(cooldown)
                self.subtitle = "Resuming in \(TimeFormatting.formatDurationSummary(cooldown))"
                self.heroAccessibilityLabel = "Smart paused, resuming in \(TimeFormatting.formatDurationSummary(cooldown))"
            } else if !sortedNames.isEmpty {
                self.primaryReadout = "Paused"
                self.subtitle = "Paused automatically"
                self.heroAccessibilityLabel = "Smart paused: \(sortedNames.joined(separator: ", "))"
            } else {
                self.primaryReadout = "Paused"
                self.subtitle = "Paused automatically"
                self.heroAccessibilityLabel = "Smart paused"
            }

        case .idleAway:
            self.primaryReadout = "Away"
            self.subtitle = "Waiting for activity"
            self.heroAccessibilityLabel = "Away, waiting for activity"

        case .outsideOfficeHours:
            self.primaryReadout = "Off Hours"
            if let resumeDate = nextOfficeHoursResumeDate {
                let formatted = TimerPresentationModel.formatOfficeHoursResume(resumeDate, now: now, calendar: calendar)
                self.subtitle = "Resumes \(formatted)"
                self.heroAccessibilityLabel = "Outside office hours, breaks resume \(formatted)"
            } else {
                self.subtitle = "Outside scheduled hours"
                self.heroAccessibilityLabel = "Outside office hours"
            }

        case .stopped:
            self.primaryReadout = "Stopped"
            self.subtitle = "Scheduler stopped"
            self.heroAccessibilityLabel = "Scheduler stopped"
        }
    }

    /// Computes normalized 0...1 hero ring progress without reading unrelated session or pause counters.
    public static func ringProgress(
        state: EngineState,
        secondsUntilNextBreak: Int,
        effectiveIntervalTargetSeconds: Int
    ) -> Double {
        switch state {
        case .onBreak(let session):
            return session.progress
        case .outsideOfficeHours, .stopped:
            return 0.0
        case .running, .preBreakWarning, .holdingForInput, .manualPaused, .smartPaused, .idleAway:
            let clampedRemaining = max(0, secondsUntilNextBreak)
            let target = Double(max(1, effectiveIntervalTargetSeconds))
            return min(1.0, max(0.0, 1.0 - Double(clampedRemaining) / target))
        }
    }

    /// Computes concise header status badge text while only needing pause remaining seconds during `.manualPaused`.
    public static func headerStatusText(
        state: EngineState,
        manualPauseRemainingSeconds: Int? = nil,
        now: Date = Date()
    ) -> String {
        switch state {
        case .onBreak(let session):
            return session.title
        case .manualPaused:
            let remainingPause =
                manualPauseRemainingSeconds ?? MenuBarStateFormatter.manualPauseRemainingSeconds(state: state, now: now)
            if let remainingPause, remainingPause > 0 {
                return "Paused · \(TimeFormatting.formatCountdown(remainingPause))"
            }
            return "Paused"
        case .running, .preBreakWarning, .holdingForInput, .smartPaused, .idleAway, .outsideOfficeHours, .stopped:
            return state.statusLabel
        }
    }
}

/// Pure-Foundation presentation model unifying timer state across Quick Look and the macOS menu bar.
public struct TimerPresentationModel: Equatable {
    public enum VisualTone: Equatable {
        case running
        case warning
        case onBreak
        case paused
        case smartPaused
        case muted
    }

    public struct ContextBanner: Equatable {
        public let symbolName: String
        public let title: String
        public let detail: String
        public let tone: VisualTone
        public let attributions: [SmartPauseAttribution]

        public init(
            symbolName: String,
            title: String,
            detail: String,
            tone: VisualTone,
            attributions: [SmartPauseAttribution] = []
        ) {
            self.symbolName = symbolName
            self.title = title
            self.detail = detail
            self.tone = tone
            self.attributions = attributions
        }
    }

    public let ringProgress: Double
    public let visualTone: VisualTone
    public let isMutedRing: Bool
    public let isActivePulse: Bool
    public let headerStatusText: String
    public let heroSymbolName: String
    public let heroTitle: String
    public let primaryReadout: String
    public let subtitle: String
    public let heroAccessibilityLabel: String
    public let contextBanner: ContextBanner?

    // Shared action-eligibility flags for Quick Look & right-click context menu.
    public let canPostpone: Bool
    public let canAdvanceSkip: Bool
    public let canPause: Bool
    public let showsResume: Bool
    public let canStartBreakNow: Bool
    public let canRestartCycle: Bool

    private struct ActionCapabilities {
        let canPostpone: Bool
        let canAdvanceSkip: Bool
        let canPause: Bool
        let showsResume: Bool
        let canStartBreakNow: Bool
        let canRestartCycle: Bool
    }

    private static func actionCapabilities(for state: EngineState) -> ActionCapabilities {
        switch state {
        case .running, .preBreakWarning, .holdingForInput:
            return ActionCapabilities(
                canPostpone: true,
                canAdvanceSkip: true,
                canPause: true,
                showsResume: false,
                canStartBreakNow: true,
                canRestartCycle: true
            )
        case .onBreak:
            return ActionCapabilities(
                canPostpone: false,
                canAdvanceSkip: false,
                canPause: false,
                showsResume: false,
                canStartBreakNow: false,
                canRestartCycle: false
            )
        case .manualPaused:
            return ActionCapabilities(
                canPostpone: false,
                canAdvanceSkip: false,
                canPause: false,
                showsResume: true,
                canStartBreakNow: true,
                canRestartCycle: true
            )
        case .smartPaused, .idleAway, .outsideOfficeHours:
            return ActionCapabilities(
                canPostpone: false,
                canAdvanceSkip: false,
                canPause: false,
                showsResume: false,
                canStartBreakNow: true,
                canRestartCycle: true
            )
        case .stopped:
            return ActionCapabilities(
                canPostpone: false,
                canAdvanceSkip: false,
                canPause: false,
                showsResume: true,
                canStartBreakNow: true,
                canRestartCycle: false
            )
        }
    }

    public init(
        state: EngineState,
        secondsUntilNextBreak: Int,
        effectiveIntervalTargetSeconds: Int,
        nextBreakKind: BreakKind,
        currentSessionSeconds: Int,
        manualPauseRemainingSeconds: Int? = nil,
        nextOfficeHoursResumeDate: Date? = nil,
        smartPauseAttributions: [SmartPauseAttribution] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let statePresentation = TimerStatePresentation(
            state: state,
            nextBreakKind: nextBreakKind,
            nextOfficeHoursResumeDate: nextOfficeHoursResumeDate,
            smartPauseAttributions: smartPauseAttributions
        )
        let liveReadout = TimerLiveReadout(
            state: state,
            secondsUntilNextBreak: secondsUntilNextBreak,
            effectiveIntervalTargetSeconds: effectiveIntervalTargetSeconds,
            nextBreakKind: nextBreakKind,
            currentSessionSeconds: currentSessionSeconds,
            manualPauseRemainingSeconds: manualPauseRemainingSeconds,
            nextOfficeHoursResumeDate: nextOfficeHoursResumeDate,
            smartPauseAttributions: smartPauseAttributions,
            now: now,
            calendar: calendar
        )

        self.ringProgress = liveReadout.ringProgress
        self.visualTone = statePresentation.visualTone
        self.isMutedRing = statePresentation.isMutedRing
        self.isActivePulse = statePresentation.isActivePulse
        self.headerStatusText = liveReadout.headerStatusText
        self.heroSymbolName = statePresentation.heroSymbolName
        self.heroTitle = statePresentation.heroTitle
        self.primaryReadout = liveReadout.primaryReadout
        self.subtitle = liveReadout.subtitle
        self.heroAccessibilityLabel = liveReadout.heroAccessibilityLabel
        self.contextBanner = statePresentation.contextBanner
        self.canPostpone = statePresentation.canPostpone
        self.canAdvanceSkip = statePresentation.canAdvanceSkip
        self.canPause = statePresentation.canPause
        self.showsResume = statePresentation.showsResume
        self.canStartBreakNow = statePresentation.canStartBreakNow
        self.canRestartCycle = statePresentation.canRestartCycle
    }

    /// Formats a scheduled Office Hours resume timestamp cleanly (e.g. "today at 09:00", "tomorrow at 09:00", "Mon at 09:00").
    public static func formatOfficeHoursResume(
        _ resumeDate: Date,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let timeFormatter = DateFormatter()
        timeFormatter.calendar = calendar
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        timeFormatter.timeZone = calendar.timeZone
        timeFormatter.dateFormat = "HH:mm"
        let timeText = timeFormatter.string(from: resumeDate)

        if calendar.isDate(resumeDate, inSameDayAs: now) {
            return "today at \(timeText)"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) {
            if calendar.isDate(resumeDate, inSameDayAs: tomorrow) {
                return "tomorrow at \(timeText)"
            }
        }

        let weekdayFormatter = DateFormatter()
        weekdayFormatter.calendar = calendar
        weekdayFormatter.locale = Locale(identifier: "en_US_POSIX")
        weekdayFormatter.timeZone = calendar.timeZone
        weekdayFormatter.dateFormat = "EEE"
        let dayText = weekdayFormatter.string(from: resumeDate)
        return "\(dayText) at \(timeText)"
    }
}
