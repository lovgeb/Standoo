import Foundation
import StandooCore

/// Samples only the active website hostname (never full URL or path) using static
/// `on run argv` AppleScript templates, non-blocking subprocess execution with a
/// 2-second watchdog timeout, generation guards, and adaptive polling backoff.
public final class ActiveUsageTracker {
    public static let shared = ActiveUsageTracker()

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

        if let proc, proc.isRunning {
            proc.terminate()
        }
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

            let readHandle = outPipe.fileHandleForReading
            let errHandle = errPipe.fileHandleForReading
            readHandle.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                bufferLock.lock()
                stdoutData.append(chunk)
                bufferLock.unlock()
            }
            errHandle.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                bufferLock.lock()
                stderrData.append(chunk)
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

                readHandle.readabilityHandler = nil
                errHandle.readabilityHandler = nil
                if let proc, proc.isRunning {
                    proc.terminate()
                }
                self?.clearActiveProcessIfMatching(proc)
                self?.finishQuery(generation: generation, bundleIdentifier: bundleIdentifier, outcome: .transientFailure)
            }

            proc.terminationHandler = { [weak self] finishedProc in
                watchdog.cancel()
                readHandle.readabilityHandler = nil
                errHandle.readabilityHandler = nil
                let remainingOut = readHandle.availableData
                let remainingErr = errHandle.availableData

                bufferLock.lock()
                guard !didComplete else {
                    bufferLock.unlock()
                    return
                }
                didComplete = true
                if !remainingOut.isEmpty {
                    stdoutData.append(remainingOut)
                }
                if !remainingErr.isEmpty {
                    stderrData.append(remainingErr)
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
                return
            }

            do {
                try proc.run()
                self.watchdogQueue.asyncAfter(
                    deadline: .now() + BrowserDomainTrackerState.queryTimeoutSeconds,
                    execute: watchdog
                )
            } catch {
                watchdog.cancel()
                readHandle.readabilityHandler = nil
                errHandle.readabilityHandler = nil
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
