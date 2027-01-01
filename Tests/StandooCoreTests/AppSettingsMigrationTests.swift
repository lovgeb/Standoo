import XCTest
@testable import StandooCore

final class AppSettingsMigrationTests: XCTestCase {
    func testLegacySettingsJSONWithoutPauseAnimationsDecodesWithFalseDefaultAndPreservesFields() throws {
        var original = AppSettings.default
        original.workIntervalMinutes = 35
        original.shortBreakSeconds = 40
        original.longBreakEnabled = true
        original.longBreakSeconds = 420
        original.skipDifficulty = .hardcore
        original.soundVolume = 0.75
        original.hasCompletedOnboarding = true
        original.pauseAnimations = true

        let encodedData = try JSONEncoder().encode(original)
        guard var jsonObject = try JSONSerialization.jsonObject(with: encodedData) as? [String: Any] else {
            XCTFail("Expected encoded AppSettings to be a JSON object")
            return
        }

        // Simulate a legacy settings.json written before pauseAnimations existed
        jsonObject.removeValue(forKey: "pauseAnimations")
        let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)

        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyData)

        XCTAssertFalse(decoded.pauseAnimations)
        XCTAssertEqual(decoded.workIntervalMinutes, 35)
        XCTAssertEqual(decoded.shortBreakSeconds, 40)
        XCTAssertTrue(decoded.longBreakEnabled)
        XCTAssertEqual(decoded.longBreakSeconds, 420)
        XCTAssertEqual(decoded.skipDifficulty, .hardcore)
        XCTAssertEqual(decoded.soundVolume, 0.75, accuracy: 0.0001)
        XCTAssertTrue(decoded.hasCompletedOnboarding)
    }

    func testPauseAnimationsRoundTripsWhenEnabled() throws {
        var settings = AppSettings.default
        settings.pauseAnimations = true

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)

        XCTAssertTrue(decoded.pauseAnimations)
    }

    func testLegacySettingsJSONWithLaunchAtLoginDecodesCleanlyAndPreservesFields() throws {
        var original = AppSettings.default
        original.workIntervalMinutes = 25
        original.shortBreakSeconds = 30
        original.longBreakEnabled = true
        original.longBreakSeconds = 360
        original.skipDifficulty = .hardcore
        original.soundVolume = 0.8
        original.hasCompletedOnboarding = true

        let encodedData = try JSONEncoder().encode(original)
        guard var jsonObject = try JSONSerialization.jsonObject(with: encodedData) as? [String: Any] else {
            XCTFail("Expected encoded AppSettings to be a JSON object")
            return
        }

        // Simulate a legacy settings.json written when launchAtLogin was persisted
        jsonObject["launchAtLogin"] = true
        let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)

        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyData)

        XCTAssertEqual(decoded.workIntervalMinutes, 25)
        XCTAssertEqual(decoded.shortBreakSeconds, 30)
        XCTAssertTrue(decoded.longBreakEnabled)
        XCTAssertEqual(decoded.longBreakSeconds, 360)
        XCTAssertEqual(decoded.skipDifficulty, .hardcore)
        XCTAssertEqual(decoded.soundVolume, 0.8, accuracy: 0.0001)
        XCTAssertTrue(decoded.hasCompletedOnboarding)
    }
}
