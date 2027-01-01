import Foundation

public struct SettingsLoadResult: Equatable {
    public let settings: AppSettings
    public let corruptBackupURL: URL?
    public let errorDescription: String?

    public init(settings: AppSettings, corruptBackupURL: URL? = nil, errorDescription: String? = nil) {
        self.settings = settings
        self.corruptBackupURL = corruptBackupURL
        self.errorDescription = errorDescription
    }
}

public final class SettingsStore {
    public let fileURL: URL
    public let debounceInterval: TimeInterval
    public var onSaveResult: ((Result<Void, Error>) -> Void)?
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let ioQueue = DispatchQueue(label: "com.lovgeb.Standoo.SettingsStore", qos: .utility)
    private var directoryCreated: Bool = false
    private var pendingSettings: AppSettings?
    private var pendingWorkItem: DispatchWorkItem?

    public init(baseDirectory: URL? = nil, debounceInterval: TimeInterval = 0.3) {
        let dir = baseDirectory ?? SettingsStore.defaultBaseDirectory()
        self.fileURL = dir.appendingPathComponent("settings.json")
        self.debounceInterval = max(0, debounceInterval)

        let enc = JSONEncoder()
        enc.outputFormatting = []
        self.encoder = enc
        self.decoder = JSONDecoder()
    }

    public static func defaultBaseDirectory() -> URL {
        let appSupport =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("Standoo", isDirectory: true)
    }

    public func load() -> AppSettings {
        loadWithStatus().settings
    }

    public func loadWithStatus(now: Date = Date()) -> SettingsLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return SettingsLoadResult(settings: .default)
        }
        do {
            let data = try Data(contentsOf: fileURL)
            var decoded = try decoder.decode(AppSettings.self, from: data)
            decoded.browserTracking = BrowserTrackingPreference.normalized(decoded.browserTracking)
            return SettingsLoadResult(settings: decoded)
        } catch {
            let backupURL = backupCorruptFile(now: now, error: error)
            return SettingsLoadResult(
                settings: .default,
                corruptBackupURL: backupURL,
                errorDescription: error.localizedDescription
            )
        }
    }

    public func save(_ settings: AppSettings) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            self.pendingSettings = settings
            self.pendingWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, let snapshot = self.pendingSettings else { return }
                self.pendingSettings = nil
                self.pendingWorkItem = nil
                let result = self.writeSync(snapshot)
                self.onSaveResult?(result)
            }
            self.pendingWorkItem = item
            if self.debounceInterval > 0 {
                self.ioQueue.asyncAfter(deadline: .now() + self.debounceInterval, execute: item)
            } else {
                item.perform()
            }
        }
    }

    @discardableResult
    public func saveSync(_ settings: AppSettings) -> Result<Void, Error> {
        let result: Result<Void, Error> = ioQueue.sync {
            pendingWorkItem?.cancel()
            pendingWorkItem = nil
            pendingSettings = nil
            return writeSync(settings)
        }
        onSaveResult?(result)
        return result
    }

    @discardableResult
    public func flush() -> Result<Void, Error> {
        var result: Result<Void, Error> = .success(())
        var didWrite = false
        ioQueue.sync {
            pendingWorkItem?.cancel()
            pendingWorkItem = nil
            if let snapshot = pendingSettings {
                pendingSettings = nil
                result = writeSync(snapshot)
                didWrite = true
            }
        }
        if didWrite {
            onSaveResult?(result)
        }
        return result
    }

    @discardableResult
    private func writeSync(_ settings: AppSettings) -> Result<Void, Error> {
        let dir = fileURL.deletingLastPathComponent()
        do {
            if !directoryCreated {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                directoryCreated = true
            }
            let data = try encoder.encode(settings)
            do {
                try data.write(to: fileURL, options: [.atomic])
            } catch {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                directoryCreated = true
                try data.write(to: fileURL, options: [.atomic])
            }
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    private func backupCorruptFile(now: Date, error: Error) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return nil }
        let dir = fileURL.deletingLastPathComponent()
        let stamp = Self.backupTimestamp(for: now)
        var candidate = dir.appendingPathComponent("settings-\(stamp).corrupt")
        var suffix = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("settings-\(stamp)-\(suffix).corrupt")
            suffix += 1
        }
        do {
            try fm.moveItem(at: fileURL, to: candidate)
            NSLog("Standoo SettingsStore: backed up corrupt settings.json to %@ (error: %@)", candidate.lastPathComponent, error.localizedDescription)
            return candidate
        } catch {
            do {
                try fm.copyItem(at: fileURL, to: candidate)
                NSLog("Standoo SettingsStore: backed up corrupt settings.json to %@ (error: %@)", candidate.lastPathComponent, error.localizedDescription)
                return candidate
            } catch {
                NSLog("Standoo SettingsStore: failed to back up corrupt settings.json (error: %@)", error.localizedDescription)
                return nil
            }
        }
    }

    private static func backupTimestamp(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: date)
    }
}
