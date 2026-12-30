import Foundation

public final class StatsStore {
    public let statsDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var cache: [String: DailyStats] = [:]

    public init(baseDirectory: URL? = nil) {
        let dir = baseDirectory ?? SettingsStore.defaultBaseDirectory()
        self.statsDirectory = dir.appendingPathComponent("stats", isDirectory: true)

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    private func fileURL(for dateKey: String) -> URL {
        statsDirectory.appendingPathComponent("\(dateKey).json")
    }

    public func loadDay(dateKey: String) -> DailyStats {
        if let cached = cache[dateKey] {
            return cached
        }
        let url = fileURL(for: dateKey)
        guard FileManager.default.fileExists(atPath: url.path) else {
            let empty = DailyStats(dateKey: dateKey)
            cache[dateKey] = empty
            return empty
        }
        do {
            let data = try Data(contentsOf: url)
            let decoded = try decoder.decode(DailyStats.self, from: data)
            cache[dateKey] = decoded
            return decoded
        } catch {
            let empty = DailyStats(dateKey: dateKey)
            cache[dateKey] = empty
            return empty
        }
    }

    public func loadDay(for date: Date, calendar: Calendar = .current) -> DailyStats {
        loadDay(dateKey: DailyStats.dateKey(for: date, calendar: calendar))
    }

    public func save(_ stats: DailyStats) {
        cache[stats.dateKey] = stats
        do {
            try FileManager.default.createDirectory(at: statsDirectory, withIntermediateDirectories: true)
            let data = try encoder.encode(stats)
            try data.write(to: fileURL(for: stats.dateKey), options: [.atomic])
        } catch {
            // Preserve in-memory stats even if disk write fails.
        }
    }

    /// Lazily loads only the most recent N days without scanning historical archive files.
    public func loadRecentDays(count: Int, endingAt endDate: Date = Date(), calendar: Calendar = .current) -> [DailyStats] {
        guard count > 0 else { return [] }
        var results: [DailyStats] = []
        for offset in stride(from: count - 1, through: 0, by: -1) {
            if let dayDate = calendar.date(byAdding: .day, value: -offset, to: endDate) {
                let key = DailyStats.dateKey(for: dayDate, calendar: calendar)
                results.append(loadDay(dateKey: key))
            }
        }
        return results
    }
}
