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
    private var activeProcess: Process?

    private init() {}

    public func currentDomain(
        frontmostBundleID: String?,
        browserPreferences: [BrowserTrackingPreference],
        now: Date = Date()
    ) -> String? {
        stateLock.lock()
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
            finishQuery(generation: generation, result: .success(domain: nil))
            return
        }

        launchQueue.async { [weak self] in
            guard let self else { return }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", scriptSource, bundleIdentifier]

            let outPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = FileHandle.nullDevice

            let bufferLock = NSLock()
            var stdoutData = Data()
            var didComplete = false

            let readHandle = outPipe.fileHandleForReading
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

            let watchdog = DispatchWorkItem { [weak self, weak proc] in
                bufferLock.lock()
                guard !didComplete else {
                    bufferLock.unlock()
                    return
                }
                didComplete = true
                bufferLock.unlock()

                readHandle.readabilityHandler = nil
                if let proc, proc.isRunning {
                    proc.terminate()
                }
                self?.clearActiveProcessIfMatching(proc)
                self?.finishQuery(generation: generation, result: .failure)
            }

            proc.terminationHandler = { [weak self] finishedProc in
                watchdog.cancel()
                readHandle.readabilityHandler = nil
                let remaining = readHandle.availableData

                bufferLock.lock()
                guard !didComplete else {
                    bufferLock.unlock()
                    return
                }
                didComplete = true
                if !remaining.isEmpty {
                    stdoutData.append(remaining)
                }
                let finalData = stdoutData
                bufferLock.unlock()

                self?.clearActiveProcessIfMatching(finishedProc)

                guard finishedProc.terminationStatus == 0,
                      let raw = String(data: finalData, encoding: .utf8) else {
                    self?.finishQuery(generation: generation, result: .failure)
                    return
                }

                let domain = BrowserDomainTrackerState.extractHostname(from: raw)
                self?.finishQuery(generation: generation, result: .success(domain: domain))
            }

            self.stateLock.lock()
            let stillCurrent = (self.state.generation == generation)
            if stillCurrent {
                self.activeProcess = proc
            }
            self.stateLock.unlock()

            guard stillCurrent else {
                readHandle.readabilityHandler = nil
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
                self.clearActiveProcessIfMatching(proc)
                self.finishQuery(generation: generation, result: .failure)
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

    private func finishQuery(generation: UInt64, result: BrowserDomainTrackerState.QueryResult) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            self.state.completeQuery(generation: generation, result: result)
            self.stateLock.unlock()
        }
    }
}
