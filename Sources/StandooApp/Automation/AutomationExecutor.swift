import Foundation
import Observation
import StandooCore

public struct AutomationRunLog: Identifiable, Equatable {
    public let id = UUID()
    public let ruleName: String
    public let timestamp: Date
    public let succeeded: Bool
    public let message: String
}

@Observable
public final class AutomationExecutor {
    public static let shared = AutomationExecutor()

    public private(set) var recentLogs: [AutomationRunLog] = []
    @ObservationIgnored private let runner = AutomationProcessRunner()

    private init() {}

    public func execute(
        rules: [AutomationRule],
        trigger: AutomationTrigger,
        kind: BreakKind,
        durationSeconds: Int
    ) {
        let matching = rules.filter { $0.isEnabled && $0.trigger == trigger && !$0.payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !matching.isEmpty else { return }

        for rule in matching {
            runner.run(
                rule: rule,
                trigger: trigger,
                kind: kind,
                durationSeconds: durationSeconds
            ) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.recentLogs.insert(
                        AutomationRunLog(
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
                }
            }
        }
    }

    public func testRun(rule: AutomationRule) {
        execute(rules: [rule], trigger: rule.trigger, kind: .short, durationSeconds: 20)
    }
}
