import Foundation

public enum AutomationScriptErrorKind: Equatable {
    case tccDenied
    case transientFailure
}

public enum AutomationErrorClassifier {
    /// Detects macOS TCC Apple Events authorization denial (-1743 / "Not authorized to send Apple events").
    public static func classify(stderr: String, exitCode: Int32) -> AutomationScriptErrorKind {
        let lower = stderr.lowercased()
        let isTCCDenied =
            lower.contains("-1743")
            || lower.contains("not authorized to send apple events")
            || lower.contains("not authorised to send apple events")
            || lower.contains("errAEEventNotPermitted".lowercased())
        if isTCCDenied {
            return .tccDenied
        }
        return .transientFailure
    }
}

/// Pure Foundation per-browser polling backoff state used by ActiveUsageTracker.
public struct BrowserPollBackoffState: Equatable {
    public private(set) var deniedBundleIDs: Set<String> = []
    private var failureCounts: [String: Int] = [:]
    private var nextAllowedDate: [String: Date] = [:]

    public let baseIntervalSeconds: TimeInterval
    public let maxBackoffSeconds: TimeInterval

    public init(baseIntervalSeconds: TimeInterval = 5.0, maxBackoffSeconds: TimeInterval = 300.0) {
        self.baseIntervalSeconds = baseIntervalSeconds
        self.maxBackoffSeconds = maxBackoffSeconds
    }

    public func canPoll(bundleID: String, now: Date) -> Bool {
        if deniedBundleIDs.contains(bundleID) {
            return false
        }
        if let allowed = nextAllowedDate[bundleID], now < allowed {
            return false
        }
        return true
    }

    public mutating func recordSuccess(bundleID: String) {
        deniedBundleIDs.remove(bundleID)
        failureCounts[bundleID] = nil
        nextAllowedDate[bundleID] = nil
    }

    public mutating func recordTCCDenied(bundleID: String) {
        deniedBundleIDs.insert(bundleID)
        failureCounts[bundleID] = nil
        nextAllowedDate[bundleID] = nil
    }

    @discardableResult
    public mutating func recordTransientFailure(bundleID: String, now: Date) -> TimeInterval {
        let count = (failureCounts[bundleID] ?? 0) + 1
        failureCounts[bundleID] = count
        let exponent = min(count - 1, 10)
        let delay = min(maxBackoffSeconds, baseIntervalSeconds * pow(2.0, Double(exponent)))
        nextAllowedDate[bundleID] = now.addingTimeInterval(delay)
        return delay
    }

    public mutating func reset(bundleID: String) {
        deniedBundleIDs.remove(bundleID)
        failureCounts[bundleID] = nil
        nextAllowedDate[bundleID] = nil
    }

    public mutating func resetAll() {
        deniedBundleIDs.removeAll()
        failureCounts.removeAll()
        nextAllowedDate.removeAll()
    }
}
