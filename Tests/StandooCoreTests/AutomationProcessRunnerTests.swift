import XCTest

@testable import StandooCore

final class AutomationProcessRunnerTests: XCTestCase {
    func testShortcutPayloadValidationAndCommandResolution() {
        let validRule = AutomationRule(
            name: "Pause Music",
            trigger: .breakStart,
            kind: .shortcut,
            payload: "Pause Music"
        )
        switch AutomationProcessRunner.resolveCommand(for: validRule) {
        case .success(let command):
            XCTAssertEqual(command.executableURL.path, "/usr/bin/shortcuts")
            XCTAssertEqual(command.arguments, ["run", "--", "Pause Music"])
        case .failure(let error):
            XCTFail("Expected valid shortcut to resolve, got \(error)")
        }

        let flagRule = AutomationRule(
            name: "Injected Flag",
            trigger: .breakStart,
            kind: .shortcut,
            payload: "--help"
        )
        if case .success = AutomationProcessRunner.resolveCommand(for: flagRule) {
            XCTFail("Expected leading-dash shortcut payload to be rejected")
        }

        let controlCharRule = AutomationRule(
            name: "Control Char",
            trigger: .breakStart,
            kind: .shortcut,
            payload: "My\u{0000}Shortcut"
        )
        if case .success = AutomationProcessRunner.resolveCommand(for: controlCharRule) {
            XCTFail("Expected NUL-containing shortcut payload to be rejected")
        }

        let newlineRule = AutomationRule(
            name: "Newline Char",
            trigger: .breakStart,
            kind: .shortcut,
            payload: "Line1\nLine2"
        )
        if case .success = AutomationProcessRunner.resolveCommand(for: newlineRule) {
            XCTFail("Expected control-character shortcut payload to be rejected")
        }
    }

    func testEnvironmentAllowlistStripsParentSecrets() {
        let parentEnv: [String: String] = [
            "PATH": "/usr/bin:/bin",
            "HOME": "/Users/tester",
            "USER": "tester",
            "LOGNAME": "tester",
            "TMPDIR": "/tmp",
            "LANG": "en_US.UTF-8",
            "AWS_SECRET_ACCESS_KEY": "top-secret",
            "GITHUB_TOKEN": "ghp_secret"
        ]

        let childEnv = AutomationProcessRunner.buildEnvironment(
            parentEnvironment: parentEnv,
            trigger: .breakStart,
            kind: .standUp,
            durationSeconds: 180
        )

        XCTAssertEqual(childEnv["PATH"], "/usr/bin:/bin")
        XCTAssertEqual(childEnv["HOME"], "/Users/tester")
        XCTAssertEqual(childEnv["USER"], "tester")
        XCTAssertEqual(childEnv["LOGNAME"], "tester")
        XCTAssertEqual(childEnv["TMPDIR"], "/tmp")
        XCTAssertEqual(childEnv["LANG"], "en_US.UTF-8")
        XCTAssertEqual(childEnv["STANDOO_EVENT"], "breakStart")
        XCTAssertEqual(childEnv["STANDOO_BREAK_KIND"], "standUp")
        XCTAssertEqual(childEnv["STANDOO_DURATION_SECONDS"], "180")
        XCTAssertNil(childEnv["AWS_SECRET_ACCESS_KEY"])
        XCTAssertNil(childEnv["GITHUB_TOKEN"])
    }

    func testSleepingShellScriptTimesOutPromptly() {
        let runner = AutomationProcessRunner(timeoutSeconds: 0.4, killGracePeriodSeconds: 0.2)
        let rule = AutomationRule(
            name: "Sleep Forever",
            trigger: .breakStart,
            kind: .shellScript,
            payload: "sleep 10"
        )

        let exp = expectation(description: "Timed out automation completes")
        let start = Date()
        var captured: AutomationExecutionResult?

        runner.run(rule: rule, trigger: .breakStart, kind: .short, durationSeconds: 20) { result in
            captured = result
            exp.fulfill()
        }

        waitForExpectations(timeout: 3.0)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 2.5)
        XCTAssertEqual(captured?.succeeded, false)
        XCTAssertEqual(captured?.timedOut, true)
    }

    func testVerboseStdoutAndStderrDoNotDeadlockAndCapStderr() {
        let maxStderr = 4_096
        let runner = AutomationProcessRunner(
            timeoutSeconds: 5.0,
            killGracePeriodSeconds: 0.5,
            maxStderrBytes: maxStderr
        )
        // Writes ~131 KiB to stdout and ~131 KiB to stderr, then exits non-zero.
        let payload = """
            head -c 131072 /dev/zero | tr '\\0' 'A'
            head -c 131072 /dev/zero | tr '\\0' 'E' >&2
            exit 1
            """
        let rule = AutomationRule(
            name: "Verbose Output",
            trigger: .breakStart,
            kind: .shellScript,
            payload: payload
        )

        let exp = expectation(description: "Verbose script finishes without pipe deadlock")
        var captured: AutomationExecutionResult?

        runner.run(rule: rule, trigger: .breakStart, kind: .short, durationSeconds: 20) { result in
            captured = result
            exp.fulfill()
        }

        waitForExpectations(timeout: 5.0)
        XCTAssertEqual(captured?.succeeded, false)
        XCTAssertEqual(captured?.timedOut, false)
        XCTAssertEqual(captured?.exitCode, 1)
        XCTAssertLessThanOrEqual(captured?.message.utf8.count ?? 0, maxStderr)
        XCTAssertGreaterThan(captured?.message.utf8.count ?? 0, 0)
    }

    func testConcurrentRulesCompleteWithoutBlocking() {
        let runner = AutomationProcessRunner(
            timeoutSeconds: 0.4,
            killGracePeriodSeconds: 0.2,
            maxConcurrentProcesses: 4
        )
        let slowRule = AutomationRule(
            name: "Slow Rule",
            trigger: .breakStart,
            kind: .shellScript,
            payload: "sleep 10"
        )
        let fastRule = AutomationRule(
            name: "Fast Rule",
            trigger: .breakStart,
            kind: .shellScript,
            payload: "echo ok"
        )

        let slowExp = expectation(description: "Slow rule times out")
        let fastExp = expectation(description: "Fast rule succeeds")
        var fastCompletedBeforeSlow = false
        var slowDone = false
        let lock = NSLock()

        runner.run(rule: slowRule, trigger: .breakStart, kind: .short, durationSeconds: 20) { result in
            lock.lock()
            slowDone = true
            lock.unlock()
            XCTAssertFalse(result.succeeded)
            XCTAssertTrue(result.timedOut)
            slowExp.fulfill()
        }

        runner.run(rule: fastRule, trigger: .breakStart, kind: .short, durationSeconds: 20) { result in
            lock.lock()
            fastCompletedBeforeSlow = !slowDone
            lock.unlock()
            XCTAssertTrue(result.succeeded)
            fastExp.fulfill()
        }

        wait(for: [fastExp, slowExp], timeout: 3.0)
        XCTAssertTrue(fastCompletedBeforeSlow)
    }

    func testDrainAvailableNonBlockingPipeReadsTruncationLimitsAndEmptyPipe() throws {
        let pipe = Pipe()
        let readHandle = pipe.fileHandleForReading
        let writeHandle = pipe.fileHandleForWriting
        defer {
            try? readHandle.close()
            try? writeHandle.close()
        }

        // Empty open pipe returns immediately without blocking
        let start = Date()
        let emptyResult = AutomationProcessRunner.drainAvailableNonBlocking(from: readHandle, maxBytes: 1024)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertTrue(emptyResult.isEmpty)
        XCTAssertLessThan(elapsed, 0.5)

        // Normal read drains written payload
        let greeting = Data("hello pipe".utf8)
        writeHandle.write(greeting)
        let drained = AutomationProcessRunner.drainAvailableNonBlocking(from: readHandle, maxBytes: 1024)
        XCTAssertEqual(drained, greeting)

        // Non-positive limits return empty data without consuming queued bytes
        let payload = Data("0123456789ABCDEF".utf8)
        writeHandle.write(payload)
        XCTAssertTrue(AutomationProcessRunner.drainAvailableNonBlocking(from: readHandle, maxBytes: 0).isEmpty)
        XCTAssertTrue(AutomationProcessRunner.drainAvailableNonBlocking(from: readHandle, maxBytes: -10).isEmpty)

        // maxBytes truncates read and leaves remaining bytes available
        let truncated = AutomationProcessRunner.drainAvailableNonBlocking(from: readHandle, maxBytes: 6)
        XCTAssertEqual(truncated, Data("012345".utf8))
        let remainder = AutomationProcessRunner.drainAvailableNonBlocking(from: readHandle, maxBytes: 1024)
        XCTAssertEqual(remainder, Data("6789ABCDEF".utf8))
    }
}
