import Foundation
import StandooCore

// Objective-C class names match <cocoa class="..."/> in Resources/Standoo.sdef 1:1.

@objc(StandooStartNextBreakCommand)
final class StandooStartNextBreakCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            AppCoordinator.shared.startNextBreakNow()
        }
        return nil
    }
}

@objc(StandooStartLongBreakCommand)
final class StandooStartLongBreakCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            AppCoordinator.shared.startLongBreakNow()
        }
        return nil
    }
}

@objc(StandooStartStandBreakCommand)
final class StandooStartStandBreakCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            AppCoordinator.shared.startStandBreakNow()
        }
        return nil
    }
}

@objc(StandooStartCustomBreakCommand)
final class StandooStartCustomBreakCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        let secs = (evaluatedArguments?["seconds"] as? NSNumber)?.intValue ?? 120
        let msg = evaluatedArguments?["message"] as? String
        DispatchQueue.main.async {
            AppCoordinator.shared.startCustomBreak(seconds: max(10, secs), message: msg)
        }
        return nil
    }
}

@objc(StandooPauseCommand)
final class StandooPauseCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            AppCoordinator.shared.pauseManual(for: nil)
        }
        return nil
    }
}

@objc(StandooPauseTemporarilyCommand)
final class StandooPauseTemporarilyCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        let secs = (evaluatedArguments?["seconds"] as? NSNumber)?.intValue ?? 600
        DispatchQueue.main.async {
            AppCoordinator.shared.pauseManual(for: max(30, secs))
        }
        return nil
    }
}

@objc(StandooPostponeBreakCommand)
final class StandooPostponeBreakCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        let secs = (evaluatedArguments?["seconds"] as? NSNumber)?.intValue ?? 300
        DispatchQueue.main.async {
            AppCoordinator.shared.postponeBreak(by: max(60, secs))
        }
        return nil
    }
}

@objc(StandooResumeCommand)
final class StandooResumeCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            AppCoordinator.shared.resumeManual()
        }
        return nil
    }
}

@objc(StandooRestartCommand)
final class StandooRestartCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            AppCoordinator.shared.restartCycle()
        }
        return nil
    }
}

@objc(StandooOpenSettingsCommand)
final class StandooOpenSettingsCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            AppCoordinator.shared.openSettings()
        }
        return nil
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
