import Foundation
import StandooCore

// Objective-C class names match <cocoa class="..."/> in Resources/Standoo.sdef 1:1.

class MainActorScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.execute(on: .shared)
            }
        }
        return nil
    }

    @MainActor
    func execute(on coordinator: AppCoordinator) {}

    func secondsArgument(default defaultValue: Int, range: ClosedRange<Int>) -> Int {
        let value = (evaluatedArguments?["seconds"] as? NSNumber)?.intValue ?? defaultValue
        return URLCommandParser.clamp(value, to: range)
    }
}

@objc(StandooStartNextBreakCommand)
final class StandooStartNextBreakCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.startNextBreakNow()
    }
}

@objc(StandooStartLongBreakCommand)
final class StandooStartLongBreakCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.startLongBreakNow()
    }
}

@objc(StandooStartStandBreakCommand)
final class StandooStartStandBreakCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.startStandBreakNow()
    }
}

@objc(StandooStartCustomBreakCommand)
final class StandooStartCustomBreakCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        let secs = secondsArgument(default: 120, range: URLCommandParser.customBreakSecondsRange)
        let msg = (evaluatedArguments?["message"] as? String).flatMap { URLCommandParser.sanitizeMessage($0) }
        coordinator.startCustomBreak(seconds: secs, message: msg)
    }
}

@objc(StandooPauseCommand)
final class StandooPauseCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.pauseManual(for: nil)
    }
}

@objc(StandooPauseTemporarilyCommand)
final class StandooPauseTemporarilyCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.pauseManual(for: secondsArgument(default: 600, range: URLCommandParser.pauseSecondsRange))
    }
}

@objc(StandooPostponeBreakCommand)
final class StandooPostponeBreakCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.postponeBreak(by: secondsArgument(default: 300, range: URLCommandParser.postponeSecondsRange))
    }
}

@objc(StandooResumeCommand)
final class StandooResumeCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.resumeManual()
    }
}

@objc(StandooTogglePauseCommand)
final class StandooTogglePauseCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.togglePauseOrResume()
    }
}

@objc(StandooSkipBreakCommand)
final class StandooSkipBreakCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.skipOrAdvanceSkip()
    }
}

@objc(StandooEndBreakCommand)
final class StandooEndBreakCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.endBreakEarly()
    }
}

@objc(StandooRestartCommand)
final class StandooRestartCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.restartCycle()
    }
}

@objc(StandooOpenSettingsCommand)
final class StandooOpenSettingsCommand: MainActorScriptCommand {
    override func execute(on coordinator: AppCoordinator) {
        coordinator.openSettings()
    }
}

@objc(StandooGetStatusCommand)
final class StandooGetStatusCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                AppCoordinator.shared.statusJSONString()
            }
        }
        return DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                AppCoordinator.shared.statusJSONString()
            }
        }
    }
}
