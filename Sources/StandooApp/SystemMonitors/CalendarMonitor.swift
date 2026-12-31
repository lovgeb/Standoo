import EventKit
import Foundation

public enum CalendarPermissionState: Equatable {
    case notDetermined
    case granted
    case denied
    case restricted
}

public final class CalendarMonitor {
    public static let shared = CalendarMonitor()

    private let store = EKEventStore()
    private var lastQueryDate: Date = .distantPast
    private var cachedIsInMeeting: Bool = false

    private init() {}

    public var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    public var permissionState: CalendarPermissionState {
        let status = authorizationStatus
        if #available(macOS 14.0, *) {
            switch status {
            case .fullAccess:
                return .granted
            case .notDetermined:
                return .notDetermined
            case .restricted:
                return .restricted
            case .denied, .writeOnly:
                return .denied
            case .authorized:
                return .granted
            @unknown default:
                return .denied
            }
        } else {
            switch status {
            case .authorized:
                return .granted
            case .notDetermined:
                return .notDetermined
            case .restricted:
                return .restricted
            case .denied:
                return .denied
            default:
                return .denied
            }
        }
    }

    public var hasAccess: Bool {
        permissionState == .granted
    }

    public func requestAccess(completion: @escaping (Bool) -> Void) {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
        } else {
            store.requestAccess(to: .event) { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
        }
    }

    public func isCurrentlyInEvent(now: Date = Date()) -> Bool {
        guard hasAccess else { return false }
        // Cache for 30s to keep EventKit overhead negligible.
        if now.timeIntervalSince(lastQueryDate) < 30.0 {
            return cachedIsInMeeting
        }
        lastQueryDate = now

        let start = now.addingTimeInterval(-60)
        let end = now.addingTimeInterval(60)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)

        let active = events.contains { event in
            if event.isAllDay { return false }
            if event.availability == .free { return false }
            if event.startDate > now || event.endDate <= now { return false }
            if let attendees = event.attendees,
               let me = attendees.first(where: { $0.isCurrentUser }),
               me.participantStatus == .declined {
                return false
            }
            return true
        }
        cachedIsInMeeting = active
        return active
    }
}
