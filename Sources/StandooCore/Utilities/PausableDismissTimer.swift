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

    public var totalDurationSeconds: TimeInterval {
        totalDuration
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

    /// Returns the remaining fraction in `[0, 1]` relative to the active total duration.
    public func remainingFraction(at date: Date? = nil) -> Double {
        guard isRunning, totalDuration > 0 else { return 0 }
        let remaining = remainingSeconds(at: date)
        return min(1.0, max(0.0, remaining / totalDuration))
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

/// Non-expiring double-Escape skip confirmation state machine (WCAG 2.2 SC 2.2.1).
/// Armed state persists without a timeout until Escape is pressed again, another break action runs,
/// or the break session ends.
public struct BreakEscapeConfirmationState: Equatable {
    public enum Action: Equatable {
        case armed
        case confirmedSkip
    }

    public private(set) var isArmed: Bool = false

    public init() {}

    /// Processes an Escape press when skipping is currently unlocked.
    public mutating func handleEscapePress() -> Action {
        if isArmed {
            isArmed = false
            return .confirmedSkip
        }
        isArmed = true
        return .armed
    }

    /// Disarms the confirmation state when another break action occurs or the session ends.
    public mutating func disarm() {
        isArmed = false
    }
}

/// Static source guardrail scanner enforcing WCAG 2.2 SC 2.5.8 hit targets and `DismissIconButton` usage.
public enum HitTargetGuardrailScanner {
    public struct Violation: Equatable {
        public let filePath: String
        public let lineNumber: Int
        public let rule: String
        public let snippet: String

        public init(filePath: String, lineNumber: Int, rule: String, snippet: String) {
            self.filePath = filePath
            self.lineNumber = lineNumber
            self.rule = rule
            self.snippet = snippet
        }
    }

    private static let rawXmarkPattern = #"Image\s*\(\s*systemName:\s*"xmark"\s*\)"#
    private static let undersizedHitTargetPattern = #"\.minimumHitTarget\s*\(\s*minSize:\s*(?:[0-9]|1[0-9]|2[0-3])(?:\.[0-9]+)?\s*\)"#
    private static let undersizedButtonFramePattern =
        #"Image\s*\(\s*systemName:\s*"(?:minus|plus|xmark)"\s*\)[^\n]*"#
        + #"\.frame\s*\(\s*width:\s*(?:[0-9]|1[0-9]|2[0-4])(?:\.[0-9]+)?\s*,\s*height:\s*(?:[0-9]|1[0-9]|2[0-3])(?:\.[0-9]+)?\s*\)"#

    /// Scans a Swift source string for undersized button frames and raw `xmark` dismiss buttons.
    public static func scan(source: String, filePath: String) -> [Violation] {
        let isAccessibleControls = filePath.hasSuffix("AccessibleControls.swift")
        let lines = source.components(separatedBy: .newlines)
        var violations: [Violation] = []

        let rawXmarkRegex = try? NSRegularExpression(pattern: rawXmarkPattern)
        let undersizedMinRegex = try? NSRegularExpression(pattern: undersizedHitTargetPattern)
        let undersizedFrameRegex = try? NSRegularExpression(pattern: undersizedButtonFramePattern)

        for (idx, line) in lines.enumerated() {
            let lineNum = idx + 1
            let range = NSRange(line.startIndex..., in: line)

            if !isAccessibleControls,
                let regex = rawXmarkRegex,
                regex.firstMatch(in: line, range: range) != nil
            {
                violations.append(
                    Violation(
                        filePath: filePath,
                        lineNumber: lineNum,
                        rule: "raw_xmark_dismiss_button",
                        snippet: line.trimmingCharacters(in: .whitespaces)
                    )
                )
            }

            if let regex = undersizedMinRegex,
                regex.firstMatch(in: line, range: range) != nil
            {
                violations.append(
                    Violation(
                        filePath: filePath,
                        lineNumber: lineNum,
                        rule: "undersized_hit_target",
                        snippet: line.trimmingCharacters(in: .whitespaces)
                    )
                )
            }

            if let regex = undersizedFrameRegex,
                regex.firstMatch(in: line, range: range) != nil
            {
                violations.append(
                    Violation(
                        filePath: filePath,
                        lineNumber: lineNum,
                        rule: "undersized_button_frame",
                        snippet: line.trimmingCharacters(in: .whitespaces)
                    )
                )
            }
        }

        // Also detect multiline raw Button { ... } label: { ... .frame(width: <24, height: <24) } without .minimumHitTarget
        violations.append(contentsOf: scanMultilineUndersizedButtons(lines: lines, filePath: filePath))
        return violations
    }

    private static func scanMultilineUndersizedButtons(lines: [String], filePath: String) -> [Violation] {
        var violations: [Violation] = []
        let frameRegex = try? NSRegularExpression(
            pattern: #"\.frame\s*\(\s*width:\s*([0-9]+(?:\.[0-9]+)?)\s*,\s*height:\s*([0-9]+(?:\.[0-9]+)?)\s*\)"#
        )
        let buttonStartRegex = try? NSRegularExpression(pattern: #"\bButton\s*(?:\(|\{)"#)

        guard let frameRegex, let buttonStartRegex else { return [] }

        for idx in lines.indices {
            let line = lines[idx]
            let range = NSRange(line.startIndex..., in: line)
            guard let match = frameRegex.firstMatch(in: line, range: range),
                let wRange = Range(match.range(at: 1), in: line),
                let hRange = Range(match.range(at: 2), in: line),
                let width = Double(line[wRange]),
                let height = Double(line[hRange]),
                width < 24.0 || height < 24.0
            else {
                continue
            }

            // Look back up to 8 lines for a Button label that directly wraps an interactive icon/swatch
            let lookbackStart = max(0, idx - 8)
            let lookaheadEnd = min(lines.count - 1, idx + 12)
            let priorWindow = lines[lookbackStart...idx].joined(separator: "\n")
            let fullWindow = lines[lookbackStart...lookaheadEnd].joined(separator: "\n")

            let priorRange = NSRange(priorWindow.startIndex..., in: priorWindow)
            let isInsideButton = buttonStartRegex.firstMatch(in: priorWindow, range: priorRange) != nil
            let hasIconOrSwatch = priorWindow.contains("Image(systemName:") || priorWindow.contains("Circle()")
            let hasMinimumHitTarget = fullWindow.contains(".minimumHitTarget")
            let isDecorative = fullWindow.contains("decorativeAccessibilityHidden()") || fullWindow.contains("accessibilityHidden(true)")

            if isInsideButton && hasIconOrSwatch && !hasMinimumHitTarget && !isDecorative {
                violations.append(
                    Violation(
                        filePath: filePath,
                        lineNumber: idx + 1,
                        rule: "undersized_button_frame",
                        snippet: line.trimmingCharacters(in: .whitespaces)
                    )
                )
            }
        }
        return violations
    }
}
