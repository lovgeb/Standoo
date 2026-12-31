import XCTest
@testable import StandooCore

final class Wave5CoreTests: XCTestCase {
    // MARK: - SettingsStore Recovery & Result-Returning Save

    func testSettingsStoreValidSaveAndLoadRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-wave5-valid-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SettingsStore(baseDirectory: tempDir)
        var settings = AppSettings.default
        settings.workIntervalMinutes = 25
        settings.hasCompletedOnboarding = true

        let saveResult = store.save(settings)
        if case .failure(let error) = saveResult {
            XCTFail("Expected save to succeed, got error: \(error)")
        }

        let loadResult = store.loadWithStatus()
        XCTAssertEqual(loadResult.settings.workIntervalMinutes, 25)
        XCTAssertTrue(loadResult.settings.hasCompletedOnboarding)
        XCTAssertNil(loadResult.corruptBackupURL)
        XCTAssertNil(loadResult.errorDescription)
    }

    func testSettingsStoreCorruptJSONCreatesBackupAndFallsBackToDefault() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-wave5-corrupt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SettingsStore(baseDirectory: tempDir)
        try Data("{ invalid json !!!".utf8).write(to: store.fileURL)

        let fixedNow = Date(timeIntervalSince1970: 1_770_000_000)
        let result = store.loadWithStatus(now: fixedNow)

        XCTAssertEqual(result.settings, AppSettings.default)
        XCTAssertNotNil(result.errorDescription)
        let backupURL = try XCTUnwrap(result.corruptBackupURL)
        XCTAssertTrue(backupURL.lastPathComponent.hasPrefix("settings.corrupt-"))
        XCTAssertTrue(backupURL.lastPathComponent.hasSuffix(".json"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testSettingsStoreSaveReturnsFailureWhenDirectoryIsBlockedByFile() throws {
        let blockerFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-wave5-blocker-\(UUID().uuidString)")
        try Data("not-a-directory".utf8).write(to: blockerFile)
        defer { try? FileManager.default.removeItem(at: blockerFile) }

        let store = SettingsStore(baseDirectory: blockerFile)
        let result = store.save(.default)
        switch result {
        case .success:
            XCTFail("Expected save to fail when baseDirectory is a regular file")
        case .failure:
            break
        }
    }

    // MARK: - ShortcutValidator & HotKeysConfig Backward Compatibility

    func testShortcutValidatorRejectsMissingPrimaryModifierForRegularKey() {
        let config = HotKeysConfig.default
        let noMod = ShortcutValidator.validate(keyCode: 11, modifiers: 0, for: .takeBreakNow, in: config)
        XCTAssertEqual(noMod, .failure(.missingModifier))

        let shiftOnly = ShortcutValidator.validate(
            keyCode: 11,
            modifiers: ShortcutValidator.shiftKeyMask,
            for: .takeBreakNow,
            in: config
        )
        XCTAssertEqual(shiftOnly, .failure(.missingModifier))
    }

    func testShortcutValidatorAcceptsPrimaryModifierAndFunctionKeys() {
        let config = HotKeysConfig.default
        let cmdShiftK = ShortcutValidator.validate(
            keyCode: 40,
            modifiers: ShortcutValidator.cmdKeyMask | ShortcutValidator.shiftKeyMask,
            for: .takeBreakNow,
            in: config
        )
        XCTAssertEqual(cmdShiftK, .success(()))

        // F6 (keyCode 97) without modifiers is valid
        let f6 = ShortcutValidator.validate(keyCode: 97, modifiers: 0, for: .takeBreakNow, in: config)
        XCTAssertEqual(f6, .success(()))
    }

    func testShortcutValidatorDetectsDuplicateAcrossSlotsAndAllowsSelfOrUnassigned() {
        var config = HotKeysConfig.default
        let existingPause = config[.pauseOrResume]

        // Assigning pauseOrResume's chord to takeBreakNow fails with duplicate
        let dup = ShortcutValidator.validate(
            keyCode: existingPause.keyCode,
            modifiers: existingPause.modifiers,
            for: .takeBreakNow,
            in: config
        )
        XCTAssertEqual(dup, .failure(.duplicateShortcut(conflictingSlot: .pauseOrResume)))

        // Re-assigning the same chord to its own slot succeeds
        let sameSlot = ShortcutValidator.validate(
            keyCode: existingPause.keyCode,
            modifiers: existingPause.modifiers,
            for: .pauseOrResume,
            in: config
        )
        XCTAssertEqual(sameSlot, .success(()))

        // Clearing pauseOrResume allows takeBreakNow to claim it
        config[.pauseOrResume] = .unassigned
        XCTAssertFalse(config[.pauseOrResume].isAssigned)
        let afterClear = ShortcutValidator.validate(
            keyCode: existingPause.keyCode,
            modifiers: existingPause.modifiers,
            for: .takeBreakNow,
            in: config
        )
        XCTAssertEqual(afterClear, .success(()))
    }

    func testHotKeysConfigBackwardCompatibleJSONDecoding() throws {
        let legacyJSON = """
        {
          "takeBreakNow": { "keyCode": 11, "modifiers": 6912, "displayLabel": "⌃⌥⌘B" },
          "pauseOrResume": { "keyCode": 35, "modifiers": 6912, "displayLabel": "⌃⌥⌘P" },
          "postpone5m": { "keyCode": 23, "modifiers": 6912, "displayLabel": "⌃⌥⌘5" },
          "startStandBreak": { "keyCode": 1, "modifiers": 6912, "displayLabel": "⌃⌥⌘S" },
          "openQuickLook": { "keyCode": 40, "modifiers": 6912, "displayLabel": "⌃⌥⌘K" }
        }
        """
        let decoded = try JSONDecoder().decode(HotKeysConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.takeBreakNow.keyCode, 11)
        XCTAssertEqual(decoded[.openQuickLook].displayLabel, "⌃⌥⌘K")
        XCTAssertTrue(decoded.takeBreakNow.isAssigned)
        XCTAssertEqual(ShortcutValidator.modifierSymbols(for: 6912), "⌃⌥⌘")
    }

    // MARK: - Automation Backoff & Brave Browser Display Name

    func testSupportedBrowserBraveDisplayName() {
        XCTAssertEqual(SupportedBrowser.brave.displayName, "Brave Browser")
        XCTAssertEqual(SupportedBrowser.brave.bundleIdentifier, "com.brave.Browser")
    }

    func testAutomationErrorClassifierDetectsTCC1743() {
        XCTAssertEqual(
            AutomationErrorClassifier.classify(
                stderr: "34:62: execution error: Not authorized to send Apple events to Safari. (-1743)",
                exitCode: 1
            ),
            .tccDenied
        )
        XCTAssertEqual(
            AutomationErrorClassifier.classify(
                stderr: "execution error: Application isn't running. (-600)",
                exitCode: 1
            ),
            .transientFailure
        )
    }

    func testBrowserPollBackoffStateDenialAndExponentialBackoff() {
        var backoff = BrowserPollBackoffState(baseIntervalSeconds: 5, maxBackoffSeconds: 40)
        let bundle = SupportedBrowser.chrome.bundleIdentifier
        let t0 = Date(timeIntervalSince1970: 1_000)

        XCTAssertTrue(backoff.canPoll(bundleID: bundle, now: t0))

        // Exponential transient backoff: 5s, 10s, 20s, 40s, capped at 40s
        let d1 = backoff.recordTransientFailure(bundleID: bundle, now: t0)
        XCTAssertEqual(d1, 5)
        XCTAssertFalse(backoff.canPoll(bundleID: bundle, now: t0.addingTimeInterval(4)))
        XCTAssertTrue(backoff.canPoll(bundleID: bundle, now: t0.addingTimeInterval(5)))

        let d2 = backoff.recordTransientFailure(bundleID: bundle, now: t0.addingTimeInterval(5))
        XCTAssertEqual(d2, 10)

        let d3 = backoff.recordTransientFailure(bundleID: bundle, now: t0.addingTimeInterval(15))
        XCTAssertEqual(d3, 20)

        let d4 = backoff.recordTransientFailure(bundleID: bundle, now: t0.addingTimeInterval(35))
        XCTAssertEqual(d4, 40)

        let d5 = backoff.recordTransientFailure(bundleID: bundle, now: t0.addingTimeInterval(75))
        XCTAssertEqual(d5, 40)

        // TCC denial pauses polling indefinitely until reset
        backoff.recordTCCDenied(bundleID: bundle)
        XCTAssertTrue(backoff.deniedBundleIDs.contains(bundle))
        XCTAssertFalse(backoff.canPoll(bundleID: bundle, now: t0.addingTimeInterval(10_000)))

        backoff.reset(bundleID: bundle)
        XCTAssertFalse(backoff.deniedBundleIDs.contains(bundle))
        XCTAssertTrue(backoff.canPoll(bundleID: bundle, now: t0.addingTimeInterval(10_000)))
    }

    // MARK: - MenuBarStateFormatter & PreBreakCapabilities

    func testMenuBarStateFormatterAcrossModesAndStates() {
        let now = Date(timeIntervalSince1970: 2_000)
        let timedPause = EngineState.manualPaused(until: now.addingTimeInterval(900))

        // Running
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .timeOnly, state: .running, secondsUntilNextBreak: 720, now: now),
            "12m"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .iconAndTime, state: .running, secondsUntilNextBreak: 720, now: now),
            " 12m"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .iconOnly, state: .running, secondsUntilNextBreak: 720, now: now),
            ""
        )

        // Manual paused (indefinite & timed)
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .timeOnly, state: .manualPaused(until: nil), secondsUntilNextBreak: 720, now: now),
            "Paused"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .timeOnly, state: timedPause, secondsUntilNextBreak: 720, now: now),
            "Paused 15m"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.manualPauseRemainingSeconds(state: timedPause, now: now),
            900
        )

        // Smart paused, Away, Stopped, Outside Office Hours
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .timeOnly, state: .smartPaused(reasons: [.microphoneActive]), secondsUntilNextBreak: 720, now: now),
            "Smart"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .timeOnly, state: .idleAway, secondsUntilNextBreak: 720, now: now),
            "Away"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .timeOnly, state: .stopped, secondsUntilNextBreak: 720, now: now),
            "Off"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .iconAndTime, state: .stopped, secondsUntilNextBreak: 720, now: now),
            ""
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .timeOnly, state: .outsideOfficeHours, secondsUntilNextBreak: 720, now: now),
            "Off"
        )
    }

    func testPreBreakCapabilitiesClampsNegativeCountsToZero() {
        let caps = PreBreakCapabilities(
            canPostponeToday: false,
            postponesRemainingToday: -2,
            canAdvanceSkipToday: false,
            advanceSkipsRemainingToday: -1
        )
        XCTAssertEqual(caps.postponesRemainingToday, 0)
        XCTAssertEqual(caps.advanceSkipsRemainingToday, 0)
        XCTAssertFalse(caps.canPostponeToday)
        XCTAssertFalse(caps.canAdvanceSkipToday)
    }
}
