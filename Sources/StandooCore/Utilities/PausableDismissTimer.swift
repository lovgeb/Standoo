import Foundation

/// A reusable dismiss timer that tracks remaining duration and pauses cleanly on pointer hover,
/// keyboard focus, or VoiceOver focus, resuming with a minimum grace period.
public final class PausableDismissTimer {
    public let minimumResumeGraceSeconds: TimeInterval

    private let nowProvider: () -> Date
    private var totalDuration: TimeInterval = 0
    private var remainingDuration: TimeInterval = 0
    private var deadline: Date?
    private var activePauseReasons: Set<String> = []
    private var workItem: DispatchWorkItem?
    private var onFire: (() -> Void)?
    private var isRunning: Bool = false

    public init(
        minimumResumeGraceSeconds: TimeInterval = 3.0,
        nowProvider: @escaping () -> Date = { Date() }
    ) {
        self.minimumResumeGraceSeconds = max(0, minimumResumeGraceSeconds)
        self.nowProvider = nowProvider
    }

    deinit {
        cancel()
    }

    public var isPaused: Bool {
        !activePauseReasons.isEmpty
    }

    public var isActive: Bool {
        isRunning
    }

    /// Starts (or restarts) the dismiss timer. Pass `nil` for `duration` when auto-dismiss is disabled.
    public func start(duration: TimeInterval?, onFire: @escaping () -> Void) {
        cancel()
        guard let duration = duration, duration.isFinite, duration > 0 else {
            return
        }
        self.totalDuration = duration
        self.remainingDuration = duration
        self.onFire = onFire
        self.isRunning = true
        self.activePauseReasons.removeAll()
        schedule(after: duration)
    }

    /// Returns the remaining time in seconds at the supplied timestamp.
    public func remainingSeconds(at date: Date? = nil) -> TimeInterval {
        guard isRunning else { return 0 }
        if isPaused {
            return max(0, remainingDuration)
        }
        guard let deadline = deadline else { return max(0, remainingDuration) }
        let now = date ?? nowProvider()
        return max(0, deadline.timeIntervalSince(now))
    }

    /// Pauses the timer for a given reason (e.g. "hover", "focus", "voiceOver").
    /// Multiple reasons can overlap; the timer resumes only once all reasons are cleared.
    public func pause(reason: String = "default", at date: Date? = nil) {
        guard isRunning else { return }
        let wasPaused = isPaused
        activePauseReasons.insert(reason)
        guard !wasPaused else { return }

        let now = date ?? nowProvider()
        if let deadline = deadline {
            remainingDuration = max(0, deadline.timeIntervalSince(now))
        }
        self.deadline = nil
        workItem?.cancel()
        workItem = nil
    }

    /// Clears the specified pause reason. When no pause reasons remain, resumes the countdown
    /// with at least `minimumResumeGraceSeconds` remaining.
    @discardableResult
    public func resume(reason: String = "default", at date: Date? = nil) -> TimeInterval? {
        guard isRunning else { return nil }
        activePauseReasons.remove(reason)
        guard !isPaused else { return nil }

        let effectiveDelay = max(minimumResumeGraceSeconds, remainingDuration)
        remainingDuration = effectiveDelay
        let now = date ?? nowProvider()
        schedule(after: effectiveDelay, from: now)
        return effectiveDelay
    }

    /// Cancels any pending dismissal and resets timer state.
    public func cancel() {
        workItem?.cancel()
        workItem = nil
        deadline = nil
        onFire = nil
        totalDuration = 0
        remainingDuration = 0
        activePauseReasons.removeAll()
        isRunning = false
    }

    private func schedule(after delay: TimeInterval, from startDate: Date? = nil) {
        workItem?.cancel()
        let now = startDate ?? nowProvider()
        deadline = now.addingTimeInterval(delay)
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, self.isRunning, !self.isPaused else { return }
            let callback = self.onFire
            self.cancel()
            callback?()
        }
        workItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
}
