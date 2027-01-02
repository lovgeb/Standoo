import Foundation
import XCTest

@testable import StandooCore

final class AppVersionAndUpdatesTests: XCTestCase {
    func testSemanticVersionParsingAndComparison() {
        XCTAssertEqual(SemanticVersion(parsing: "v1.2.3"), SemanticVersion(major: 1, minor: 2, patch: 3))
        XCTAssertEqual(SemanticVersion(parsing: "1.2"), SemanticVersion(major: 1, minor: 2, patch: 0))
        XCTAssertEqual(
            SemanticVersion(parsing: "1.2.3-beta.1+build.42"),
            SemanticVersion(major: 1, minor: 2, patch: 3, prerelease: "beta.1")
        )
        XCTAssertNil(SemanticVersion(parsing: ""))
        XCTAssertNil(SemanticVersion(parsing: "1"))
        XCTAssertNil(SemanticVersion(parsing: "1.2.3.4"))
        XCTAssertNil(SemanticVersion(parsing: "v1.a.3"))

        let v100Beta = SemanticVersion(major: 1, minor: 0, patch: 0, prerelease: "beta.1")
        let v100 = SemanticVersion(major: 1, minor: 0, patch: 0)
        let v110 = SemanticVersion(major: 1, minor: 1, patch: 0)
        let v200 = SemanticVersion(major: 2, minor: 0, patch: 0)

        XCTAssertLessThan(v100Beta, v100)
        XCTAssertLessThan(v100, v110)
        XCTAssertLessThan(v110, v200)
        XCTAssertTrue(v100Beta.isPrerelease)
        XCTAssertFalse(v100.isPrerelease)
    }

    func testReleaseUpdateEvaluatorDecisions() {
        let newerStable = GitHubReleasePayload(
            tagName: "v1.3.0",
            htmlURL: "https://github.com/lovgeb/Standoo/releases/tag/v1.3.0",
            body: "Bug fixes",
            draft: false,
            prerelease: false
        )
        if case .updateAvailable(let version, let url, let notes) = ReleaseUpdateEvaluator.evaluate(
            currentVersionString: "1.2.0",
            release: newerStable
        ) {
            XCTAssertEqual(version, SemanticVersion(major: 1, minor: 3, patch: 0))
            XCTAssertEqual(url.absoluteString, "https://github.com/lovgeb/Standoo/releases/tag/v1.3.0")
            XCTAssertEqual(notes, "Bug fixes")
        } else {
            XCTFail("Expected updateAvailable for newer stable release")
        }

        // Same or older version is up to date
        XCTAssertEqual(
            ReleaseUpdateEvaluator.evaluate(currentVersionString: "1.3.0", release: newerStable),
            .upToDate
        )
        XCTAssertEqual(
            ReleaseUpdateEvaluator.evaluate(currentVersionString: "1.4.0", release: newerStable),
            .upToDate
        )

        // Draft and prerelease payloads are ignored
        let draftRelease = GitHubReleasePayload(
            tagName: "v2.0.0",
            htmlURL: "https://github.com/lovgeb/Standoo/releases/tag/v2.0.0",
            draft: true,
            prerelease: false
        )
        XCTAssertEqual(
            ReleaseUpdateEvaluator.evaluate(currentVersionString: "1.2.0", release: draftRelease),
            .ignoredNonStable
        )

        let prereleaseTag = GitHubReleasePayload(
            tagName: "v2.0.0-rc.1",
            htmlURL: "https://github.com/lovgeb/Standoo/releases/tag/v2.0.0-rc.1",
            draft: false,
            prerelease: false
        )
        XCTAssertEqual(
            ReleaseUpdateEvaluator.evaluate(currentVersionString: "1.2.0", release: prereleaseTag),
            .ignoredNonStable
        )

        // Non-HTTPS release URL is not offered as an update
        let insecureRelease = GitHubReleasePayload(
            tagName: "v2.0.0",
            htmlURL: "http://example.com/release",
            draft: false,
            prerelease: false
        )
        XCTAssertEqual(
            ReleaseUpdateEvaluator.evaluate(currentVersionString: "1.2.0", release: insecureRelease),
            .upToDate
        )

        // Invalid version string returns .invalidVersion
        XCTAssertEqual(
            ReleaseUpdateEvaluator.evaluate(currentVersionString: "dev", release: newerStable),
            .invalidVersion
        )
    }

    func testReleaseUpdateEvaluatorPinsOfficialGitHubReleaseURLs() {
        let validURLs = [
            "https://github.com/lovgeb/Standoo/releases/tag/v2.0.0",
            "HTTPS://GITHUB.COM/LOVGEB/STANDOO/releases/tag/v2.0.0"
        ]
        for validURL in validURLs {
            let release = GitHubReleasePayload(
                tagName: "v2.0.0",
                htmlURL: validURL,
                draft: false,
                prerelease: false
            )
            if case .updateAvailable(let version, let url, _) = ReleaseUpdateEvaluator.evaluate(
                currentVersionString: "1.2.0",
                release: release
            ) {
                XCTAssertEqual(version, SemanticVersion(major: 2, minor: 0, patch: 0))
                XCTAssertEqual(url.absoluteString, validURL)
            } else {
                XCTFail("Expected updateAvailable for valid official URL: \(validURL)")
            }
        }

        let rejectedURLs = [
            "http://github.com/lovgeb/Standoo/releases/tag/v2.0.0",
            "https://attacker.example/lovgeb/Standoo/releases/tag/v2.0.0",
            "https://github.com.attacker.example/lovgeb/Standoo/releases/tag/v2.0.0",
            "https://github.com/other/repo/releases/tag/v2.0.0",
            "https://user@github.com/lovgeb/Standoo/releases/tag/v2.0.0",
            "https://user:pass@github.com/lovgeb/Standoo/releases/tag/v2.0.0",
            "https://github.com:8443/lovgeb/Standoo/releases/tag/v2.0.0",
            "https://github.com/lovgeb/Standoo/releases/../../other/repo",
            "https://github.com/lovgeb/Standoo/releases/%2e%2e/%2e%2e/other/repo",
            "https://github.com/lovgeb/Standoo/releases/"
        ]
        for rejectedURL in rejectedURLs {
            XCTAssertNil(
                ReleaseUpdateEvaluator.validatedReleaseURL(from: rejectedURL),
                "Expected validatedReleaseURL to reject \(rejectedURL)"
            )
            let release = GitHubReleasePayload(
                tagName: "v2.0.0",
                htmlURL: rejectedURL,
                draft: false,
                prerelease: false
            )
            XCTAssertEqual(
                ReleaseUpdateEvaluator.evaluate(currentVersionString: "1.2.0", release: release),
                .upToDate,
                "Expected evaluate to reject untrusted URL \(rejectedURL)"
            )
        }
    }

    func testAutomaticUpdateCheckCadence() {
        let now = Date(timeIntervalSince1970: 1_700_100_000)

        XCTAssertFalse(
            ReleaseUpdateEvaluator.shouldPerformAutomaticCheck(
                automaticallyCheckForUpdates: false,
                lastCheckTimestamp: nil,
                now: now
            )
        )
        XCTAssertTrue(
            ReleaseUpdateEvaluator.shouldPerformAutomaticCheck(
                automaticallyCheckForUpdates: true,
                lastCheckTimestamp: nil,
                now: now
            )
        )
        XCTAssertFalse(
            ReleaseUpdateEvaluator.shouldPerformAutomaticCheck(
                automaticallyCheckForUpdates: true,
                lastCheckTimestamp: now.timeIntervalSince1970 - 3600,
                now: now
            )
        )
        XCTAssertTrue(
            ReleaseUpdateEvaluator.shouldPerformAutomaticCheck(
                automaticallyCheckForUpdates: true,
                lastCheckTimestamp: now.timeIntervalSince1970 - ReleaseUpdateEvaluator.minimumCheckIntervalSeconds,
                now: now
            )
        )
    }

    func testDiagnosticsRedactorMasksSensitivePathsPayloadsAndURLs() {
        var settings = AppSettings.default
        settings.coverBackground = .customImage(path: "/Users/alice/Pictures/secret.png")
        settings.automations = [
            AutomationRule(
                name: "Notify Slack",
                trigger: .breakStart,
                kind: .shellScript,
                payload: "curl https://hooks.slack.com/services/T00/B00/SECRET",
                isEnabled: true
            )
        ]
        settings.customBreakMessages = ["Secret personal break note"]
        settings.standBreakMessages = ["Secret stand note"]
        settings.plannedBreaks = [
            PlannedBreak(
                name: "Doctor Call",
                icon: "stethoscope",
                hour: 15,
                minute: 0,
                durationSeconds: 300,
                weekdays: [2],
                isEnabled: true,
                message: "Confidential appointment"
            )
        ]
        settings.wellness.blink.message = "Private blink reminder"
        settings.wellness.posture.message = "Private posture reminder"
        settings.wellness.standUp.message = "Private stand-up reminder"
        settings.wellness.customReminders = [
            CustomWellnessReminder(
                title: "Private Pill",
                message: "Take prescription",
                symbolName: "pills",
                intervalMinutes: 60,
                sound: .none,
                staysUntilCheckedOff: true,
                isEnabled: true
            )
        ]
        settings.ignoredMicUIDs = ["AA-BB-CC-DD-EE-FF:input", "BuiltInMicrophoneDevice"]
        settings.deepFocusRules = [
            DeepFocusAppRule(bundleIdentifier: "com.secret.app", appName: "SecretApp")
        ]
        settings.excludedMeetingBundleIDs = ["com.private.meet"]
        settings.excludedRecordingBundleIDs = ["com.private.rec"]

        let redacted = DiagnosticsRedactor.redactedSettings(settings)
        XCTAssertEqual(redacted.coverBackground, .customImage(path: "[REDACTED_PATH]"))
        XCTAssertEqual(redacted.automations.first?.name, "[REDACTED_AUTOMATION]")
        XCTAssertEqual(redacted.automations.first?.payload, "[REDACTED]")
        XCTAssertEqual(redacted.customBreakMessages, ["[REDACTED_MESSAGE]"])
        XCTAssertEqual(redacted.standBreakMessages, ["[REDACTED_MESSAGE]"])
        XCTAssertEqual(redacted.plannedBreaks.first?.name, "[REDACTED_PLANNED_BREAK]")
        XCTAssertEqual(redacted.plannedBreaks.first?.message, "[REDACTED_MESSAGE]")
        XCTAssertEqual(redacted.wellness.blink.message, "[REDACTED_MESSAGE]")
        XCTAssertEqual(redacted.wellness.posture.message, "[REDACTED_MESSAGE]")
        XCTAssertEqual(redacted.wellness.standUp.message, "[REDACTED_MESSAGE]")
        XCTAssertEqual(redacted.wellness.customReminders.first?.title, "[REDACTED_TITLE]")
        XCTAssertEqual(redacted.wellness.customReminders.first?.message, "[REDACTED_MESSAGE]")
        XCTAssertEqual(redacted.ignoredMicUIDs, ["[REDACTED_MIC]", "[REDACTED_MIC]"])
        XCTAssertEqual(redacted.deepFocusRules.first?.bundleIdentifier, "[REDACTED_APP]")
        XCTAssertEqual(redacted.deepFocusRules.first?.appName, "[REDACTED_APP]")
        XCTAssertEqual(redacted.excludedMeetingBundleIDs, ["[REDACTED_APP]"])
        XCTAssertEqual(redacted.excludedRecordingBundleIDs, ["[REDACTED_APP]"])
        XCTAssertFalse(AppSettings.default.automaticallyCheckForUpdates)

        let rawLog =
            "[2027-01-01T12:00:00Z] Loaded /Users/alice/Desktop/photo.png, /users/bob/Notes/private.md, "
            + "https://example.com/hook?token=abc, file:///Users/alice/secret.pdf, "
            + "and standoo://pause?minutes=15&reason=therapy"
        let redactedLog = DiagnosticsRedactor.redactLogText(rawLog)
        XCTAssertTrue(redactedLog.contains("[2027-01-01T12:00:00Z]"))
        XCTAssertFalse(redactedLog.contains("alice"))
        XCTAssertFalse(redactedLog.contains("bob"))
        XCTAssertFalse(redactedLog.contains("example.com"))
        XCTAssertFalse(redactedLog.contains("secret.pdf"))
        XCTAssertFalse(redactedLog.contains("therapy"))
        XCTAssertFalse(redactedLog.contains("file://"))
        XCTAssertFalse(redactedLog.contains("standoo://"))
        XCTAssertTrue(redactedLog.contains("/Users/[REDACTED]/Desktop/photo.png"))
        XCTAssertTrue(redactedLog.contains("/Users/[REDACTED]/Notes/private.md"))
        XCTAssertTrue(redactedLog.contains("[REDACTED_URL]"))
    }
}
