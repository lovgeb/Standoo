import Dispatch
import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

public struct AutomationExecutionResult: Equatable, Sendable {
    public let succeeded: Bool
    public let message: String
    public let timedOut: Bool
    public let exitCode: Int32?

    public init(succeeded: Bool, message: String, timedOut: Bool = false, exitCode: Int32? = nil) {
        self.succeeded = succeeded
        self.message = message
        self.timedOut = timedOut
        self.exitCode = exitCode
    }
}

public enum AutomationValidationError: Error, LocalizedError, Equatable {
    case emptyPayload
    case invalidShortcutName(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPayload:
            return "Automation payload is empty."
        case .invalidShortcutName(let reason):
            return "Invalid shortcut name: \(reason)"
        }
    }
}

/// Executes automation rules in child processes with non-blocking timeouts,
/// drained/bounded pipes, shortcut argument validation, allowlisted environments,
/// and bounded concurrency.
public final class AutomationProcessRunner {
    public static let allowedEnvironmentKeys: Set<String> = [
        "PATH",
        "HOME",
        "USER",
        "LOGNAME",
        "TMPDIR",
        "LANG"
    ]

    public static let defaultTimeoutSeconds: TimeInterval = 15.0
    public static let defaultKillGracePeriodSeconds: TimeInterval = 2.0
    public static let defaultMaxStderrBytes: Int = 65_536
    public static let defaultMaxConcurrentProcesses: Int = 4

    public let timeoutSeconds: TimeInterval
    public let killGracePeriodSeconds: TimeInterval
    public let maxStderrBytes: Int
    public let maxConcurrentProcesses: Int

    private let coordinatorQueue = DispatchQueue(label: "com.lovgeb.Standoo.automations.coordinator")
    private let timeoutQueue = DispatchQueue(
        label: "com.lovgeb.Standoo.automations.timeout",
        qos: .utility,
        attributes: .concurrent
    )
    private var activeCount: Int = 0
    private var pendingTasks: [() -> Void] = []

    public init(
        timeoutSeconds: TimeInterval = AutomationProcessRunner.defaultTimeoutSeconds,
        killGracePeriodSeconds: TimeInterval = AutomationProcessRunner.defaultKillGracePeriodSeconds,
        maxStderrBytes: Int = AutomationProcessRunner.defaultMaxStderrBytes,
        maxConcurrentProcesses: Int = AutomationProcessRunner.defaultMaxConcurrentProcesses
    ) {
        self.timeoutSeconds = max(0.05, timeoutSeconds)
        self.killGracePeriodSeconds = max(0.05, killGracePeriodSeconds)
        self.maxStderrBytes = max(1, maxStderrBytes)
        self.maxConcurrentProcesses = max(1, maxConcurrentProcesses)
    }

    public static func validateShortcutPayload(_ payload: String) -> AutomationValidationError? {
        if payload.isEmpty {
            return .emptyPayload
        }
        if payload.hasPrefix("-") {
            return .invalidShortcutName("must not start with '-'")
        }
        if payload.unicodeScalars.contains(where: { $0.value == 0 || CharacterSet.controlCharacters.contains($0) }) {
            return .invalidShortcutName("must not contain NUL or control characters")
        }
        return nil
    }

    public static func resolveCommand(
        for rule: AutomationRule
    ) -> Result<(executableURL: URL, arguments: [String]), AutomationValidationError> {
        let payload = rule.payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payload.isEmpty else {
            return .failure(.emptyPayload)
        }

        switch rule.kind {
        case .shortcut:
            if let validationError = validateShortcutPayload(payload) {
                return .failure(validationError)
            }
            return .success((URL(fileURLWithPath: "/usr/bin/shortcuts"), ["run", "--", payload]))
        case .appleScript:
            return .success((URL(fileURLWithPath: "/usr/bin/osascript"), ["-e", payload]))
        case .shellScript:
            #if os(macOS)
                return .success((URL(fileURLWithPath: "/bin/zsh"), ["-c", payload]))
            #else
                return .success((URL(fileURLWithPath: "/bin/sh"), ["-c", payload]))
            #endif
        }
    }

    public static func buildEnvironment(
        parentEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        trigger: AutomationTrigger,
        kind: BreakKind,
        durationSeconds: Int
    ) -> [String: String] {
        var env: [String: String] = [:]
        for key in allowedEnvironmentKeys {
            if let value = parentEnvironment[key] {
                env[key] = value
            }
        }
        env["STANDOO_EVENT"] = trigger.rawValue
        env["STANDOO_BREAK_KIND"] = kind.kindKey
        env["STANDOO_DURATION_SECONDS"] = String(durationSeconds)
        return env
    }

    public func run(
        rule: AutomationRule,
        trigger: AutomationTrigger,
        kind: BreakKind,
        durationSeconds: Int,
        parentEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        completion: @escaping (AutomationExecutionResult) -> Void
    ) {
        coordinatorQueue.async { [weak self] in
            guard let self = self else {
                completion(AutomationExecutionResult(succeeded: false, message: "Executor released"))
                return
            }

            let task: () -> Void = { [weak self] in
                guard let self = self else {
                    completion(AutomationExecutionResult(succeeded: false, message: "Executor released"))
                    return
                }
                self.startProcess(
                    rule: rule,
                    trigger: trigger,
                    kind: kind,
                    durationSeconds: durationSeconds,
                    parentEnvironment: parentEnvironment,
                    completion: completion
                )
            }

            if self.activeCount < self.maxConcurrentProcesses {
                self.activeCount += 1
                task()
            } else {
                self.pendingTasks.append(task)
            }
        }
    }

    private func releaseSlotAndStartNext() {
        coordinatorQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.pendingTasks.isEmpty {
                let next = self.pendingTasks.removeFirst()
                next()
            } else {
                self.activeCount = max(0, self.activeCount - 1)
            }
        }
    }

    private func startProcess(
        rule: AutomationRule,
        trigger: AutomationTrigger,
        kind: BreakKind,
        durationSeconds: Int,
        parentEnvironment: [String: String],
        completion: @escaping (AutomationExecutionResult) -> Void
    ) {
        let resolved: (executableURL: URL, arguments: [String])
        switch Self.resolveCommand(for: rule) {
        case .success(let command):
            resolved = command
        case .failure(let error):
            releaseSlotAndStartNext()
            completion(AutomationExecutionResult(succeeded: false, message: error.localizedDescription))
            return
        }

        let proc = Process()
        proc.executableURL = resolved.executableURL
        proc.arguments = resolved.arguments
        proc.environment = Self.buildEnvironment(
            parentEnvironment: parentEnvironment,
            trigger: trigger,
            kind: kind,
            durationSeconds: durationSeconds
        )
        proc.standardOutput = FileHandle.nullDevice

        let errPipe = Pipe()
        let errReadHandle = errPipe.fileHandleForReading
        let errWriteHandle = errPipe.fileHandleForWriting
        proc.standardError = errPipe

        final class RunState {
            let lock = NSLock()
            var stderrBuffer = Data()
            var didComplete = false
            var didTimeout = false
            var killWorkItem: DispatchWorkItem?
            var isolatedProcessGroup = false
        }

        let state = RunState()
        let maxBytes = self.maxStderrBytes
        let timeoutSec = self.timeoutSeconds
        let graceSec = self.killGracePeriodSeconds

        errReadHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            state.lock.lock()
            let remaining = maxBytes - state.stderrBuffer.count
            if remaining > 0 {
                state.stderrBuffer.append(chunk.prefix(remaining))
            }
            state.lock.unlock()
        }

        let timeoutWorkItem = DispatchWorkItem { [weak self] in
            state.lock.lock()
            if state.didComplete {
                state.lock.unlock()
                return
            }
            state.didTimeout = true
            let useProcessGroup = state.isolatedProcessGroup
            state.lock.unlock()

            if proc.isRunning {
                let pid = proc.processIdentifier
                if useProcessGroup && pid > 0 {
                    Self.sendSignal(SIGTERM, toProcessGroup: pid)
                } else {
                    proc.terminate()
                }
                let killWork = DispatchWorkItem {
                    state.lock.lock()
                    let alreadyDone = state.didComplete
                    state.lock.unlock()
                    guard !alreadyDone else { return }
                    if proc.isRunning && pid > 0 {
                        if useProcessGroup {
                            Self.sendSignal(SIGKILL, toProcessGroup: pid)
                        } else {
                            Self.sendSignal(SIGKILL, toProcess: pid)
                        }
                    }
                }
                state.lock.lock()
                if !state.didComplete {
                    state.killWorkItem = killWork
                    state.lock.unlock()
                    self?.timeoutQueue.asyncAfter(deadline: .now() + graceSec, execute: killWork)
                } else {
                    state.lock.unlock()
                }
            }
        }

        let finish: (AutomationExecutionResult) -> Void = { [weak self] result in
            self?.releaseSlotAndStartNext()
            completion(result)
        }

        proc.terminationHandler = { [weak self] terminatedProcess in
            timeoutWorkItem.cancel()

            state.lock.lock()
            if state.didComplete {
                state.lock.unlock()
                return
            }
            state.didComplete = true
            let timedOut = state.didTimeout
            let pendingKill = state.killWorkItem
            state.killWorkItem = nil
            let remainingBudget = max(0, maxBytes - state.stderrBuffer.count)
            state.lock.unlock()

            pendingKill?.cancel()
            errReadHandle.readabilityHandler = nil

            // Drain any remaining kernel-buffered stderr bytes without blocking.
            let tailData = Self.drainAvailableNonBlocking(from: errReadHandle, maxBytes: remainingBudget)
            try? errReadHandle.close()

            state.lock.lock()
            if !tailData.isEmpty {
                let remaining = maxBytes - state.stderrBuffer.count
                if remaining > 0 {
                    state.stderrBuffer.append(tailData.prefix(remaining))
                }
            }
            let capturedStderr = state.stderrBuffer
            state.lock.unlock()

            let status = terminatedProcess.terminationStatus
            let result: AutomationExecutionResult
            if timedOut {
                let formattedTimeout = Self.formatTimeout(timeoutSec)
                result = AutomationExecutionResult(
                    succeeded: false,
                    message: "Timed out after \(formattedTimeout)",
                    timedOut: true,
                    exitCode: status
                )
            } else if status == 0 {
                result = AutomationExecutionResult(
                    succeeded: true,
                    message: "Completed",
                    timedOut: false,
                    exitCode: 0
                )
            } else {
                let errText =
                    String(data: capturedStderr, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                result = AutomationExecutionResult(
                    succeeded: false,
                    message: errText.isEmpty ? "Exit code \(status)" : errText,
                    timedOut: false,
                    exitCode: status
                )
            }

            _ = self
            finish(result)
        }

        do {
            try proc.run()
            let isIsolatedGroup = Self.isIsolatedProcessGroup(pid: proc.processIdentifier)
            state.lock.lock()
            state.isolatedProcessGroup = isIsolatedGroup
            state.lock.unlock()
            try? errWriteHandle.close()
            timeoutQueue.asyncAfter(deadline: .now() + timeoutSec, execute: timeoutWorkItem)
        } catch {
            timeoutWorkItem.cancel()
            errReadHandle.readabilityHandler = nil
            try? errReadHandle.close()
            try? errWriteHandle.close()

            state.lock.lock()
            let alreadyDone = state.didComplete
            state.didComplete = true
            let pendingKill = state.killWorkItem
            state.killWorkItem = nil
            state.lock.unlock()
            pendingKill?.cancel()

            if !alreadyDone {
                finish(AutomationExecutionResult(succeeded: false, message: error.localizedDescription))
            }
        }
    }

    private static func drainAvailableNonBlocking(
        from handle: FileHandle,
        maxBytes: Int
    ) -> Data {
        guard maxBytes > 0 else { return Data() }
        let fd = handle.fileDescriptor
        guard fd >= 0 else { return Data() }
        var collected = Data()
        var temp = [UInt8](repeating: 0, count: 4096)

        while collected.count < maxBytes {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            #if canImport(Darwin)
                let pollResult = Darwin.poll(&pfd, 1, 0)
            #elseif canImport(Glibc)
                let pollResult = Glibc.poll(&pfd, 1, 0)
            #else
                let pollResult: Int32 = 0
            #endif
            guard pollResult > 0, (pfd.revents & Int16(POLLIN)) != 0 else {
                break
            }
            let toRead = min(temp.count, maxBytes - collected.count)
            #if canImport(Darwin)
                let bytesRead = Darwin.read(fd, &temp, toRead)
            #elseif canImport(Glibc)
                let bytesRead = Glibc.read(fd, &temp, toRead)
            #else
                let bytesRead = 0
            #endif
            guard bytesRead > 0 else { break }
            collected.append(contentsOf: temp[0..<bytesRead])
        }
        return collected
    }

    private static func isIsolatedProcessGroup(pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        #if canImport(Darwin)
            let pgid = Darwin.getpgid(pid)
            let selfPgid = Darwin.getpgid(0)
            return pgid == pid && pgid > 0 && pgid != selfPgid
        #elseif canImport(Glibc)
            let pgid = Glibc.getpgid(pid)
            let selfPgid = Glibc.getpgid(0)
            return pgid == pid && pgid > 0 && pgid != selfPgid
        #else
            return false
        #endif
    }

    private static func sendSignal(_ signal: Int32, toProcessGroup pgid: Int32) {
        guard pgid > 0 else { return }
        #if canImport(Darwin)
            _ = Darwin.kill(-pgid, signal)
        #elseif canImport(Glibc)
            _ = Glibc.kill(-pgid, signal)
        #endif
    }

    private static func sendSignal(_ signal: Int32, toProcess pid: Int32) {
        guard pid > 0 else { return }
        #if canImport(Darwin)
            _ = Darwin.kill(pid, signal)
        #elseif canImport(Glibc)
            _ = Glibc.kill(pid, signal)
        #endif
    }

    private static func formatTimeout(_ seconds: TimeInterval) -> String {
        if seconds.rounded() == seconds {
            return "\(Int(seconds))s"
        }
        return String(format: "%.1fs", seconds)
    }
}
