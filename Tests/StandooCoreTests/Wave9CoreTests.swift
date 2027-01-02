import XCTest

@testable import StandooCore

final class Wave9CoreTests: XCTestCase {
    // MARK: - SoundChoice Backward-Compatible Codable & Custom Case

    func testSoundChoiceBuiltInRoundTripMatchesLegacyRawStrings() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for choice in SoundChoice.builtInCases {
            let encoded = try encoder.encode(choice)
            let jsonString = String(data: encoded, encoding: .utf8)
            XCTAssertEqual(jsonString, "\"\(choice.rawValue)\"")

            let decoded = try decoder.decode(SoundChoice.self, from: encoded)
            XCTAssertEqual(decoded, choice)
            XCTAssertFalse(decoded.isCustom)
        }
    }

    func testSoundChoiceCustomRoundTripAndInvalidRawRejection() throws {
        let custom = SoundChoice.custom(id: "clip-123")
        XCTAssertTrue(custom.isCustom)
        XCTAssertEqual(custom.rawValue, "custom:clip-123")

        let encoded = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(SoundChoice.self, from: encoded)
        XCTAssertEqual(decoded, custom)

        XCTAssertNil(SoundChoice(rawValue: "custom:"))
        XCTAssertNil(SoundChoice(rawValue: "unknownSound"))
        XCTAssertThrowsError(try JSONDecoder().decode(SoundChoice.self, from: Data("\"notAValidSound\"".utf8)))
    }

    // MARK: - CustomSoundLibrary Import, Copy Isolation & Validation

    func testCustomSoundLibraryCopiesFileAndSurvivesSourceDeletion() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-wave9-audio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceFile = tempDir.appendingPathComponent("Gentle Chime.wav")
        let payload = Data("RIFF0000WAVEfmt mock-audio-bytes".utf8)
        try payload.write(to: sourceFile)

        let library = CustomSoundLibrary(baseDirectory: tempDir)
        let imported = try library.importAudioFile(from: sourceFile) { _ in 2.4 }

        XCTAssertEqual(imported.displayName, "Gentle Chime")
        XCTAssertEqual(imported.durationSeconds, 2.4, accuracy: 0.001)
        XCTAssertEqual(library.items.count, 1)
        XCTAssertEqual(library.displayName(for: .custom(id: imported.id)), "Gentle Chime")

        // Delete original source file and confirm managed copy still exists.
        try FileManager.default.removeItem(at: sourceFile)
        let copiedURL = try XCTUnwrap(library.fileURL(for: imported.id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: copiedURL.path))
        XCTAssertEqual(try Data(contentsOf: copiedURL), payload)

        // Reload from manifest into a fresh library instance.
        let reloaded = CustomSoundLibrary(baseDirectory: tempDir)
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(reloaded.items.first?.id, imported.id)

        // Remove clip and confirm missing lookup & fallback display name.
        try reloaded.remove(id: imported.id)
        XCTAssertTrue(reloaded.items.isEmpty)
        XCTAssertNil(reloaded.fileURL(for: imported.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: copiedURL.path))
        XCTAssertEqual(reloaded.displayName(for: .custom(id: imported.id)), "Custom Sound (Missing)")
    }

    func testCustomSoundLibraryRejectsUnsupportedFormatEmptyAndTooLongClips() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-wave9-audio-err-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = CustomSoundLibrary(baseDirectory: tempDir)

        let textFile = tempDir.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: textFile)
        XCTAssertThrowsError(try library.importAudioFile(from: textFile)) { error in
            XCTAssertEqual(error as? CustomSoundImportError, .unsupportedFormat("txt"))
        }

        let emptyWav = tempDir.appendingPathComponent("empty.wav")
        try Data().write(to: emptyWav)
        XCTAssertThrowsError(try library.importAudioFile(from: emptyWav)) { error in
            XCTAssertEqual(error as? CustomSoundImportError, .unreadableAudio)
        }

        let longMp3 = tempDir.appendingPathComponent("long.mp3")
        try Data("fake-mp3-data".utf8).write(to: longMp3)
        XCTAssertThrowsError(try library.importAudioFile(from: longMp3) { _ in 25.0 }) { error in
            XCTAssertEqual(error as? CustomSoundImportError, .durationTooLong(maxSeconds: 15))
        }

        XCTAssertTrue(library.items.isEmpty)
    }

    // MARK: - Diagnostics Redaction & ScreenCaptureMuteGate for Custom Sounds

    func testDiagnosticsRedactorMasksCustomSoundIDsAcrossBreakAndWellnessSlots() {
        var settings = AppSettings.default
        settings.breakStartSound = .custom(id: "secret-start-sound")
        settings.breakEndSound = .softChime
        settings.preBreakSound = .custom(id: "secret-prebreak-sound")
        settings.wellness.blink.sound = .custom(id: "secret-blink-sound")
        settings.wellness.posture.sound = .woodTap
        settings.wellness.standUp.sound = .custom(id: "secret-standup-sound")
        settings.wellness.customReminders = [
            CustomWellnessReminder(
                title: "Hydrate",
                message: "Drink water",
                intervalMinutes: 30,
                sound: .custom(id: "secret-custom-reminder-sound")
            )
        ]

        let redacted = DiagnosticsRedactor.redactedSettings(settings)
        XCTAssertEqual(redacted.breakStartSound, .custom(id: "[REDACTED_CUSTOM_SOUND]"))
        XCTAssertEqual(redacted.breakEndSound, .softChime)
        XCTAssertEqual(redacted.preBreakSound, .custom(id: "[REDACTED_CUSTOM_SOUND]"))
        XCTAssertEqual(redacted.wellness.blink.sound, .custom(id: "[REDACTED_CUSTOM_SOUND]"))
        XCTAssertEqual(redacted.wellness.posture.sound, .woodTap)
        XCTAssertEqual(redacted.wellness.standUp.sound, .custom(id: "[REDACTED_CUSTOM_SOUND]"))
        XCTAssertEqual(redacted.wellness.customReminders.first?.sound, .custom(id: "[REDACTED_CUSTOM_SOUND]"))
    }

    func testScreenCaptureMuteGateRespectsCustomSounds() {
        let gate = ScreenCaptureMuteGate(muteNonCriticalDuringScreenRecording: true, isScreenCaptureActive: true)
        let custom = SoundChoice.custom(id: "my-chime")

        XCTAssertTrue(gate.shouldMute(custom, isWellnessCue: true))
        XCTAssertFalse(gate.shouldMute(custom, isWellnessCue: false))

        gate.setScreenCaptureActive(false)
        XCTAssertFalse(gate.shouldMute(custom, isWellnessCue: true))
    }

    // MARK: - AppSettings Backward-Compatible URL Side-Effects & HotKeys Durations

    func testAppSettingsLegacyJSONDefaultsAllowUnconfirmedURLSideEffectsToFalse() throws {
        let legacyJSON = """
            {
              "enableURLSchemeControl": true,
              "confirmPrivilegedURLActions": false
            }
            """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(decoded.enableURLSchemeControl)
        XCTAssertFalse(decoded.confirmPrivilegedURLActions)
        XCTAssertFalse(decoded.allowUnconfirmedURLSideEffects)
    }

    func testHotKeysConfigCustomDurationsAndNewSlotsRoundTrip() throws {
        var config = HotKeysConfig.default
        config.startStandBreak = HotKeyBinding(
            keyCode: 1,
            modifiers: ShortcutValidator.cmdKeyMask | ShortcutValidator.shiftKeyMask,
            displayLabel: "⇧⌘S",
            isEnabled: true
        )
        config.startLongBreak = HotKeyBinding(
            keyCode: 37,
            modifiers: ShortcutValidator.cmdKeyMask | ShortcutValidator.shiftKeyMask,
            displayLabel: "⇧⌘L",
            isEnabled: true
        )
        config.customBreakShortcutSeconds = 300
        config.postponeShortcutSeconds = 600

        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(HotKeysConfig.self, from: data)
        XCTAssertEqual(decoded.startStandBreak, config.startStandBreak)
        XCTAssertEqual(decoded.startLongBreak, config.startLongBreak)
        XCTAssertEqual(decoded.customBreakShortcutSeconds, 300)
        XCTAssertEqual(decoded.postponeShortcutSeconds, 600)
    }
}
