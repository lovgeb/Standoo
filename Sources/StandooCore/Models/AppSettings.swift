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
        case .wellness: return "25m work · 45s short · 5m long every 2 · 3m stand every 4"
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

public enum SplitTexturePreset: String, Codable, CaseIterable, Identifiable, Sendable {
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
}

public enum SoundChoice: Codable, Equatable, Hashable, Identifiable, Sendable {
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
    case custom(id: String)

    public static let builtInCases: [SoundChoice] = [
        .none, .softChime, .crystalReturn, .singingBowl, .waterDrop, .woodTap,
        .windBreeze, .morningHarp, .zenGong, .glassPing, .gentlePulse
    ]

    public static var allCases: [SoundChoice] { builtInCases }

    public var rawValue: String {
        switch self {
        case .none: return "none"
        case .softChime: return "softChime"
        case .crystalReturn: return "crystalReturn"
        case .singingBowl: return "singingBowl"
        case .waterDrop: return "waterDrop"
        case .woodTap: return "woodTap"
        case .windBreeze: return "windBreeze"
        case .morningHarp: return "morningHarp"
        case .zenGong: return "zenGong"
        case .glassPing: return "glassPing"
        case .gentlePulse: return "gentlePulse"
        case .custom(let id): return "custom:\(id)"
        }
    }

    public init?(rawValue: String) {
        switch rawValue {
        case "none": self = .none
        case "softChime": self = .softChime
        case "crystalReturn": self = .crystalReturn
        case "singingBowl": self = .singingBowl
        case "waterDrop": self = .waterDrop
        case "woodTap": self = .woodTap
        case "windBreeze": self = .windBreeze
        case "morningHarp": self = .morningHarp
        case "zenGong": self = .zenGong
        case "glassPing": self = .glassPing
        case "gentlePulse": self = .gentlePulse
        default:
            if rawValue.hasPrefix("custom:") {
                let id = String(rawValue.dropFirst("custom:".count))
                guard !id.isEmpty else { return nil }
                self = .custom(id: id)
            } else {
                return nil
            }
        }
    }

    public var id: String { rawValue }

    public var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }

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
        case .custom: return "Custom Sound"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let parsed = SoundChoice(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown SoundChoice value: \(raw)"
            )
        }
        self = parsed
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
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
    case topLeft
    case topCenter
    case topRight
    case centerLeft
    case center
    case centerRight
    case bottomLeft
    case bottomCenter
    case bottomRight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .topLeft: return "Top Left"
        case .topCenter: return "Top Center"
        case .topRight: return "Top Right"
        case .centerLeft: return "Center Left"
        case .center: return "Center"
        case .centerRight: return "Center Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomCenter: return "Bottom Center"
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

public enum HotKeySlot: String, Codable, CaseIterable, Identifiable {
    case toggleQuickLook
    case startNextBreak
    case startStandBreak
    case startLongBreak
    case startCustomBreak
    case togglePause
    case restartCycle
    case skipOrEndBreak
    case postponeBreak
    case focusActiveHUD

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .toggleQuickLook: return "Toggle Quick Look Popover"
        case .startNextBreak: return "Start Next Break"
        case .startStandBreak: return "Start Stand-Up Break"
        case .startLongBreak: return "Start Long Break"
        case .startCustomBreak: return "Start Custom Break"
        case .togglePause: return "Pause / Resume Standoo"
        case .restartCycle: return "Restart Session Cycle"
        case .skipOrEndBreak: return "Skip / End Current Break"
        case .postponeBreak: return "Postpone Break"
        case .focusActiveHUD: return "Focus Active HUD"
        }
    }

    public var defaultBinding: HotKeyBinding {
        HotKeysConfig.default[self]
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

    public var isAssigned: Bool {
        !displayLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static let unassigned = HotKeyBinding(keyCode: 0, modifiers: 0, displayLabel: "", isEnabled: false)
}

public struct HotKeysConfig: Codable, Equatable {
    // Carbon modifier masks: cmdKey=256, shiftKey=512, optionKey=2048, controlKey=4096
    public var toggleQuickLook: HotKeyBinding
    public var startNextBreak: HotKeyBinding
    public var startStandBreak: HotKeyBinding
    public var startLongBreak: HotKeyBinding
    public var startCustomBreak: HotKeyBinding
    public var togglePause: HotKeyBinding
    public var restartCycle: HotKeyBinding
    public var skipOrEndBreak: HotKeyBinding
    public var postponeBreak: HotKeyBinding
    public var focusActiveHUD: HotKeyBinding
    public var customBreakShortcutSeconds: Int
    public var postponeShortcutSeconds: Int

    public init(
        toggleQuickLook: HotKeyBinding,
        startNextBreak: HotKeyBinding,
        startStandBreak: HotKeyBinding = .unassigned,
        startLongBreak: HotKeyBinding = .unassigned,
        startCustomBreak: HotKeyBinding,
        togglePause: HotKeyBinding,
        restartCycle: HotKeyBinding,
        skipOrEndBreak: HotKeyBinding = HotKeysConfig.defaultSkipOrEndBreak,
        postponeBreak: HotKeyBinding = HotKeysConfig.defaultPostponeBreak,
        focusActiveHUD: HotKeyBinding = HotKeysConfig.defaultFocusActiveHUD,
        customBreakShortcutSeconds: Int = 120,
        postponeShortcutSeconds: Int = 300
    ) {
        self.toggleQuickLook = toggleQuickLook
        self.startNextBreak = startNextBreak
        self.startStandBreak = startStandBreak
        self.startLongBreak = startLongBreak
        self.startCustomBreak = startCustomBreak
        self.togglePause = togglePause
        self.restartCycle = restartCycle
        self.skipOrEndBreak = skipOrEndBreak
        self.postponeBreak = postponeBreak
        self.focusActiveHUD = focusActiveHUD
        self.customBreakShortcutSeconds = max(15, customBreakShortcutSeconds)
        self.postponeShortcutSeconds = max(60, postponeShortcutSeconds)
    }

    public subscript(slot: HotKeySlot) -> HotKeyBinding {
        get {
            switch slot {
            case .toggleQuickLook: return toggleQuickLook
            case .startNextBreak: return startNextBreak
            case .startStandBreak: return startStandBreak
            case .startLongBreak: return startLongBreak
            case .startCustomBreak: return startCustomBreak
            case .togglePause: return togglePause
            case .restartCycle: return restartCycle
            case .skipOrEndBreak: return skipOrEndBreak
            case .postponeBreak: return postponeBreak
            case .focusActiveHUD: return focusActiveHUD
            }
        }
        set {
            switch slot {
            case .toggleQuickLook: toggleQuickLook = newValue
            case .startNextBreak: startNextBreak = newValue
            case .startStandBreak: startStandBreak = newValue
            case .startLongBreak: startLongBreak = newValue
            case .startCustomBreak: startCustomBreak = newValue
            case .togglePause: togglePause = newValue
            case .restartCycle: restartCycle = newValue
            case .skipOrEndBreak: skipOrEndBreak = newValue
            case .postponeBreak: postponeBreak = newValue
            case .focusActiveHUD: focusActiveHUD = newValue
            }
        }
    }

    public static let defaultSkipOrEndBreak = HotKeyBinding(
        keyCode: 1,
        modifiers: 256 | 2048 | 4096,
        displayLabel: "⌃⌥⌘S"
    )
    public static let defaultPostponeBreak = HotKeyBinding(
        keyCode: 23,
        modifiers: 256 | 2048 | 4096,
        displayLabel: "⌃⌥⌘5"
    )
    public static let defaultFocusActiveHUD = HotKeyBinding(
        keyCode: 4,
        modifiers: 256 | 2048 | 4096,
        displayLabel: "⌃⌥⌘H"
    )

    public static let `default` = HotKeysConfig(
        toggleQuickLook: HotKeyBinding(keyCode: 37, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘L"),
        startNextBreak: HotKeyBinding(keyCode: 11, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘B"),
        startStandBreak: .unassigned,
        startLongBreak: .unassigned,
        startCustomBreak: HotKeyBinding(keyCode: 8, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘C"),
        togglePause: HotKeyBinding(keyCode: 35, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘P"),
        restartCycle: HotKeyBinding(keyCode: 15, modifiers: 256 | 2048 | 4096, displayLabel: "⌃⌥⌘R"),
        skipOrEndBreak: defaultSkipOrEndBreak,
        postponeBreak: defaultPostponeBreak,
        focusActiveHUD: defaultFocusActiveHUD,
        customBreakShortcutSeconds: 120,
        postponeShortcutSeconds: 300
    )

    private enum CodingKeys: String, CodingKey {
        case toggleQuickLook, startNextBreak, startStandBreak, startLongBreak
        case startCustomBreak, togglePause, restartCycle, skipOrEndBreak
        case postponeBreak, focusActiveHUD, customBreakShortcutSeconds, postponeShortcutSeconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HotKeysConfig.default
        self.toggleQuickLook = try c.decodeIfPresent(HotKeyBinding.self, forKey: .toggleQuickLook) ?? d.toggleQuickLook
        self.startNextBreak = try c.decodeIfPresent(HotKeyBinding.self, forKey: .startNextBreak) ?? d.startNextBreak
        self.startStandBreak = try c.decodeIfPresent(HotKeyBinding.self, forKey: .startStandBreak) ?? .unassigned
        self.startLongBreak = try c.decodeIfPresent(HotKeyBinding.self, forKey: .startLongBreak) ?? .unassigned
        self.startCustomBreak = try c.decodeIfPresent(HotKeyBinding.self, forKey: .startCustomBreak) ?? d.startCustomBreak
        self.togglePause = try c.decodeIfPresent(HotKeyBinding.self, forKey: .togglePause) ?? d.togglePause
        self.restartCycle = try c.decodeIfPresent(HotKeyBinding.self, forKey: .restartCycle) ?? d.restartCycle
        self.skipOrEndBreak = try c.decodeIfPresent(HotKeyBinding.self, forKey: .skipOrEndBreak) ?? d.skipOrEndBreak
        self.postponeBreak = try c.decodeIfPresent(HotKeyBinding.self, forKey: .postponeBreak) ?? d.postponeBreak
        self.focusActiveHUD = try c.decodeIfPresent(HotKeyBinding.self, forKey: .focusActiveHUD) ?? d.focusActiveHUD
        self.customBreakShortcutSeconds = max(
            15,
            try c.decodeIfPresent(Int.self, forKey: .customBreakShortcutSeconds) ?? d.customBreakShortcutSeconds
        )
        self.postponeShortcutSeconds = max(
            60,
            try c.decodeIfPresent(Int.self, forKey: .postponeShortcutSeconds) ?? d.postponeShortcutSeconds
        )
    }
}

public struct DaySchedule: Codable, Equatable, Identifiable {
    public var weekday: Int  // 1=Sun, 2=Mon, ..., 7=Sat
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

    public var isAllDay: Bool {
        (startHour * 60 + startMinute) == (endHour * 60 + endMinute)
    }

    public var isOvernight: Bool {
        (endHour * 60 + endMinute) < (startHour * 60 + startMinute)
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

    enum CodingKeys: String, CodingKey {
        case isEnabled, schedules
    }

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

extension OfficeHoursConfig {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        self.schedules = try container.decodeIfPresent([DaySchedule].self, forKey: .schedules) ?? OfficeHoursConfig.defaultSchedules
    }
}

public struct BuiltInWellnessConfig: Codable, Equatable {
    public var isEnabled: Bool
    public var intervalMinutes: Int
    public var size: ReminderSize
    public var position: ReminderPosition
    public var sound: SoundChoice
    public var message: String

    private enum CodingKeys: String, CodingKey {
        case isEnabled, intervalMinutes, size, position, sound, message
    }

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
    public var autoDismissEnabled: Bool
    public var displayDurationSeconds: Int
    public var muteDuringScreenRecording: Bool
    public var preBreakAvoidanceSeconds: Int
    public var soundVolume: Double

    public init(
        blink: BuiltInWellnessConfig,
        posture: BuiltInWellnessConfig,
        standUp: BuiltInWellnessConfig,
        customReminders: [CustomWellnessReminder] = [],
        resetTimersAfterBreak: Bool = false,
        combineDueReminders: Bool = true,
        rippleScreenOnReminder: Bool = true,
        autoDismissEnabled: Bool = true,
        displayDurationSeconds: Int = 6,
        muteDuringScreenRecording: Bool = true,
        preBreakAvoidanceSeconds: Int = 8,
        soundVolume: Double = 0.65
    ) {
        self.blink = blink
        self.posture = posture
        self.standUp = standUp
        self.customReminders = customReminders
        self.resetTimersAfterBreak = resetTimersAfterBreak
        self.combineDueReminders = combineDueReminders
        self.rippleScreenOnReminder = rippleScreenOnReminder
        self.autoDismissEnabled = autoDismissEnabled
        self.displayDurationSeconds = max(1, displayDurationSeconds)
        self.muteDuringScreenRecording = muteDuringScreenRecording
        self.preBreakAvoidanceSeconds = max(0, preBreakAvoidanceSeconds)
        self.soundVolume = min(1.0, max(0.0, soundVolume))
    }

    enum CodingKeys: String, CodingKey {
        case blink, posture, standUp, customReminders, resetTimersAfterBreak, combineDueReminders
        case rippleScreenOnReminder, autoDismissEnabled, displayDurationSeconds
        case muteDuringScreenRecording, preBreakAvoidanceSeconds, soundVolume
    }

    public init(from decoder: Decoder) throws {
        let d = WellnessConfig.default
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.blink = try c.decodeIfPresent(BuiltInWellnessConfig.self, forKey: .blink) ?? d.blink
        self.posture = try c.decodeIfPresent(BuiltInWellnessConfig.self, forKey: .posture) ?? d.posture
        self.standUp = try c.decodeIfPresent(BuiltInWellnessConfig.self, forKey: .standUp) ?? d.standUp
        self.customReminders = try c.decodeIfPresent([CustomWellnessReminder].self, forKey: .customReminders) ?? d.customReminders
        self.resetTimersAfterBreak = try c.decodeIfPresent(Bool.self, forKey: .resetTimersAfterBreak) ?? d.resetTimersAfterBreak
        self.combineDueReminders = try c.decodeIfPresent(Bool.self, forKey: .combineDueReminders) ?? d.combineDueReminders
        self.rippleScreenOnReminder = try c.decodeIfPresent(Bool.self, forKey: .rippleScreenOnReminder) ?? d.rippleScreenOnReminder
        self.autoDismissEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoDismissEnabled) ?? d.autoDismissEnabled
        self.displayDurationSeconds = max(1, try c.decodeIfPresent(Int.self, forKey: .displayDurationSeconds) ?? d.displayDurationSeconds)
        self.muteDuringScreenRecording = try c.decodeIfPresent(Bool.self, forKey: .muteDuringScreenRecording) ?? d.muteDuringScreenRecording
        self.preBreakAvoidanceSeconds = max(0, try c.decodeIfPresent(Int.self, forKey: .preBreakAvoidanceSeconds) ?? d.preBreakAvoidanceSeconds)
        let rawVolume = try c.decodeIfPresent(Double.self, forKey: .soundVolume) ?? d.soundVolume
        self.soundVolume = min(1.0, max(0.0, rawVolume))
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
        autoDismissEnabled: true,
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
        BrowserTrackingPreference(bundleIdentifier: "com.brave.Browser", displayName: "Brave Browser", isEnabled: false, family: .chromium),
        BrowserTrackingPreference(bundleIdentifier: "com.microsoft.edgemac", displayName: "Microsoft Edge", isEnabled: false, family: .chromium),
        BrowserTrackingPreference(bundleIdentifier: "com.vivaldi.Vivaldi", displayName: "Vivaldi", isEnabled: false, family: .chromium),
        BrowserTrackingPreference(bundleIdentifier: "com.operasoftware.Opera", displayName: "Opera", isEnabled: false, family: .chromium)
    ]

    public static let allowedBrowsersByBundleID: [String: BrowserTrackingPreference] = Dictionary(
        uniqueKeysWithValues: defaultBrowsers.map { ($0.bundleIdentifier, $0) }
    )

    /// Maps loaded preferences onto canonical `defaultBrowsers`, preserving only `isEnabled`
    /// for allowlisted bundle identifiers and discarding untrusted display names or unknown entries.
    public static func normalized(_ loaded: [BrowserTrackingPreference]) -> [BrowserTrackingPreference] {
        let enabledByBundleID = Dictionary(
            loaded.map { ($0.bundleIdentifier, $0.isEnabled) },
            uniquingKeysWith: { _, latest in latest }
        )
        return defaultBrowsers.map { canonical in
            var copy = canonical
            copy.isEnabled = enabledByBundleID[canonical.bundleIdentifier] ?? canonical.isEnabled
            return copy
        }
    }
}

public struct AppSettings: Codable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int = AppSettings.currentSchemaVersion

    // General & Onboarding
    public var hasCompletedOnboarding: Bool
    public var launchAtLogin: Bool
    public var menuBarDisplayMode: MenuBarDisplayMode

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
    public var autoDismissNotifications: Bool
    public var naturalBreakToastDurationSeconds: Int
    public var overtimeNudgeDurationSeconds: Int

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
    public var ignoredMicNames: [String: String]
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
    public var pauseAnimations: Bool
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
    public var enableURLSchemeControl: Bool
    public var confirmPrivilegedURLActions: Bool
    public var allowUnconfirmedURLSideEffects: Bool

    // Updates
    public var automaticallyCheckForUpdates: Bool
    public var lastUpdateCheckTimestamp: TimeInterval?

    public init(
        schemaVersion: Int = AppSettings.currentSchemaVersion,
        hasCompletedOnboarding: Bool,
        launchAtLogin: Bool,
        menuBarDisplayMode: MenuBarDisplayMode,
        preset: BreakPreset,
        workIntervalMinutes: Int,
        shortBreakSeconds: Int,
        longBreakEnabled: Bool,
        longBreakEveryNBreaks: Int,
        longBreakSeconds: Int,
        standBreakEnabled: Bool,
        standBreakEveryNBreaks: Int,
        standBreakSeconds: Int,
        showPreBreakWarning: Bool,
        preBreakWarningSeconds: Int,
        preBreakVisibleSeconds: Int,
        showCursorCountdown: Bool,
        showOvertimeNudge: Bool,
        overtimeNudgeMinutes: Int,
        autoDismissNotifications: Bool = true,
        naturalBreakToastDurationSeconds: Int = 8,
        overtimeNudgeDurationSeconds: Int = 9,
        skipDifficulty: SkipDifficulty,
        skipDelaySeconds: Int,
        allowEndBreakEarly: Bool,
        endBreakEarlyRatio: Double,
        lockMacOnBreakStart: Bool,
        dailyPostponeLimit: Int,
        allowAdvanceSkip: Bool,
        dailyAdvanceSkipLimit: Int,
        holdWhileTypingOrDragging: Bool,
        pauseDuringMeetings: Bool,
        pauseOnCameraOnly: Bool,
        ignoredMicUIDs: [String],
        ignoredMicNames: [String: String] = [:],
        excludedMeetingBundleIDs: [String],
        pauseDuringVideo: Bool,
        videoDetectionMode: VideoDetectionMode,
        pauseDuringScreenRecording: Bool,
        excludedRecordingBundleIDs: [String],
        pauseDuringFullscreenGames: Bool,
        pauseDuringCalendarEvents: Bool,
        deepFocusRules: [DeepFocusAppRule],
        smartPauseCooldownSeconds: Int,
        idlePauseThresholdSeconds: Int,
        naturalBreakIdleThresholdSeconds: Int,
        naturalBreakRestartThresholdSeconds: Int,
        showNaturalBreakToast: Bool,
        officeHours: OfficeHoursConfig,
        plannedBreaks: [PlannedBreak],
        breakScreenStyle: BreakScreenStyle,
        coverBackground: CoverBackgroundType,
        splitTexture: SplitTexturePreset,
        blurIntensity: Double,
        showClockDuringBreak: Bool,
        showMotivationalMessage: Bool,
        showBreathingRing: Bool,
        showSecondaryScreenTimer: Bool,
        pauseAnimations: Bool = false,
        customBreakMessages: [String],
        standBreakMessages: [String],
        wellness: WellnessConfig,
        breakStartSound: SoundChoice,
        breakEndSound: SoundChoice,
        preBreakSound: SoundChoice,
        soundVolume: Double,
        trackAppUsage: Bool,
        browserTracking: [BrowserTrackingPreference],
        automations: [AutomationRule],
        hotKeys: HotKeysConfig,
        enableURLSchemeControl: Bool = false,
        confirmPrivilegedURLActions: Bool = true,
        allowUnconfirmedURLSideEffects: Bool = false,
        automaticallyCheckForUpdates: Bool = false,
        lastUpdateCheckTimestamp: TimeInterval? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.launchAtLogin = launchAtLogin
        self.menuBarDisplayMode = menuBarDisplayMode
        self.preset = preset
        self.workIntervalMinutes = workIntervalMinutes
        self.shortBreakSeconds = shortBreakSeconds
        self.longBreakEnabled = longBreakEnabled
        self.longBreakEveryNBreaks = longBreakEveryNBreaks
        self.longBreakSeconds = longBreakSeconds
        self.standBreakEnabled = standBreakEnabled
        self.standBreakEveryNBreaks = standBreakEveryNBreaks
        self.standBreakSeconds = standBreakSeconds
        self.showPreBreakWarning = showPreBreakWarning
        self.preBreakWarningSeconds = preBreakWarningSeconds
        self.preBreakVisibleSeconds = preBreakVisibleSeconds
        self.showCursorCountdown = showCursorCountdown
        self.showOvertimeNudge = showOvertimeNudge
        self.overtimeNudgeMinutes = overtimeNudgeMinutes
        self.autoDismissNotifications = autoDismissNotifications
        self.naturalBreakToastDurationSeconds = naturalBreakToastDurationSeconds
        self.overtimeNudgeDurationSeconds = overtimeNudgeDurationSeconds
        self.skipDifficulty = skipDifficulty
        self.skipDelaySeconds = skipDelaySeconds
        self.allowEndBreakEarly = allowEndBreakEarly
        self.endBreakEarlyRatio = endBreakEarlyRatio
        self.lockMacOnBreakStart = lockMacOnBreakStart
        self.dailyPostponeLimit = dailyPostponeLimit
        self.allowAdvanceSkip = allowAdvanceSkip
        self.dailyAdvanceSkipLimit = dailyAdvanceSkipLimit
        self.holdWhileTypingOrDragging = holdWhileTypingOrDragging
        self.pauseDuringMeetings = pauseDuringMeetings
        self.pauseOnCameraOnly = pauseOnCameraOnly
        self.ignoredMicUIDs = ignoredMicUIDs
        self.ignoredMicNames = ignoredMicNames
        self.excludedMeetingBundleIDs = excludedMeetingBundleIDs
        self.pauseDuringVideo = pauseDuringVideo
        self.videoDetectionMode = videoDetectionMode
        self.pauseDuringScreenRecording = pauseDuringScreenRecording
        self.excludedRecordingBundleIDs = excludedRecordingBundleIDs
        self.pauseDuringFullscreenGames = pauseDuringFullscreenGames
        self.pauseDuringCalendarEvents = pauseDuringCalendarEvents
        self.deepFocusRules = deepFocusRules
        self.smartPauseCooldownSeconds = smartPauseCooldownSeconds
        self.idlePauseThresholdSeconds = idlePauseThresholdSeconds
        self.naturalBreakIdleThresholdSeconds = naturalBreakIdleThresholdSeconds
        self.naturalBreakRestartThresholdSeconds = naturalBreakRestartThresholdSeconds
        self.showNaturalBreakToast = showNaturalBreakToast
        self.officeHours = officeHours
        self.plannedBreaks = plannedBreaks
        self.breakScreenStyle = breakScreenStyle
        self.coverBackground = coverBackground
        self.splitTexture = splitTexture
        self.blurIntensity = blurIntensity
        self.showClockDuringBreak = showClockDuringBreak
        self.showMotivationalMessage = showMotivationalMessage
        self.showBreathingRing = showBreathingRing
        self.showSecondaryScreenTimer = showSecondaryScreenTimer
        self.pauseAnimations = pauseAnimations
        self.customBreakMessages = customBreakMessages
        self.standBreakMessages = standBreakMessages
        self.wellness = wellness
        self.breakStartSound = breakStartSound
        self.breakEndSound = breakEndSound
        self.preBreakSound = preBreakSound
        self.soundVolume = soundVolume
        self.trackAppUsage = trackAppUsage
        self.browserTracking = browserTracking
        self.automations = automations
        self.hotKeys = hotKeys
        self.enableURLSchemeControl = enableURLSchemeControl
        self.confirmPrivilegedURLActions = confirmPrivilegedURLActions
        self.allowUnconfirmedURLSideEffects = allowUnconfirmedURLSideEffects
        self.automaticallyCheckForUpdates = automaticallyCheckForUpdates
        self.lastUpdateCheckTimestamp = lastUpdateCheckTimestamp
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case hasCompletedOnboarding, launchAtLogin, menuBarDisplayMode
        case preset, workIntervalMinutes, shortBreakSeconds, longBreakEnabled, longBreakEveryNBreaks, longBreakSeconds
        case standBreakEnabled, standBreakEveryNBreaks, standBreakSeconds
        case showPreBreakWarning, preBreakWarningSeconds, preBreakVisibleSeconds, showCursorCountdown
        case showOvertimeNudge, overtimeNudgeMinutes, autoDismissNotifications, naturalBreakToastDurationSeconds, overtimeNudgeDurationSeconds
        case skipDifficulty, skipDelaySeconds, allowEndBreakEarly, endBreakEarlyRatio, lockMacOnBreakStart
        case dailyPostponeLimit, allowAdvanceSkip, dailyAdvanceSkipLimit
        case holdWhileTypingOrDragging, pauseDuringMeetings, pauseOnCameraOnly, ignoredMicUIDs, ignoredMicNames, excludedMeetingBundleIDs
        case pauseDuringVideo, videoDetectionMode, pauseDuringScreenRecording, excludedRecordingBundleIDs
        case pauseDuringFullscreenGames, pauseDuringCalendarEvents, deepFocusRules, smartPauseCooldownSeconds
        case idlePauseThresholdSeconds, naturalBreakIdleThresholdSeconds, naturalBreakRestartThresholdSeconds, showNaturalBreakToast
        case officeHours, plannedBreaks
        case breakScreenStyle, coverBackground, splitTexture, blurIntensity, showClockDuringBreak
        case showMotivationalMessage, showBreathingRing, showSecondaryScreenTimer, pauseAnimations, customBreakMessages, standBreakMessages
        case wellness
        case breakStartSound, breakEndSound, preBreakSound, soundVolume
        case trackAppUsage, browserTracking
        case automations, hotKeys, enableURLSchemeControl, confirmPrivilegedURLActions, allowUnconfirmedURLSideEffects
        case automaticallyCheckForUpdates, lastUpdateCheckTimestamp
    }

    public static let `default` = AppSettings(
        hasCompletedOnboarding: false,
        launchAtLogin: false,
        menuBarDisplayMode: .iconAndTime,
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
        autoDismissNotifications: true,
        naturalBreakToastDurationSeconds: 8,
        overtimeNudgeDurationSeconds: 9,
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
        ignoredMicNames: [:],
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
        pauseAnimations: false,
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
        hotKeys: .default,
        enableURLSchemeControl: false,
        confirmPrivilegedURLActions: true,
        allowUnconfirmedURLSideEffects: false
    )
}

extension AppSettings {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings.default

        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion

        // General & Onboarding
        self.hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? d.hasCompletedOnboarding
        self.launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        self.menuBarDisplayMode = try container.decodeIfPresent(MenuBarDisplayMode.self, forKey: .menuBarDisplayMode) ?? d.menuBarDisplayMode

        // Break Engine
        self.preset = try container.decodeIfPresent(BreakPreset.self, forKey: .preset) ?? d.preset
        self.workIntervalMinutes = try container.decodeIfPresent(Int.self, forKey: .workIntervalMinutes) ?? d.workIntervalMinutes
        self.shortBreakSeconds = try container.decodeIfPresent(Int.self, forKey: .shortBreakSeconds) ?? d.shortBreakSeconds
        self.longBreakEnabled = try container.decodeIfPresent(Bool.self, forKey: .longBreakEnabled) ?? d.longBreakEnabled
        self.longBreakEveryNBreaks = try container.decodeIfPresent(Int.self, forKey: .longBreakEveryNBreaks) ?? d.longBreakEveryNBreaks
        self.longBreakSeconds = try container.decodeIfPresent(Int.self, forKey: .longBreakSeconds) ?? d.longBreakSeconds
        self.standBreakEnabled = try container.decodeIfPresent(Bool.self, forKey: .standBreakEnabled) ?? d.standBreakEnabled
        self.standBreakEveryNBreaks = try container.decodeIfPresent(Int.self, forKey: .standBreakEveryNBreaks) ?? d.standBreakEveryNBreaks
        self.standBreakSeconds = try container.decodeIfPresent(Int.self, forKey: .standBreakSeconds) ?? d.standBreakSeconds

        // Pre-break & Nudges
        self.showPreBreakWarning = try container.decodeIfPresent(Bool.self, forKey: .showPreBreakWarning) ?? d.showPreBreakWarning
        self.preBreakWarningSeconds = try container.decodeIfPresent(Int.self, forKey: .preBreakWarningSeconds) ?? d.preBreakWarningSeconds
        self.preBreakVisibleSeconds = try container.decodeIfPresent(Int.self, forKey: .preBreakVisibleSeconds) ?? d.preBreakVisibleSeconds
        self.showCursorCountdown = try container.decodeIfPresent(Bool.self, forKey: .showCursorCountdown) ?? d.showCursorCountdown
        self.showOvertimeNudge = try container.decodeIfPresent(Bool.self, forKey: .showOvertimeNudge) ?? d.showOvertimeNudge
        self.overtimeNudgeMinutes = try container.decodeIfPresent(Int.self, forKey: .overtimeNudgeMinutes) ?? d.overtimeNudgeMinutes
        self.autoDismissNotifications = try container.decodeIfPresent(Bool.self, forKey: .autoDismissNotifications) ?? d.autoDismissNotifications
        self.naturalBreakToastDurationSeconds =
            try container.decodeIfPresent(
                Int.self, forKey: .naturalBreakToastDurationSeconds
            ) ?? d.naturalBreakToastDurationSeconds
        self.overtimeNudgeDurationSeconds = try container.decodeIfPresent(Int.self, forKey: .overtimeNudgeDurationSeconds) ?? d.overtimeNudgeDurationSeconds

        // Discipline & Enforcement
        self.skipDifficulty = try container.decodeIfPresent(SkipDifficulty.self, forKey: .skipDifficulty) ?? d.skipDifficulty
        self.skipDelaySeconds = try container.decodeIfPresent(Int.self, forKey: .skipDelaySeconds) ?? d.skipDelaySeconds
        self.allowEndBreakEarly = try container.decodeIfPresent(Bool.self, forKey: .allowEndBreakEarly) ?? d.allowEndBreakEarly
        self.endBreakEarlyRatio = try container.decodeIfPresent(Double.self, forKey: .endBreakEarlyRatio) ?? d.endBreakEarlyRatio
        self.lockMacOnBreakStart = try container.decodeIfPresent(Bool.self, forKey: .lockMacOnBreakStart) ?? d.lockMacOnBreakStart
        self.dailyPostponeLimit = try container.decodeIfPresent(Int.self, forKey: .dailyPostponeLimit) ?? d.dailyPostponeLimit
        self.allowAdvanceSkip = try container.decodeIfPresent(Bool.self, forKey: .allowAdvanceSkip) ?? d.allowAdvanceSkip
        self.dailyAdvanceSkipLimit = try container.decodeIfPresent(Int.self, forKey: .dailyAdvanceSkipLimit) ?? d.dailyAdvanceSkipLimit

        // Smart Pause & Idle
        self.holdWhileTypingOrDragging = try container.decodeIfPresent(Bool.self, forKey: .holdWhileTypingOrDragging) ?? d.holdWhileTypingOrDragging
        self.pauseDuringMeetings = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringMeetings) ?? d.pauseDuringMeetings
        self.pauseOnCameraOnly = try container.decodeIfPresent(Bool.self, forKey: .pauseOnCameraOnly) ?? d.pauseOnCameraOnly
        self.ignoredMicUIDs = try container.decodeIfPresent([String].self, forKey: .ignoredMicUIDs) ?? d.ignoredMicUIDs
        self.ignoredMicNames = try container.decodeIfPresent([String: String].self, forKey: .ignoredMicNames) ?? d.ignoredMicNames
        self.excludedMeetingBundleIDs = try container.decodeIfPresent([String].self, forKey: .excludedMeetingBundleIDs) ?? d.excludedMeetingBundleIDs
        self.pauseDuringVideo = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringVideo) ?? d.pauseDuringVideo
        self.videoDetectionMode = try container.decodeIfPresent(VideoDetectionMode.self, forKey: .videoDetectionMode) ?? d.videoDetectionMode
        self.pauseDuringScreenRecording = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringScreenRecording) ?? d.pauseDuringScreenRecording
        self.excludedRecordingBundleIDs = try container.decodeIfPresent([String].self, forKey: .excludedRecordingBundleIDs) ?? d.excludedRecordingBundleIDs
        self.pauseDuringFullscreenGames = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringFullscreenGames) ?? d.pauseDuringFullscreenGames
        self.pauseDuringCalendarEvents = try container.decodeIfPresent(Bool.self, forKey: .pauseDuringCalendarEvents) ?? d.pauseDuringCalendarEvents
        self.deepFocusRules = try container.decodeIfPresent([DeepFocusAppRule].self, forKey: .deepFocusRules) ?? d.deepFocusRules
        self.smartPauseCooldownSeconds = try container.decodeIfPresent(Int.self, forKey: .smartPauseCooldownSeconds) ?? d.smartPauseCooldownSeconds
        self.idlePauseThresholdSeconds = try container.decodeIfPresent(Int.self, forKey: .idlePauseThresholdSeconds) ?? d.idlePauseThresholdSeconds
        self.naturalBreakIdleThresholdSeconds =
            try container.decodeIfPresent(
                Int.self,
                forKey: .naturalBreakIdleThresholdSeconds
            ) ?? d.naturalBreakIdleThresholdSeconds
        self.naturalBreakRestartThresholdSeconds =
            try container.decodeIfPresent(
                Int.self,
                forKey: .naturalBreakRestartThresholdSeconds
            ) ?? d.naturalBreakRestartThresholdSeconds
        self.showNaturalBreakToast = try container.decodeIfPresent(Bool.self, forKey: .showNaturalBreakToast) ?? d.showNaturalBreakToast

        // Schedules
        self.officeHours = try container.decodeIfPresent(OfficeHoursConfig.self, forKey: .officeHours) ?? d.officeHours
        self.plannedBreaks = try container.decodeIfPresent([PlannedBreak].self, forKey: .plannedBreaks) ?? d.plannedBreaks

        // Break Screen Customization
        self.breakScreenStyle = try container.decodeIfPresent(BreakScreenStyle.self, forKey: .breakScreenStyle) ?? d.breakScreenStyle
        self.coverBackground = try container.decodeIfPresent(CoverBackgroundType.self, forKey: .coverBackground) ?? d.coverBackground
        self.splitTexture = try container.decodeIfPresent(SplitTexturePreset.self, forKey: .splitTexture) ?? d.splitTexture
        self.blurIntensity = try container.decodeIfPresent(Double.self, forKey: .blurIntensity) ?? d.blurIntensity
        self.showClockDuringBreak = try container.decodeIfPresent(Bool.self, forKey: .showClockDuringBreak) ?? d.showClockDuringBreak
        self.showMotivationalMessage = try container.decodeIfPresent(Bool.self, forKey: .showMotivationalMessage) ?? d.showMotivationalMessage
        self.showBreathingRing = try container.decodeIfPresent(Bool.self, forKey: .showBreathingRing) ?? d.showBreathingRing
        self.showSecondaryScreenTimer = try container.decodeIfPresent(Bool.self, forKey: .showSecondaryScreenTimer) ?? d.showSecondaryScreenTimer
        self.pauseAnimations = try container.decodeIfPresent(Bool.self, forKey: .pauseAnimations) ?? d.pauseAnimations
        self.customBreakMessages = try container.decodeIfPresent([String].self, forKey: .customBreakMessages) ?? d.customBreakMessages
        self.standBreakMessages = try container.decodeIfPresent([String].self, forKey: .standBreakMessages) ?? d.standBreakMessages

        // Sounds & Wellness Reminders (seed legacy wellness.soundVolume from global soundVolume when absent)
        self.breakStartSound = try container.decodeIfPresent(SoundChoice.self, forKey: .breakStartSound) ?? d.breakStartSound
        self.breakEndSound = try container.decodeIfPresent(SoundChoice.self, forKey: .breakEndSound) ?? d.breakEndSound
        self.preBreakSound = try container.decodeIfPresent(SoundChoice.self, forKey: .preBreakSound) ?? d.preBreakSound
        self.soundVolume = try container.decodeIfPresent(Double.self, forKey: .soundVolume) ?? d.soundVolume
        var decodedWellness = try container.decodeIfPresent(WellnessConfig.self, forKey: .wellness) ?? d.wellness
        if container.contains(.wellness) {
            if let wellnessContainer = try? container.nestedContainer(keyedBy: WellnessConfig.CodingKeys.self, forKey: .wellness) {
                if !wellnessContainer.contains(.soundVolume) {
                    decodedWellness.soundVolume = min(1.0, max(0.0, self.soundVolume))
                }
            }
        }
        self.wellness = decodedWellness

        // Stats & Browsers
        self.trackAppUsage = try container.decodeIfPresent(Bool.self, forKey: .trackAppUsage) ?? d.trackAppUsage
        self.browserTracking = try container.decodeIfPresent([BrowserTrackingPreference].self, forKey: .browserTracking) ?? d.browserTracking

        // Automations & Shortcuts
        self.automations = try container.decodeIfPresent([AutomationRule].self, forKey: .automations) ?? d.automations
        self.hotKeys = try container.decodeIfPresent(HotKeysConfig.self, forKey: .hotKeys) ?? d.hotKeys
        self.enableURLSchemeControl = try container.decodeIfPresent(Bool.self, forKey: .enableURLSchemeControl) ?? d.enableURLSchemeControl
        self.confirmPrivilegedURLActions = try container.decodeIfPresent(Bool.self, forKey: .confirmPrivilegedURLActions) ?? d.confirmPrivilegedURLActions
        self.allowUnconfirmedURLSideEffects =
            try container.decodeIfPresent(Bool.self, forKey: .allowUnconfirmedURLSideEffects) ?? d.allowUnconfirmedURLSideEffects
        self.automaticallyCheckForUpdates = try container.decodeIfPresent(Bool.self, forKey: .automaticallyCheckForUpdates) ?? d.automaticallyCheckForUpdates
        self.lastUpdateCheckTimestamp = try container.decodeIfPresent(TimeInterval.self, forKey: .lastUpdateCheckTimestamp)
    }
}
