import XCTest

@testable import StandooCore

final class ScreenScoreCalculatorTests: XCTestCase {
    func testPerfectDayScores100() {
        let stats = DailyStats(
            dateKey: "2026-12-30",
            totalActiveSeconds: 3600,
            completedBreaks: 3,
            skippedBreaks: 0,
            advanceSkipsUsed: 0,
            postponesUsed: 1,
            completedSessionLengths: [1200, 1180, 1200],
            currentSessionSeconds: 600
        )
        let breakdown = ScreenScoreCalculator.calculate(stats: stats, targetIntervalMinutes: 20)
        XCTAssertEqual(breakdown.totalScore, 100)
        XCTAssertEqual(breakdown.sessionDisciplineScore, 60)
        XCTAssertEqual(breakdown.breakAdherenceScore, 40)
        XCTAssertEqual(breakdown.gradeLabel, "Excellent")
    }

    func testAdvanceSkipDeductsExactlyFourPoints() {
        let stats = DailyStats(
            dateKey: "2026-12-30",
            advanceSkipsUsed: 2,
            completedSessionLengths: [1200]
        )
        let breakdown = ScreenScoreCalculator.calculate(stats: stats, targetIntervalMinutes: 20)
        XCTAssertEqual(breakdown.breakAdherenceScore, 32)
        XCTAssertEqual(breakdown.totalScore, 92)
    }

    func testLongOvertimeSessionsReduceDisciplineAndClampZero() {
        let stats = DailyStats(
            dateKey: "2026-12-30",
            skippedBreaks: 10,
            advanceSkipsUsed: 5,
            postponesUsed: 10,
            completedSessionLengths: [7200, 6000],
            currentSessionSeconds: 5000
        )
        let breakdown = ScreenScoreCalculator.calculate(stats: stats, targetIntervalMinutes: 20)
        XCTAssertLessThan(breakdown.sessionDisciplineScore, 30)
        XCTAssertEqual(breakdown.breakAdherenceScore, 0)
        XCTAssertGreaterThanOrEqual(breakdown.totalScore, 0)
        XCTAssertEqual(breakdown.longestSessionSeconds, 7200)
    }

    func testZeroActivityDayIsUnscoredWithNoDataGrade() {
        let empty = DailyStats(dateKey: "2026-12-30")
        let breakdown = ScreenScoreCalculator.calculate(stats: empty, targetIntervalMinutes: 20)
        XCTAssertFalse(breakdown.hasActivity)
        XCTAssertEqual(breakdown.gradeLabel, "No Data")
        XCTAssertEqual(breakdown.totalScore, 0)
        XCTAssertEqual(breakdown.sessionDisciplineScore, 0)
        XCTAssertEqual(breakdown.breakAdherenceScore, 0)
    }
}
