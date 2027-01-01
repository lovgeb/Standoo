import Foundation

public struct CalendarRefreshDecision: Equatable {
    public let cachedIsInMeeting: Bool
    public let shouldStartRefresh: Bool
    public let generation: UInt64

    public init(cachedIsInMeeting: Bool, shouldStartRefresh: Bool, generation: UInt64) {
        self.cachedIsInMeeting = cachedIsInMeeting
        self.shouldStartRefresh = shouldStartRefresh
        self.generation = generation
    }
}

/// Pure-Foundation, lock-protected cache state controller for calendar event polling.
/// Serves O(1) non-blocking reads on the caller thread while gating background refreshes
/// to a configurable interval with in-flight deduplication and invalidation support.
public final class CalendarMonitorStateController {
    public let refreshInterval: TimeInterval

    private let lock = NSLock()
    private var cachedIsInMeeting: Bool = false
    private var lastQueryDate: Date = .distantPast
    private var isQueryInFlight: Bool = false
    private var generation: UInt64 = 0

    public init(refreshInterval: TimeInterval = 30.0) {
        self.refreshInterval = refreshInterval
    }

    public var currentIsInMeeting: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cachedIsInMeeting
    }

    public var isRefreshInFlight: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isQueryInFlight
    }

    public var lastRefreshDate: Date {
        lock.lock()
        defer { lock.unlock() }
        return lastQueryDate
    }

    /// Reads the cached meeting state in O(1) time and determines whether a new
    /// background refresh should be started for `now`.
    public func readAndEvaluateRefresh(now: Date = Date()) -> CalendarRefreshDecision {
        lock.lock()
        defer { lock.unlock() }

        let isStale = now.timeIntervalSince(lastQueryDate) >= refreshInterval
        let shouldStart = !isQueryInFlight && isStale
        if shouldStart {
            isQueryInFlight = true
        }
        return CalendarRefreshDecision(
            cachedIsInMeeting: cachedIsInMeeting,
            shouldStartRefresh: shouldStart,
            generation: generation
        )
    }

    /// Completes an in-flight refresh. Returns `true` if the cache was invalidated while
    /// this query was in flight and a follow-up refresh should be scheduled immediately.
    @discardableResult
    public func completeRefresh(
        isInMeeting: Bool,
        hasAccess: Bool,
        now: Date = Date(),
        generation queryGeneration: UInt64
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        isQueryInFlight = false
        guard queryGeneration == generation else {
            return true
        }

        cachedIsInMeeting = hasAccess ? isInMeeting : false
        lastQueryDate = now
        return false
    }

    /// Resets `lastQueryDate` and advances the generation token so the next refresh runs
    /// immediately and any in-flight stale query result is discarded.
    public func invalidate() {
        lock.lock()
        lastQueryDate = .distantPast
        generation &+= 1
        lock.unlock()
    }
}
