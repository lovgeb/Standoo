import Foundation

public enum TimeFormatting {
    public static func formatCountdown(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let hours = s / 3600
        let minutes = (s % 3600) / 60
        let secs = s % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    public static func formatCompactMenuBar(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 3600 {
            let h = s / 3600
            let m = (s % 3600) / 60
            return m > 0 ? "\(h)h\(m)m" : "\(h)h"
        } else if s >= 60 {
            let m = (s + 59) / 60
            return "\(m)m"
        } else {
            return "\(s)s"
        }
    }

    public static func formatDurationSummary(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 {
            return m > 0 ? "\(h)h \(m)m" : "\(h)h"
        } else if m > 0 {
            return "\(m)m"
        } else {
            return "\(sec)s"
        }
    }

    public static func formatMinutes(_ minutes: Int) -> String {
        "\(max(0, minutes)) min"
    }

    public static func formatSeconds(_ seconds: Int) -> String {
        "\(max(0, seconds)) sec"
    }

    public static func formatSettingsDuration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 60 {
            let mins = s / 60
            let rem = s % 60
            return rem == 0 ? "\(mins) min" : "\(mins) min \(rem) sec"
        }
        return "\(s) sec"
    }

    public static func formatCount(_ count: Int, singular: String, plural: String? = nil) -> String {
        let noun = count == 1 ? singular : (plural ?? "\(singular)s")
        return "\(count) \(noun)"
    }

    public static func formatHumanDuration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let hours = s / 3600
        let minutes = (s % 3600) / 60
        let secs = s % 60
        var parts: [String] = []
        if hours > 0 {
            parts.append(formatCount(hours, singular: "hour"))
        }
        if minutes > 0 {
            parts.append(formatCount(minutes, singular: "minute"))
        }
        if secs > 0 || parts.isEmpty {
            parts.append(formatCount(secs, singular: "second"))
        }
        return parts.joined(separator: " ")
    }
}
