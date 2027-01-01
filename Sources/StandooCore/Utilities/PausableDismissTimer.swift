import Foundation

/// Read-only snapshot of a `PausableDismissTimer` used to keep UI progress bars synchronized
/// across hover/focus pauses and minimum grace-period resumes.
public struct PausableDismissProgressSnapshot: Equatable, Sendable {
    public let isActive: Bool
    public let isPaused: Bool
    public let remainingSeconds: TimeInterval
    public let totalDuration: TimeInterval
    public let deadline: Date?

    public init(
        isActive: Bool = false,
        isPaused: Bool = false,
        remainingSeconds: TimeInterval = 0,
        totalDuration: TimeInterval = 0,
        deadline: Date? = nil
    ) {
        self.isActive = isActive
        self.isPaused = isPaused
        self.remainingSeconds = max(0, remainingSeconds)
        self.totalDuration = max(0, totalDuration)
        self.deadline = deadline
    }

    public static let inactive = PausableDismissProgressSnapshot()

    /// Computes the remaining fraction in `[0, 1]` at the supplied timestamp.
    public func fractionRemaining(at date: Date) -> Double {
        guard isActive, totalDuration > 0 else { return 0 }
        let remaining: TimeInterval
        if isPaused {
            remaining = remainingSeconds
        } else if let deadline = deadline {
            remaining = max(0, deadline.timeIntervalSince(date))
        } else {
            remaining = remainingSeconds
        }
        return min(1.0, max(0.0, remaining / totalDuration))
    }
}

/// A reusable dismiss timer that tracks remaining duration and pauses cleanly on pointer hover,
/// keyboard focus, or VoiceOver focus, resuming with a minimum grace period.
public final class PausableDismissTimer {
    public let minimumResumeGraceSeconds: TimeInterval
    public var onStateChange: ((PausableDismissProgressSnapshot) -> Void)?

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
        cancelInternal(notify: false)
    }

    public var isPaused: Bool {
        !activePauseReasons.isEmpty
    }

    public var isActive: Bool {
        isRunning
    }

    /// Starts (or restarts) the dismiss timer. Pass `nil` for `duration` when auto-dismiss is disabled.
    public func start(duration: TimeInterval?, onFire: @escaping () -> Void) {
        cancelInternal(notify: false)
        guard let duration = duration, duration.isFinite, duration > 0 else {
            notifyStateChange(at: nowProvider())
            return
        }
        let now = nowProvider()
        self.totalDuration = duration
        self.remainingDuration = duration
        self.onFire = onFire
        self.isRunning = true
        self.activePauseReasons.removeAll()
        schedule(after: duration, from: now)
        notifyStateChange(at: now)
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

    /// Returns a read-only progress snapshot at the supplied timestamp.
    public func progressSnapshot(at date: Date? = nil) -> PausableDismissProgressSnapshot {
        guard isRunning else { return .inactive }
        let now = date ?? nowProvider()
        return PausableDismissProgressSnapshot(
            isActive: true,
            isPaused: isPaused,
            remainingSeconds: remainingSeconds(at: now),
            totalDuration: totalDuration,
            deadline: isPaused ? nil : deadline
        )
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
        notifyStateChange(at: now)
    }

    /// Clears the specified pause reason. When no pause reasons remain, resumes the countdown
    /// with at least `minimumResumeGraceSeconds` remaining.
    @discardableResult
    public func resume(reason: String = "default", at date: Date? = nil) -> TimeInterval? {
        guard isRunning else { return nil }
        let wasPaused = isPaused
        activePauseReasons.remove(reason)
        guard wasPaused, !isPaused else { return nil }

        let effectiveDelay = max(minimumResumeGraceSeconds, remainingDuration)
        remainingDuration = effectiveDelay
        totalDuration = max(totalDuration, effectiveDelay)
        let now = date ?? nowProvider()
        schedule(after: effectiveDelay, from: now)
        notifyStateChange(at: now)
        return effectiveDelay
    }

    /// Cancels any pending dismissal and resets timer state.
    public func cancel() {
        cancelInternal(notify: true)
    }

    private func cancelInternal(notify: Bool) {
        let wasRunning = isRunning
        workItem?.cancel()
        workItem = nil
        deadline = nil
        onFire = nil
        totalDuration = 0
        remainingDuration = 0
        activePauseReasons.removeAll()
        isRunning = false
        if notify && wasRunning {
            notifyStateChange(at: nowProvider())
        }
    }

    private func notifyStateChange(at date: Date) {
        onStateChange?(progressSnapshot(at: date))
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
