import Foundation

public enum StatsExportFormat: String, CaseIterable, Equatable {
    case json
    case csv

    public var fileExtension: String {
        switch self {
        case .json:
            return "json"
        case .csv:
            return "csv"
        }
    }
}

public final class StatsStore: @unchecked Sendable {
    public static let defaultMaxCacheEntries = 60

    public let statsDirectory: URL
    public let maxCacheEntries: Int
    private let encoder: JSONEncoder
    private let ioDecoder: JSONDecoder
    private let ioQueue = DispatchQueue(label: "com.lovgeb.Standoo.StatsStore", qos: .utility)
    private var directoryCreated: Bool = false

    private let stateLock = NSLock()
    private var cache: [String: DailyStats] = [:]
    private var cacheOrder: [String] = []
    private var cachedEarliestDateKey: String?
    private var hasScannedEarliestDateKey: Bool = false
    internal private(set) var directoryScanCount: Int = 0

    internal var cachedEntryCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return cache.count
    }

    public init(baseDirectory: URL? = nil, maxCacheEntries: Int = StatsStore.defaultMaxCacheEntries) {
        let dir = baseDirectory ?? SettingsStore.defaultBaseDirectory()
        self.statsDirectory = dir.appendingPathComponent("stats", isDirectory: true)
        self.maxCacheEntries = max(1, maxCacheEntries)

        let enc = JSONEncoder()
        enc.outputFormatting = []
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
        self.ioDecoder = Self.makeDecoder()
    }

    private static func makeDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    private func fileURL(for dateKey: String) -> URL {
        statsDirectory.appendingPathComponent("\(dateKey).json")
    }

    public func loadDay(dateKey: String) -> DailyStats {
        loadDayInternal(dateKey: dateKey, decoder: Self.makeDecoder())
    }

    public func loadDay(for date: Date, calendar: Calendar = .current) -> DailyStats {
        loadDay(dateKey: DailyStats.dateKey(for: date, calendar: calendar))
    }

    public func save(_ stats: DailyStats) {
        stateLock.lock()
        storeInCacheLocked(stats)
        if stats.hasActivity && Self.isValidDateKey(stats.dateKey) {
            updateEarliestDateKeyLocked(candidate: stats.dateKey)
        }
        stateLock.unlock()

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
        let localDecoder = Self.makeDecoder()
        let keys = Self.dateKeys(count: count, endingAt: endDate, calendar: calendar)
        return keys.map { loadDayInternal(dateKey: $0, decoder: localDecoder) }
    }

    /// Asynchronously loads the most recent N days on `ioQueue` so disk I/O stays off `@MainActor`.
    public func loadRecentDaysAsync(count: Int, endingAt endDate: Date = Date(), calendar: Calendar = .current) async -> [DailyStats] {
        guard count > 0 else { return [] }
        let keys = Self.dateKeys(count: count, endingAt: endDate, calendar: calendar)
        return await withCheckedContinuation { continuation in
            ioQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: keys.map { DailyStats(dateKey: $0) })
                    return
                }
                let loaded = keys.map { self.loadDayInternal(dateKey: $0, decoder: self.ioDecoder) }
                continuation.resume(returning: loaded)
            }
        }
    }

    /// Returns the earliest recorded `YYYY-MM-DD` date key available on disk or in memory, if any.
    public func earliestRecordedDateKey(forceRescan: Bool = false) -> String? {
        if !forceRescan {
            stateLock.lock()
            if hasScannedEarliestDateKey {
                let cached = cachedEarliestDateKey
                stateLock.unlock()
                return cached
            }
            stateLock.unlock()
        }
        return scanAndCacheEarliestDateKey()
    }

    /// Asynchronously resolves the earliest recorded `YYYY-MM-DD` date key on `ioQueue`.
    public func earliestRecordedDateKeyAsync(forceRescan: Bool = false) async -> String? {
        if !forceRescan {
            stateLock.lock()
            if hasScannedEarliestDateKey {
                let cached = cachedEarliestDateKey
                stateLock.unlock()
                return cached
            }
            stateLock.unlock()
        }
        return await withCheckedContinuation { continuation in
            ioQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                let earliest = self.scanAndCacheEarliestDateKey()
                continuation.resume(returning: earliest)
            }
        }
    }

    /// Removes persisted and cached stats for a single `YYYY-MM-DD` date key.
    public func clearDay(dateKey: String) throws {
        var removeError: Error?
        ioQueue.sync {
            let url = fileURL(for: dateKey)
            if FileManager.default.fileExists(atPath: url.path) {
                do {
                    try FileManager.default.removeItem(at: url)
                } catch {
                    removeError = error
                }
            }
        }
        if let removeError {
            throw removeError
        }

        stateLock.lock()
        cache.removeValue(forKey: dateKey)
        cacheOrder.removeAll { $0 == dateKey }
        hasScannedEarliestDateKey = false
        cachedEarliestDateKey = nil
        stateLock.unlock()
    }

    /// Removes all persisted daily stats files and clears the in-memory cache.
    public func clearAllStats() throws {
        var removeError: Error?
        ioQueue.sync {
            let fm = FileManager.default
            guard fm.fileExists(atPath: statsDirectory.path) else { return }
            do {
                let urls = try fm.contentsOfDirectory(
                    at: statsDirectory,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )
                for url in urls where url.pathExtension == "json" {
                    let stem = url.deletingPathExtension().lastPathComponent
                    if Self.isValidDateKey(stem) {
                        try fm.removeItem(at: url)
                    }
                }
            } catch {
                removeError = error
            }
        }
        if let removeError {
            throw removeError
        }

        stateLock.lock()
        cache.removeAll(keepingCapacity: false)
        cacheOrder.removeAll(keepingCapacity: false)
        cachedEarliestDateKey = nil
        hasScannedEarliestDateKey = true
        stateLock.unlock()
    }

    /// Loads all recorded daily stats sorted chronologically by `dateKey`.
    public func loadAllRecordedDays() -> [DailyStats] {
        ioQueue.sync {
            loadAllRecordedDaysOnIOQueue()
        }
    }

    /// Encodes daily stats as human-readable pretty-printed JSON.
    public func exportJSONData(days: [DailyStats]) throws -> Data {
        let exportEncoder = JSONEncoder()
        exportEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        exportEncoder.dateEncodingStrategy = .iso8601
        return try exportEncoder.encode(days)
    }

    /// Formats daily stats as RFC 4180 CSV data.
    public func exportCSVData(days: [DailyStats], targetIntervalMinutes: Int = 20) -> Data {
        var lines: [String] = [
            "date,total_active_seconds,completed_breaks,short_breaks_completed,long_breaks_completed,"
                + "stand_breaks_completed,skipped_breaks,advance_skips_used,postpones_used,"
                + "longest_session_seconds,median_session_seconds,screen_score"
        ]
        lines.reserveCapacity(days.count + 1)
        for day in days {
            let breakdown = ScreenScoreCalculator.calculate(
                stats: day,
                targetIntervalMinutes: targetIntervalMinutes
            )
            let scoreField = breakdown.hasActivity ? "\(breakdown.totalScore)" : ""
            let row = [
                day.dateKey,
                "\(day.totalActiveSeconds)",
                "\(day.completedBreaks)",
                "\(day.shortBreaksCompleted)",
                "\(day.longBreaksCompleted)",
                "\(day.standBreaksCompleted)",
                "\(day.skippedBreaks)",
                "\(day.advanceSkipsUsed)",
                "\(day.postponesUsed)",
                "\(breakdown.longestSessionSeconds)",
                "\(breakdown.medianSessionSeconds)",
                scoreField
            ].joined(separator: ",")
            lines.append(row)
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    /// Exports all recorded daily stats to `url` in the requested format.
    public func exportStats(
        to url: URL,
        format: StatsExportFormat,
        targetIntervalMinutes: Int = 20
    ) throws {
        let days = loadAllRecordedDays()
        let data: Data
        switch format {
        case .json:
            data = try exportJSONData(days: days)
        case .csv:
            data = exportCSVData(days: days, targetIntervalMinutes: targetIntervalMinutes)
        }
        try data.write(to: url, options: [.atomic])
    }

    private func loadAllRecordedDaysOnIOQueue() -> [DailyStats] {
        var byDateKey: [String: DailyStats] = [:]

        stateLock.lock()
        for (key, stats) in cache where Self.isValidDateKey(key) && stats.hasActivity {
            byDateKey[key] = stats
        }
        stateLock.unlock()

        if let urls = try? FileManager.default.contentsOfDirectory(
            at: statsDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            for url in urls where url.pathExtension == "json" {
                let stem = url.deletingPathExtension().lastPathComponent
                guard Self.isValidDateKey(stem), byDateKey[stem] == nil else { continue }
                do {
                    let data = try Data(contentsOf: url)
                    var decoded = try ioDecoder.decode(DailyStats.self, from: data)
                    if decoded.dateKey.isEmpty {
                        decoded.dateKey = stem
                    }
                    byDateKey[stem] = decoded
                } catch {
                    backupCorruptFile(at: url, dateKey: stem, error: error)
                }
            }
        }

        return byDateKey.keys.sorted().compactMap { byDateKey[$0] }
    }

    private func loadDayInternal(dateKey: String, decoder: JSONDecoder) -> DailyStats {
        stateLock.lock()
        if let cached = cache[dateKey] {
            touchCacheKeyLocked(dateKey)
            stateLock.unlock()
            return cached
        }
        stateLock.unlock()

        let url = fileURL(for: dateKey)
        let loaded: DailyStats
        if !FileManager.default.fileExists(atPath: url.path) {
            loaded = DailyStats(dateKey: dateKey)
        } else {
            do {
                let data = try Data(contentsOf: url)
                var decoded = try decoder.decode(DailyStats.self, from: data)
                if decoded.dateKey.isEmpty {
                    decoded.dateKey = dateKey
                }
                loaded = decoded
            } catch {
                backupCorruptFile(at: url, dateKey: dateKey, error: error)
                loaded = DailyStats(dateKey: dateKey)
            }
        }

        stateLock.lock()
        if let newer = cache[dateKey] {
            touchCacheKeyLocked(dateKey)
            stateLock.unlock()
            return newer
        }
        storeInCacheLocked(loaded)
        stateLock.unlock()
        return loaded
    }

    private func scanAndCacheEarliestDateKey() -> String? {
        var diskEarliest: String?
        if let urls = try? FileManager.default.contentsOfDirectory(
            at: statsDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            for url in urls where url.pathExtension == "json" {
                let stem = url.deletingPathExtension().lastPathComponent
                if Self.isValidDateKey(stem) {
                    if let current = diskEarliest {
                        if stem < current { diskEarliest = stem }
                    } else {
                        diskEarliest = stem
                    }
                }
            }
        }

        stateLock.lock()
        directoryScanCount += 1
        var earliest = diskEarliest
        for (key, stats) in cache where Self.isValidDateKey(key) && stats.hasActivity {
            if let current = earliest {
                if key < current { earliest = key }
            } else {
                earliest = key
            }
        }
        cachedEarliestDateKey = earliest
        hasScannedEarliestDateKey = true
        stateLock.unlock()
        return earliest
    }

    private func touchCacheKeyLocked(_ key: String) {
        if cacheOrder.last != key {
            cacheOrder.removeAll { $0 == key }
            cacheOrder.append(key)
        }
    }

    private func storeInCacheLocked(_ stats: DailyStats) {
        let key = stats.dateKey
        cache[key] = stats
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)
        while cacheOrder.count > maxCacheEntries {
            let evicted = cacheOrder.removeFirst()
            cache.removeValue(forKey: evicted)
        }
    }

    private func updateEarliestDateKeyLocked(candidate: String) {
        if let current = cachedEarliestDateKey {
            if candidate < current {
                cachedEarliestDateKey = candidate
            }
        } else {
            cachedEarliestDateKey = candidate
        }
    }

    private static func dateKeys(count: Int, endingAt endDate: Date, calendar: Calendar) -> [String] {
        var keys: [String] = []
        keys.reserveCapacity(count)
        for offset in stride(from: count - 1, through: 0, by: -1) {
            if let dayDate = calendar.date(byAdding: .day, value: -offset, to: endDate) {
                keys.append(DailyStats.dateKey(for: dayDate, calendar: calendar))
            }
        }
        return keys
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
            let data = try encoder.encode(stats)
            try PersistenceFileIO.writeAtomically(
                data,
                to: targetURL,
                directory: statsDirectory,
                directoryCreated: &directoryCreated
            )
        } catch {
            // Preserve in-memory stats even if disk write fails.
        }
    }

    private func backupCorruptFile(at url: URL, dateKey: String, error: Error) {
        let stamp = PersistenceFileIO.backupTimestamp()
        let backupURL = PersistenceFileIO.uniqueBackupURL(
            in: statsDirectory,
            prefix: dateKey,
            timestamp: stamp,
            fileExtension: "corrupt"
        )
        do {
            try FileManager.default.copyItem(at: url, to: backupURL)
            NSLog("Standoo StatsStore: backed up corrupt %@.json to %@ (error: %@)", dateKey, backupURL.lastPathComponent, error.localizedDescription)
        } catch {
            NSLog("Standoo StatsStore: failed to back up corrupt %@.json (error: %@)", dateKey, error.localizedDescription)
        }
    }
}
