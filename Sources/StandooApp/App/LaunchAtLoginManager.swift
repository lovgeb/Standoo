import Foundation
import ServiceManagement

public enum LaunchAtLoginStatus: Equatable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound
    case unavailableOutsideBundle

    public var isEffectivelyEnabled: Bool {
        self == .enabled
    }

    public var statusDescription: String? {
        switch self {
        case .enabled, .notRegistered:
            return nil
        case .requiresApproval:
            return "Approve Standoo in System Settings → General → Login Items to finish enabling Launch at Login."
        case .notFound:
            return "macOS could not locate the Standoo app bundle for Login Items registration."
        case .unavailableOutsideBundle:
            return "Launch at Login requires running Standoo from an installed .app bundle (e.g. /Applications/Standoo.app)."
        }
    }
}

public enum LaunchAtLoginError: Error, LocalizedError, Equatable {
    case unavailableOutsideBundle
    case registrationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unavailableOutsideBundle:
            return "Launch at Login is only available when running Standoo as a packaged .app bundle."
        case .registrationFailed(let message):
            return "Could not update Launch at Login: \(message)"
        }
    }
}

public enum LaunchAtLoginManager {
    public static var isPackagedAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public static func currentStatus() -> LaunchAtLoginStatus {
        guard isPackagedAppBundle else { return .unavailableOutsideBundle }
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .notRegistered:
            return .notRegistered
        case .requiresApproval:
            return .requiresApproval
        case .notFound:
            return .notFound
        @unknown default:
            return .notRegistered
        }
    }

    @discardableResult
    public static func setEnabled(_ enabled: Bool) -> Result<LaunchAtLoginStatus, LaunchAtLoginError> {
        guard isPackagedAppBundle else {
            return .failure(.unavailableOutsideBundle)
        }
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
            return .success(currentStatus())
        } catch {
            return .failure(.registrationFailed(error.localizedDescription))
        }
    }
}
