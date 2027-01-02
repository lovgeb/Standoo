import AVFoundation
import Foundation
import Observation
import StandooCore

/// Main-actor observable wrapper over `CustomSoundLibrary` that validates imported audio files
/// via `AVAudioFile` before copying them into Application Support and keeps `SoundEngine` cache in sync.
@MainActor
@Observable
public final class CustomSoundLibraryManager {
    public static let shared = CustomSoundLibraryManager()

    public private(set) var items: [CustomSoundItem] = []
    public var lastImportError: String?

    @ObservationIgnored private let library: CustomSoundLibrary

    public init(library: CustomSoundLibrary = .shared) {
        self.library = library
        self.items = library.items
    }

    public func reload() {
        items = library.reload()
    }

    public func displayName(for choice: SoundChoice) -> String {
        library.displayName(for: choice)
    }

    @discardableResult
    public func importAudioFile(from url: URL) throws -> CustomSoundItem {
        lastImportError = nil
        do {
            let imported = try library.importAudioFile(from: url) { candidateURL in
                try Self.validateAudioDuration(at: candidateURL)
            }
            items = library.items
            return imported
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            lastImportError = message
            throw error
        }
    }

    public func remove(id: String) {
        do {
            try library.remove(id: id)
            SoundEngine.shared.invalidateCustomBuffer(id: id)
            items = library.items
        } catch {
            lastImportError = error.localizedDescription
        }
    }

    private static func validateAudioDuration(at url: URL) throws -> Double {
        let audioFile: AVAudioFile
        do {
            audioFile = try AVAudioFile(forReading: url)
        } catch {
            throw CustomSoundImportError.unreadableAudio
        }

        let sampleRate = audioFile.processingFormat.sampleRate
        guard sampleRate > 0, audioFile.length > 0 else {
            throw CustomSoundImportError.unreadableAudio
        }

        let duration = Double(audioFile.length) / sampleRate
        guard duration.isFinite, duration > 0 else {
            throw CustomSoundImportError.unreadableAudio
        }
        if duration > CustomSoundLibrary.maxDurationSeconds {
            throw CustomSoundImportError.durationTooLong(maxSeconds: Int(CustomSoundLibrary.maxDurationSeconds))
        }

        // Verify at least one small chunk is readable so corrupted headers/streams fail cleanly on import.
        let probeFrames = AVAudioFrameCount(min(Int64(4096), audioFile.length))
        guard let probeBuffer = AVAudioPCMBuffer(pcmFormat: audioFile.processingFormat, frameCapacity: probeFrames) else {
            throw CustomSoundImportError.unreadableAudio
        }
        do {
            try audioFile.read(into: probeBuffer, frameCount: probeFrames)
        } catch {
            throw CustomSoundImportError.unreadableAudio
        }
        guard probeBuffer.frameLength > 0 else {
            throw CustomSoundImportError.unreadableAudio
        }

        return duration
    }
}
