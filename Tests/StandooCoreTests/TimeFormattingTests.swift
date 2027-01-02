import XCTest

@testable import StandooCore

final class TimeFormattingTests: XCTestCase {
    func testFormatCountHandlesSingularPluralAndZero() {
        XCTAssertEqual(TimeFormatting.formatCount(0, singular: "break"), "0 breaks")
        XCTAssertEqual(TimeFormatting.formatCount(1, singular: "break"), "1 break")
        XCTAssertEqual(TimeFormatting.formatCount(5, singular: "break"), "5 breaks")
        XCTAssertEqual(TimeFormatting.formatCount(1, singular: "rule"), "1 rule")
        XCTAssertEqual(TimeFormatting.formatCount(2, singular: "rule"), "2 rules")
        XCTAssertEqual(TimeFormatting.formatCount(1, singular: "prompt"), "1 prompt")
        XCTAssertEqual(TimeFormatting.formatCount(3, singular: "prompt"), "3 prompts")
        XCTAssertEqual(TimeFormatting.formatCount(2, singular: "entry", plural: "entries"), "2 entries")
    }

    func testFormatMinutesAndSecondsUseStandardSettingsUnits() {
        XCTAssertEqual(TimeFormatting.formatMinutes(0), "0 min")
        XCTAssertEqual(TimeFormatting.formatMinutes(1), "1 min")
        XCTAssertEqual(TimeFormatting.formatMinutes(20), "20 min")
        XCTAssertEqual(TimeFormatting.formatSeconds(0), "0 sec")
        XCTAssertEqual(TimeFormatting.formatSeconds(1), "1 sec")
        XCTAssertEqual(TimeFormatting.formatSeconds(45), "45 sec")
    }

    func testFormatSettingsDurationFormatsSecondsAndMinutes() {
        XCTAssertEqual(TimeFormatting.formatSettingsDuration(0), "0 sec")
        XCTAssertEqual(TimeFormatting.formatSettingsDuration(20), "20 sec")
        XCTAssertEqual(TimeFormatting.formatSettingsDuration(60), "1 min")
        XCTAssertEqual(TimeFormatting.formatSettingsDuration(300), "5 min")
        XCTAssertEqual(TimeFormatting.formatSettingsDuration(90), "1 min 30 sec")
        XCTAssertEqual(TimeFormatting.formatSettingsDuration(-10), "0 sec")
    }

    func testFormatHumanDurationFormatsSecondsMinutesAndHours() {
        XCTAssertEqual(TimeFormatting.formatHumanDuration(0), "0 seconds")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(-5), "0 seconds")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(1), "1 second")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(45), "45 seconds")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(60), "1 minute")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(90), "1 minute 30 seconds")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(300), "5 minutes")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(3600), "1 hour")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(5400), "1 hour 30 minutes")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(7200), "2 hours")
        XCTAssertEqual(TimeFormatting.formatHumanDuration(3661), "1 hour 1 minute 1 second")
    }
}
