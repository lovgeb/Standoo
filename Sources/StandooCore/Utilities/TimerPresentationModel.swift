import Foundation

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

    public init(
        state: EngineState,
        secondsUntilNextBreak: Int,
        effectiveIntervalTargetSeconds: Int,
        nextBreakKind: BreakKind,
        currentSessionSeconds: Int,
        nextOfficeHoursResumeDate: Date? = nil,
        smartPauseAttributions: [SmartPauseAttribution] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let clampedRemaining = max(0, secondsUntilNextBreak)
        let target = Double(max(1, effectiveIntervalTargetSeconds))
        let workProgress = min(1.0, max(0.0, 1.0 - Double(clampedRemaining) / target))
        let clampedSession = max(0, currentSessionSeconds)

        switch state {
        case .running:
            self.ringProgress = workProgress
            self.visualTone = .running
            self.isMutedRing = false
            self.isActivePulse = true
            self.headerStatusText = state.statusLabel
            self.heroSymbolName = nextBreakKind.symbolName
            self.heroTitle = nextBreakKind.displayTitle
            self.primaryReadout = TimeFormatting.formatCountdown(clampedRemaining)
            self.subtitle = "Focused \(TimeFormatting.formatDurationSummary(clampedSession))"
            self.heroAccessibilityLabel =
                "Next break: \(nextBreakKind.displayTitle) in \(TimeFormatting.formatDurationSummary(clampedRemaining)), "
                + "focused \(TimeFormatting.formatDurationSummary(clampedSession))"
            self.contextBanner = nil
            self.canPostpone = true
            self.canAdvanceSkip = true
            self.canPause = true
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .preBreakWarning(let nextKind, let warningRemaining):
            let rem = max(0, warningRemaining)
            self.ringProgress = workProgress
            self.visualTone = .warning
            self.isMutedRing = false
            self.isActivePulse = true
            self.headerStatusText = state.statusLabel
            self.heroSymbolName = nextKind.symbolName
            self.heroTitle = "\(nextKind.displayTitle) Soon"
            self.primaryReadout = TimeFormatting.formatCountdown(rem)
            self.subtitle = "Focused \(TimeFormatting.formatDurationSummary(clampedSession))"
            self.heroAccessibilityLabel =
                "\(nextKind.displayTitle) starting in \(TimeFormatting.formatDurationSummary(rem)), "
                + "focused \(TimeFormatting.formatDurationSummary(clampedSession))"
            self.contextBanner = nil
            self.canPostpone = true
            self.canAdvanceSkip = true
            self.canPause = true
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .holdingForInput(let nextKind):
            self.ringProgress = workProgress
            self.visualTone = .warning
            self.isMutedRing = false
            self.isActivePulse = false
            self.headerStatusText = state.statusLabel
            self.heroSymbolName = nextKind.symbolName
            self.heroTitle = nextKind.displayTitle
            self.primaryReadout = TimeFormatting.formatCountdown(clampedRemaining)
            self.subtitle = "Waiting for typing pause"
            self.heroAccessibilityLabel = "Waiting for pause before \(nextKind.displayTitle)"
            self.contextBanner = nil
            self.canPostpone = true
            self.canAdvanceSkip = true
            self.canPause = true
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .onBreak(let session):
            self.ringProgress = session.progress
            self.visualTone = .onBreak
            self.isMutedRing = false
            self.isActivePulse = true
            self.headerStatusText = session.title
            self.heroSymbolName = session.kind.symbolName
            self.heroTitle = session.title
            self.primaryReadout = TimeFormatting.formatCountdown(session.remainingSeconds)
            self.subtitle = session.subtitle.isEmpty ? "Break in progress" : session.subtitle
            self.heroAccessibilityLabel =
                "\(session.title) in progress, \(TimeFormatting.formatDurationSummary(session.remainingSeconds)) remaining"
            self.contextBanner = nil
            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = false
            self.canStartBreakNow = false
            self.canRestartCycle = false

        case .manualPaused:
            let remainingPause = MenuBarStateFormatter.manualPauseRemainingSeconds(state: state, now: now)
            self.ringProgress = workProgress
            self.visualTone = .paused
            self.isMutedRing = true
            self.isActivePulse = false
            if let remainingPause, remainingPause > 0 {
                self.headerStatusText = "Paused · \(TimeFormatting.formatCountdown(remainingPause))"
                self.primaryReadout = TimeFormatting.formatCountdown(remainingPause)
                self.subtitle = "Resumes in \(TimeFormatting.formatDurationSummary(remainingPause))"
                self.heroAccessibilityLabel =
                    "Paused, resuming in \(TimeFormatting.formatDurationSummary(remainingPause))"
            } else {
                self.headerStatusText = "Paused"
                self.primaryReadout = "Paused"
                self.subtitle = "Breaks paused indefinitely"
                self.heroAccessibilityLabel = "Breaks paused indefinitely"
            }
            self.heroSymbolName = "pause.circle"
            self.heroTitle = "Manually Paused"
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
            self.ringProgress = workProgress
            self.visualTone = .smartPaused
            self.isMutedRing = true
            self.isActivePulse = false
            self.headerStatusText = state.statusLabel
            self.heroSymbolName = "moon.zzz"
            self.heroTitle = "Smart Paused"

            if let cooldown, cooldown > 0 {
                self.primaryReadout = TimeFormatting.formatCountdown(cooldown)
                self.subtitle = "Resuming in \(TimeFormatting.formatDurationSummary(cooldown))"
                let detail: String
                if sortedNames.isEmpty {
                    detail = "Breaks resume in \(TimeFormatting.formatDurationSummary(cooldown))."
                } else {
                    detail = "\(sortedNames.joined(separator: ", ")) · resuming in \(TimeFormatting.formatDurationSummary(cooldown))."
                }
                self.contextBanner = ContextBanner(
                    symbolName: "moon.zzz.fill",
                    title: "Smart Pause Cooldown",
                    detail: detail,
                    tone: .smartPaused,
                    attributions: effectiveAttributions
                )
                self.heroAccessibilityLabel = "Smart paused, resuming in \(TimeFormatting.formatDurationSummary(cooldown))"
            } else if !sortedNames.isEmpty {
                self.primaryReadout = "Paused"
                self.subtitle = "Paused automatically"
                let joined = sortedNames.joined(separator: ", ")
                self.contextBanner = ContextBanner(
                    symbolName: "moon.zzz.fill",
                    title: sortedNames.count == 1 ? "Smart Pause Active" : "Smart Pause (\(sortedNames.count) active)",
                    detail: joined,
                    tone: .smartPaused,
                    attributions: effectiveAttributions
                )
                self.heroAccessibilityLabel = "Smart paused: \(joined)"
            } else {
                self.primaryReadout = "Paused"
                self.subtitle = "Paused automatically"
                self.contextBanner = ContextBanner(
                    symbolName: "moon.zzz.fill",
                    title: "Smart Pause Active",
                    detail: "Breaks are paused automatically.",
                    tone: .smartPaused,
                    attributions: []
                )
                self.heroAccessibilityLabel = "Smart paused"
            }

            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .idleAway:
            self.ringProgress = workProgress
            self.visualTone = .muted
            self.isMutedRing = true
            self.isActivePulse = false
            self.headerStatusText = state.statusLabel
            self.heroSymbolName = "eye.circle"
            self.heroTitle = "Away"
            self.primaryReadout = "Away"
            self.subtitle = "Waiting for activity"
            self.heroAccessibilityLabel = "Away, waiting for activity"
            self.contextBanner = nil
            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .outsideOfficeHours:
            self.ringProgress = 0.0
            self.visualTone = .muted
            self.isMutedRing = true
            self.isActivePulse = false
            self.headerStatusText = state.statusLabel
            self.heroSymbolName = "clock.badge.xmark"
            self.heroTitle = "Outside Office Hours"
            self.primaryReadout = "Off Hours"
            if let resumeDate = nextOfficeHoursResumeDate {
                let formatted = Self.formatOfficeHoursResume(resumeDate, now: now, calendar: calendar)
                self.subtitle = "Resumes \(formatted)"
                self.contextBanner = ContextBanner(
                    symbolName: "clock.badge.checkmark",
                    title: "Office Hours Paused",
                    detail: "Breaks resume \(formatted).",
                    tone: .muted
                )
                self.heroAccessibilityLabel = "Outside office hours, breaks resume \(formatted)"
            } else {
                self.subtitle = "Outside scheduled hours"
                self.contextBanner = ContextBanner(
                    symbolName: "clock.badge.xmark",
                    title: "Office Hours Paused",
                    detail: "No upcoming office hours scheduled.",
                    tone: .muted
                )
                self.heroAccessibilityLabel = "Outside office hours"
            }
            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = false
            self.canStartBreakNow = true
            self.canRestartCycle = true

        case .stopped:
            self.ringProgress = 0.0
            self.visualTone = .muted
            self.isMutedRing = true
            self.isActivePulse = false
            self.headerStatusText = state.statusLabel
            self.heroSymbolName = "eye.slash"
            self.heroTitle = "Stopped"
            self.primaryReadout = "Stopped"
            self.subtitle = "Scheduler stopped"
            self.heroAccessibilityLabel = "Scheduler stopped"
            self.contextBanner = nil
            self.canPostpone = false
            self.canAdvanceSkip = false
            self.canPause = false
            self.showsResume = true
            self.canStartBreakNow = true
            self.canRestartCycle = false
        }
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
