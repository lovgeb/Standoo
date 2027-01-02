import Foundation
import Observation
import StandooCore

public struct AutomationRunLog: Identifiable, Equatable {
    public let id = UUID()
    public let ruleID: UUID?
    public let ruleName: String
    public let timestamp: Date
    public let succeeded: Bool
    public let message: String

    public init(
        ruleID: UUID? = nil,
        ruleName: String,
        timestamp: Date,
        succeeded: Bool,
        message: String
    ) {
        self.ruleID = ruleID
        self.ruleName = ruleName
        self.timestamp = timestamp
        self.succeeded = succeeded
        self.message = message
    }
}

@Observable
public final class AutomationExecutor {
    public static let shared = AutomationExecutor()

    public private(set) var recentLogs: [AutomationRunLog] = []
    public private(set) var runningRuleIDs: Set<UUID> = []
    @ObservationIgnored private let runner = AutomationProcessRunner()

    private init() {}

    public func isRunning(ruleID: UUID) -> Bool {
        runningRuleIDs.contains(ruleID)
    }

    public func execute(
        rules: [AutomationRule],
        trigger: AutomationTrigger,
        kind: BreakKind,
        durationSeconds: Int
    ) {
        let matching = rules.filter { $0.isEnabled && $0.trigger == trigger && !$0.payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !matching.isEmpty else { return }

        for rule in matching {
            runRule(rule, trigger: trigger, kind: kind, durationSeconds: durationSeconds, completion: nil)
        }
    }

    public func testRun(
        rule: AutomationRule,
        settings: AppSettings = .default,
        completion: ((AutomationExecutionResult) -> Void)? = nil
    ) {
        guard !rule.payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            let emptyResult = AutomationExecutionResult(succeeded: false, message: "Automation payload is empty.")
            completion?(emptyResult)
            return
        }
        guard !runningRuleIDs.contains(rule.id) else { return }
        let (kind, durationSeconds) = testParameters(for: rule.trigger, settings: settings)
        runRule(rule, trigger: rule.trigger, kind: kind, durationSeconds: durationSeconds, completion: completion)
    }

    private func testParameters(for trigger: AutomationTrigger, settings: AppSettings) -> (BreakKind, Int) {
        switch trigger {
        case .longBreakStart, .longBreakEnd:
            return (.long, max(15, settings.longBreakSeconds))
        case .standBreakStart, .standBreakEnd:
            return (.standUp, max(15, settings.standBreakSeconds))
        case .breakStart, .breakEnd:
            return (.short, max(5, settings.shortBreakSeconds))
        }
    }

    private func runRule(
        _ rule: AutomationRule,
        trigger: AutomationTrigger,
        kind: BreakKind,
        durationSeconds: Int,
        completion: ((AutomationExecutionResult) -> Void)?
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.runningRuleIDs.insert(rule.id)
        }
        runner.run(
            rule: rule,
            trigger: trigger,
            kind: kind,
            durationSeconds: durationSeconds
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.runningRuleIDs.remove(rule.id)
                self.recentLogs.insert(
                    AutomationRunLog(
                        ruleID: rule.id,
                        ruleName: rule.name,
                        timestamp: Date(),
                        succeeded: result.succeeded,
                        message: result.message
                    ),
                    at: 0
                )
                if self.recentLogs.count > 20 {
                    self.recentLogs.removeLast(self.recentLogs.count - 20)
                }
                completion?(result)
            }
        }
    }
}
