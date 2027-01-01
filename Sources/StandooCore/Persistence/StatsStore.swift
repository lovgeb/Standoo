import Foundation

public final class StatsStore {
    public let statsDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let ioQueue = DispatchQueue(label: "com.lovgeb.Standoo.StatsStore", qos: .utility)
    private var directoryCreated: Bool = false
    private var cache: [String: DailyStats] = [:]

    public init(baseDirectory: URL? = nil) {
        let dir = baseDirectory ?? SettingsStore.defaultBaseDirectory()
        self.statsDirectory = dir.appendingPathComponent("stats", isDirectory: true)

        let enc = JSONEncoder()
        enc.outputFormatting = []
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
            var decoded = try decoder.decode(DailyStats.self, from: data)
            if decoded.dateKey.isEmpty {
                decoded.dateKey = dateKey
            }
            cache[dateKey] = decoded
            return decoded
        } catch {
            backupCorruptFile(at: url, dateKey: dateKey, error: error)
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
        ioQueue.async { [weak self] in
            self?.writeSync(stats)
        }
    }

    public func flush() {
        ioQueue.sync {}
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

    /// Returns the earliest recorded `YYYY-MM-DD` date key available on disk or in memory, if any.
    public func earliestRecordedDateKey() -> String? {
        var earliest: String?

        if let urls = try? FileManager.default.contentsOfDirectory(
            at: statsDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            for url in urls where url.pathExtension == "json" {
                let stem = url.deletingPathExtension().lastPathComponent
                if Self.isValidDateKey(stem) {
                    if let current = earliest {
                        if stem < current { earliest = stem }
                    } else {
                        earliest = stem
                    }
                }
            }
        }

        for (key, stats) in cache where Self.isValidDateKey(key) {
            let hasActivity =
                stats.totalActiveSeconds > 0
                || stats.currentSessionSeconds > 0
                || !stats.completedSessionLengths.isEmpty
                || stats.completedBreaks > 0
                || stats.skippedBreaks > 0
                || stats.advanceSkipsUsed > 0
                || stats.postponesUsed > 0
            if hasActivity {
                if let current = earliest {
                    if key < current { earliest = key }
                } else {
                    earliest = key
                }
            }
        }

        return earliest
    }

    private static func isValidDateKey(_ value: String) -> Bool {
        guard value.count == 10 else { return false }
        let chars = Array(value)
        guard chars[4] == "-", chars[7] == "-" else { return false }
        for (idx, ch) in chars.enumerated() where idx != 4 && idx != 7 {
            if !ch.isASCII || !ch.isNumber {
                return false
            }
        }
        return true
    }

    private func writeSync(_ stats: DailyStats) {
        let targetURL = fileURL(for: stats.dateKey)
        do {
            if !directoryCreated {
                try FileManager.default.createDirectory(at: statsDirectory, withIntermediateDirectories: true)
                directoryCreated = true
            }
            let data = try encoder.encode(stats)
            do {
                try data.write(to: targetURL, options: [.atomic])
            } catch {
                try FileManager.default.createDirectory(at: statsDirectory, withIntermediateDirectories: true)
                directoryCreated = true
                try data.write(to: targetURL, options: [.atomic])
            }
        } catch {
            // Preserve in-memory stats even if disk write fails.
        }
    }

    private func backupCorruptFile(at url: URL, dateKey: String, error: Error) {
        let stamp = Self.backupTimestamp()
        let backupURL = statsDirectory.appendingPathComponent("\(dateKey)-\(stamp).corrupt")
        do {
            try FileManager.default.copyItem(at: url, to: backupURL)
            NSLog("Standoo StatsStore: backed up corrupt %@.json to %@ (error: %@)", dateKey, backupURL.lastPathComponent, error.localizedDescription)
        } catch {
            NSLog("Standoo StatsStore: failed to back up corrupt %@.json (error: %@)", dateKey, error.localizedDescription)
        }
    }

    private static func backupTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: Date())
    }
}
