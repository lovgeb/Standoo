import XCTest
@testable import StandooCore

final class OfficeHoursAndPlannedBreaksTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)

    private func date(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var c = DateComponents()
        c.year = year
        c.month = month
        c.day = day
        c.hour = hour
        c.minute = minute
        return calendar.date(from: c)!
    }

    func testDaytimeAndOvernightOfficeHours() {
        let schedules = [
            DaySchedule(weekday: 4, isEnabled: true, startHour: 22, startMinute: 0, endHour: 4, endMinute: 0), // Wednesday night
            DaySchedule(weekday: 5, isEnabled: true, startHour: 9, startMinute: 0, endHour: 17, endMinute: 0)   // Thursday day
        ]
        let config = OfficeHoursConfig(isEnabled: true, schedules: schedules)

        // Wed 2026-12-30 at 23:00 -> in shift
        XCTAssertTrue(
            OfficeHoursEvaluator.isWithinOfficeHours(
                at: date(year: 2026, month: 12, day: 30, hour: 23, minute: 0),
                config: config,
                calendar: calendar
            )
        )
        // Thu 2026-12-31 at 02:30 -> in Wed's overnight tail
        XCTAssertTrue(
            OfficeHoursEvaluator.isWithinOfficeHours(
                at: date(year: 2026, month: 12, day: 31, hour: 2, minute: 30),
                config: config,
                calendar: calendar
            )
        )
        // Thu 2026-12-31 at 06:00 -> outside
        XCTAssertFalse(
            OfficeHoursEvaluator.isWithinOfficeHours(
                at: date(year: 2026, month: 12, day: 31, hour: 6, minute: 0),
                config: config,
                calendar: calendar
            )
        )
        // Thu 2026-12-31 at 10:00 -> inside Thu daytime
        XCTAssertTrue(
            OfficeHoursEvaluator.isWithinOfficeHours(
                at: date(year: 2026, month: 12, day: 31, hour: 10, minute: 0),
                config: config,
                calendar: calendar
            )
        )
    }

    func testPlannedBreakDefersDuringMeetingAndCreditsIdleTime() {
        let lunch = PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 600, weekdays: [4], isEnabled: true)
        let scheduler = PlannedBreakScheduler(suppressionWindowSeconds: 180)
        let noon28 = date(year: 2026, month: 12, day: 30, hour: 12, minute: 28) // Wed = weekday 4
        XCTAssertTrue(scheduler.shouldSuppressIntervalBreak(now: noon28, plannedBreaks: [lunch], calendar: calendar))

        let noon31 = date(year: 2026, month: 12, day: 30, hour: 12, minute: 31)
        let deferred = scheduler.evaluateTick(
            now: noon31,
            elapsedSeconds: 1,
            isUserAwayOrLocked: false,
            smartPauseReasons: [.meeting],
            plannedBreaks: [lunch],
            calendar: calendar
        )
        if case .deferred(let info) = deferred {
            XCTAssertEqual(info.plannedBreak.name, "Lunch")
        } else {
            XCTFail("Expected deferred planned break during meeting")
        }

        // Credit full 600s idle -> auto-completes quietly!
        let autoDone = scheduler.evaluateTick(
            now: noon31.addingTimeInterval(600),
            elapsedSeconds: 600,
            isUserAwayOrLocked: true,
            smartPauseReasons: [],
            plannedBreaks: [lunch],
            calendar: calendar
        )
        XCTAssertEqual(autoDone, .autoCompleted(lunch))
    }
}
