import Foundation
import XCTest

@testable import StandooCore

final class SettingsStoreTests: XCTestCase {
    func testLoadDecodesLegacySettingsPayloadWithRemovedKeys() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-settings-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var expected = AppSettings.default
        expected.hasCompletedOnboarding = true
        expected.workIntervalMinutes = 35
        expected.shortBreakSeconds = 45

        let encoded = try JSONEncoder().encode(expected)
        var jsonObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        jsonObject["showMenuBarIconOnAllDisplays"] = true
        jsonObject["preferredLanguage"] = "en-US"

        let legacyData = try JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted])
        let store = SettingsStore(baseDirectory: tempDir)
        try legacyData.write(to: store.fileURL, options: [.atomic])

        let loaded = store.load()
        XCTAssertEqual(loaded, expected)
        XCTAssertTrue(loaded.hasCompletedOnboarding)
        XCTAssertEqual(loaded.workIntervalMinutes, 35)
        XCTAssertEqual(loaded.shortBreakSeconds, 45)
    }
}
