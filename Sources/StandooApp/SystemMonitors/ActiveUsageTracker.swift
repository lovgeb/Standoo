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

    private init() {}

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

        if now.timeIntervalSince(lastSampleDate) >= 5.0 && !isQueryInFlight {
            lastSampleDate = now
            isQueryInFlight = true
            let family = pref.family
            let appName = pref.displayName
            queue.async { [weak self] in
                let domain = Self.fetchHostname(appName: appName, family: family)
                DispatchQueue.main.async {
                    self?.cachedDomain = domain
                    self?.isQueryInFlight = false
                }
            }
        }

        return cachedDomain
    }

    private static func fetchHostname(appName: String, family: BrowserTrackingPreference.BrowserFamily) -> String? {
        let scriptSource: String
        switch family {
        case .safari:
            scriptSource = """
            if application "\(appName)" is running then
                tell application "\(appName)"
                    if (count of documents) > 0 then
                        return URL of front document
                    end if
                end tell
            end if
            return ""
            """
        case .chromium:
            scriptSource = """
            if application "\(appName)" is running then
                tell application "\(appName)"
                    if (count of windows) > 0 then
                        return URL of active tab of front window
                    end if
                end tell
            end if
            return ""
            """
        case .firefox:
            return nil
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", scriptSource]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()

        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
            let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !raw.isEmpty, let url = URL(string: raw), let host = url.host?.lowercased() else {
                return nil
            }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        } catch {
            return nil
        }
    }
}
