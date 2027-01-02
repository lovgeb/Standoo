import Foundation

public enum StandooCommand: Equatable, Hashable {
    case startNextBreak
    case startLongBreak
    case startStandBreak
    case startCustomBreak(seconds: Int, message: String?)
    case pause(seconds: Int?)
    case togglePause
    case postpone(seconds: Int)
    case resume
    case skip
    case endBreak
    case restart
    case openSettings(tab: String?)
    case toggleQuickLook
}

/// Suppresses duplicate identical URL commands within a short debounce window while allowing distinct sequential commands.
public struct URLCommandDeduplicator {
    public let windowSeconds: TimeInterval
    private var lastHandledByCommand: [StandooCommand: Date] = [:]

    public init(windowSeconds: TimeInterval = 1.0) {
        self.windowSeconds = max(0, windowSeconds)
    }

    public mutating func shouldAllow(_ command: StandooCommand, at now: Date = Date()) -> Bool {
        if windowSeconds > 0 {
            lastHandledByCommand = lastHandledByCommand.filter { now.timeIntervalSince($0.value) < windowSeconds }
            if let lastDate = lastHandledByCommand[command], now.timeIntervalSince(lastDate) < windowSeconds {
                return false
            }
        }
        lastHandledByCommand[command] = now
        return true
    }

    public mutating func reset() {
        lastHandledByCommand.removeAll()
    }
}

public enum URLCommandParser {
    public static let customBreakSecondsRange: ClosedRange<Int> = 10...3600
    public static let pauseSecondsRange: ClosedRange<Int> = 60...28800
    public static let postponeSecondsRange: ClosedRange<Int> = 60...3600
    public static let maxMessageLength: Int = 140

    public static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(range.upperBound, max(range.lowerBound, value))
    }

    public static func clampMinutesToSeconds(_ minutes: Int, range: ClosedRange<Int>) -> Int {
        let minMinutes = range.lowerBound / 60
        let maxMinutes = max(minMinutes, range.upperBound / 60)
        let clampedMinutes = clamp(minutes, to: minMinutes...maxMinutes)
        return clamp(clampedMinutes * 60, to: range)
    }

    public static func sanitizeMessage(_ raw: String) -> String? {
        let filteredScalars = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let cleaned = String(String.UnicodeScalarView(filteredScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(maxMessageLength))
    }

    public static func parse(_ url: URL) -> StandooCommand? {
        guard url.scheme?.lowercased() == "standoo" else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        func intParam(_ name: String) -> Int? {
            guard let raw = queryItems.first(where: { $0.name == name })?.value else { return nil }
            return Int(raw)
        }

        func stringParam(_ name: String) -> String? {
            guard let raw = queryItems.first(where: { $0.name == name })?.value else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        func messageParam(_ name: String) -> String? {
            guard let raw = queryItems.first(where: { $0.name == name })?.value else { return nil }
            return sanitizeMessage(raw)
        }

        let host = (url.host ?? "").lowercased()
        let trimmedPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let verb = host.isEmpty ? trimmedPath : host

        switch verb {
        case "start-break", "start-next-break", "break":
            return .startNextBreak
        case "start-long-break", "long-break":
            return .startLongBreak
        case "start-stand-break", "stand-break":
            return .startStandBreak
        case "start-custom-break", "custom-break":
            let seconds = clamp(intParam("seconds") ?? 120, to: customBreakSecondsRange)
            return .startCustomBreak(seconds: seconds, message: messageParam("message"))
        case "pause":
            if let seconds = intParam("seconds"), seconds > 0 {
                return .pause(seconds: clamp(seconds, to: pauseSecondsRange))
            }
            if let minutes = intParam("minutes"), minutes > 0 {
                return .pause(seconds: clampMinutesToSeconds(minutes, range: pauseSecondsRange))
            }
            return .pause(seconds: nil)
        case "toggle-pause", "toggle":
            return .togglePause
        case "postpone", "snooze":
            if let seconds = intParam("seconds") {
                return .postpone(seconds: clamp(seconds, to: postponeSecondsRange))
            }
            if let minutes = intParam("minutes") {
                return .postpone(seconds: clampMinutesToSeconds(minutes, range: postponeSecondsRange))
            }
            return .postpone(seconds: 300)
        case "resume":
            return .resume
        case "skip":
            return .skip
        case "end-break", "end-break-early":
            return .endBreak
        case "restart", "reset":
            return .restart
        case "settings", "preferences":
            return .openSettings(tab: stringParam("tab"))
        case "quicklook", "status", "popover":
            return .toggleQuickLook
        default:
            return nil
        }
    }
}
