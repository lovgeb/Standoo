import Foundation

public final class SettingsStore {
    public let fileURL: URL
    public let debounceInterval: TimeInterval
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
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("Standoo", isDirectory: true)
    }

    public func load() -> AppSettings {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return .default
        }
        do {
            let data = try Data(contentsOf: fileURL)
            var loaded = try decoder.decode(AppSettings.self, from: data)
            loaded.browserTracking = BrowserTrackingPreference.normalized(loaded.browserTracking)
            return loaded
        } catch {
            backupCorruptFile(error: error)
            return .default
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
                self.writeSync(snapshot)
            }
            self.pendingWorkItem = item
            if self.debounceInterval > 0 {
                self.ioQueue.asyncAfter(deadline: .now() + self.debounceInterval, execute: item)
            } else {
                item.perform()
            }
        }
    }

    public func flush() {
        ioQueue.sync {
            pendingWorkItem?.cancel()
            pendingWorkItem = nil
            if let snapshot = pendingSettings {
                pendingSettings = nil
                writeSync(snapshot)
            }
        }
    }

    private func writeSync(_ settings: AppSettings) {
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
        } catch {
            // Silently fail on read-only paths; UI remains functional in-memory.
        }
    }

    private func backupCorruptFile(error: Error) {
        let dir = fileURL.deletingLastPathComponent()
        let stamp = Self.backupTimestamp()
        let backupURL = dir.appendingPathComponent("settings-\(stamp).corrupt")
        do {
            try FileManager.default.copyItem(at: fileURL, to: backupURL)
            NSLog("Standoo SettingsStore: backed up corrupt settings.json to %@ (error: %@)", backupURL.lastPathComponent, error.localizedDescription)
        } catch {
            NSLog("Standoo SettingsStore: failed to back up corrupt settings.json (error: %@)", error.localizedDescription)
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
