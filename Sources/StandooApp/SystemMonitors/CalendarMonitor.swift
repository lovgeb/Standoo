import Combine
import EventKit
import Foundation
import StandooCore

public enum CalendarPermissionState: Equatable {
    case notDetermined
    case granted
    case denied
    case restricted
}

public struct CalendarSourceInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let sourceTitle: String
    public let colorHex: String?

    public init(id: String, title: String, sourceTitle: String, colorHex: String? = nil) {
        self.id = id
        self.title = title
        self.sourceTitle = sourceTitle
        self.colorHex = colorHex
    }
}

public final class CalendarMonitor {
    public static let shared = CalendarMonitor()

    private let store = EKEventStore()
    private let queryQueue = DispatchQueue(label: "com.lovgeb.Standoo.calendarMonitor", qos: .utility)
    private let stateController = CalendarMonitorStateController(refreshInterval: 30.0)
    private let configLock = NSLock()
    private var filterPreferences = CalendarFilterPreferences()
    private var cachedAvailableCalendars: [CalendarSourceInfo] = []
    private let availableCalendarsSubject = CurrentValueSubject<[CalendarSourceInfo], Never>([])
    private var eventStoreObserver: NSObjectProtocol?

    public var availableCalendarsPublisher: AnyPublisher<[CalendarSourceInfo], Never> {
        availableCalendarsSubject.eraseToAnyPublisher()
    }

    public var availableCalendars: [CalendarSourceInfo] {
        configLock.lock()
        defer { configLock.unlock() }
        return cachedAvailableCalendars
    }

    public var activeEventTitle: String? {
        stateController.currentEventTitle
    }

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

    public func updateFilterPreferences(_ preferences: CalendarFilterPreferences) {
        configLock.lock()
        let changed = filterPreferences != preferences
        filterPreferences = preferences
        configLock.unlock()
        if changed {
            invalidateAndRefresh()
        }
    }

    public func refreshAvailableCalendars() {
        queryQueue.async { [weak self] in
            guard let self else { return }
            let calendars = self.hasAccess ? self.queryAvailableCalendarsOnQueue() : []
            self.publishAvailableCalendars(calendars)
        }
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

    private func currentFilterPreferences() -> CalendarFilterPreferences {
        configLock.lock()
        defer { configLock.unlock() }
        return filterPreferences
    }

    private func publishAvailableCalendars(_ calendars: [CalendarSourceInfo]) {
        configLock.lock()
        let changed = cachedAvailableCalendars != calendars
        cachedAvailableCalendars = calendars
        configLock.unlock()
        if changed {
            DispatchQueue.main.async { [weak self] in
                self?.availableCalendarsSubject.send(calendars)
            }
        }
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
            let matchedEvent: CalendarEventCandidate?
            if access {
                let calendars = self.queryAvailableCalendarsOnQueue()
                self.publishAvailableCalendars(calendars)
                matchedEvent = self.queryActiveEventOnQueue(now: now)
            } else {
                self.publishAvailableCalendars([])
                matchedEvent = nil
            }
            let needsFollowUp = self.stateController.completeRefresh(
                isInMeeting: matchedEvent != nil,
                activeEventTitle: matchedEvent?.title,
                hasAccess: access,
                now: now,
                generation: generation
            )
            if needsFollowUp {
                self.triggerRefreshIfNeeded(now: Date())
            }
        }
    }

    private func queryAvailableCalendarsOnQueue() -> [CalendarSourceInfo] {
        store.calendars(for: .event)
            .map { calendar in
                CalendarSourceInfo(
                    id: calendar.calendarIdentifier,
                    title: calendar.title,
                    sourceTitle: calendar.source?.title ?? "Other",
                    colorHex: Self.hexColor(from: calendar.cgColor)
                )
            }
            .sorted { lhs, rhs in
                let sourceOrder = lhs.sourceTitle.localizedCaseInsensitiveCompare(rhs.sourceTitle)
                if sourceOrder != .orderedSame {
                    return sourceOrder == .orderedAscending
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
    }

    private func queryActiveEventOnQueue(now: Date) -> CalendarEventCandidate? {
        let preferences = currentFilterPreferences()
        let allCalendars = store.calendars(for: .event)
        let includedCalendars = allCalendars.filter { !preferences.excludedCalendarIdentifiers.contains($0.calendarIdentifier) }
        guard !includedCalendars.isEmpty else { return nil }

        let start = now.addingTimeInterval(-60)
        let end = now.addingTimeInterval(60)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: includedCalendars)
        let events = store.events(matching: predicate)

        let candidates = events.map { event -> CalendarEventCandidate in
            let attendees = event.attendees ?? []
            let currentUser = attendees.first(where: { $0.isCurrentUser })
            let otherAttendeeCount = attendees.reduce(into: 0) { count, attendee in
                if !attendee.isCurrentUser {
                    count += 1
                }
            }
            return CalendarEventCandidate(
                calendarIdentifier: event.calendar.calendarIdentifier,
                title: event.title,
                startDate: event.startDate,
                endDate: event.endDate,
                isAllDay: event.isAllDay,
                availability: Self.mapAvailability(event.availability),
                otherAttendeeCount: otherAttendeeCount,
                currentUserStatus: Self.mapParticipantStatus(currentUser?.participantStatus)
            )
        }

        return CalendarEventFilter.firstMatchingEvent(from: candidates, at: now, preferences: preferences)
    }

    private static func mapAvailability(_ availability: EKEventAvailability) -> CalendarEventAvailability {
        switch availability {
        case .free:
            return .free
        case .tentative:
            return .tentative
        case .unavailable:
            return .unavailable
        case .busy:
            return .busy
        case .notSupported:
            return .notSupported
        @unknown default:
            return .busy
        }
    }

    private static func mapParticipantStatus(_ status: EKParticipantStatus?) -> CalendarParticipantStatus? {
        guard let status else { return nil }
        switch status {
        case .accepted:
            return .accepted
        case .declined:
            return .declined
        case .tentative:
            return .tentative
        case .pending:
            return .pending
        case .delegated:
            return .delegated
        case .completed:
            return .completed
        case .inProcess:
            return .inProcess
        case .unknown:
            return .unknown
        @unknown default:
            return .unknown
        }
    }

    private static func hexColor(from cgColor: CGColor?) -> String? {
        guard let components = cgColor?.components, components.count >= 3 else { return nil }
        let red = Int((max(0, min(1, components[0])) * 255).rounded())
        let green = Int((max(0, min(1, components[1])) * 255).rounded())
        let blue = Int((max(0, min(1, components[2])) * 255).rounded())
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}
