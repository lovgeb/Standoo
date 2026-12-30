import Combine
import Foundation
import StandooCore

public struct AutomationRunLog: Identifiable, Equatable {
    public let id = UUID()
    public let ruleName: String
    public let timestamp: Date
    public let succeeded: Bool
    public let message: String
}

public final class AutomationExecutor: ObservableObject {
    public static let shared = AutomationExecutor()

    @Published public private(set) var recentLogs: [AutomationRunLog] = []
    private let queue = DispatchQueue(label: "com.lovgeb.Standoo.automations", qos: .utility)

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
            queue.async { [weak self] in
                let result = self?.runSingle(rule: rule, trigger: trigger, kind: kind, durationSeconds: durationSeconds)
                    ?? (false, "Executor released")
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.recentLogs.insert(
                        AutomationRunLog(
                            ruleName: rule.name,
                            timestamp: Date(),
                            succeeded: result.0,
                            message: result.1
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

    private func runSingle(
        rule: AutomationRule,
        trigger: AutomationTrigger,
        kind: BreakKind,
        durationSeconds: Int
    ) -> (Bool, String) {
        let proc = Process()
        var env = ProcessInfo.processInfo.environment
        env["STANDOO_EVENT"] = trigger.rawValue
        env["STANDOO_BREAK_KIND"] = kind.kindKey
        env["STANDOO_DURATION_SECONDS"] = String(durationSeconds)
        proc.environment = env

        let payload = rule.payload.trimmingCharacters(in: .whitespacesAndNewlines)
        switch rule.kind {
        case .shortcut:
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            proc.arguments = ["run", payload]
        case .appleScript:
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", payload]
        case .shellScript:
            proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
            proc.arguments = ["-c", payload]
        }

        let errPipe = Pipe()
        let outPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = outPipe

        let timeoutWork = DispatchWorkItem {
            if proc.isRunning {
                proc.terminate()
            }
        }

        do {
            try proc.run()
            queue.asyncAfter(deadline: .now() + 15.0, execute: timeoutWork)
            proc.waitUntilExit()
            timeoutWork.cancel()

            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if proc.terminationStatus == 0 {
                return (true, "Completed")
            } else {
                return (false, errText.isEmpty ? "Exit code \(proc.terminationStatus)" : errText)
            }
        } catch {
            timeoutWork.cancel()
            return (false, error.localizedDescription)
        }
    }
}
