import Foundation

public enum CalendarParticipantStatus: String, Equatable, Sendable {
    case unknown
    case pending
    case accepted
    case declined
    case tentative
    case delegated
    case completed
    case inProcess
}

public enum CalendarEventAvailability: String, Equatable, Sendable {
    case notSupported
    case busy
    case free
    case tentative
    case unavailable
}

public struct CalendarEventCandidate: Equatable, Sendable {
    public let calendarIdentifier: String
    public let title: String?
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let availability: CalendarEventAvailability
    public let otherAttendeeCount: Int
    public let currentUserStatus: CalendarParticipantStatus?

    public init(
        calendarIdentifier: String,
        title: String? = nil,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        availability: CalendarEventAvailability = .busy,
        otherAttendeeCount: Int = 0,
        currentUserStatus: CalendarParticipantStatus? = nil
    ) {
        self.calendarIdentifier = calendarIdentifier
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.availability = availability
        self.otherAttendeeCount = max(0, otherAttendeeCount)
        self.currentUserStatus = currentUserStatus
    }
}

public struct CalendarFilterPreferences: Equatable, Sendable {
    public let excludedCalendarIdentifiers: Set<String>
    public let onlyWithAttendees: Bool
    public let ignoreTentativeInvites: Bool

    public init(
        excludedCalendarIdentifiers: Set<String> = [],
        onlyWithAttendees: Bool = false,
        ignoreTentativeInvites: Bool = false
    ) {
        self.excludedCalendarIdentifiers = excludedCalendarIdentifiers
        self.onlyWithAttendees = onlyWithAttendees
        self.ignoreTentativeInvites = ignoreTentativeInvites
    }

    public init(settings: AppSettings) {
        self.excludedCalendarIdentifiers = Set(settings.excludedCalendarIdentifiers)
        self.onlyWithAttendees = settings.calendarPauseOnlyWithAttendees
        self.ignoreTentativeInvites = settings.calendarPauseIgnoreTentativeInvites
    }
}

/// Pure-Foundation calendar event filter for Smart Pause.
public enum CalendarEventFilter {
    public static func shouldPause(
        for event: CalendarEventCandidate,
        at now: Date,
        preferences: CalendarFilterPreferences
    ) -> Bool {
        if preferences.excludedCalendarIdentifiers.contains(event.calendarIdentifier) {
            return false
        }
        if event.isAllDay {
            return false
        }
        if event.availability == .free {
            return false
        }
        if event.startDate > now || event.endDate <= now {
            return false
        }
        if event.currentUserStatus == .declined {
            return false
        }
        if preferences.onlyWithAttendees && event.otherAttendeeCount == 0 {
            return false
        }
        if preferences.ignoreTentativeInvites {
            if event.availability == .tentative || event.currentUserStatus == .tentative || event.currentUserStatus == .pending {
                return false
            }
        }
        return true
    }

    public static func firstMatchingEvent(
        from events: [CalendarEventCandidate],
        at now: Date,
        preferences: CalendarFilterPreferences
    ) -> CalendarEventCandidate? {
        events.first { shouldPause(for: $0, at: now, preferences: preferences) }
    }
}
