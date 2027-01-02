import Foundation

public struct CustomSoundItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public var displayName: String
    public let storedFilename: String
    public let durationSeconds: Double
    public let fileSizeBytes: Int64
    public let importedAt: Date

    public init(
        id: String,
        displayName: String,
        storedFilename: String,
        durationSeconds: Double,
        fileSizeBytes: Int64,
        importedAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.storedFilename = storedFilename
        self.durationSeconds = durationSeconds
        self.fileSizeBytes = fileSizeBytes
        self.importedAt = importedAt
    }
}

public enum CustomSoundImportError: Error, LocalizedError, Equatable {
    case fileNotFound
    case unsupportedFormat(String)
    case fileTooLarge(maxMB: Int)
    case unreadableAudio
    case durationTooLong(maxSeconds: Int)
    case copyFailed(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound:
            return "The selected audio file could not be found."
        case .unsupportedFormat(let ext):
            let shown = ext.isEmpty ? "unknown" : ".\(ext)"
            return "Unsupported audio format (\(shown)). Use m4a, mp3, wav, aiff, or caf."
        case .fileTooLarge(let maxMB):
            return "Audio file exceeds the \(maxMB) MB size limit."
        case .unreadableAudio:
            return "The selected file could not be decoded as a valid audio clip."
        case .durationTooLong(let maxSeconds):
            return "Audio clips must be \(maxSeconds) seconds or shorter."
        case .copyFailed(let reason):
            return "Could not copy audio file into Standoo's library: \(reason)"
        }
    }
}

/// Pure-Foundation manager for Standoo's managed custom audio library stored under
/// `Application Support/Standoo/CustomSounds/`.
public final class CustomSoundLibrary: @unchecked Sendable {
    public static let supportedExtensions: Set<String> = ["m4a", "mp3", "wav", "aiff", "aif", "caf"]
    public static let maxDurationSeconds: Double = 15.0
    public static let maxFileSizeBytes: Int64 = 10 * 1024 * 1024

    public let directoryURL: URL
    public let manifestURL: URL

    private let lock = NSLock()
    private var storedItems: [CustomSoundItem] = []

    public static let shared = CustomSoundLibrary()

    public init(baseDirectory: URL? = nil) {
        let base = baseDirectory ?? SettingsStore.defaultBaseDirectory()
        self.directoryURL = base.appendingPathComponent("CustomSounds", isDirectory: true)
        self.manifestURL = directoryURL.appendingPathComponent("library.json")
        self.storedItems = Self.loadManifest(from: manifestURL)
    }

    public var items: [CustomSoundItem] {
        lock.lock()
        defer { lock.unlock() }
        return storedItems
    }

    public func reload() -> [CustomSoundItem] {
        let loaded = Self.loadManifest(from: manifestURL)
        lock.lock()
        storedItems = loaded
        lock.unlock()
        return loaded
    }

    public func item(for id: String) -> CustomSoundItem? {
        lock.lock()
        defer { lock.unlock() }
        return storedItems.first { $0.id == id }
    }

    public func fileURL(for id: String) -> URL? {
        guard let entry = item(for: id) else { return nil }
        let url = directoryURL.appendingPathComponent(entry.storedFilename)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    public func displayName(for choice: SoundChoice) -> String {
        switch choice {
        case .custom(let id):
            if let entry = item(for: id) {
                return entry.displayName
            }
            return "Custom Sound (Missing)"
        default:
            return choice.displayName
        }
    }

    @discardableResult
    public func importAudioFile(
        from sourceURL: URL,
        displayName: String? = nil,
        durationValidator: ((URL) throws -> Double)? = nil
    ) throws -> CustomSoundItem {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw CustomSoundImportError.fileNotFound
        }

        let ext = sourceURL.pathExtension.lowercased()
        guard Self.supportedExtensions.contains(ext) else {
            throw CustomSoundImportError.unsupportedFormat(ext)
        }

        let attributes = try? fm.attributesOfItem(atPath: sourceURL.path)
        let fileSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        guard fileSize > 0 else {
            throw CustomSoundImportError.unreadableAudio
        }
        guard fileSize <= Self.maxFileSizeBytes else {
            let maxMB = Int(Self.maxFileSizeBytes / (1024 * 1024))
            throw CustomSoundImportError.fileTooLarge(maxMB: maxMB)
        }

        let duration: Double
        if let durationValidator {
            do {
                duration = try durationValidator(sourceURL)
            } catch let importError as CustomSoundImportError {
                throw importError
            } catch {
                throw CustomSoundImportError.unreadableAudio
            }
            guard duration.isFinite, duration > 0 else {
                throw CustomSoundImportError.unreadableAudio
            }
            guard duration <= Self.maxDurationSeconds else {
                throw CustomSoundImportError.durationTooLong(maxSeconds: Int(Self.maxDurationSeconds))
            }
        } else {
            duration = 0
        }

        do {
            try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        } catch {
            throw CustomSoundImportError.copyFailed(error.localizedDescription)
        }

        let id = UUID().uuidString.lowercased()
        let storedFilename = "\(id).\(ext)"
        let destinationURL = directoryURL.appendingPathComponent(storedFilename)

        do {
            try fm.copyItem(at: sourceURL, to: destinationURL)
        } catch {
            throw CustomSoundImportError.copyFailed(error.localizedDescription)
        }

        let rawName = (displayName ?? sourceURL.deletingPathExtension().lastPathComponent)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = rawName.isEmpty ? "Custom Sound" : rawName

        let newItem = CustomSoundItem(
            id: id,
            displayName: safeName,
            storedFilename: storedFilename,
            durationSeconds: duration,
            fileSizeBytes: fileSize,
            importedAt: Date()
        )

        lock.lock()
        storedItems.append(newItem)
        let snapshot = storedItems
        lock.unlock()

        try saveManifest(snapshot)
        return newItem
    }

    public func remove(id: String) throws {
        lock.lock()
        guard let index = storedItems.firstIndex(where: { $0.id == id }) else {
            lock.unlock()
            return
        }
        let removed = storedItems.remove(at: index)
        let snapshot = storedItems
        lock.unlock()

        let fileURL = directoryURL.appendingPathComponent(removed.storedFilename)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try? FileManager.default.removeItem(at: fileURL)
        }

        try saveManifest(snapshot)
    }

    private func saveManifest(_ items: [CustomSoundItem]) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(items)
        try data.write(to: manifestURL, options: .atomic)
    }

    private static func loadManifest(from url: URL) -> [CustomSoundItem] {
        guard FileManager.default.fileExists(atPath: url.path),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode([CustomSoundItem].self, from: data)
        else {
            return []
        }
        return decoded
    }
}
