import Foundation

public enum BreakPreset: String, Codable, CaseIterable, Identifiable {
    case standooErgonomic
    case balanced
    case deepFocus
    case eyeCare
    case wellness
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standooErgonomic: return "Standoo Ergonomic"
        case .balanced: return "Balanced (20-20-20)"
        case .deepFocus: return "Deep Focus"
        case .eyeCare: return "Eye Care"
        case .wellness: return "Wellness"
        case .custom: return "Custom"
        }
    }

    public var subtitle: String {
        switch self {
        case .standooErgonomic: return "20m work · 20s eye break · 3m stand every 3"
        case .balanced: return "20m work · 20s eye break · Long off"
        case .deepFocus: return "45m work · 30s short · 5m long every 3"
        case .eyeCare: return "15m work · 15s short · 3m long every 4"
        case .wellness: return "25m work · 45s short · 5m long every 2"
        case .custom: return "Tailored intervals"
        }
    }

    public func apply(to settings: inout AppSettings) {
        settings.preset = self
        switch self {
        case .standooErgonomic:
            settings.workIntervalMinutes = 20
            settings.shortBreakSeconds = 20
            settings.longBreakEnabled = false
            settings.standBreakEnabled = true
            settings.standBreakEveryNBreaks = 3
            settings.standBreakSeconds = 180
        case .balanced:
            settings.workIntervalMinutes = 20
            settings.shortBreakSeconds = 20
            settings.longBreakEnabled = false
            settings.standBreakEnabled = false
        case .deepFocus:
            settings.workIntervalMinutes = 45
            settings.shortBreakSeconds = 30
            settings.longBreakEnabled = true
            settings.longBreakEveryNBreaks = 3
            settings.longBreakSeconds = 300
            settings.standBreakEnabled = false
        case .eyeCare:
            settings.workIntervalMinutes = 15
            settings.shortBreakSeconds = 15
            settings.longBreakEnabled = true
            settings.longBreakEveryNBreaks = 4
            settings.longBreakSeconds = 180
            settings.standBreakEnabled = false
        case .wellness:
            settings.workIntervalMinutes = 25
            settings.shortBreakSeconds = 45
            settings.longBreakEnabled = true
            settings.longBreakEveryNBreaks = 2
            settings.longBreakSeconds = 300
            settings.standBreakEnabled = true
            settings.standBreakEveryNBreaks = 4
            settings.standBreakSeconds = 180
        case .custom:
            break
        }
    }
}

public enum SkipDifficulty: String, Codable, CaseIterable, Identifiable {
    case casual
    case balanced
    case hardcore

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .casual: return "Casual"
        case .balanced: return "Balanced"
        case .hardcore: return "Hardcore"
        }
    }

    public var description: String {
        switch self {
        case .casual: return "Skip any break instantly without delay."
        case .balanced: return "Skip unlocks after a brief mindful delay."
        case .hardcore: return "Breaks are locked and cannot be skipped."
        }
    }
}

public enum BreakScreenStyle: String, Codable, CaseIterable, Identifiable {
    case cover
    case splitScreen

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cover: return "Cover Screen"
        case .splitScreen: return "Split the Screen"
        }
    }
}

public enum AnimatedBackgroundPreset: String, Codable, CaseIterable, Identifiable {
    case aurora
    case vortex
    case nebula
    case galaxy
    case oceanDrift
    case warmDusk

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .aurora: return "Aurora"
        case .vortex: return "Vortex"
        case .nebula: return "Nebula"
        case .galaxy: return "Galaxy"
        case .oceanDrift: return "Ocean Drift"
        case .warmDusk: return "Warm Dusk"
        }
    }
}

public enum CoverBackgroundType: Codable, Equatable, Identifiable {
    case desktopBlur
    case wallpaper
    case animated(AnimatedBackgroundPreset)
    case customImage(path: String)

    public var id: String {
        switch self {
        case .desktopBlur: return "desktopBlur"
        case .wallpaper: return "wallpaper"
        case .animated(let preset): return "animated-\(preset.rawValue)"
        case .customImage(let path): return "custom-\(path)"
        }
    }

    public var displayName: String {
        switch self {
        case .desktopBlur: return "Desktop Blur"
        case .wallpaper: return "Wallpaper"
        case .animated(let preset): return preset.displayName
        case .customImage: return "Custom Image"
        }
    }
}

public enum SplitTexturePreset: String, Codable, CaseIterable, Identifiable {
    case linen
    case leatherDark
    case leatherSaddle
    case leatherOlive
    case cuttingMatGreen
    case cuttingMatNavy
    case cuttingMatCharcoal
    case cuttingMatTerracotta
    case cuttingMatSand
    case brushedMetal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .linen: return "Linen"
        case .leatherDark: return "Leather · Espresso"
        case .leatherSaddle: return "Leather · Saddle"
        case .leatherOlive: return "Leather · Olive"
        case .cuttingMatGreen: return "Cutting Mat · Classic Green"
        case .cuttingMatNavy: return "Cutting Mat · Navy"
        case .cuttingMatCharcoal: return "Cutting Mat · Charcoal"
        case .cuttingMatTerracotta: return "Cutting Mat · Terracotta"
        case .cuttingMatSand: return "Cutting Mat · Sand"
        case .brushedMetal: return "Brushed Metal"
        }
    }

    public var categoryName: String {
        switch self {
        case .linen: return "Linen"
        case .leatherDark, .leatherSaddle, .leatherOlive: return "Leather"
        case .cuttingMatGreen, .cuttingMatNavy, .cuttingMatCharcoal, .cuttingMatTerracotta, .cuttingMatSand:
            return "Cutting Mat"
        case .brushedMetal: return "Brushed Metal"
        }
    }
}

public enum SoundChoice: String, Codable, CaseIterable, Identifiable {
    case none
    case softChime
    case crystalReturn
    case singingBowl
    case waterDrop
    case woodTap
    case windBreeze
    case morningHarp
    case zenGong
    case glassPing
    case gentlePulse

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .softChime: return "Soft Chime"
        case .crystalReturn: return "Crystal Return"
        case .singingBowl: return "Singing Bowl"
        case .waterDrop: return "Water Drop"
        case .woodTap: return "Wood Tap"
        case .windBreeze: return "Wind Breeze"
        case .morningHarp: return "Morning Harp"
        case .zenGong: return "Zen Gong"
        case .glassPing: return "Glass Ping"
        case .gentlePulse: return "Gentle Pulse"
        }
    }
}

public enum ReminderSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var displayName: String { rawValue.capitalized }
}

public enum ReminderPosition: String, Codable, CaseIterable, Identifiable {
    case topCenter
    case center
    case bottomCenter
    case topRight
    case bottomRight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .topCenter: return "Top Center"
        case .center: return "Center"
        case .bottomCenter: return "Bottom Center"
        case .topRight: return "Top Right"
        case .bottomRight: return "Bottom Right"
        }
    }
}

public enum VideoDetectionMode: String, Codable, CaseIterable, Identifiable {
    case foregroundOnly
    case foregroundAndBackground

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .foregroundOnly: return "Frontmost Only"
        case .foregroundAndBackground: return "Including Background"
        }
    }
}

public enum MenuBarDisplayMode: String, Codable, CaseIterable, Identifiable {
    case iconAndTime
    case iconOnly
    case timeOnly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .iconAndTime: return "Icon & Countdown"
        case .iconOnly: return "Icon Only"
        case .timeOnly: return "Countdown Only"
        }
    }
}

public struct HotKeyBinding: Codable, Equatable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public var displayLabel: String
    public var isEnabled: Bool

    public init(keyCode: UInt32, modifiers: UInt32, displayLabel: String, isEnabled: Bool = true) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.displayLabel = displayLabel
        self.isEnabled = isEnabled
    }
}

public struct HotKeysConfig: Codable, Equatable {
    // Carbon modifier masks: cmdKey=256, shiftKey=512, optionKey=2048, controlKey=4096
    public var toggleQuickLook: HotKeyBinding
    public var startNextBreak: HotKeyBinding
    public var startCustomBreak: HotKeyBinding
    public var togglePause: HotKeyBinding
    public var restartCycle: HotKeyBinding

    public static let `default` = HotKeysConfig(
        toggleQuickLook: HotKeyBinding(keyCode: 37, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘L"),
        startNextBreak: HotKeyBinding(keyCode: 11, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘B"),
        startCustomBreak: HotKeyBinding(keyCode: 8, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘C"),
        togglePause: HotKeyBinding(keyCode: 35, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘P"),
        restartCycle: HotKeyBinding(keyCode: 15, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘R")
    )
}

public struct DaySchedule: Codable, Equatable, Identifiable {
    public var weekday: Int // 1=Sun, 2=Mon, ..., 7=Sat
    public var isEnabled: Bool
    public var startHour: Int
    public var startMinute: Int
    public var endHour: Int
    public var endMinute: Int

    public var id: Int { weekday }

    public var weekdayName: String {
        switch weekday {
        case 1: return "Sunday"
        case 2: return "Monday"
        case 3: return "Tuesday"
        case 4: return "Wednesday"
        case 5: return "Thursday"
        case 6: return "Friday"
        case 7: return "Saturday"
        default: return "Day \(weekday)"
        }
    }

    public var shortName: String {
        String(weekdayName.prefix(3))
    }

    public var isOvernight: Bool {
        let startTotal = startHour * 60 + startMinute
        let endTotal = endHour * 60 + endMinute
        return endTotal <= startTotal
    }

    public init(weekday: Int, isEnabled: Bool, startHour: Int, startMinute: Int, endHour: Int, endMinute: Int) {
        self.weekday = weekday
        self.isEnabled = isEnabled
        self.startHour = startHour
        self.startMinute = startMinute
        self.endHour = endHour
        self.endMinute = endMinute
    }
}

public struct OfficeHoursConfig: Codable, Equatable {
    public var isEnabled: Bool
    public var schedules: [DaySchedule]

    public init(isEnabled: Bool = false, schedules: [DaySchedule] = OfficeHoursConfig.defaultSchedules) {
        self.isEnabled = isEnabled
        self.schedules = schedules
    }

    public static let defaultSchedules: [DaySchedule] = [
        DaySchedule(weekday: 2, isEnabled: true, startHour: 9, startMinute: 0, endHour: 18, endMinute: 0),
        DaySchedule(weekday: 3, isEnabled: true, startHour: 9, startMinute: 0, endHour: 18, endMinute: 0),
        DaySchedule(weekday: 4, isEnabled: true, startHour: 9, startMinute: 0, endHour: 18, endMinute: 0),
        DaySchedule(weekday: 5, isEnabled: true, startHour: 9, startMinute: 0, endHour: 18, endMinute: 0),
        DaySchedule(weekday: 6, isEnabled: true, startHour: 9, startMinute: 0, endHour: 18, endMinute: 0),
        DaySchedule(weekday: 7, isEnabled: false, startHour: 10, startMinute: 0, endHour: 16, endMinute: 0),
        DaySchedule(weekday: 1, isEnabled: false, startHour: 10, startMinute: 0, endHour: 16, endMinute: 0)
    ]

    public func schedule(for weekday: Int) -> DaySchedule? {
        schedules.first { $0.weekday == weekday }
    }
}

public struct BuiltInWellnessConfig: Codable, Equatable {
    public var isEnabled: Bool
    public var intervalMinutes: Int
    public var size: ReminderSize
    public var position: ReminderPosition
    public var sound: SoundChoice
    public var message: String

    public init(
        isEnabled: Bool,
        intervalMinutes: Int,
        size: ReminderSize = .medium,
        position: ReminderPosition = .topCenter,
        sound: SoundChoice = .gentlePulse,
        message: String
    ) {
        self.isEnabled = isEnabled
        self.intervalMinutes = intervalMinutes
        self.size = size
        self.position = position
        self.sound = sound
        self.message = message
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled, intervalMinutes, size, position, sound, message
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.intervalMinutes = max(1, try container.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 15)
        self.size = try container.decodeIfPresent(ReminderSize.self, forKey: .size) ?? .medium
        self.position = try container.decodeIfPresent(ReminderPosition.self, forKey: .position) ?? .topCenter
        self.sound = try container.decodeIfPresent(SoundChoice.self, forKey: .sound) ?? .gentlePulse
        self.message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
    }
}

public struct WellnessConfig: Codable, Equatable {
    public var blink: BuiltInWellnessConfig
    public var posture: BuiltInWellnessConfig
    public var standUp: BuiltInWellnessConfig
    public var customReminders: [CustomWellnessReminder]
    public var resetTimersAfterBreak: Bool
    public var combineDueReminders: Bool
    public var rippleScreenOnReminder: Bool
    public var displayDurationSeconds: Int
    public var muteDuringScreenRecording: Bool
    public var preBreakAvoidanceSeconds: Int

    public init(
        blink: BuiltInWellnessConfig,
        posture: BuiltInWellnessConfig,
        standUp: BuiltInWellnessConfig,
        customReminders: [CustomWellnessReminder] = [],
        resetTimersAfterBreak: Bool = false,
        combineDueReminders: Bool = true,
        rippleScreenOnReminder: Bool = true,
        displayDurationSeconds: Int = 6,
        muteDuringScreenRecording: Bool = true,
        preBreakAvoidanceSeconds: Int = 8
    ) {
        self.blink = blink
        self.posture = posture
        self.standUp = standUp
        self.customReminders = customReminders
        self.resetTimersAfterBreak = resetTimersAfterBreak
        self.combineDueReminders = combineDueReminders
        self.rippleScreenOnReminder = rippleScreenOnReminder
        self.displayDurationSeconds = max(1, displayDurationSeconds)
        self.muteDuringScreenRecording = muteDuringScreenRecording
        self.preBreakAvoidanceSeconds = max(0, preBreakAvoidanceSeconds)
    }

    private enum CodingKeys: String, CodingKey {
        case blink
        case posture
        case standUp
        case customReminders
        case resetTimersAfterBreak
        case combineDueReminders
        case rippleScreenOnReminder
        case displayDurationSeconds
        case muteDuringScreenRecording
        case preBreakAvoidanceSeconds
    }

    public init(from decoder: Decoder) throws {
        let defaults = WellnessConfig.default
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.blink = try container.decodeIfPresent(BuiltInWellnessConfig.self, forKey: .blink) ?? defaults.blink
        self.posture = try container.decodeIfPresent(BuiltInWellnessConfig.self, forKey: .posture) ?? defaults.posture
        self.standUp = try container.decodeIfPresent(BuiltInWellnessConfig.self, forKey: .standUp) ?? defaults.standUp
        self.customReminders = try container.decodeIfPresent([CustomWellnessReminder].self, forKey: .customReminders) ?? defaults.customReminders
        self.resetTimersAfterBreak = try container.decodeIfPresent(Bool.self, forKey: .resetTimersAfterBreak) ?? defaults.resetTimersAfterBreak
        self.combineDueReminders = try container.decodeIfPresent(Bool.self, forKey: .combineDueReminders) ?? defaults.combineDueReminders
        self.rippleScreenOnReminder = try container.decodeIfPresent(Bool.self, forKey: .rippleScreenOnReminder) ?? defaults.rippleScreenOnReminder
        self.displayDurationSeconds = max(1, try container.decodeIfPresent(Int.self, forKey: .displayDurationSeconds) ?? defaults.displayDurationSeconds)
        self.muteDuringScreenRecording = try container.decodeIfPresent(Bool.self, forKey: .muteDuringScreenRecording) ?? defaults.muteDuringScreenRecording
        self.preBreakAvoidanceSeconds = max(0, try container.decodeIfPresent(Int.self, forKey: .preBreakAvoidanceSeconds) ?? defaults.preBreakAvoidanceSeconds)
    }

    public static let `default` = WellnessConfig(
        blink: BuiltInWellnessConfig(
            isEnabled: true,
            intervalMinutes: 12,
            size: .small,
            position: .topCenter,
            sound: .waterDrop,
            message: "Blink slowly a few times to refresh your eyes."
        ),
        posture: BuiltInWellnessConfig(
            isEnabled: true,
            intervalMinutes: 25,
            size: .medium,
            position: .topCenter,
            sound: .woodTap,
            message: "Relax your shoulders, unclench your jaw, sit tall."
        ),
        standUp: BuiltInWellnessConfig(
            isEnabled: true,
            intervalMinutes: 45,
            size: .medium,
            position: .topCenter,
            sound: .softChime,
            message: "Stand up, roll your shoulders, and shift your weight."
        ),
        customReminders: [],
        resetTimersAfterBreak: false,
        combineDueReminders: true,
        rippleScreenOnReminder: true,
        displayDurationSeconds: 6,
        muteDuringScreenRecording: true,
        preBreakAvoidanceSeconds: 8
    )

    public static let maxCustomReminders = 5
}

public struct BrowserTrackingPreference: Codable, Equatable, Identifiable {
    public var bundleIdentifier: String
    public var displayName: String
    public var isEnabled: Bool
    public var family: BrowserFamily

    public var id: String { bundleIdentifier }

    public enum BrowserFamily: String, Codable {
        case safari
        case chromium
        case firefox
    }

    public init(bundleIdentifier: String, displayName: String, isEnabled: Bool, family: BrowserFamily) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.isEnabled = isEnabled
        self.family = family
    }

    public static let defaultBrowsers: [BrowserTrackingPreference] = [
        BrowserTrackingPreference(bundleIdentifier: "com.apple.Safari", displayName: "Safari", isEnabled: false, family: .safari),
        BrowserTrackingPreference(bundleIdentifier: "com.kagi.kagimacOS", displayName: "Orion", isEnabled: false, family: .safari),
        BrowserTrackingPreference(bundleIdentifier: "com.google.Chrome", displayName: "Google Chrome", isEnabled: false, family: .chromium),
        BrowserTrackingPreference(bundleIdentifier: "company.thebrowser.Browser", displayName: "Arc", isEnabled: false, family: .chromium),
        BrowserTrackingPreference(bundleIdentifier: "com.brave.Browser", displayName: "Brave", isEnabled: false, family: .chromium),
        BrowserTrackingPreference(bundleIdentifier: "com.microsoft.edgemac", displayName: "Microsoft Edge", isEnabled: false, family: .chromium),
        BrowserTrackingPreference(bundleIdentifier: "com.vivaldi.Vivaldi", displayName: "Vivaldi", isEnabled: false, family: .chromium),
        BrowserTrackingPreference(bundleIdentifier: "com.operasoftware.Opera", displayName: "Opera", isEnabled: false, family: .chromium)
    ]
}

public struct AppSettings: Codable, Equatable {
    // General & Onboarding
    public var hasCompletedOnboarding: Bool
    public var launchAtLogin: Bool
    public var menuBarDisplayMode: MenuBarDisplayMode
    public var showMenuBarIconOnAllDisplays: Bool
    public var preferredLanguage: String

    // Break Engine
    public var preset: BreakPreset
    public var workIntervalMinutes: Int
    public var shortBreakSeconds: Int
    public var longBreakEnabled: Bool
    public var longBreakEveryNBreaks: Int
    public var longBreakSeconds: Int
    public var standBreakEnabled: Bool
    public var standBreakEveryNBreaks: Int
    public var standBreakSeconds: Int

    // Pre-break & Nudges
    public var showPreBreakWarning: Bool
    public var preBreakWarningSeconds: Int
    public var preBreakVisibleSeconds: Int
    public var showCursorCountdown: Bool
    public var showOvertimeNudge: Bool
    public var overtimeNudgeMinutes: Int

    // Discipline & Enforcement
    public var skipDifficulty: SkipDifficulty
    public var skipDelaySeconds: Int
    public var allowEndBreakEarly: Bool
    public var endBreakEarlyRatio: Double
    public var lockMacOnBreakStart: Bool
    public var dailyPostponeLimit: Int
    public var allowAdvanceSkip: Bool
    public var dailyAdvanceSkipLimit: Int

    // Smart Pause & Idle
    public var holdWhileTypingOrDragging: Bool
    public var pauseDuringMeetings: Bool
    public var pauseOnCameraOnly: Bool
    public var ignoredMicUIDs: [String]
    public var excludedMeetingBundleIDs: [String]
    public var pauseDuringVideo: Bool
    public var videoDetectionMode: VideoDetectionMode
    public var pauseDuringScreenRecording: Bool
    public var excludedRecordingBundleIDs: [String]
    public var pauseDuringFullscreenGames: Bool
    public var pauseDuringCalendarEvents: Bool
    public var deepFocusRules: [DeepFocusAppRule]
    public var smartPauseCooldownSeconds: Int
    public var idlePauseThresholdSeconds: Int
    public var naturalBreakIdleThresholdSeconds: Int
    public var naturalBreakRestartThresholdSeconds: Int
    public var showNaturalBreakToast: Bool

    // Schedules
    public var officeHours: OfficeHoursConfig
    public var plannedBreaks: [PlannedBreak]

    // Break Screen Customization
    public var breakScreenStyle: BreakScreenStyle
    public var coverBackground: CoverBackgroundType
    public var splitTexture: SplitTexturePreset
    public var blurIntensity: Double
    public var showClockDuringBreak: Bool
    public var showMotivationalMessage: Bool
    public var showBreathingRing: Bool
    public var showSecondaryScreenTimer: Bool
    public var customBreakMessages: [String]
    public var standBreakMessages: [String]

    // Wellness Reminders
    public var wellness: WellnessConfig

    // Sounds
    public var breakStartSound: SoundChoice
    public var breakEndSound: SoundChoice
    public var preBreakSound: SoundChoice
    public var soundVolume: Double

    // Stats & Browsers
    public var trackAppUsage: Bool
    public var browserTracking: [BrowserTrackingPreference]

    // Automations & Shortcuts
    public var automations: [AutomationRule]
    public var hotKeys: HotKeysConfig

    public static let `default` = AppSettings(
        hasCompletedOnboarding: false,
        launchAtLogin: false,
        menuBarDisplayMode: .iconAndTime,
        showMenuBarIconOnAllDisplays: false,
        preferredLanguage: "system",
        preset: .standooErgonomic,
        workIntervalMinutes: 20,
        shortBreakSeconds: 20,
        longBreakEnabled: false,
        longBreakEveryNBreaks: 3,
        longBreakSeconds: 300,
        standBreakEnabled: true,
        standBreakEveryNBreaks: 3,
        standBreakSeconds: 180,
        showPreBreakWarning: true,
        preBreakWarningSeconds: 60,
        preBreakVisibleSeconds: 10,
        showCursorCountdown: true,
        showOvertimeNudge: true,
        overtimeNudgeMinutes: 10,
        skipDifficulty: .balanced,
        skipDelaySeconds: 5,
        allowEndBreakEarly: true,
        endBreakEarlyRatio: 0.75,
        lockMacOnBreakStart: false,
        dailyPostponeLimit: 5,
        allowAdvanceSkip: false,
        dailyAdvanceSkipLimit: 3,
        holdWhileTypingOrDragging: true,
        pauseDuringMeetings: true,
        pauseOnCameraOnly: true,
        ignoredMicUIDs: [],
        excludedMeetingBundleIDs: [],
        pauseDuringVideo: true,
        videoDetectionMode: .foregroundOnly,
        pauseDuringScreenRecording: true,
        excludedRecordingBundleIDs: [],
        pauseDuringFullscreenGames: true,
        pauseDuringCalendarEvents: false,
        deepFocusRules: [],
        smartPauseCooldownSeconds: 60,
        idlePauseThresholdSeconds: 60,
        naturalBreakIdleThresholdSeconds: 180,
        naturalBreakRestartThresholdSeconds: 300,
        showNaturalBreakToast: true,
        officeHours: OfficeHoursConfig(),
        plannedBreaks: PlannedBreak.defaultSamples,
        breakScreenStyle: .cover,
        coverBackground: .animated(.aurora),
        splitTexture: .cuttingMatGreen,
        blurIntensity: 0.65,
        showClockDuringBreak: true,
        showMotivationalMessage: true,
        showBreathingRing: true,
        showSecondaryScreenTimer: true,
        customBreakMessages: [
            "Look at something 20 feet away and soften your gaze.",
            "Blink slowly and let your eyes recover from the glow.",
            "Take three deep breaths — shoulders down, jaw relaxed.",
            "Step back mentally for a moment; your focus will return sharper."
        ],
        standBreakMessages: [
            "Stand up, step back from the desk, and stretch your arms overhead.",
            "Roll your shoulders back and gently tilt your neck side to side.",
            "Walk for a minute and look out a window to reset your posture.",
            "Shift your weight, open your chest, and hydrate with a glass of water."
        ],
        wellness: .default,
        breakStartSound: .softChime,
        breakEndSound: .crystalReturn,
        preBreakSound: .gentlePulse,
        soundVolume: 0.65,
        trackAppUsage: true,
        browserTracking: BrowserTrackingPreference.defaultBrowsers,
        automations: [],
        hotKeys: .default
    )
}
