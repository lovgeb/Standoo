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

    func testExportAndImportSettingsCreatesBackupAndPersists() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-export-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0)
        var initial = AppSettings.default
        initial.workIntervalMinutes = 25
        _ = store.saveSync(initial)

        var exported = AppSettings.default
        exported.workIntervalMinutes = 40
        exported.shortBreakSeconds = 45
        exported.wellness.soundVolume = 0.8
        let exportURL = tempDir.appendingPathComponent("backup-export.json")
        try store.exportSettings(exported, to: exportURL)

        let result = try store.importSettings(from: exportURL, now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(result.settings.workIntervalMinutes, 40)
        XCTAssertEqual(result.settings.shortBreakSeconds, 45)
        XCTAssertEqual(result.settings.wellness.soundVolume, 0.8, accuracy: 0.0001)
        let backupURL = try XCTUnwrap(result.backupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
        XCTAssertEqual(store.load().workIntervalMinutes, 40)
    }

    func testImportRejectsInvalidPayloadsWithoutMutatingExistingSettings() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-import-invalid-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0)
        var initial = AppSettings.default
        initial.workIntervalMinutes = 33
        _ = store.saveSync(initial)

        // 1. Invalid JSON
        let badJSON = tempDir.appendingPathComponent("bad.json")
        try Data("not json".utf8).write(to: badJSON)
        XCTAssertThrowsError(try store.importSettings(from: badJSON)) { error in
            XCTAssertEqual(error as? SettingsImportError, .invalidJSONStructure)
        }

        // 2. Unsupported future schemaVersion
        let futureURL = tempDir.appendingPathComponent("future.json")
        let futureData = try JSONSerialization.data(withJSONObject: ["schemaVersion": AppSettings.currentSchemaVersion + 10])
        try futureData.write(to: futureURL)
        XCTAssertThrowsError(try store.importSettings(from: futureURL)) { error in
            XCTAssertEqual(error as? SettingsImportError, .unsupportedSchemaVersion(AppSettings.currentSchemaVersion + 10))
        }

        // 3. Invalid break intervals (0 minutes)
        var invalidValues = AppSettings.default
        invalidValues.workIntervalMinutes = 0
        let invalidURL = tempDir.appendingPathComponent("invalid-values.json")
        try store.exportSettings(invalidValues, to: invalidURL)
        XCTAssertThrowsError(try store.importSettings(from: invalidURL)) { error in
            XCTAssertEqual(error as? SettingsImportError, .invalidSettingsValues)
        }

        // Existing settings remain untouched
        XCTAssertEqual(store.load().workIntervalMinutes, 33)
    }

    func testResetToDefaultsCreatesBackupAndResetsSettings() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-reset-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0)
        var custom = AppSettings.default
        custom.workIntervalMinutes = 55
        _ = store.saveSync(custom)

        let result = try store.resetToDefaults(now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(result.settings, AppSettings.default)
        XCTAssertEqual(store.load(), AppSettings.default)
        let backupURL = try XCTUnwrap(result.backupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testImportDisablesAutomationsAndResetsURLSchemeGuards() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-import-sanitize-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0)
        var exported = AppSettings.default
        exported.enableURLSchemeControl = true
        exported.confirmPrivilegedURLActions = false
        exported.automations = [
            AutomationRule(
                name: "Shell Rule",
                trigger: .breakStart,
                kind: .shellScript,
                payload: "echo hello",
                isEnabled: true
            ),
            AutomationRule(
                name: "AppleScript Rule",
                trigger: .breakEnd,
                kind: .appleScript,
                payload: "display notification \"done\"",
                isEnabled: true
            ),
            AutomationRule(
                name: "Shortcut Rule",
                trigger: .breakStart,
                kind: .shortcut,
                payload: "Pause Music",
                isEnabled: true
            ),
            AutomationRule(
                name: "Already Disabled Rule",
                trigger: .breakEnd,
                kind: .shellScript,
                payload: "echo noop",
                isEnabled: false
            )
        ]

        let exportURL = tempDir.appendingPathComponent("untrusted-export.json")
        try store.exportSettings(exported, to: exportURL)

        let result = try store.importSettings(from: exportURL, now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(result.disabledAutomationsCount, 3)
        XCTAssertTrue(result.didResetURLSchemeGuards)
        XCTAssertFalse(result.settings.enableURLSchemeControl)
        XCTAssertTrue(result.settings.confirmPrivilegedURLActions)
        XCTAssertEqual(result.settings.automations.count, 4)
        XCTAssertTrue(result.settings.automations.allSatisfy { !$0.isEnabled })
        XCTAssertEqual(result.settings.automations.map(\.payload), ["echo hello", "display notification \"done\"", "Pause Music", "echo noop"])

        let persisted = store.load()
        XCTAssertFalse(persisted.enableURLSchemeControl)
        XCTAssertTrue(persisted.confirmPrivilegedURLActions)
        XCTAssertTrue(persisted.automations.allSatisfy { !$0.isEnabled })
    }

    func testImportCleanLegacyBackupReportsNoSecurityRestrictions() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-import-clean-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0)
        let legacyJSON: [String: Any] = [
            "schemaVersion": AppSettings.currentSchemaVersion,
            "workIntervalMinutes": 30,
            "shortBreakSeconds": 25,
            "longBreakSeconds": 180,
            "standBreakSeconds": 60
        ]
        let legacyURL = tempDir.appendingPathComponent("legacy-export.json")
        let data = try JSONSerialization.data(withJSONObject: legacyJSON, options: [.prettyPrinted])
        try data.write(to: legacyURL)

        let result = try store.importSettings(from: legacyURL, now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(result.disabledAutomationsCount, 0)
        XCTAssertFalse(result.didResetURLSchemeGuards)
        XCTAssertFalse(result.settings.enableURLSchemeControl)
        XCTAssertTrue(result.settings.confirmPrivilegedURLActions)
        XCTAssertTrue(result.settings.automations.isEmpty)
    }

    func testResetToDefaultsFollowedByOnboardingCompletionPersistsCompletedFlag() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-onboarding-defaults-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SettingsStore(baseDirectory: tempDir, debounceInterval: 0)

        var editedDuringOnboarding = AppSettings.default
        BreakPreset.deepFocus.apply(to: &editedDuringOnboarding)
        editedDuringOnboarding.pauseDuringCalendarEvents = true
        _ = store.saveSync(editedDuringOnboarding)

        // Simulates clicking "Start with Defaults" then completing onboarding.
        var resetSettings = AppSettings.default
        resetSettings.hasCompletedOnboarding = true
        _ = store.saveSync(resetSettings)

        let loaded = store.load()
        XCTAssertTrue(loaded.hasCompletedOnboarding)
        XCTAssertEqual(loaded.preset, AppSettings.default.preset)
        XCTAssertEqual(loaded.workIntervalMinutes, AppSettings.default.workIntervalMinutes)
        XCTAssertFalse(loaded.pauseDuringCalendarEvents)
    }
}
