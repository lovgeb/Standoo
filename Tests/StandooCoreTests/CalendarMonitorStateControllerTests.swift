import Foundation
import XCTest

@testable import StandooCore

final class CalendarMonitorStateControllerTests: XCTestCase {
    func testNonBlockingReadsWhileSimulatedQueryBlocks() {
        let controller = CalendarMonitorStateController(refreshInterval: 30.0)
        let t0 = Date(timeIntervalSince1970: 10_000)

        let initial = controller.readAndEvaluateRefresh(now: t0)
        XCTAssertFalse(initial.cachedIsInMeeting)
        XCTAssertTrue(initial.shouldStartRefresh)
        XCTAssertTrue(controller.isRefreshInFlight)

        let queryStarted = DispatchSemaphore(value: 0)
        let unblockQuery = DispatchSemaphore(value: 0)
        let queryFinished = expectation(description: "Background calendar query finishes")

        DispatchQueue.global(qos: .utility).async {
            queryStarted.signal()
            _ = unblockQuery.wait(timeout: .now() + 5.0)
            controller.completeRefresh(
                isInMeeting: true,
                hasAccess: true,
                now: t0,
                generation: initial.generation
            )
            queryFinished.fulfill()
        }

        XCTAssertEqual(queryStarted.wait(timeout: .now() + 2.0), .success)

        // Repeated reads while the background query is blocked must remain O(1) and non-blocking.
        let start = Date()
        for offset in 1...100 {
            let decision = controller.readAndEvaluateRefresh(now: t0.addingTimeInterval(Double(offset)))
            XCTAssertFalse(decision.cachedIsInMeeting)
            XCTAssertFalse(decision.shouldStartRefresh)
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 0.25, "Cached reads should never block on an in-flight query")

        unblockQuery.signal()
        wait(for: [queryFinished], timeout: 2.0)

        XCTAssertTrue(controller.currentIsInMeeting)
        XCTAssertFalse(controller.isRefreshInFlight)
        XCTAssertEqual(controller.lastRefreshDate, t0)
    }

    func testThirtySecondRefreshThrottling() {
        let controller = CalendarMonitorStateController(refreshInterval: 30.0)
        let t0 = Date(timeIntervalSince1970: 20_000)

        let first = controller.readAndEvaluateRefresh(now: t0)
        XCTAssertTrue(first.shouldStartRefresh)
        XCTAssertFalse(first.cachedIsInMeeting)
        controller.completeRefresh(isInMeeting: true, hasAccess: true, now: t0, generation: first.generation)

        // Within 30 seconds: cached value is served without scheduling a refresh.
        let at1s = controller.readAndEvaluateRefresh(now: t0.addingTimeInterval(1.0))
        XCTAssertTrue(at1s.cachedIsInMeeting)
        XCTAssertFalse(at1s.shouldStartRefresh)

        let at29s = controller.readAndEvaluateRefresh(now: t0.addingTimeInterval(29.9))
        XCTAssertTrue(at29s.cachedIsInMeeting)
        XCTAssertFalse(at29s.shouldStartRefresh)

        // At 30 seconds: refresh is triggered while returning the previous cached value.
        let at30s = controller.readAndEvaluateRefresh(now: t0.addingTimeInterval(30.0))
        XCTAssertTrue(at30s.cachedIsInMeeting)
        XCTAssertTrue(at30s.shouldStartRefresh)
        XCTAssertTrue(controller.isRefreshInFlight)

        controller.completeRefresh(isInMeeting: false, hasAccess: true, now: t0.addingTimeInterval(30.0), generation: at30s.generation)
        XCTAssertFalse(controller.currentIsInMeeting)
        XCTAssertEqual(controller.lastRefreshDate, t0.addingTimeInterval(30.0))
    }

    func testInFlightDeduplication() {
        let controller = CalendarMonitorStateController(refreshInterval: 30.0)
        let t0 = Date(timeIntervalSince1970: 30_000)

        let first = controller.readAndEvaluateRefresh(now: t0)
        XCTAssertTrue(first.shouldStartRefresh)

        // Subsequent ticks while in flight must not schedule duplicate queries, even past 30s.
        let second = controller.readAndEvaluateRefresh(now: t0.addingTimeInterval(1.0))
        XCTAssertFalse(second.shouldStartRefresh)

        let third = controller.readAndEvaluateRefresh(now: t0.addingTimeInterval(60.0))
        XCTAssertFalse(third.shouldStartRefresh)

        controller.completeRefresh(isInMeeting: true, hasAccess: true, now: t0, generation: first.generation)
        XCTAssertFalse(controller.isRefreshInFlight)
        XCTAssertTrue(controller.currentIsInMeeting)
    }

    func testCacheInvalidationResetsLastQueryDateAndPreservesCachedValue() {
        let controller = CalendarMonitorStateController(refreshInterval: 30.0)
        let t0 = Date(timeIntervalSince1970: 40_000)

        let first = controller.readAndEvaluateRefresh(now: t0)
        controller.completeRefresh(isInMeeting: true, hasAccess: true, now: t0, generation: first.generation)

        // Invalidate after 2 seconds (well within the 30s throttle window).
        controller.invalidate()
        XCTAssertEqual(controller.lastRefreshDate, .distantPast)
        XCTAssertTrue(controller.currentIsInMeeting)

        let afterInvalidate = controller.readAndEvaluateRefresh(now: t0.addingTimeInterval(2.0))
        XCTAssertTrue(afterInvalidate.cachedIsInMeeting)
        XCTAssertTrue(afterInvalidate.shouldStartRefresh)
        XCTAssertNotEqual(afterInvalidate.generation, first.generation)

        controller.completeRefresh(
            isInMeeting: false,
            hasAccess: true,
            now: t0.addingTimeInterval(2.0),
            generation: afterInvalidate.generation
        )
        XCTAssertFalse(controller.currentIsInMeeting)
        XCTAssertEqual(controller.lastRefreshDate, t0.addingTimeInterval(2.0))
    }

    func testInvalidationDuringInFlightQueryDiscardsStaleResultAndRequestsFollowUp() {
        let controller = CalendarMonitorStateController(refreshInterval: 30.0)
        let t0 = Date(timeIntervalSince1970: 50_000)

        let first = controller.readAndEvaluateRefresh(now: t0)
        XCTAssertTrue(first.shouldStartRefresh)

        // Event store changes while the query is still running.
        controller.invalidate()

        // Stale completion must be ignored and signal that a follow-up refresh is needed.
        let needsFollowUp = controller.completeRefresh(
            isInMeeting: true,
            hasAccess: true,
            now: t0,
            generation: first.generation
        )
        XCTAssertTrue(needsFollowUp)
        XCTAssertFalse(controller.currentIsInMeeting)
        XCTAssertFalse(controller.isRefreshInFlight)
        XCTAssertEqual(controller.lastRefreshDate, .distantPast)

        // Follow-up refresh proceeds with the new generation and updates the cache.
        let followUp = controller.readAndEvaluateRefresh(now: t0.addingTimeInterval(1.0))
        XCTAssertTrue(followUp.shouldStartRefresh)
        let secondNeedsFollowUp = controller.completeRefresh(
            isInMeeting: true,
            hasAccess: true,
            now: t0.addingTimeInterval(1.0),
            generation: followUp.generation
        )
        XCTAssertFalse(secondNeedsFollowUp)
        XCTAssertTrue(controller.currentIsInMeeting)
        XCTAssertEqual(controller.lastRefreshDate, t0.addingTimeInterval(1.0))
    }

    func testPermissionRevocationClearsCachedIsInMeeting() {
        let controller = CalendarMonitorStateController(refreshInterval: 30.0)
        let t0 = Date(timeIntervalSince1970: 60_000)

        let first = controller.readAndEvaluateRefresh(now: t0)
        controller.completeRefresh(isInMeeting: true, hasAccess: true, now: t0, generation: first.generation)
        XCTAssertTrue(controller.currentIsInMeeting)

        // After 30 seconds, calendar permission has been revoked.
        let t1 = t0.addingTimeInterval(30.0)
        let second = controller.readAndEvaluateRefresh(now: t1)
        XCTAssertTrue(second.shouldStartRefresh)

        // Even if isInMeeting were true, hasAccess: false must clear cachedIsInMeeting to false.
        controller.completeRefresh(isInMeeting: true, hasAccess: false, now: t1, generation: second.generation)
        XCTAssertFalse(controller.currentIsInMeeting)
        XCTAssertEqual(controller.lastRefreshDate, t1)
    }

    func testDefaultSettingsKeepCalendarPauseDisabledUntilExplicitOptIn() {
        let defaults = AppSettings.default
        XCTAssertFalse(defaults.pauseDuringCalendarEvents)

        var optedIn = defaults
        optedIn.pauseDuringCalendarEvents = true
        XCTAssertTrue(optedIn.pauseDuringCalendarEvents)
    }
}
