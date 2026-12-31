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
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectory: URL? = nil) {
        let dir = baseDirectory ?? SettingsStore.defaultBaseDirectory()
        self.fileURL = dir.appendingPathComponent("settings.json")

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = enc
        self.decoder = JSONDecoder()
    }

    public static func defaultBaseDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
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
            let decoded = try decoder.decode(AppSettings.self, from: data)
            return SettingsLoadResult(settings: decoded)
        } catch {
            let backupURL = backupCorruptFile(now: now)
            return SettingsLoadResult(
                settings: .default,
                corruptBackupURL: backupURL,
                errorDescription: error.localizedDescription
            )
        }
    }

    @discardableResult
    public func save(_ settings: AppSettings) -> Result<Void, Error> {
        let dir = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try encoder.encode(settings)
            try data.write(to: fileURL, options: [.atomic])
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    private func backupCorruptFile(now: Date) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now)
        let dir = fileURL.deletingLastPathComponent()
        var candidate = dir.appendingPathComponent("settings.corrupt-\(stamp).json")
        var suffix = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("settings.corrupt-\(stamp)-\(suffix).json")
            suffix += 1
        }
        do {
            try fm.moveItem(at: fileURL, to: candidate)
            return candidate
        } catch {
            do {
                try fm.copyItem(at: fileURL, to: candidate)
                return candidate
            } catch {
                return nil
            }
        }
    }
}
