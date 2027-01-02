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

public enum SmartPauseReason: String, Codable, Hashable, CaseIterable, Sendable {
    case meeting
    case videoPlayback
    case screenRecording
    case fullscreenGame
    case keepAwake
    case presentation
    case fullscreenApp
    case deepFocusApp
    case calendarEvent
    case focusFilter

    public var displayName: String {
        switch self {
        case .meeting: return "Meeting / Call"
        case .videoPlayback: return "Video Playback"
        case .screenRecording: return "Screen Recording"
        case .fullscreenGame: return "Fullscreen Game"
        case .keepAwake: return "Keep-Awake Utility"
        case .presentation: return "Presentation"
        case .fullscreenApp: return "Fullscreen App"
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
        case .keepAwake: return "cup.and.saucer.fill"
        case .presentation: return "play.tv.fill"
        case .fullscreenApp: return "arrow.up.left.and.arrow.down.right"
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
        .fullscreenGame,
        .presentation,
        .fullscreenApp
    ]
}

public enum SmartPauseExclusionAction: Equatable, Hashable, Sendable {
    case excludeMeetingApp(bundleID: String, displayName: String)
    case ignoreMicrophone(uid: String, displayName: String)
    case excludeScreenRecorder(bundleID: String, displayName: String)
    case excludeKeepAwake(identifier: String, displayName: String)

    public var targetDisplayName: String {
        switch self {
        case .excludeMeetingApp(_, let displayName),
            .ignoreMicrophone(_, let displayName),
            .excludeScreenRecorder(_, let displayName),
            .excludeKeepAwake(_, let displayName):
            return displayName
        }
    }

    public var buttonTitle: String {
        switch self {
        case .ignoreMicrophone(_, let displayName):
            return "Ignore \(displayName)"
        case .excludeMeetingApp(_, let displayName),
            .excludeScreenRecorder(_, let displayName),
            .excludeKeepAwake(_, let displayName):
            return "Exclude \(displayName)"
        }
    }
}

public struct SmartPauseAttribution: Equatable, Hashable, Sendable {
    public let reason: SmartPauseReason
    public let detail: String?
    public let exclusionAction: SmartPauseExclusionAction?

    public init(
        reason: SmartPauseReason,
        detail: String? = nil,
        exclusionAction: SmartPauseExclusionAction? = nil
    ) {
        self.reason = reason
        self.detail = detail
        self.exclusionAction = exclusionAction
    }

    public var formattedLabel: String {
        if let detail, !detail.isEmpty {
            return "\(reason.displayName): \(detail)"
        }
        return reason.displayName
    }
}

public struct ActivitySnapshot: Equatable {
    public var idleSeconds: Double
    public var isTyping: Bool
    public var isDragging: Bool
    public var isScreenLocked: Bool
    public var isSystemAsleep: Bool
    public var isMicActive: Bool
    public var activeMicUIDs: [String]
    public var activeMicNamesByUID: [String: String]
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
    public var activeVideoAppName: String?
    public var isFullscreenGame: Bool
    public var isPresentationActive: Bool
    public var activeKeepAwakeIdentifiers: Set<String>
    public var activeKeepAwakeNames: [String: String]
    public var screenRecordingAppName: String?
    public var screenRecordingBundleID: String?
    public var activeScreenRecorderBundleIDs: Set<String>
    public var isInCalendarMeeting: Bool
    public var activeCalendarEventTitle: String?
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
        activeMicNamesByUID: [String: String] = [:],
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
        activeVideoAppName: String? = nil,
        isFullscreenGame: Bool = false,
        isPresentationActive: Bool = false,
        activeKeepAwakeIdentifiers: Set<String> = [],
        activeKeepAwakeNames: [String: String] = [:],
        screenRecordingAppName: String? = nil,
        screenRecordingBundleID: String? = nil,
        activeScreenRecorderBundleIDs: Set<String> = [],
        isInCalendarMeeting: Bool = false,
        activeCalendarEventTitle: String? = nil,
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
        self.activeMicNamesByUID = activeMicNamesByUID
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
        self.activeVideoAppName = activeVideoAppName
        self.isFullscreenGame = isFullscreenGame
        self.isPresentationActive = isPresentationActive
        self.activeKeepAwakeIdentifiers = activeKeepAwakeIdentifiers
        self.activeKeepAwakeNames = activeKeepAwakeNames
        self.screenRecordingAppName = screenRecordingAppName
        self.screenRecordingBundleID = screenRecordingBundleID
        self.activeScreenRecorderBundleIDs = activeScreenRecorderBundleIDs
        self.isInCalendarMeeting = isInCalendarMeeting
        self.activeCalendarEventTitle = activeCalendarEventTitle
        self.isFocusFilterPaused = isFocusFilterPaused
        self.activeBrowserDomain = activeBrowserDomain
    }
}
