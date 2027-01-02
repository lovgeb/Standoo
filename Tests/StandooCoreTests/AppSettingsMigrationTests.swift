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

    func testWellnessSoundVolumeRoundTripsIndependentlyAndSeedsFromLegacySoundVolume() throws {
        var settings = AppSettings.default
        settings.soundVolume = 0.25
        settings.wellness.soundVolume = 0.85

        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertEqual(decoded.soundVolume, 0.25, accuracy: 0.0001)
        XCTAssertEqual(decoded.wellness.soundVolume, 0.85, accuracy: 0.0001)

        // Simulate legacy JSON where wellness.soundVolume did not exist yet
        var jsonObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        var wellnessDict = try XCTUnwrap(jsonObject["wellness"] as? [String: Any])
        wellnessDict.removeValue(forKey: "soundVolume")
        jsonObject["wellness"] = wellnessDict
        jsonObject["soundVolume"] = 0.42

        let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)
        let legacyDecoded = try JSONDecoder().decode(AppSettings.self, from: legacyData)
        XCTAssertEqual(legacyDecoded.soundVolume, 0.42, accuracy: 0.0001)
        XCTAssertEqual(legacyDecoded.wellness.soundVolume, 0.42, accuracy: 0.0001)
    }

    func testBreakPresetMatchingAndCustomReconciliation() {
        for preset in BreakPreset.namedPresets {
            var settings = AppSettings.default
            preset.apply(to: &settings)
            XCTAssertEqual(settings.preset, preset)
            XCTAssertEqual(BreakPreset.matching(settings), preset)
            XCTAssertEqual(settings.matchedPreset, preset)
        }

        // Modifying any interval field makes matching return .custom
        var customSettings = AppSettings.default
        BreakPreset.wellness.apply(to: &customSettings)
        XCTAssertEqual(BreakPreset.matching(customSettings), .wellness)
        customSettings.workIntervalMinutes += 5
        XCTAssertEqual(BreakPreset.matching(customSettings), .custom)

        // Restoring the interval field matches .wellness again
        customSettings.workIntervalMinutes -= 5
        XCTAssertEqual(BreakPreset.matching(customSettings), .wellness)
    }

    func testDefaultSettingsStartWithOnboardingIncompleteAndAutoUpdatesDisabled() {
        let defaults = AppSettings.default
        XCTAssertFalse(defaults.hasCompletedOnboarding)
        XCTAssertFalse(defaults.automaticallyCheckForUpdates)
        XCTAssertNil(defaults.lastUpdateCheckTimestamp)
        XCTAssertTrue(defaults.ignoredMicNames.isEmpty)
    }

    func testIgnoredMicNamesDecodesEmptyWhenMissingAndRoundTripsWhenPopulated() throws {
        var settings = AppSettings.default
        settings.ignoredMicUIDs = ["BuiltInMicrophoneDevice", "AppleUSBAudioEngine:Shure:MV7:1234"]
        settings.ignoredMicNames = [
            "BuiltInMicrophoneDevice": "MacBook Pro Microphone",
            "AppleUSBAudioEngine:Shure:MV7:1234": "Shure MV7"
        ]

        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertEqual(decoded.ignoredMicUIDs, settings.ignoredMicUIDs)
        XCTAssertEqual(decoded.ignoredMicNames, settings.ignoredMicNames)

        // Simulate legacy JSON written before ignoredMicNames existed
        var jsonObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        jsonObject.removeValue(forKey: "ignoredMicNames")
        let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)
        let legacyDecoded = try JSONDecoder().decode(AppSettings.self, from: legacyData)
        XCTAssertEqual(legacyDecoded.ignoredMicUIDs, settings.ignoredMicUIDs)
        XCTAssertTrue(legacyDecoded.ignoredMicNames.isEmpty)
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
