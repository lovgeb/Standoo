import Foundation

/// Pure-Foundation state machine for browser domain polling cache, generation tokens,
/// allowlisted static AppleScript templates, and adaptive polling backoff.
public struct BrowserDomainTrackerState: Equatable {
    public enum TickAction: Equatable {
        case none(cachedDomain: String?)
        case cancelAndClear
        case startQuery(
            bundleIdentifier: String,
            family: BrowserTrackingPreference.BrowserFamily,
            generation: UInt64,
            cachedDomain: String?,
            cancelPrevious: Bool
        )
    }

    public enum QueryResult: Equatable {
        case success(domain: String?)
        case failure
    }

    public static let initialInterval: TimeInterval = 10.0
    public static let maxUnchangedInterval: TimeInterval = 30.0
    public static let maxFailureInterval: TimeInterval = 60.0
    public static let queryTimeoutSeconds: TimeInterval = 2.0

    public private(set) var cachedDomain: String?
    public private(set) var lastSampledBundleID: String?
    public private(set) var generation: UInt64 = 0
    public private(set) var isQueryInFlight: Bool = false
    public private(set) var lastSampleDate: Date = .distantPast
    public private(set) var currentInterval: TimeInterval = BrowserDomainTrackerState.initialInterval

    public init() {}

    public mutating func evaluateTick(
        frontmostBundleID: String?,
        browserPreferences: [BrowserTrackingPreference],
        now: Date
    ) -> TickAction {
        guard let bid = frontmostBundleID,
            let canonical = BrowserTrackingPreference.allowedBrowsersByBundleID[bid],
            canonical.family != .firefox,
            browserPreferences.contains(where: { $0.bundleIdentifier == bid && $0.isEnabled })
        else {
            let hadState = cachedDomain != nil || lastSampledBundleID != nil || isQueryInFlight
            if hadState {
                generation &+= 1
                cachedDomain = nil
                lastSampledBundleID = nil
                isQueryInFlight = false
                lastSampleDate = .distantPast
                currentInterval = Self.initialInterval
                return .cancelAndClear
            }
            return .none(cachedDomain: nil)
        }

        var cancelPrevious = false
        if bid != lastSampledBundleID {
            generation &+= 1
            cachedDomain = nil
            lastSampledBundleID = bid
            isQueryInFlight = false
            lastSampleDate = .distantPast
            currentInterval = Self.initialInterval
            cancelPrevious = true
        }

        if now.timeIntervalSince(lastSampleDate) >= currentInterval && !isQueryInFlight {
            lastSampleDate = now
            isQueryInFlight = true
            return .startQuery(
                bundleIdentifier: canonical.bundleIdentifier,
                family: canonical.family,
                generation: generation,
                cachedDomain: cachedDomain,
                cancelPrevious: cancelPrevious
            )
        }

        return .none(cachedDomain: cachedDomain)
    }

    public mutating func completeQuery(generation completedGeneration: UInt64, result: QueryResult) {
        guard completedGeneration == generation else {
            return
        }
        isQueryInFlight = false
        switch result {
        case .success(let domain):
            if domain == cachedDomain {
                currentInterval = min(Self.maxUnchangedInterval, currentInterval * 2.0)
            } else {
                cachedDomain = domain
                currentInterval = Self.initialInterval
            }
        case .failure:
            currentInterval = min(Self.maxFailureInterval, max(Self.initialInterval, currentInterval * 2.0))
        }
    }

    /// Returns a static `on run argv` AppleScript template with zero string interpolation.
    /// Note: Safari's AppleScript dictionary does not expose a Private Browsing window flag
    /// without additional Accessibility permissions.
    public static func staticAppleScript(for family: BrowserTrackingPreference.BrowserFamily) -> String? {
        switch family {
        case .safari:
            return """
                on run argv
                    set targetBundleID to item 1 of argv
                    if application id targetBundleID is running then
                        tell application id targetBundleID
                            if (count of documents) > 0 then
                                return URL of front document
                            end if
                        end tell
                    end if
                    return ""
                end run
                """
        case .chromium:
            return """
                on run argv
                    set targetBundleID to item 1 of argv
                    if application id targetBundleID is running then
                        tell application id targetBundleID
                            if (count of windows) > 0 then
                                try
                                    if mode of front window is "incognito" then return ""
                                end try
                                return URL of active tab of front window
                            end if
                        end tell
                    end if
                    return ""
                end run
                """
        case .firefox:
            return nil
        }
    }

    public static func extractHostname(from rawOutput: String) -> String? {
        let trimmed = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
            let url = URL(string: trimmed),
            let host = url.host?.lowercased(),
            !host.isEmpty
        else {
            return nil
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
