import Foundation

/// Lock-protected, push-only screen-capture mute state shared between `@MainActor`
/// status ticks and background audio playback queues without invoking external probes.
public final class ScreenCaptureMuteGate: @unchecked Sendable {
    private let lock = NSLock()
    private var muteNonCriticalStorage: Bool
    private var screenCaptureActiveStorage: Bool

    public init(
        muteNonCriticalDuringScreenRecording: Bool = true,
        isScreenCaptureActive: Bool = false
    ) {
        self.muteNonCriticalStorage = muteNonCriticalDuringScreenRecording
        self.screenCaptureActiveStorage = isScreenCaptureActive
    }

    public var muteNonCriticalDuringScreenRecording: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return muteNonCriticalStorage
        }
        set {
            lock.lock()
            muteNonCriticalStorage = newValue
            lock.unlock()
        }
    }

    public var isScreenCaptureActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return screenCaptureActiveStorage
    }

    public func setScreenCaptureActive(_ active: Bool) {
        lock.lock()
        screenCaptureActiveStorage = active
        lock.unlock()
    }

    public func shouldMute(isWellnessCue: Bool) -> Bool {
        lock.lock()
        let muteEnabled = muteNonCriticalStorage
        let captureActive = screenCaptureActiveStorage
        lock.unlock()
        return muteEnabled && isWellnessCue && captureActive
    }

    public func shouldMute(_ choice: SoundChoice, isWellnessCue: Bool = false) -> Bool {
        guard choice != .none else { return true }
        return shouldMute(isWellnessCue: isWellnessCue)
    }
}
