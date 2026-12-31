import AppKit
import Foundation

/// Centralized VoiceOver live-announcement helper with 1-second duplicate coalescing
/// (WCAG 2.2 SC 4.1.3 Status Messages).
@MainActor
final class AccessibilityAnnouncer {
    static let shared = AccessibilityAnnouncer()

    private var lastMessage: String?
    private var lastAnnouncementDate: Date = .distantPast

    private init() {}

    func announce(
        _ message: String,
        priority: NSAccessibilityPriorityLevel = .medium,
        coalesceWindow: TimeInterval = 1.0
    ) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let now = Date()
        if trimmed == lastMessage && now.timeIntervalSince(lastAnnouncementDate) < coalesceWindow {
            return
        }

        lastMessage = trimmed
        lastAnnouncementDate = now

        let userInfo: [NSAccessibility.NotificationUserInfoKey: Any] = [
            .announcement: trimmed,
            .priority: priority.rawValue
        ]
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: userInfo
        )
    }
}
