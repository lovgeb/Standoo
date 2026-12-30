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
    public static func parse(_ url: URL) -> StandooCommand? {
        guard url.scheme?.lowercased() == "standoo" else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        func intParam(_ name: String) -> Int? {
            guard let raw = queryItems.first(where: { $0.name == name })?.value else { return nil }
            return Int(raw)
        }

        func stringParam(_ name: String) -> String? {
            guard let raw = queryItems.first(where: { $0.name == name })?.value,
                  !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return raw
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
            let seconds = max(10, intParam("seconds") ?? 120)
            return .startCustomBreak(seconds: seconds, message: stringParam("message"))
        case "pause":
            if let seconds = intParam("seconds"), seconds > 0 {
                return .pause(seconds: seconds)
            }
            return .pause(seconds: nil)
        case "postpone", "snooze":
            let seconds = max(60, intParam("seconds") ?? 300)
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
