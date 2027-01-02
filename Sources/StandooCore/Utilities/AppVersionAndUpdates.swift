import Foundation

public struct SemanticVersion: Comparable, Equatable, Codable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public var isPrerelease: Bool {
        guard let prerelease else { return false }
        return !prerelease.isEmpty
    }

    public init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
        let trimmed = prerelease?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.prerelease = (trimmed?.isEmpty == false) ? trimmed : nil
    }

    public init?(parsing raw: String) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        guard !cleaned.isEmpty else { return nil }

        // Strip build metadata (+...)
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }

        let corePart: String
        let prereleasePart: String?
        if let dashIdx = cleaned.firstIndex(of: "-") {
            corePart = String(cleaned[..<dashIdx])
            let pre = String(cleaned[cleaned.index(after: dashIdx)...])
            prereleasePart = pre.isEmpty ? nil : pre
        } else {
            corePart = cleaned
            prereleasePart = nil
        }

        let components = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(components.count) else { return nil }
        guard let maj = Int(components[0]), maj >= 0,
            let min = Int(components[1]), min >= 0
        else {
            return nil
        }
        let pat: Int
        if components.count == 3 {
            guard let parsedPatch = Int(components[2]), parsedPatch >= 0 else { return nil }
            pat = parsedPatch
        } else {
            pat = 0
        }

        self.major = maj
        self.minor = min
        self.patch = pat
        self.prerelease = prereleasePart
    }

    public var description: String {
        if let prerelease {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (_?, nil):
            return true  // prerelease has lower precedence than stable release
        case (nil, _?):
            return false
        case (let lPre?, let rPre?):
            return comparePrerelease(lPre, rPre)
        }
    }

    private static func comparePrerelease(_ lhs: String, _ rhs: String) -> Bool {
        let lParts = lhs.split(separator: ".")
        let rParts = rhs.split(separator: ".")
        for (lPart, rPart) in zip(lParts, rParts) where lPart != rPart {
            if let lInt = Int(lPart), let rInt = Int(rPart) {
                return lInt < rInt
            }
            return String(lPart) < String(rPart)
        }
        return lParts.count < rParts.count
    }
}

public struct GitHubReleasePayload: Codable, Equatable, Sendable {
    public let tagName: String
    public let name: String?
    public let htmlURL: String
    public let body: String?
    public let draft: Bool
    public let prerelease: Bool
    public let publishedAt: String?

    public init(
        tagName: String,
        name: String? = nil,
        htmlURL: String,
        body: String? = nil,
        draft: Bool = false,
        prerelease: Bool = false,
        publishedAt: String? = nil
    ) {
        self.tagName = tagName
        self.name = name
        self.htmlURL = htmlURL
        self.body = body
        self.draft = draft
        self.prerelease = prerelease
        self.publishedAt = publishedAt
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlURL = "html_url"
        case body
        case draft
        case prerelease
        case publishedAt = "published_at"
    }
}

public enum UpdateAvailability: Equatable {
    case upToDate
    case updateAvailable(version: SemanticVersion, releaseURL: URL, releaseNotes: String?)
    case ignoredNonStable
    case invalidVersion
}

public enum ReleaseUpdateEvaluator {
    public static let minimumCheckIntervalSeconds: TimeInterval = 24 * 60 * 60
    public static let officialReleasesPathPrefix = "/lovgeb/standoo/releases/"

    public static func validatedReleaseURL(from rawURLString: String) -> URL? {
        guard let components = URLComponents(string: rawURLString),
            components.scheme?.lowercased() == "https",
            components.host?.lowercased() == "github.com",
            components.user == nil,
            components.password == nil,
            components.port == nil,
            let url = components.url
        else {
            return nil
        }
        let rawPathComponents = components.path.split(separator: "/", omittingEmptySubsequences: false)
        guard !rawPathComponents.contains(".."), !rawPathComponents.contains(".") else {
            return nil
        }
        let standardizedPath = url.standardized.path.lowercased()
        guard standardizedPath.hasPrefix(officialReleasesPathPrefix),
            standardizedPath.count > officialReleasesPathPrefix.count
        else {
            return nil
        }
        return url
    }

    public static func shouldPerformAutomaticCheck(
        automaticallyCheckForUpdates: Bool,
        lastCheckTimestamp: TimeInterval?,
        now: Date = Date()
    ) -> Bool {
        guard automaticallyCheckForUpdates else { return false }
        guard let lastCheckTimestamp else { return true }
        return now.timeIntervalSince1970 - lastCheckTimestamp >= minimumCheckIntervalSeconds
    }

    public static func evaluate(
        currentVersionString: String,
        release: GitHubReleasePayload
    ) -> UpdateAvailability {
        guard !release.draft && !release.prerelease else {
            return .ignoredNonStable
        }
        guard let current = SemanticVersion(parsing: currentVersionString),
            let latest = SemanticVersion(parsing: release.tagName)
        else {
            return .invalidVersion
        }
        guard !latest.isPrerelease else {
            return .ignoredNonStable
        }
        if latest > current, let url = validatedReleaseURL(from: release.htmlURL) {
            return .updateAvailable(version: latest, releaseURL: url, releaseNotes: release.body)
        }
        return .upToDate
    }
}

public enum DiagnosticsRedactor {
    private static func redactedSoundChoice(_ choice: SoundChoice) -> SoundChoice {
        if case .custom = choice {
            return .custom(id: "[REDACTED_CUSTOM_SOUND]")
        }
        return choice
    }

    /// Returns a privacy-safe copy of `AppSettings` suitable for diagnostic export,
    /// redacting custom automation payloads, custom image file paths, custom sound IDs,
    /// custom messages, planned break details, wellness reminder text, deep-focus rules,
    /// and excluded app IDs.
    public static func redactedSettings(_ settings: AppSettings) -> AppSettings {
        var copy = settings
        if case .customImage = copy.coverBackground {
            copy.coverBackground = .customImage(path: "[REDACTED_PATH]")
        }
        copy.breakStartSound = redactedSoundChoice(copy.breakStartSound)
        copy.breakEndSound = redactedSoundChoice(copy.breakEndSound)
        copy.preBreakSound = redactedSoundChoice(copy.preBreakSound)
        copy.wellness.blink.sound = redactedSoundChoice(copy.wellness.blink.sound)
        copy.wellness.posture.sound = redactedSoundChoice(copy.wellness.posture.sound)
        copy.wellness.standUp.sound = redactedSoundChoice(copy.wellness.standUp.sound)
        copy.customBreakMessages = copy.customBreakMessages.map { _ in "[REDACTED_MESSAGE]" }
        copy.standBreakMessages = copy.standBreakMessages.map { _ in "[REDACTED_MESSAGE]" }
        copy.plannedBreaks = copy.plannedBreaks.map { planned in
            PlannedBreak(
                id: planned.id,
                name: "[REDACTED_PLANNED_BREAK]",
                icon: planned.icon,
                hour: planned.hour,
                minute: planned.minute,
                durationSeconds: planned.durationSeconds,
                weekdays: planned.weekdays,
                isEnabled: planned.isEnabled,
                message: "[REDACTED_MESSAGE]"
            )
        }
        copy.wellness.blink.message = "[REDACTED_MESSAGE]"
        copy.wellness.posture.message = "[REDACTED_MESSAGE]"
        copy.wellness.standUp.message = "[REDACTED_MESSAGE]"
        copy.wellness.customReminders = copy.wellness.customReminders.map { reminder in
            var redactedReminder = reminder
            redactedReminder.title = "[REDACTED_TITLE]"
            redactedReminder.message = "[REDACTED_MESSAGE]"
            redactedReminder.sound = redactedSoundChoice(redactedReminder.sound)
            return redactedReminder
        }
        copy.ignoredMicUIDs = copy.ignoredMicUIDs.map { _ in "[REDACTED_MIC]" }
        copy.deepFocusRules = copy.deepFocusRules.map { rule in
            var redactedRule = rule
            redactedRule.bundleIdentifier = "[REDACTED_APP]"
            redactedRule.appName = "[REDACTED_APP]"
            return redactedRule
        }
        copy.excludedMeetingBundleIDs = copy.excludedMeetingBundleIDs.map { _ in "[REDACTED_APP]" }
        copy.excludedRecordingBundleIDs = copy.excludedRecordingBundleIDs.map { _ in "[REDACTED_APP]" }
        copy.automations = copy.automations.map { rule in
            AutomationRule(
                id: rule.id,
                name: "[REDACTED_AUTOMATION]",
                trigger: rule.trigger,
                kind: rule.kind,
                payload: "[REDACTED]",
                isEnabled: rule.isEnabled
            )
        }
        copy.browserTracking = copy.browserTracking.map { pref in
            BrowserTrackingPreference(
                bundleIdentifier: pref.bundleIdentifier,
                displayName: pref.displayName,
                isEnabled: pref.isEnabled,
                family: pref.family
            )
        }
        return copy
    }

    /// Redacts macOS user home directory paths and common URLs/hostnames from diagnostic log lines.
    public static func redactLogText(_ text: String) -> String {
        var output = text
        let patterns: [(String, String)] = [
            ("(?:https?|file|standoo)://[^\\s\"'<>]+", "[REDACTED_URL]"),
            ("/Users/[^/\\s\"'<>]+", "/Users/[REDACTED]")
        ]
        for (pattern, replacement) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(output.startIndex..<output.endIndex, in: output)
                output = regex.stringByReplacingMatches(in: output, options: [], range: range, withTemplate: replacement)
            }
        }
        return output
    }
}
