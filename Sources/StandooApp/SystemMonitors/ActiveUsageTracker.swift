import Foundation
import StandooCore

/// Samples only the active website hostname (never full URL or path) at a low 5-second interval
/// for browsers explicitly enabled in Settings → Stats.
public final class ActiveUsageTracker {
    public static let shared = ActiveUsageTracker()

    private let queue = DispatchQueue(label: "com.lovgeb.Standoo.domainTracker", qos: .utility)
    private var lastSampleDate: Date = .distantPast
    private var cachedDomain: String?
    private var lastSampledBundleID: String?
    private var isQueryInFlight: Bool = false
    private var backoffState = BrowserPollBackoffState()

    /// Invoked on the main thread when macOS returns TCC -1743 for a browser bundle identifier.
    public var onAutomationDenied: ((String) -> Void)?
    /// Invoked on the main thread when an AppleScript browser query succeeds.
    public var onAutomationSucceeded: ((String) -> Void)?

    private init() {}

    public func resetBackoff(for bundleID: String) {
        backoffState.reset(bundleID: bundleID)
        if lastSampledBundleID == bundleID {
            lastSampleDate = .distantPast
        }
    }

    public func resetAllBackoffs() {
        backoffState.resetAll()
        lastSampleDate = .distantPast
    }

    public func currentDomain(
        frontmostBundleID: String?,
        browserPreferences: [BrowserTrackingPreference],
        now: Date = Date()
    ) -> String? {
        guard let bid = frontmostBundleID,
              let pref = browserPreferences.first(where: { $0.bundleIdentifier == bid && $0.isEnabled }) else {
            cachedDomain = nil
            lastSampledBundleID = nil
            return nil
        }

        if bid != lastSampledBundleID {
            cachedDomain = nil
            lastSampledBundleID = bid
            lastSampleDate = .distantPast
        }

        guard backoffState.canPoll(bundleID: bid, now: now) else {
            return cachedDomain
        }

        if now.timeIntervalSince(lastSampleDate) >= 5.0 && !isQueryInFlight {
            lastSampleDate = now
            isQueryInFlight = true
            let family = pref.family
            let bundleID = pref.bundleIdentifier
            queue.async { [weak self] in
                let outcome = Self.fetchHostname(bundleIdentifier: bundleID, family: family)
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.isQueryInFlight = false
                    switch outcome {
                    case .success(let domain):
                        self.cachedDomain = domain
                        self.backoffState.recordSuccess(bundleID: bundleID)
                        self.onAutomationSucceeded?(bundleID)
                    case .tccDenied:
                        self.cachedDomain = nil
                        self.backoffState.recordTCCDenied(bundleID: bundleID)
                        self.onAutomationDenied?(bundleID)
                    case .transientFailure:
                        self.cachedDomain = nil
                        self.backoffState.recordTransientFailure(bundleID: bundleID, now: Date())
                    }
                }
            }
        }

        return cachedDomain
    }

    private enum FetchOutcome {
        case success(String?)
        case tccDenied
        case transientFailure
    }

    private static func fetchHostname(bundleIdentifier: String, family: BrowserTrackingPreference.BrowserFamily) -> FetchOutcome {
        let escapedBundleID = bundleIdentifier
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let scriptSource: String
        switch family {
        case .safari:
            scriptSource = """
            if application id "\(escapedBundleID)" is running then
                tell application id "\(escapedBundleID)"
                    if (count of documents) > 0 then
                        return URL of front document
                    end if
                end tell
            end if
            return ""
            """
        case .chromium:
            scriptSource = """
            if application id "\(escapedBundleID)" is running then
                tell application id "\(escapedBundleID)"
                    if (count of windows) > 0 then
                        return URL of active tab of front window
                    end if
                end tell
            end if
            return ""
            """
        case .firefox:
            return .success(nil)
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", scriptSource]
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        do {
            try proc.run()
            proc.waitUntilExit()
            let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            guard proc.terminationStatus == 0 else {
                let stderrText = String(data: stderrData, encoding: .utf8) ?? ""
                let kind = AutomationErrorClassifier.classify(stderr: stderrText, exitCode: proc.terminationStatus)
                return kind == .tccDenied ? .tccDenied : .transientFailure
            }
            let raw = String(data: stdoutData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !raw.isEmpty, let url = URL(string: raw), let host = url.host?.lowercased() else {
                return .success(nil)
            }
            return .success(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
        } catch {
            return .transientFailure
        }
    }
}
