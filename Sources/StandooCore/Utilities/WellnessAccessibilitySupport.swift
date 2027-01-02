import Foundation

/// Pure-Foundation reactive state model for combining macOS Reduce Motion
/// with Standoo's in-app Pause Animations preference.
public struct MotionPolicyState: Equatable, Sendable {
    public var systemReduceMotion: Bool
    public var pauseAnimations: Bool

    public init(systemReduceMotion: Bool = false, pauseAnimations: Bool = false) {
        self.systemReduceMotion = systemReduceMotion
        self.pauseAnimations = pauseAnimations
    }

    /// True whenever either macOS Reduce Motion or Standoo's Pause Animations is active.
    public var shouldReduceMotion: Bool {
        systemReduceMotion || pauseAnimations
    }

    /// Resolves effective reduced-motion status including optional SwiftUI environment or local override.
    public func resolvedShouldReduceMotion(
        environmentReduceMotion: Bool = false,
        pauseAnimationsOverride: Bool = false
    ) -> Bool {
        shouldReduceMotion || environmentReduceMotion || pauseAnimationsOverride
    }
}

/// Distinguishes preview rest from live reduced-motion auto-dismiss playback
/// for wellness choreography overlays.
public enum WellnessPlaybackMode: Equatable, Sendable {
    case animatedLive
    case staticLiveAutoDismiss(duration: TimeInterval)
    case animatedPreview
    case staticPreviewRest

    public static func resolve(
        forPreview: Bool,
        shouldReduceMotion: Bool,
        autoDismissDuration: TimeInterval
    ) -> WellnessPlaybackMode {
        if forPreview {
            return shouldReduceMotion ? .staticPreviewRest : .animatedPreview
        }
        if shouldReduceMotion {
            return .staticLiveAutoDismiss(duration: max(1.0, autoDismissDuration))
        }
        return .animatedLive
    }

    public var shouldPlayMotion: Bool {
        switch self {
        case .animatedLive, .animatedPreview:
            return true
        case .staticLiveAutoDismiss, .staticPreviewRest:
            return false
        }
    }

    public var shouldAutoDismiss: Bool {
        switch self {
        case .animatedLive, .staticLiveAutoDismiss:
            return true
        case .animatedPreview, .staticPreviewRest:
            return false
        }
    }
}

/// Formats VoiceOver live announcements for wellness choreography overlays.
public enum WellnessAnnouncementFormatter {
    public static let persistentReminderInteractiveHint = "Use the focus overlay shortcut to check off this reminder."

    public static func arrivalAnnouncement(
        title: String,
        message: String,
        ergonomicCue: String? = nil,
        interactiveHint: String? = nil
    ) -> String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCue = ergonomicCue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedHint = interactiveHint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        var parts: [String] = []
        if !trimmedTitle.isEmpty {
            parts.append("\(trimmedTitle) reminder.")
        }
        if !trimmedMessage.isEmpty {
            parts.append(trimmedMessage.hasSuffix(".") ? trimmedMessage : "\(trimmedMessage).")
        }
        if !trimmedCue.isEmpty {
            parts.append(trimmedCue.hasSuffix(".") ? trimmedCue : "\(trimmedCue).")
        }
        if !trimmedHint.isEmpty {
            parts.append(trimmedHint.hasSuffix(".") ? trimmedHint : "\(trimmedHint).")
        }
        return parts.joined(separator: " ")
    }

    public static func standUpCheckedOffAnnouncement() -> String {
        "Stand-up reminder completed."
    }

    public static func customReminderStateAnnouncement(title: String, isExpanded: Bool) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Custom reminder" : trimmed
        return isExpanded
            ? "\(name) expanded. Activate again to mark as done."
            : "\(name) folded. Activate to expand."
    }

    public static func customReminderCheckedOffAnnouncement(title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Custom reminder" : trimmed
        return "\(name) marked as done."
    }
}
