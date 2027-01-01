import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Prevent duplicate menu bar instances when launched twice.
        if let bundleID = Bundle.main.bundleIdentifier {
            let matches = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            if matches.count > 1 {
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            AppCoordinator.shared.bootstrap()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            for url in urls {
                AppCoordinator.shared.handleURL(url)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppCoordinator.shared.flushStatsBeforeTerminate()
        }
    }
}

@main
struct StandooApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    Task { @MainActor in
                        AppCoordinator.shared.openSettings(tab: .screenBreaks)
                    }
                }
                .keyboardShortcut(",", modifiers: .command)

                Button("Check for Updates…") {
                    Task { @MainActor in
                        AppCoordinator.shared.checkForUpdates(userInitiated: true)
                    }
                }
            }
            CommandGroup(replacing: .help) {
                Button("Export Diagnostics…") {
                    Task { @MainActor in
                        AppCoordinator.shared.exportDiagnostics()
                    }
                }

                Button("Send Feedback…") {
                    Task { @MainActor in
                        AppCoordinator.shared.openFeedbackPage()
                    }
                }
            }
            CommandGroup(replacing: .appTermination) {
                Button("Quit Standoo") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q", modifiers: .command)
            }
        }
    }
}
