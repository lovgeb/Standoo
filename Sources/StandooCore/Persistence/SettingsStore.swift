import Foundation

public enum SettingsImportError: Error, LocalizedError, Equatable {
    case unreadableFile
    case invalidJSONStructure
    case unsupportedSchemaVersion(Int)
    case invalidSettingsValues

    public var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return "The selected file could not be read."
        case .invalidJSONStructure:
            return "The selected file is not a valid Standoo settings backup."
        case .unsupportedSchemaVersion(let version):
            return "This backup uses a newer settings format (v\(version)) that this version of Standoo cannot import."
        case .invalidSettingsValues:
            return "The backup contains invalid break interval values and was not imported."
        }
    }
}

public struct SettingsImportResult: Equatable {
    public let settings: AppSettings
    public let backupURL: URL?
    public let disabledAutomationsCount: Int
    public let didResetURLSchemeGuards: Bool

    public init(
        settings: AppSettings,
        backupURL: URL?,
        disabledAutomationsCount: Int = 0,
        didResetURLSchemeGuards: Bool = false
    ) {
        self.settings = settings
        self.backupURL = backupURL
        self.disabledAutomationsCount = disabledAutomationsCount
        self.didResetURLSchemeGuards = didResetURLSchemeGuards
    }
}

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

    public func exportData(for settings: AppSettings) throws -> Data {
        let exportEncoder = JSONEncoder()
        exportEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try exportEncoder.encode(settings)
    }

    public func exportSettings(_ settings: AppSettings, to url: URL) throws {
        let data = try exportData(for: settings)
        try data.write(to: url, options: [.atomic])
    }

    public func importSettings(from url: URL, now: Date = Date()) throws -> SettingsImportResult {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw SettingsImportError.unreadableFile
        }
        guard let rawObject = try? JSONSerialization.jsonObject(with: data, options: []),
            let jsonDict = rawObject as? [String: Any]
        else {
            throw SettingsImportError.invalidJSONStructure
        }
        if let version = jsonDict["schemaVersion"] as? Int, version > AppSettings.currentSchemaVersion {
            throw SettingsImportError.unsupportedSchemaVersion(version)
        }
        var decoded: AppSettings
        do {
            decoded = try decoder.decode(AppSettings.self, from: data)
        } catch {
            throw SettingsImportError.invalidJSONStructure
        }
        guard decoded.workIntervalMinutes >= 1,
            decoded.shortBreakSeconds >= 1,
            decoded.longBreakSeconds >= 1,
            decoded.standBreakSeconds >= 1
        else {
            throw SettingsImportError.invalidSettingsValues
        }
        decoded.browserTracking = BrowserTrackingPreference.normalized(decoded.browserTracking)
        var disabledAutomationsCount = 0
        decoded.automations = decoded.automations.map { rule in
            var sanitized = rule
            if sanitized.isEnabled {
                disabledAutomationsCount += 1
                sanitized.isEnabled = false
            }
            return sanitized
        }
        let didResetURLSchemeGuards = decoded.enableURLSchemeControl || !decoded.confirmPrivilegedURLActions
        decoded.enableURLSchemeControl = false
        decoded.confirmPrivilegedURLActions = true
        let backupURL = backupCurrentFile(prefix: "settings-pre-import", now: now)
        let saveResult = saveSync(decoded)
        if case .failure(let error) = saveResult {
            throw error
        }
        return SettingsImportResult(
            settings: decoded,
            backupURL: backupURL,
            disabledAutomationsCount: disabledAutomationsCount,
            didResetURLSchemeGuards: didResetURLSchemeGuards
        )
    }

    public func resetToDefaults(now: Date = Date()) throws -> SettingsImportResult {
        let backupURL = backupCurrentFile(prefix: "settings-pre-reset", now: now)
        let defaults = AppSettings.default
        let saveResult = saveSync(defaults)
        if case .failure(let error) = saveResult {
            throw error
        }
        return SettingsImportResult(settings: defaults, backupURL: backupURL)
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

    private func backupCurrentFile(prefix: String, now: Date) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return nil }
        let dir = fileURL.deletingLastPathComponent()
        let stamp = Self.backupTimestamp(for: now)
        var candidate = dir.appendingPathComponent("\(prefix)-\(stamp).json")
        var suffix = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(prefix)-\(stamp)-\(suffix).json")
            suffix += 1
        }
        do {
            try fm.copyItem(at: fileURL, to: candidate)
            return candidate
        } catch {
            return nil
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
