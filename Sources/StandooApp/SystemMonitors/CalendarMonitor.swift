import EventKit
import Foundation
import StandooCore

public enum CalendarPermissionState: Equatable {
    case notDetermined
    case granted
    case denied
    case restricted
}

public final class CalendarMonitor {
    public static let shared = CalendarMonitor()

    private let store = EKEventStore()
    private let queryQueue = DispatchQueue(label: "com.lovgeb.Standoo.calendarMonitor", qos: .utility)
    private let stateController = CalendarMonitorStateController(refreshInterval: 30.0)
    private var eventStoreObserver: NSObjectProtocol?

    private init() {
        eventStoreObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.invalidateAndRefresh()
        }
    }

    deinit {
        if let eventStoreObserver {
            NotificationCenter.default.removeObserver(eventStoreObserver)
        }
    }

    public var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    public var permissionState: CalendarPermissionState {
        switch authorizationStatus {
        case .fullAccess:
            return .granted
        case .notDetermined:
            return .notDetermined
        case .restricted:
            return .restricted
        case .denied, .writeOnly:
            return .denied
        @unknown default:
            return .denied
        }
    }

    public var hasAccess: Bool {
        permissionState == .granted
    }

    public func requestAccess(completion: @escaping (Bool) -> Void) {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            if granted {
                self?.invalidateAndRefresh()
            }
            DispatchQueue.main.async { completion(granted) }
        }
    }

    /// Reads cached calendar meeting status in O(1) time with zero synchronous EventKit IPC
    /// on the caller thread, scheduling an asynchronous refresh on `queryQueue` when stale.
    public func isCurrentlyInEvent(now: Date = Date()) -> Bool {
        let decision = stateController.readAndEvaluateRefresh(now: now)
        if decision.shouldStartRefresh {
            scheduleRefresh(now: now, generation: decision.generation)
        }
        return decision.cachedIsInMeeting
    }

    private func invalidateAndRefresh(now: Date = Date()) {
        stateController.invalidate()
        triggerRefreshIfNeeded(now: now)
    }

    private func triggerRefreshIfNeeded(now: Date) {
        let decision = stateController.readAndEvaluateRefresh(now: now)
        if decision.shouldStartRefresh {
            scheduleRefresh(now: now, generation: decision.generation)
        }
    }

    private func scheduleRefresh(now: Date, generation: UInt64) {
        queryQueue.async { [weak self] in
            guard let self else { return }
            let access = self.hasAccess
            let active = access ? self.queryActiveEventOnQueue(now: now) : false
            let needsFollowUp = self.stateController.completeRefresh(
                isInMeeting: active,
                hasAccess: access,
                now: now,
                generation: generation
            )
            if needsFollowUp {
                self.triggerRefreshIfNeeded(now: Date())
            }
        }
    }

    private func queryActiveEventOnQueue(now: Date) -> Bool {
        let start = now.addingTimeInterval(-60)
        let end = now.addingTimeInterval(60)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)

        return events.contains { event in
            if event.isAllDay { return false }
            if event.availability == .free { return false }
            if event.startDate > now || event.endDate <= now { return false }
            if let attendees = event.attendees, let me = attendees.first(where: { $0.isCurrentUser }) {
                if me.participantStatus == .declined {
                    return false
                }
            }
            return true
        }
    }
}
