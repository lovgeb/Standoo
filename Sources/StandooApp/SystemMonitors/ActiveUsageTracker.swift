import Darwin
import Foundation
import StandooCore

/// Samples only the active website hostname (never full URL or path) using static
/// `on run argv` AppleScript templates, non-blocking subprocess execution with a
/// 2-second watchdog timeout, generation guards, and adaptive polling backoff.
public final class ActiveUsageTracker {
    public static let shared = ActiveUsageTracker()

    private static let maxOutputBytes = 8192
    private static let killGracePeriodSeconds: TimeInterval = 1.5

    private let launchQueue = DispatchQueue(label: "com.lovgeb.Standoo.domainTracker", qos: .utility)
    private let watchdogQueue = DispatchQueue(label: "com.lovgeb.Standoo.domainTracker.watchdog", qos: .utility)
    private let stateLock = NSLock()
    private var state = BrowserDomainTrackerState()
    private var backoffState = BrowserPollBackoffState()
    private var activeProcess: Process?

    /// Invoked on the main thread when macOS returns TCC -1743 for a browser bundle identifier.
    public var onAutomationDenied: ((String) -> Void)?
    /// Invoked on the main thread when an AppleScript browser query succeeds.
    public var onAutomationSucceeded: ((String) -> Void)?

    private init() {}

    public func resetBackoff(for bundleID: String) {
        stateLock.lock()
        backoffState.reset(bundleID: bundleID)
        if state.lastSampledBundleID == bundleID {
            state = BrowserDomainTrackerState()
        }
        stateLock.unlock()
    }

    public func resetAllBackoffs() {
        stateLock.lock()
        backoffState.resetAll()
        state = BrowserDomainTrackerState()
        stateLock.unlock()
    }

    public func currentDomain(
        frontmostBundleID: String?,
        browserPreferences: [BrowserTrackingPreference],
        now: Date = Date()
    ) -> String? {
        stateLock.lock()
        if let bid = frontmostBundleID, !backoffState.canPoll(bundleID: bid, now: now) {
            let cached = (state.lastSampledBundleID == bid) ? state.cachedDomain : nil
            stateLock.unlock()
            return cached
        }
        let action = state.evaluateTick(
            frontmostBundleID: frontmostBundleID,
            browserPreferences: browserPreferences,
            now: now
        )
        stateLock.unlock()

        switch action {
        case .none(let cachedDomain):
            return cachedDomain
        case .cancelAndClear:
            cancelActiveProcess()
            return nil
        case .startQuery(let bundleID, let family, let generation, let cachedDomain, let cancelPrevious):
            if cancelPrevious {
                cancelActiveProcess()
            }
            launchQuery(bundleIdentifier: bundleID, family: family, generation: generation)
            return cachedDomain
        }
    }

    private enum FetchOutcome {
        case success(String?)
        case tccDenied
        case transientFailure
    }

    private func cancelActiveProcess() {
        stateLock.lock()
        let proc = activeProcess
        activeProcess = nil
        stateLock.unlock()

        if let proc {
            terminateWithEscalation(proc)
        }
    }

    @discardableResult
    private func terminateWithEscalation(_ proc: Process) -> DispatchWorkItem? {
        guard proc.isRunning else { return nil }
        let pid = proc.processIdentifier
        proc.terminate()
        guard pid > 0 else { return nil }
        let killWork = DispatchWorkItem { [weak proc] in
            guard let proc, proc.isRunning else { return }
            _ = Darwin.kill(pid, SIGKILL)
        }
        watchdogQueue.asyncAfter(deadline: .now() + Self.killGracePeriodSeconds, execute: killWork)
        return killWork
    }

    private static func drainAvailableNonBlocking(from handle: FileHandle, maxBytes: Int) -> Data {
        guard maxBytes > 0 else { return Data() }
        let fd = handle.fileDescriptor
        guard fd >= 0 else { return Data() }

        var collected = Data()
        var buffer = [UInt8](repeating: 0, count: min(maxBytes, 4096))

        while collected.count < maxBytes {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let pollResult = Darwin.poll(&pfd, 1, 0)
            guard pollResult > 0, (pfd.revents & Int16(POLLIN)) != 0 else {
                break
            }
            let remaining = maxBytes - collected.count
            let toRead = min(remaining, buffer.count)
            let bytesRead = Darwin.read(fd, &buffer, toRead)
            if bytesRead > 0 {
                collected.append(buffer, count: bytesRead)
            } else {
                break
            }
        }
        return collected
    }

    private func launchQuery(
        bundleIdentifier: String,
        family: BrowserTrackingPreference.BrowserFamily,
        generation: UInt64
    ) {
        guard let scriptSource = BrowserDomainTrackerState.staticAppleScript(for: family) else {
            finishQuery(generation: generation, bundleIdentifier: bundleIdentifier, outcome: .success(nil))
            return
        }

        launchQueue.async { [weak self] in
            guard let self else { return }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", scriptSource, bundleIdentifier]

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            let bufferLock = NSLock()
            var stdoutData = Data()
            var stderrData = Data()
            var didComplete = false
            var didCloseHandles = false
            var killWorkItem: DispatchWorkItem?
            let maxBytes = Self.maxOutputBytes

            let readHandle = outPipe.fileHandleForReading
            let writeHandle = outPipe.fileHandleForWriting
            let errHandle = errPipe.fileHandleForReading
            let errWriteHandle = errPipe.fileHandleForWriting

            func closeReadHandlesOnce() {
                bufferLock.lock()
                guard !didCloseHandles else {
                    bufferLock.unlock()
                    return
                }
                didCloseHandles = true
                bufferLock.unlock()
                readHandle.readabilityHandler = nil
                errHandle.readabilityHandler = nil
                try? readHandle.close()
                try? errHandle.close()
            }

            readHandle.readabilityHandler = { handle in
                bufferLock.lock()
                let closed = didCloseHandles
                bufferLock.unlock()
                guard !closed else {
                    handle.readabilityHandler = nil
                    return
                }
                guard let chunk = try? handle.read(upToCount: 4096), !chunk.isEmpty else {
                    handle.readabilityHandler = nil
                    return
                }
                bufferLock.lock()
                let remaining = maxBytes - stdoutData.count
                if remaining > 0 {
                    stdoutData.append(chunk.prefix(remaining))
                }
                bufferLock.unlock()
            }
            errHandle.readabilityHandler = { handle in
                bufferLock.lock()
                let closed = didCloseHandles
                bufferLock.unlock()
                guard !closed else {
                    handle.readabilityHandler = nil
                    return
                }
                guard let chunk = try? handle.read(upToCount: 4096), !chunk.isEmpty else {
                    handle.readabilityHandler = nil
                    return
                }
                bufferLock.lock()
                let remaining = maxBytes - stderrData.count
                if remaining > 0 {
                    stderrData.append(chunk.prefix(remaining))
                }
                bufferLock.unlock()
            }

            let watchdog = DispatchWorkItem { [weak self, weak proc] in
                bufferLock.lock()
                guard !didComplete else {
                    bufferLock.unlock()
                    return
                }
                didComplete = true
                bufferLock.unlock()

                closeReadHandlesOnce()
                if let proc {
                    let killWork = self?.terminateWithEscalation(proc)
                    bufferLock.lock()
                    killWorkItem = killWork
                    bufferLock.unlock()
                }
                self?.clearActiveProcessIfMatching(proc)
                self?.finishQuery(generation: generation, bundleIdentifier: bundleIdentifier, outcome: .transientFailure)
            }

            proc.terminationHandler = { [weak self] finishedProc in
                watchdog.cancel()

                bufferLock.lock()
                let pendingKill = killWorkItem
                killWorkItem = nil
                if didComplete {
                    bufferLock.unlock()
                    pendingKill?.cancel()
                    closeReadHandlesOnce()
                    return
                }
                didComplete = true
                let remainingOutBudget = max(0, maxBytes - stdoutData.count)
                let remainingErrBudget = max(0, maxBytes - stderrData.count)
                bufferLock.unlock()

                pendingKill?.cancel()
                readHandle.readabilityHandler = nil
                errHandle.readabilityHandler = nil
                let remainingOut = Self.drainAvailableNonBlocking(from: readHandle, maxBytes: remainingOutBudget)
                let remainingErr = Self.drainAvailableNonBlocking(from: errHandle, maxBytes: remainingErrBudget)
                closeReadHandlesOnce()

                bufferLock.lock()
                if !remainingOut.isEmpty {
                    let rem = maxBytes - stdoutData.count
                    if rem > 0 {
                        stdoutData.append(remainingOut.prefix(rem))
                    }
                }
                if !remainingErr.isEmpty {
                    let rem = maxBytes - stderrData.count
                    if rem > 0 {
                        stderrData.append(remainingErr.prefix(rem))
                    }
                }
                let finalOut = stdoutData
                let finalErr = stderrData
                bufferLock.unlock()

                self?.clearActiveProcessIfMatching(finishedProc)

                guard finishedProc.terminationStatus == 0 else {
                    let stderrText = String(data: finalErr, encoding: .utf8) ?? ""
                    let kind = AutomationErrorClassifier.classify(stderr: stderrText, exitCode: finishedProc.terminationStatus)
                    self?.finishQuery(
                        generation: generation,
                        bundleIdentifier: bundleIdentifier,
                        outcome: kind == .tccDenied ? .tccDenied : .transientFailure
                    )
                    return
                }

                let raw = String(data: finalOut, encoding: .utf8) ?? ""
                let domain = BrowserDomainTrackerState.extractHostname(from: raw)
                self?.finishQuery(generation: generation, bundleIdentifier: bundleIdentifier, outcome: .success(domain))
            }

            self.stateLock.lock()
            let stillCurrent = (self.state.generation == generation)
            if stillCurrent {
                self.activeProcess = proc
            }
            self.stateLock.unlock()

            guard stillCurrent else {
                readHandle.readabilityHandler = nil
                errHandle.readabilityHandler = nil
                try? readHandle.close()
                try? errHandle.close()
                try? writeHandle.close()
                try? errWriteHandle.close()
                return
            }

            do {
                try proc.run()
                try? writeHandle.close()
                try? errWriteHandle.close()
                self.watchdogQueue.asyncAfter(
                    deadline: .now() + BrowserDomainTrackerState.queryTimeoutSeconds,
                    execute: watchdog
                )
            } catch {
                watchdog.cancel()
                readHandle.readabilityHandler = nil
                errHandle.readabilityHandler = nil
                try? readHandle.close()
                try? errHandle.close()
                try? writeHandle.close()
                try? errWriteHandle.close()
                self.clearActiveProcessIfMatching(proc)
                self.finishQuery(generation: generation, bundleIdentifier: bundleIdentifier, outcome: .transientFailure)
            }
        }
    }

    private func clearActiveProcessIfMatching(_ proc: Process?) {
        guard let proc else { return }
        stateLock.lock()
        if activeProcess === proc {
            activeProcess = nil
        }
        stateLock.unlock()
    }

    private func finishQuery(generation: UInt64, bundleIdentifier: String, outcome: FetchOutcome) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            switch outcome {
            case .success(let domain):
                self.state.completeQuery(generation: generation, result: .success(domain: domain))
                self.backoffState.recordSuccess(bundleID: bundleIdentifier)
            case .tccDenied:
                self.state.completeQuery(generation: generation, result: .failure)
                self.backoffState.recordTCCDenied(bundleID: bundleIdentifier)
            case .transientFailure:
                self.state.completeQuery(generation: generation, result: .failure)
                self.backoffState.recordTransientFailure(bundleID: bundleIdentifier, now: Date())
            }
            self.stateLock.unlock()

            switch outcome {
            case .success:
                self.onAutomationSucceeded?(bundleIdentifier)
            case .tccDenied:
                self.onAutomationDenied?(bundleIdentifier)
            case .transientFailure:
                break
            }
        }
    }
}
