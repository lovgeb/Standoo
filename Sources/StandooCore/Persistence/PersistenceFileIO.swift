import Foundation

internal enum PersistenceFileIO {
    static func writeAtomically(
        _ data: Data,
        to fileURL: URL,
        directory: URL,
        directoryCreated: inout Bool,
        fileManager: FileManager = .default
    ) throws {
        if !directoryCreated {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            directoryCreated = true
        }
        do {
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            directoryCreated = true
            try data.write(to: fileURL, options: [.atomic])
        }
    }

    static func backupTimestamp(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: date)
    }

    static func uniqueBackupURL(
        in directory: URL,
        prefix: String,
        timestamp: String,
        fileExtension: String,
        fileManager: FileManager = .default
    ) -> URL {
        var candidate = directory.appendingPathComponent("\(prefix)-\(timestamp).\(fileExtension)")
        var suffix = 1
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(prefix)-\(timestamp)-\(suffix).\(fileExtension)")
            suffix += 1
        }
        return candidate
    }
}
