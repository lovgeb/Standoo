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

        let saveResult = store.saveSync(settings)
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
        XCTAssertTrue(backupURL.lastPathComponent.hasPrefix("settings-"))
        XCTAssertTrue(backupURL.lastPathComponent.hasSuffix(".corrupt"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testSettingsStoreSaveReturnsFailureWhenDirectoryIsBlockedByFile() throws {
        let blockerFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("standoo-wave5-blocker-\(UUID().uuidString)")
        try Data("not-a-directory".utf8).write(to: blockerFile)
        defer { try? FileManager.default.removeItem(at: blockerFile) }

        let store = SettingsStore(baseDirectory: blockerFile)
        let result = store.saveSync(.default)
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
        let noMod = ShortcutValidator.validate(keyCode: 11, modifiers: 0, for: .startNextBreak, in: config)
        if case .failure(let error) = noMod {
            XCTAssertEqual(error, .missingModifier)
        } else {
            XCTFail("Expected .failure(.missingModifier)")
        }

        let shiftOnly = ShortcutValidator.validate(
            keyCode: 11,
            modifiers: ShortcutValidator.shiftKeyMask,
            for: .startNextBreak,
            in: config
        )
        if case .failure(let error) = shiftOnly {
            XCTAssertEqual(error, .missingModifier)
        } else {
            XCTFail("Expected .failure(.missingModifier)")
        }
    }

    func testShortcutValidatorAcceptsPrimaryModifierAndFunctionKeys() {
        let config = HotKeysConfig.default
        let cmdShiftK = ShortcutValidator.validate(
            keyCode: 40,
            modifiers: ShortcutValidator.cmdKeyMask | ShortcutValidator.shiftKeyMask,
            for: .startNextBreak,
            in: config
        )
        if case .failure(let error) = cmdShiftK {
            XCTFail("Expected success, got \(error)")
        }

        // F6 (keyCode 97) without modifiers is valid
        let f6 = ShortcutValidator.validate(keyCode: 97, modifiers: 0, for: .startNextBreak, in: config)
        if case .failure(let error) = f6 {
            XCTFail("Expected success for F6, got \(error)")
        }
    }

    func testShortcutValidatorDetectsDuplicateAcrossSlotsAndAllowsSelfOrUnassigned() {
        var config = HotKeysConfig.default
        let existingPause = config[.togglePause]

        // Assigning togglePause's chord to startNextBreak fails with duplicate
        let dup = ShortcutValidator.validate(
            keyCode: existingPause.keyCode,
            modifiers: existingPause.modifiers,
            for: .startNextBreak,
            in: config
        )
        if case .failure(let error) = dup {
            XCTAssertEqual(error, .duplicateShortcut(conflictingSlot: .togglePause))
        } else {
            XCTFail("Expected duplicate shortcut failure")
        }

        // Re-assigning the same chord to its own slot succeeds
        let sameSlot = ShortcutValidator.validate(
            keyCode: existingPause.keyCode,
            modifiers: existingPause.modifiers,
            for: .togglePause,
            in: config
        )
        if case .failure(let error) = sameSlot {
            XCTFail("Expected self-assignment to succeed, got \(error)")
        }

        // Clearing togglePause allows startNextBreak to claim it
        config[.togglePause] = .unassigned
        XCTAssertFalse(config[.togglePause].isAssigned)
        let afterClear = ShortcutValidator.validate(
            keyCode: existingPause.keyCode,
            modifiers: existingPause.modifiers,
            for: .startNextBreak,
            in: config
        )
        if case .failure(let error) = afterClear {
            XCTFail("Expected success after clearing conflicting slot, got \(error)")
        }
    }

    func testHotKeysConfigBackwardCompatibleJSONDecoding() throws {
        let legacyJSON = """
            {
              "toggleQuickLook": { "keyCode": 37, "modifiers": 6400, "displayLabel": "⌃⌥⌘L", "isEnabled": true },
              "startNextBreak": { "keyCode": 11, "modifiers": 6400, "displayLabel": "⌃⌥⌘B", "isEnabled": true },
              "startCustomBreak": { "keyCode": 8, "modifiers": 6400, "displayLabel": "⌃⌥⌘C", "isEnabled": true },
              "togglePause": { "keyCode": 35, "modifiers": 6400, "displayLabel": "⌃⌥⌘P", "isEnabled": true },
              "restartCycle": { "keyCode": 15, "modifiers": 6400, "displayLabel": "⌃⌥⌘R", "isEnabled": true }
            }
            """
        let decoded = try JSONDecoder().decode(HotKeysConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.startNextBreak.keyCode, 11)
        XCTAssertEqual(decoded[.toggleQuickLook].displayLabel, "⌃⌥⌘L")
        XCTAssertTrue(decoded.startNextBreak.isAssigned)
        XCTAssertFalse(decoded.startStandBreak.isAssigned)
        XCTAssertFalse(decoded.startLongBreak.isAssigned)
        XCTAssertEqual(decoded.customBreakShortcutSeconds, 120)
        XCTAssertEqual(decoded.postponeShortcutSeconds, 300)
        XCTAssertEqual(ShortcutValidator.modifierSymbols(for: 6400), "⌃⌥⌘")
    }

    func testShortcutValidatorRejectsReservedMacOSSystemChords() {
        let config = HotKeysConfig.default
        let reservedKeyCodes: [UInt32] = [12, 13, 8, 9, 7, 0, 6, 4, 46, 48, 49]
        for keyCode in reservedKeyCodes {
            let result = ShortcutValidator.validate(
                keyCode: keyCode,
                modifiers: ShortcutValidator.cmdKeyMask,
                for: .startStandBreak,
                in: config
            )
            if case .failure(let error) = result {
                XCTAssertEqual(error, .reservedSystemShortcut)
                XCTAssertFalse(error.message.isEmpty)
            } else {
                XCTFail("Expected .failure(.reservedSystemShortcut) for ⌘ + keyCode \(keyCode)")
            }
        }
    }

    func testShortcutValidatorAcceptsSafeMultiModifierChordsForReservedBaseKeys() {
        let config = HotKeysConfig.default
        // ⇧⌘Q and ⌃⌥⌘W are multi-modifier chords and should not be blocked by single-⌘ denylist.
        let shiftCmdQ = ShortcutValidator.validate(
            keyCode: 12,
            modifiers: ShortcutValidator.cmdKeyMask | ShortcutValidator.shiftKeyMask,
            for: .startStandBreak,
            in: config
        )
        if case .failure(let error) = shiftCmdQ {
            XCTFail("Expected ⇧⌘Q to succeed, got \(error)")
        }

        let ctrlOptCmdW = ShortcutValidator.validate(
            keyCode: 13,
            modifiers: ShortcutValidator.cmdKeyMask | ShortcutValidator.optionKeyMask | ShortcutValidator.controlKeyMask,
            for: .startLongBreak,
            in: config
        )
        if case .failure(let error) = ctrlOptCmdW {
            XCTFail("Expected ⌃⌥⌘W to succeed, got \(error)")
        }
    }

    // MARK: - Automation Backoff & Brave Browser Display Name

    func testSupportedBrowserBraveDisplayName() throws {
        let brave = try XCTUnwrap(
            BrowserTrackingPreference.defaultBrowsers.first { $0.bundleIdentifier == "com.brave.Browser" }
        )
        XCTAssertEqual(brave.displayName, "Brave Browser")
        XCTAssertEqual(brave.bundleIdentifier, "com.brave.Browser")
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
        let bundle = "com.google.Chrome"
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
            MenuBarStateFormatter.title(
                mode: .timeOnly,
                state: .smartPaused(reasons: [.meeting], cooldownRemaining: nil),
                secondsUntilNextBreak: 720,
                now: now
            ),
            "Smart Pause"
        )
        XCTAssertEqual(
            MenuBarStateFormatter.title(mode: .timeOnly, state: .idleAway(since: now), secondsUntilNextBreak: 720, now: now),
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
            "Off Hours"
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
