import Foundation

public enum DeepFocusTriggerMode: String, Codable, CaseIterable, Identifiable {
    case foregroundAndFullscreen
    case foreground
    case whenOpen

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .foregroundAndFullscreen: return "When Foreground & Fullscreen"
        case .foreground: return "When in Foreground"
        case .whenOpen: return "When Open"
        }
    }
}

public struct DeepFocusAppRule: Codable, Equatable, Identifiable {
    public var id: UUID
    public var bundleIdentifier: String
    public var appName: String
    public var triggerMode: DeepFocusTriggerMode

    public init(
        id: UUID = UUID(),
        bundleIdentifier: String,
        appName: String,
        triggerMode: DeepFocusTriggerMode = .foreground
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.triggerMode = triggerMode
    }
}

public enum SmartPauseReason: String, Codable, Hashable, CaseIterable {
    case meeting
    case videoPlayback
    case screenRecording
    case fullscreenGame
    case deepFocusApp
    case calendarEvent
    case focusFilter

    public var displayName: String {
        switch self {
        case .meeting: return "Meeting / Call"
        case .videoPlayback: return "Video Playback"
        case .screenRecording: return "Screen Recording"
        case .fullscreenGame: return "Fullscreen Game"
        case .deepFocusApp: return "Deep Focus App"
        case .calendarEvent: return "Calendar Event"
        case .focusFilter: return "Focus Mode"
        }
    }

    public var symbolName: String {
        switch self {
        case .meeting: return "video.fill"
        case .videoPlayback: return "play.rectangle.fill"
        case .screenRecording: return "record.circle.fill"
        case .fullscreenGame: return "gamecontroller.fill"
        case .deepFocusApp: return "sparkles.rectangle.stack.fill"
        case .calendarEvent: return "calendar"
        case .focusFilter: return "moon.fill"
        }
    }

    /// Smart Pause reasons that inherently indicate active screen presence.
    /// `.deepFocusApp` depends on trigger mode (foreground vs `.whenOpen`) and is evaluated with rules.
    public static let activeEngagementReasons: Set<SmartPauseReason> = [
        .meeting,
        .videoPlayback,
        .screenRecording,
        .fullscreenGame
    ]
}

public struct ActivitySnapshot: Equatable {
    public var idleSeconds: Double
    public var isTyping: Bool
    public var isDragging: Bool
    public var isScreenLocked: Bool
    public var isSystemAsleep: Bool
    public var isMicActive: Bool
    public var activeMicUIDs: [String]
    public var activeMicProcessBundleIDs: Set<String>
    public var hasUnattributedMicProcess: Bool
    public var isCameraActive: Bool
    public var activeMeetingAppName: String?
    public var activeMeetingBundleID: String?
    public var frontmostAppBundleID: String?
    public var frontmostAppName: String?
    public var isFrontmostFullscreen: Bool
    public var runningAppBundleIDs: Set<String>
    public var isVideoPlayingForeground: Bool
    public var isVideoPlayingBackground: Bool
    public var isFullscreenGame: Bool
    public var screenRecordingAppName: String?
    public var screenRecordingBundleID: String?
    public var activeScreenRecorderBundleIDs: Set<String>
    public var isInCalendarMeeting: Bool
    public var isFocusFilterPaused: Bool
    public var activeBrowserDomain: String?

    public var isScreenRecording: Bool {
        screenRecordingAppName != nil || screenRecordingBundleID != nil
    }

    public init(
        idleSeconds: Double = 0,
        isTyping: Bool = false,
        isDragging: Bool = false,
        isScreenLocked: Bool = false,
        isSystemAsleep: Bool = false,
        isMicActive: Bool = false,
        activeMicUIDs: [String] = [],
        activeMicProcessBundleIDs: Set<String> = [],
        hasUnattributedMicProcess: Bool = false,
        isCameraActive: Bool = false,
        activeMeetingAppName: String? = nil,
        activeMeetingBundleID: String? = nil,
        frontmostAppBundleID: String? = nil,
        frontmostAppName: String? = nil,
        isFrontmostFullscreen: Bool = false,
        runningAppBundleIDs: Set<String> = [],
        isVideoPlayingForeground: Bool = false,
        isVideoPlayingBackground: Bool = false,
        isFullscreenGame: Bool = false,
        screenRecordingAppName: String? = nil,
        screenRecordingBundleID: String? = nil,
        activeScreenRecorderBundleIDs: Set<String> = [],
        isInCalendarMeeting: Bool = false,
        isFocusFilterPaused: Bool = false,
        activeBrowserDomain: String? = nil
    ) {
        self.idleSeconds = idleSeconds
        self.isTyping = isTyping
        self.isDragging = isDragging
        self.isScreenLocked = isScreenLocked
        self.isSystemAsleep = isSystemAsleep
        self.isMicActive = isMicActive
        self.activeMicUIDs = activeMicUIDs
        self.activeMicProcessBundleIDs = activeMicProcessBundleIDs
        self.hasUnattributedMicProcess = hasUnattributedMicProcess
        self.isCameraActive = isCameraActive
        self.activeMeetingAppName = activeMeetingAppName
        self.activeMeetingBundleID = activeMeetingBundleID
        self.frontmostAppBundleID = frontmostAppBundleID
        self.frontmostAppName = frontmostAppName
        self.isFrontmostFullscreen = isFrontmostFullscreen
        self.runningAppBundleIDs = runningAppBundleIDs
        self.isVideoPlayingForeground = isVideoPlayingForeground
        self.isVideoPlayingBackground = isVideoPlayingBackground
        self.isFullscreenGame = isFullscreenGame
        self.screenRecordingAppName = screenRecordingAppName
        self.screenRecordingBundleID = screenRecordingBundleID
        self.activeScreenRecorderBundleIDs = activeScreenRecorderBundleIDs
        self.isInCalendarMeeting = isInCalendarMeeting
        self.isFocusFilterPaused = isFocusFilterPaused
        self.activeBrowserDomain = activeBrowserDomain
    }
}
