import Foundation

extension BreakPreset {
    public static let namedPresets: [BreakPreset] = [
        .standooErgonomic,
        .balanced,
        .deepFocus,
        .eyeCare,
        .wellness
    ]

    /// Deterministically matches the interval and break-toggle fields of `settings`
    /// against the five built-in presets, returning `.custom` if none match exactly.
    public static func matching(_ settings: AppSettings) -> BreakPreset {
        for candidate in namedPresets where candidate.matches(settings) {
            return candidate
        }
        return .custom
    }

    public func matches(_ settings: AppSettings) -> Bool {
        switch self {
        case .standooErgonomic:
            return settings.workIntervalMinutes == 20
                && settings.shortBreakSeconds == 20
                && !settings.longBreakEnabled
                && settings.standBreakEnabled
                && settings.standBreakEveryNBreaks == 3
                && settings.standBreakSeconds == 180
        case .balanced:
            return settings.workIntervalMinutes == 20
                && settings.shortBreakSeconds == 20
                && !settings.longBreakEnabled
                && !settings.standBreakEnabled
        case .deepFocus:
            return settings.workIntervalMinutes == 45
                && settings.shortBreakSeconds == 30
                && settings.longBreakEnabled
                && settings.longBreakEveryNBreaks == 3
                && settings.longBreakSeconds == 300
                && !settings.standBreakEnabled
        case .eyeCare:
            return settings.workIntervalMinutes == 15
                && settings.shortBreakSeconds == 15
                && settings.longBreakEnabled
                && settings.longBreakEveryNBreaks == 4
                && settings.longBreakSeconds == 180
                && !settings.standBreakEnabled
        case .wellness:
            return settings.workIntervalMinutes == 25
                && settings.shortBreakSeconds == 45
                && settings.longBreakEnabled
                && settings.longBreakEveryNBreaks == 2
                && settings.longBreakSeconds == 300
                && settings.standBreakEnabled
                && settings.standBreakEveryNBreaks == 4
                && settings.standBreakSeconds == 180
        case .custom:
            return false
        }
    }
}

extension AppSettings {
    public var matchedPreset: BreakPreset {
        BreakPreset.matching(self)
    }

    public func hasSameBreakIntervals(as other: AppSettings) -> Bool {
        workIntervalMinutes == other.workIntervalMinutes
            && shortBreakSeconds == other.shortBreakSeconds
            && longBreakEnabled == other.longBreakEnabled
            && longBreakEveryNBreaks == other.longBreakEveryNBreaks
            && longBreakSeconds == other.longBreakSeconds
            && standBreakEnabled == other.standBreakEnabled
            && standBreakEveryNBreaks == other.standBreakEveryNBreaks
            && standBreakSeconds == other.standBreakSeconds
    }
}
