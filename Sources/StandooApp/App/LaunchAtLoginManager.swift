import Foundation
import ServiceManagement

public enum LaunchAtLoginManager {
    public static func setEnabled(_ enabled: Bool) {
        // SMAppService only works inside a proper .app bundle; fail softly during bare SwiftPM runs.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            // Silently ignore registration errors when unsigned/non-Applications location prevents launch registration.
        }
    }
}
