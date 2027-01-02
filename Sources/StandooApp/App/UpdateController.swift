import AppKit
import Foundation
import Observation
import StandooCore

public enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case updateAvailable(version: SemanticVersion, releaseURL: URL, releaseNotes: String?)
    case failed(String)
}

@MainActor
@Observable
public final class UpdateController {
    public private(set) var state: UpdateCheckState = .idle
    public private(set) var lastCheckedAt: Date?
    public private(set) var lastFailureTechnicalDetails: String?

    @ObservationIgnored private let releasesEndpoint = URL(string: "https://api.github.com/repos/lovgeb/Standoo/releases/latest")!
    @ObservationIgnored private let releasesPageURL = URL(string: "https://github.com/lovgeb/Standoo/releases")!
    @ObservationIgnored private let eTagDefaultsKey = "com.lovgeb.Standoo.lastReleasesETag"
    @ObservationIgnored private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public var currentVersionString: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    public var currentBuildString: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    public var formattedVersionBadge: String {
        "v\(currentVersionString) (\(currentBuildString))"
    }

    public var availableUpdateVersion: SemanticVersion? {
        if case .updateAvailable(let version, _, _) = state {
            return version
        }
        return nil
    }

    public var availableUpdateURL: URL? {
        if case .updateAvailable(_, let url, _) = state {
            return url
        }
        return nil
    }

    public var isChecking: Bool {
        if case .checking = state { return true }
        return false
    }

    public var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    public var statusSummaryText: String {
        switch state {
        case .idle:
            return "Ready to check for updates"
        case .checking:
            return "Checking for updates…"
        case .upToDate(let checkedAt):
            let formatted = checkedAt.formatted(date: .omitted, time: .shortened)
            return "You're up to date · Checked at \(formatted)"
        case .updateAvailable(let version, _, _):
            return "Standoo v\(version.description) is available"
        case .failed(let message):
            return message
        }
    }

    public func checkForUpdates(userInitiated: Bool) async {
        guard !isChecking else { return }
        let previousState = state
        let previousDetails = lastFailureTechnicalDetails
        state = .checking
        lastFailureTechnicalDetails = nil

        var request = URLRequest(url: releasesEndpoint)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Standoo/\(currentVersionString)", forHTTPHeaderField: "User-Agent")
        if !userInitiated, let cachedETag = UserDefaults.standard.string(forKey: eTagDefaultsKey) {
            request.setValue(cachedETag, forHTTPHeaderField: "If-None-Match")
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                state = .failed("Could not read the update response.")
                return
            }

            let now = Date()
            lastCheckedAt = now

            if http.statusCode == 304 {
                if case .updateAvailable = previousState {
                    state = previousState
                } else {
                    state = .upToDate(checkedAt: now)
                }
                return
            }

            if http.statusCode == 403 || http.statusCode == 429 {
                lastFailureTechnicalDetails = "HTTP \(http.statusCode)"
                state = .failed("Update check is temporarily rate-limited. Try again later.")
                return
            }

            guard (200...299).contains(http.statusCode) else {
                lastFailureTechnicalDetails = "HTTP \(http.statusCode)"
                state = .failed("Could not check for updates right now. Try again later.")
                return
            }

            if let etag = http.value(forHTTPHeaderField: "ETag") {
                UserDefaults.standard.set(etag, forKey: eTagDefaultsKey)
            }

            let release = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
            let evaluation = ReleaseUpdateEvaluator.evaluate(
                currentVersionString: currentVersionString,
                release: release
            )
            switch evaluation {
            case .updateAvailable(let version, let url, let notes):
                state = .updateAvailable(version: version, releaseURL: url, releaseNotes: notes)
            case .upToDate, .ignoredNonStable:
                state = .upToDate(checkedAt: now)
            case .invalidVersion:
                state = .failed("Received an unrecognized release version.")
            }
        } catch {
            if userInitiated {
                let nsError = error as NSError
                if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorNotConnectedToInternet {
                    state = .failed("You appear to be offline. Connect to the internet to check for updates.")
                } else {
                    state = .failed("Could not reach the update server. Try again later.")
                }
            } else {
                state = previousState
                lastFailureTechnicalDetails = previousDetails
            }
        }
    }

    public func openAvailableUpdate() {
        let validatedURL = availableUpdateURL.flatMap {
            ReleaseUpdateEvaluator.validatedReleaseURL(from: $0.absoluteString)
        }
        NSWorkspace.shared.open(validatedURL ?? releasesPageURL)
    }

    public func feedbackURL() -> URL {
        var components = URLComponents(string: "https://github.com/lovgeb/Standoo/issues/new")!
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let body = """
            **Standoo Version:** \(formattedVersionBadge)
            **macOS:** \(osVersion)

            **What happened or what would you like to suggest?**

            """
        components.queryItems = [
            URLQueryItem(name: "title", value: "[Feedback] "),
            URLQueryItem(name: "body", value: body)
        ]
        return components.url ?? URL(string: "https://github.com/lovgeb/Standoo/issues/new")!
    }
}
