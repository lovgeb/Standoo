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
            DaySchedule(weekday: 4, isEnabled: true, startHour: 22, startMinute: 0, endHour: 4, endMinute: 0),  // Wednesday night
            DaySchedule(weekday: 5, isEnabled: true, startHour: 9, startMinute: 0, endHour: 17, endMinute: 0)  // Thursday day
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

    func testNextOfficeHoursStartAcrossDaytimeOvernightAndWeekWrap() {
        let schedules = [
            DaySchedule(weekday: 2, isEnabled: true, startHour: 9, startMinute: 0, endHour: 18, endMinute: 0),  // Mon
            DaySchedule(weekday: 4, isEnabled: true, startHour: 22, startMinute: 0, endHour: 4, endMinute: 0),  // Wed overnight
            DaySchedule(weekday: 5, isEnabled: true, startHour: 9, startMinute: 30, endHour: 17, endMinute: 0)  // Thu
        ]
        let config = OfficeHoursConfig(isEnabled: true, schedules: schedules)

        // Wed 2026-12-30 at 18:00 -> Wed 22:00 (same day)
        let wed18 = date(year: 2026, month: 12, day: 30, hour: 18, minute: 0)
        XCTAssertEqual(
            OfficeHoursEvaluator.nextOfficeHoursStart(after: wed18, config: config, calendar: calendar),
            date(year: 2026, month: 12, day: 30, hour: 22, minute: 0)
        )

        // Thu 2026-12-31 at 06:00 -> Thu 09:30 (same day after overnight tail)
        let thu06 = date(year: 2026, month: 12, day: 31, hour: 6, minute: 0)
        XCTAssertEqual(
            OfficeHoursEvaluator.nextOfficeHoursStart(after: thu06, config: config, calendar: calendar),
            date(year: 2026, month: 12, day: 31, hour: 9, minute: 30)
        )

        // Thu 2026-12-31 at 19:00 -> skips Fri/Sat/Sun to Mon 2027-01-04 09:00
        let thu19 = date(year: 2026, month: 12, day: 31, hour: 19, minute: 0)
        XCTAssertEqual(
            OfficeHoursEvaluator.nextOfficeHoursStart(after: thu19, config: config, calendar: calendar),
            date(year: 2027, month: 1, day: 4, hour: 9, minute: 0)
        )

        // Disabled config returns nil
        let disabledConfig = OfficeHoursConfig(isEnabled: false, schedules: schedules)
        XCTAssertNil(OfficeHoursEvaluator.nextOfficeHoursStart(after: thu19, config: disabledConfig, calendar: calendar))

        // All days disabled returns nil
        let noDaysConfig = OfficeHoursConfig(
            isEnabled: true,
            schedules: [DaySchedule(weekday: 2, isEnabled: false, startHour: 9, startMinute: 0, endHour: 17, endMinute: 0)]
        )
        XCTAssertNil(OfficeHoursEvaluator.nextOfficeHoursStart(after: thu19, config: noDaysConfig, calendar: calendar))
    }

    func testPlannedBreakDefersDuringMeetingAndCreditsIdleTime() {
        let lunch = PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 600, weekdays: [4], isEnabled: true)
        let scheduler = PlannedBreakScheduler(suppressionWindowSeconds: 180)
        let noon28 = date(year: 2026, month: 12, day: 30, hour: 12, minute: 28)  // Wed = weekday 4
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

    func testClosedLidSleepOverPlannedBreakAutoCompletesQuietly() {
        let lunch = PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 1800, weekdays: [4], isEnabled: true)
        var settings = AppSettings.default
        settings.plannedBreaks = [lunch]

        let t1225 = date(year: 2026, month: 12, day: 30, hour: 12, minute: 25)
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: t1225)
        // Work 1 tick at 12:25
        _ = engine.tick(now: t1225.addingTimeInterval(1), snapshot: ActivitySnapshot())

        // Lid closed from 12:25 to 13:05 (40 min gap overlapping full 30 min lunch 12:30-13:00)
        let t1305 = date(year: 2026, month: 12, day: 30, hour: 13, minute: 5)
        let effects = engine.tick(now: t1305, snapshot: ActivitySnapshot())

        XCTAssertFalse(engine.isOnBreak)
        XCTAssertFalse(
            effects.contains(where: {
                if case .startBreakOverlay = $0 { return true }
                return false
            }))
        XCTAssertEqual(engine.lastNaturalBreakDecision?.action, .restartedSession)
        XCTAssertEqual(engine.elapsedWorkSeconds, 0)
    }

    func testPartialSleepOverlapCreditsOnlyWindowAfterTarget() {
        let lunch = PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 1800, weekdays: [4], isEnabled: true)
        var settings = AppSettings.default
        settings.plannedBreaks = [lunch]

        let t1200 = date(year: 2026, month: 12, day: 30, hour: 12, minute: 0)
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: t1200)

        // Sleep from 12:00 to 12:40 -> only 10 minutes (600s) overlaps [12:30, 12:40], leaving 1200s remaining
        let t1240 = date(year: 2026, month: 12, day: 30, hour: 12, minute: 40)
        _ = engine.tick(now: t1240, snapshot: ActivitySnapshot())

        if case .onBreak(let session) = engine.state {
            XCTAssertEqual(session.totalDuration, 1200)
            XCTAssertEqual(session.remainingSeconds, 1200)
        } else {
            XCTFail("Expected planned break to start with remaining 1200s, got \(engine.state)")
        }
    }

    func testDeferredPlannedBreakWaitsForSmartPauseCooldown() {
        let lunch = PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 600, weekdays: [4], isEnabled: true)
        var settings = AppSettings.default
        settings.plannedBreaks = [lunch]
        settings.pauseDuringMeetings = true
        settings.smartPauseCooldownSeconds = 60

        let t1231 = date(year: 2026, month: 12, day: 30, hour: 12, minute: 31)
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: t1231)

        // Meeting active at 12:31 -> Lunch deferred with .meeting reason
        _ = engine.tick(now: t1231.addingTimeInterval(1), snapshot: ActivitySnapshot(isCameraActive: true))
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertEqual(engine.plannedBreakScheduler.currentDeferredBreak?.reasons, [.meeting])

        // Meeting ends at 12:31:02 -> enters 60s cooldown, Lunch must STAY deferred with cooldownRemaining
        _ = engine.tick(now: t1231.addingTimeInterval(2), snapshot: ActivitySnapshot())
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertTrue(engine.plannedBreakScheduler.currentDeferredBreak?.reasons.isEmpty == true)
        XCTAssertGreaterThan(engine.plannedBreakScheduler.currentDeferredBreak?.cooldownRemaining ?? 0, 0)

        // Advance through remaining cooldown -> Lunch starts once cooldown expires
        var t = t1231.addingTimeInterval(2)
        for _ in 0..<60 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot())
        }
        XCTAssertTrue(engine.isOnBreak)
    }

    func testPlannedBreakDefersDuringPassiveVideoAndCreditsHardAway() {
        let lunch = PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 300, weekdays: [4], isEnabled: true)
        var settings = AppSettings.default
        settings.plannedBreaks = [lunch]
        settings.pauseDuringVideo = true
        settings.smartPauseCooldownSeconds = 10

        let t1230 = date(year: 2026, month: 12, day: 30, hour: 12, minute: 30)
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: t1230)

        // Watch passive video across the entire 300s planned break with idleSeconds >= 60 -> MUST defer, not auto-complete
        var t = t1230
        for sec in 1...310 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(
                now: t,
                snapshot: ActivitySnapshot(
                    idleSeconds: TimeInterval(60 + sec),
                    frontmostAppBundleID: "org.videolan.vlc",
                    isVideoPlayingForeground: true
                )
            )
        }
        XCTAssertFalse(engine.isOnBreak)
        XCTAssertEqual(engine.plannedBreakScheduler.currentDeferredBreak?.plannedBreak.id, lunch.id)

        // Video ends -> cooldown clears -> deferred planned break starts
        for _ in 0..<12 {
            t = t.addingTimeInterval(1)
            _ = engine.tick(now: t, snapshot: ActivitySnapshot(idleSeconds: 0))
        }
        XCTAssertTrue(engine.isOnBreak)
    }

    func testDayScheduleIsAllDayVsOvernightVsDaytime() {
        let allDay = DaySchedule(weekday: 2, isEnabled: true, startHour: 9, startMinute: 0, endHour: 9, endMinute: 0)
        XCTAssertTrue(allDay.isAllDay)
        XCTAssertFalse(allDay.isOvernight)

        let overnight = DaySchedule(weekday: 2, isEnabled: true, startHour: 22, startMinute: 0, endHour: 4, endMinute: 0)
        XCTAssertFalse(overnight.isAllDay)
        XCTAssertTrue(overnight.isOvernight)

        let daytime = DaySchedule(weekday: 2, isEnabled: true, startHour: 9, startMinute: 0, endHour: 17, endMinute: 0)
        XCTAssertFalse(daytime.isAllDay)
        XCTAssertFalse(daytime.isOvernight)
    }

    // MARK: - Daily Calendar Context, Office Hours & Planned Break Caching Tests

    func testCalendarDayContextHandlesMidnightRolloverDSTAndTimeZoneChanges() {
        var laCalendar = Calendar(identifier: .gregorian)
        let laTimeZone = TimeZone(identifier: "America/Los_Angeles")!
        laCalendar.timeZone = laTimeZone

        // Spring-forward DST day in Los Angeles: 2026-03-08 (23-hour day).
        var springComps = DateComponents(year: 2026, month: 3, day: 8, hour: 1, minute: 30)
        springComps.timeZone = laTimeZone
        let springDate = laCalendar.date(from: springComps)!
        let springCtx = CalendarDayContext(date: springDate, calendar: laCalendar)
        XCTAssertEqual(springCtx.dateKey, "2026-03-08")
        XCTAssertEqual(springCtx.nextDayStart.timeIntervalSince(springCtx.startOfDay), 23 * 3600, accuracy: 1.0)
        XCTAssertTrue(springCtx.contains(springCtx.nextDayStart.addingTimeInterval(-1), calendar: laCalendar))
        XCTAssertFalse(springCtx.contains(springCtx.nextDayStart, calendar: laCalendar))
        XCTAssertFalse(springCtx.contains(springCtx.startOfDay.addingTimeInterval(-1), calendar: laCalendar))

        // Fall-back DST day in Los Angeles: 2026-11-01 (25-hour day).
        var fallComps = DateComponents(year: 2026, month: 11, day: 1, hour: 1, minute: 30)
        fallComps.timeZone = laTimeZone
        let fallDate = laCalendar.date(from: fallComps)!
        let fallCtx = CalendarDayContext(date: fallDate, calendar: laCalendar)
        XCTAssertEqual(fallCtx.dateKey, "2026-11-01")
        XCTAssertEqual(fallCtx.nextDayStart.timeIntervalSince(fallCtx.startOfDay), 25 * 3600, accuracy: 1.0)

        // Changing calendar time zone invalidates the context.
        var nyCalendar = laCalendar
        nyCalendar.timeZone = TimeZone(identifier: "America/New_York")!
        XCTAssertFalse(springCtx.contains(springDate, calendar: nyCalendar))
    }

    func testOfficeHoursMinuteCacheEvaluatesOncePerMinuteAndInvalidatesOnConfigOrTimeZoneChange() {
        var cache = OfficeHoursMinuteCache()
        let config = OfficeHoursConfig(
            isEnabled: true,
            schedules: [
                DaySchedule(weekday: 4, isEnabled: true, startHour: 9, startMinute: 0, endHour: 17, endMinute: 0)
            ]
        )
        let t0 = date(year: 2026, month: 12, day: 30, hour: 10, minute: 0)  // Wed

        // 60 ticks within 10:00:00..10:00:59 evaluate only once.
        for sec in 0..<60 {
            let result = cache.isWithinOfficeHours(
                at: t0.addingTimeInterval(TimeInterval(sec)),
                config: config,
                calendar: calendar
            )
            XCTAssertTrue(result)
        }
        XCTAssertEqual(cache.evaluationCount, 1)

        // Crossing into 10:01 evaluates a second time.
        XCTAssertTrue(cache.isWithinOfficeHours(at: t0.addingTimeInterval(60), config: config, calendar: calendar))
        XCTAssertEqual(cache.evaluationCount, 2)

        // Modifying config invalidates immediately within the same minute.
        let updatedConfig = OfficeHoursConfig(
            isEnabled: true,
            schedules: [
                DaySchedule(weekday: 4, isEnabled: true, startHour: 11, startMinute: 0, endHour: 17, endMinute: 0)
            ]
        )
        XCTAssertFalse(cache.isWithinOfficeHours(at: t0.addingTimeInterval(61), config: updatedConfig, calendar: calendar))
        XCTAssertEqual(cache.evaluationCount, 3)

        // Changing time zone invalidates immediately within the same minute.
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        if utcCalendar.timeZone == calendar.timeZone {
            utcCalendar.timeZone = TimeZone(secondsFromGMT: 3600)!
        }
        _ = cache.isWithinOfficeHours(at: t0.addingTimeInterval(62), config: updatedConfig, calendar: utcCalendar)
        XCTAssertEqual(cache.evaluationCount, 4)
    }

    func testPlannedBreakSchedulerCachesTargetsAcrossTicksAndInvalidatesOnEditRolloverAndTimeZone() {
        let lunch = PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 600, weekdays: [4, 5], isEnabled: true)
        let walk = PlannedBreak(name: "Walk", icon: "figure.walk", hour: 15, minute: 0, durationSeconds: 300, weekdays: [4, 5], isEnabled: true)
        let scheduler = PlannedBreakScheduler(suppressionWindowSeconds: 180)
        let t0 = date(year: 2026, month: 12, day: 30, hour: 10, minute: 0)  // Wed = 4

        // 120 1 Hz ticks calling all three scheduler APIs rebuilds targets only ONCE.
        for sec in 0..<120 {
            let now = t0.addingTimeInterval(TimeInterval(sec))
            _ = scheduler.evaluateTick(
                now: now,
                elapsedSeconds: 1,
                isUserAwayOrLocked: false,
                smartPauseReasons: [],
                plannedBreaks: [lunch, walk],
                calendar: calendar
            )
            _ = scheduler.shouldSuppressIntervalBreak(now: now, plannedBreaks: [lunch, walk], calendar: calendar)
            let upcoming = scheduler.nextUpcomingPlannedBreak(after: now, plannedBreaks: [lunch, walk], calendar: calendar)
            XCTAssertEqual(upcoming?.item.id, lunch.id)
        }
        XCTAssertEqual(scheduler.targetDateRebuildCount, 1)

        // Editing plannedBreaks invalidates cache immediately.
        var editedLunch = lunch
        editedLunch.minute = 45
        let updatedUpcoming = scheduler.nextUpcomingPlannedBreak(
            after: t0.addingTimeInterval(121),
            plannedBreaks: [editedLunch, walk],
            calendar: calendar
        )
        XCTAssertEqual(scheduler.targetDateRebuildCount, 2)
        XCTAssertEqual(updatedUpcoming?.date, date(year: 2026, month: 12, day: 30, hour: 12, minute: 45))

        // Midnight rollover to Thu 2026-12-31 rebuilds targets once.
        let nextDay = date(year: 2026, month: 12, day: 31, hour: 9, minute: 0)
        let nextDayUpcoming = scheduler.nextUpcomingPlannedBreak(
            after: nextDay,
            plannedBreaks: [editedLunch, walk],
            calendar: calendar
        )
        XCTAssertEqual(scheduler.targetDateRebuildCount, 3)
        XCTAssertEqual(nextDayUpcoming?.date, date(year: 2026, month: 12, day: 31, hour: 12, minute: 45))

        // Time zone change rebuilds targets.
        var shiftedCalendar = Calendar(identifier: .gregorian)
        shiftedCalendar.timeZone = TimeZone(secondsFromGMT: calendar.timeZone.secondsFromGMT() == 0 ? 7200 : 0)!
        _ = scheduler.nextUpcomingPlannedBreak(
            after: nextDay,
            plannedBreaks: [editedLunch, walk],
            calendar: shiftedCalendar
        )
        XCTAssertEqual(scheduler.targetDateRebuildCount, 4)
    }

    func testEngineTickCachesDailyCalendarContextAndOfficeHoursOver600Ticks() {
        var settings = AppSettings.default
        settings.officeHours = OfficeHoursConfig(
            isEnabled: true,
            schedules: [
                DaySchedule(weekday: 4, isEnabled: true, startHour: 9, startMinute: 0, endHour: 18, endMinute: 0)
            ]
        )
        settings.plannedBreaks = [
            PlannedBreak(name: "Lunch", icon: "fork.knife", hour: 12, minute: 30, durationSeconds: 600, weekdays: [4], isEnabled: true),
            PlannedBreak(name: "Walk", icon: "figure.walk", hour: 15, minute: 0, durationSeconds: 300, weekdays: [4], isEnabled: true)
        ]

        let start = date(year: 2026, month: 12, day: 30, hour: 10, minute: 0)
        let engine = BreakSchedulerEngine(settings: settings, calendar: calendar, now: start)

        var now = start
        for _ in 0..<600 {
            now = now.addingTimeInterval(1)
            _ = engine.tick(now: now, snapshot: ActivitySnapshot())
            _ = engine.nextUpcomingPlannedBreak(after: now)
        }

        // 600 ticks (10 minutes) on the same day:
        // - 0 day context rebuilds (initialized for the day)
        // - 1 planned-break target build
        // - at most 11 office-hours evaluations (1 per minute boundary)
        // - 0 smart-pause exclusion set builds (no mic/camera/recorder active)
        XCTAssertEqual(engine.dayContextRebuildCount, 0)
        XCTAssertEqual(engine.plannedBreakScheduler.targetDateRebuildCount, 1)
        XCTAssertLessThanOrEqual(engine.officeHoursEvaluationCount, 11)
        XCTAssertEqual(engine.smartPauseEvaluator.exclusionSetRebuildCount, 0)
    }
}
