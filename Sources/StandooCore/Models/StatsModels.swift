import Foundation

public struct BreakEventRecord: Codable, Equatable, Identifiable {
    public var id: UUID
    public var timestamp: Date
    public var kindKey: String
    public var title: String
    public var durationSeconds: Int
    public var outcome: BreakOutcome

    public enum BreakOutcome: String, Codable {
        case completed
        case endedEarly
        case skipped
        case advanceSkipped
        case postponed
    }

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        kindKey: String,
        title: String,
        durationSeconds: Int,
        outcome: BreakOutcome
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kindKey = kindKey
        self.title = title
        self.durationSeconds = durationSeconds
        self.outcome = outcome
    }
}

public struct DailyStats: Codable, Equatable, Identifiable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var dateKey: String  // YYYY-MM-DD
    public var totalActiveSeconds: Int
    public var completedBreaks: Int
    public var shortBreaksCompleted: Int
    public var longBreaksCompleted: Int
    public var standBreaksCompleted: Int
    public var skippedBreaks: Int
    public var advanceSkipsUsed: Int
    public var postponesUsed: Int
    public var completedSessionLengths: [Int]
    public var currentSessionSeconds: Int
    public var appUsageSeconds: [String: Int]
    public var appDisplayNames: [String: String]
    public var websiteUsageSeconds: [String: Int]
    public var breakHistory: [BreakEventRecord]

    enum CodingKeys: String, CodingKey {
        case schemaVersion, dateKey, totalActiveSeconds, completedBreaks
        case shortBreaksCompleted, longBreaksCompleted, standBreaksCompleted
        case skippedBreaks, advanceSkipsUsed, postponesUsed
        case completedSessionLengths, currentSessionSeconds
        case appUsageSeconds, appDisplayNames, websiteUsageSeconds, breakHistory
    }

    public var id: String { dateKey }

    public var hasActivity: Bool {
        totalActiveSeconds > 0
            || currentSessionSeconds > 0
            || !completedSessionLengths.isEmpty
            || completedBreaks > 0
            || skippedBreaks > 0
            || advanceSkipsUsed > 0
            || postponesUsed > 0
    }

    public init(
        schemaVersion: Int = DailyStats.currentSchemaVersion,
        dateKey: String,
        totalActiveSeconds: Int = 0,
        completedBreaks: Int = 0,
        shortBreaksCompleted: Int = 0,
        longBreaksCompleted: Int = 0,
        standBreaksCompleted: Int = 0,
        skippedBreaks: Int = 0,
        advanceSkipsUsed: Int = 0,
        postponesUsed: Int = 0,
        completedSessionLengths: [Int] = [],
        currentSessionSeconds: Int = 0,
        appUsageSeconds: [String: Int] = [:],
        appDisplayNames: [String: String] = [:],
        websiteUsageSeconds: [String: Int] = [:],
        breakHistory: [BreakEventRecord] = []
    ) {
        self.schemaVersion = schemaVersion
        self.dateKey = dateKey
        self.totalActiveSeconds = totalActiveSeconds
        self.completedBreaks = completedBreaks
        self.shortBreaksCompleted = shortBreaksCompleted
        self.longBreaksCompleted = longBreaksCompleted
        self.standBreaksCompleted = standBreaksCompleted
        self.skippedBreaks = skippedBreaks
        self.advanceSkipsUsed = advanceSkipsUsed
        self.postponesUsed = postponesUsed
        self.completedSessionLengths = completedSessionLengths
        self.currentSessionSeconds = currentSessionSeconds
        self.appUsageSeconds = appUsageSeconds
        self.appDisplayNames = appDisplayNames
        self.websiteUsageSeconds = websiteUsageSeconds
        self.breakHistory = breakHistory
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.dateKey = try container.decodeIfPresent(String.self, forKey: .dateKey) ?? ""
        self.totalActiveSeconds = try container.decodeIfPresent(Int.self, forKey: .totalActiveSeconds) ?? 0
        self.completedBreaks = try container.decodeIfPresent(Int.self, forKey: .completedBreaks) ?? 0
        self.shortBreaksCompleted = try container.decodeIfPresent(Int.self, forKey: .shortBreaksCompleted) ?? 0
        self.longBreaksCompleted = try container.decodeIfPresent(Int.self, forKey: .longBreaksCompleted) ?? 0
        self.standBreaksCompleted = try container.decodeIfPresent(Int.self, forKey: .standBreaksCompleted) ?? 0
        self.skippedBreaks = try container.decodeIfPresent(Int.self, forKey: .skippedBreaks) ?? 0
        self.advanceSkipsUsed = try container.decodeIfPresent(Int.self, forKey: .advanceSkipsUsed) ?? 0
        self.postponesUsed = try container.decodeIfPresent(Int.self, forKey: .postponesUsed) ?? 0
        self.completedSessionLengths = try container.decodeIfPresent([Int].self, forKey: .completedSessionLengths) ?? []
        self.currentSessionSeconds = try container.decodeIfPresent(Int.self, forKey: .currentSessionSeconds) ?? 0
        self.appUsageSeconds = try container.decodeIfPresent([String: Int].self, forKey: .appUsageSeconds) ?? [:]
        self.appDisplayNames = try container.decodeIfPresent([String: String].self, forKey: .appDisplayNames) ?? [:]
        self.websiteUsageSeconds = try container.decodeIfPresent([String: Int].self, forKey: .websiteUsageSeconds) ?? [:]
        self.breakHistory = try container.decodeIfPresent([BreakEventRecord].self, forKey: .breakHistory) ?? []
    }

    public static func dateKey(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 2026
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public mutating func recordAppActive(bundleID: String, displayName: String, seconds: Int = 1) {
        appUsageSeconds[bundleID, default: 0] += seconds
        appDisplayNames[bundleID] = displayName
    }

    public mutating func recordDomainActive(domain: String, seconds: Int = 1) {
        let normalized = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        websiteUsageSeconds[normalized, default: 0] += seconds
    }
}

public struct ScreenScoreBreakdown: Equatable {
    public var totalScore: Int
    public var sessionDisciplineScore: Int  // 0...60
    public var breakAdherenceScore: Int  // 0...40
    public var longestSessionSeconds: Int
    public var medianSessionSeconds: Int
    public var hasActivity: Bool

    public init(
        totalScore: Int,
        sessionDisciplineScore: Int,
        breakAdherenceScore: Int,
        longestSessionSeconds: Int,
        medianSessionSeconds: Int,
        hasActivity: Bool = true
    ) {
        self.totalScore = totalScore
        self.sessionDisciplineScore = sessionDisciplineScore
        self.breakAdherenceScore = breakAdherenceScore
        self.longestSessionSeconds = longestSessionSeconds
        self.medianSessionSeconds = medianSessionSeconds
        self.hasActivity = hasActivity
    }

    public var gradeLabel: String {
        guard hasActivity else { return "No Data" }
        switch totalScore {
        case 90...100: return "Excellent"
        case 75..<90: return "Healthy"
        case 60..<75: return "Fair"
        default: return "Needs Rest"
        }
    }
}

public struct CalendarDayContext: Equatable {
    public let dateKey: String
    public let weekday: Int
    public let year: Int
    public let month: Int
    public let day: Int
    public let startOfDay: Date
    public let nextDayStart: Date
    public let timeZone: TimeZone
    public let calendarIdentifier: Calendar.Identifier

    public init(date: Date, calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: date)
        let nextStart = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let comps = calendar.dateComponents([.year, .month, .day, .weekday], from: start)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        self.dateKey = String(format: "%04d-%02d-%02d", year, month, day)
        self.weekday = comps.weekday ?? calendar.component(.weekday, from: date)
        self.year = year
        self.month = month
        self.day = day
        self.startOfDay = start
        self.nextDayStart = nextStart
        self.timeZone = calendar.timeZone
        self.calendarIdentifier = calendar.identifier
    }

    public func contains(_ date: Date, calendar: Calendar) -> Bool {
        calendar.identifier == calendarIdentifier
            && calendar.timeZone == timeZone
            && date >= startOfDay
            && date < nextDayStart
    }
}
