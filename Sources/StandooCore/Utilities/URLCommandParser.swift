import Foundation

public enum StandooCommand: Equatable {
    case startNextBreak
    case startLongBreak
    case startStandBreak
    case startCustomBreak(seconds: Int, message: String?)
    case pause(seconds: Int?)
    case postpone(seconds: Int)
    case resume
    case skip
    case restart
    case openSettings(tab: String?)
    case toggleQuickLook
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
            return .pause(seconds: nil)
        case "postpone", "snooze":
            let seconds = clamp(intParam("seconds") ?? 300, to: postponeSecondsRange)
            return .postpone(seconds: seconds)
        case "resume":
            return .resume
        case "skip":
            return .skip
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
