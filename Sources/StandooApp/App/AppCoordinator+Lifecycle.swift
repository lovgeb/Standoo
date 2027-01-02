import AppKit
import Foundation
import StandooCore
import UniformTypeIdentifiers

extension AppCoordinator {
    public func checkForUpdates(userInitiated: Bool = true) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.updater.checkForUpdates(userInitiated: userInitiated)
            switch self.updater.state {
            case .upToDate, .updateAvailable:
                self.settings.lastUpdateCheckTimestamp = Date().timeIntervalSince1970
            default:
                break
            }
        }
    }

    public func performAutomaticUpdateCheckIfNeeded() {
        let shouldCheck = ReleaseUpdateEvaluator.shouldPerformAutomaticCheck(
            automaticallyCheckForUpdates: settings.automaticallyCheckForUpdates,
            lastCheckTimestamp: settings.lastUpdateCheckTimestamp
        )
        guard shouldCheck else { return }
        checkForUpdates(userInitiated: false)
    }

    public func openFeedbackPage() {
        NSWorkspace.shared.open(updater.feedbackURL())
    }

    public func exportDiagnostics() {
        DiagnosticsExporter.exportInteractive(
            settings: settings,
            permissions: permissions,
            updater: updater,
            engineStateLabel: engineState.statusLabel
        )
    }

    public func exportSettingsInteractive() {
        let panel = NSSavePanel()
        panel.title = "Export Standoo Settings"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "standoo-settings-\(Self.exportDateStamp()).json"
        panel.canCreateDirectories = true

        NSApp.activate()
        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        do {
            try settingsStore.exportSettings(settings, to: destinationURL)
            NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
        } catch {
            presentLifecycleAlert(
                style: .warning,
                title: "Could Not Export Settings",
                message: error.localizedDescription
            )
        }
    }

    public func importSettingsInteractive() {
        let panel = NSOpenPanel()
        panel.title = "Import Standoo Settings"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        NSApp.activate()
        guard panel.runModal() == .OK, let sourceURL = panel.url else { return }

        let confirm = NSAlert()
        confirm.alertStyle = .warning
        confirm.messageText = "Import Standoo Settings?"
        confirm.informativeText =
            "Importing \"\(sourceURL.lastPathComponent)\" will replace your current preferences. "
            + "Your current settings will be backed up automatically first."
        confirm.addButton(withTitle: "Cancel")
        let importButton = confirm.addButton(withTitle: "Import Settings")
        importButton.hasDestructiveAction = true

        NSApp.activate()
        guard confirm.runModal() == .alertSecondButtonReturn else { return }

        do {
            let result = try settingsStore.importSettings(from: sourceURL)
            var imported = result.settings
            imported.hasCompletedOnboarding = true
            settings = imported
            syncPublishedState()

            let backupNote =
                result.backupURL != nil
                ? " Your previous settings were backed up automatically."
                : ""
            if result.disabledAutomationsCount > 0 || result.didResetURLSchemeGuards {
                var notices: [String] = []
                if result.disabledAutomationsCount > 0 {
                    let count = result.disabledAutomationsCount
                    let noun = count == 1 ? "automation was" : "automations were"
                    notices.append(
                        "\(count) imported \(noun) disabled for safety. Review and re-enable them manually in Settings > Automations."
                    )
                }
                if result.didResetURLSchemeGuards {
                    notices.append(
                        "URL scheme control guards were reset to safe defaults (URL scheme control disabled and confirmation required for privileged actions)."
                    )
                }
                presentLifecycleAlert(
                    style: .warning,
                    title: "Settings Imported with Security Restrictions",
                    message: "Your Standoo settings have been restored.\(backupNote)\n\n" + notices.joined(separator: "\n")
                )
            } else {
                presentBackupCompletionAlert(
                    title: "Settings Imported",
                    message: "Your Standoo settings have been restored.\(backupNote)",
                    backupURL: result.backupURL
                )
            }
        } catch {
            presentLifecycleAlert(
                style: .warning,
                title: "Could Not Import Settings",
                message: error.localizedDescription
            )
        }
    }

    public func resetSettingsToDefaultsInteractive() {
        let confirm = NSAlert()
        confirm.alertStyle = .warning
        confirm.messageText = "Reset All Settings to Defaults?"
        confirm.informativeText =
            "This restores Standoo's default break schedule, wellness reminders, and preferences. "
            + "Your current settings will be backed up automatically first."
        confirm.addButton(withTitle: "Cancel")
        let resetButton = confirm.addButton(withTitle: "Reset to Defaults")
        resetButton.hasDestructiveAction = true

        NSApp.activate()
        guard confirm.runModal() == .alertSecondButtonReturn else { return }

        do {
            let result = try settingsStore.resetToDefaults()
            var defaults = result.settings
            defaults.hasCompletedOnboarding = true
            settings = defaults
            syncPublishedState()

            let backupNote =
                result.backupURL != nil
                ? " Your previous settings were backed up automatically."
                : ""
            presentBackupCompletionAlert(
                title: "Settings Reset to Defaults",
                message: "Standoo's default settings have been restored.\(backupNote)",
                backupURL: result.backupURL
            )
        } catch {
            presentLifecycleAlert(
                style: .warning,
                title: "Could Not Reset Settings",
                message: error.localizedDescription
            )
        }
    }

    private func presentBackupCompletionAlert(title: String, message: String, backupURL: URL?) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if backupURL != nil {
            alert.addButton(withTitle: "Reveal Backup in Finder")
        }
        NSApp.activate()
        if alert.runModal() == .alertSecondButtonReturn, let backupURL {
            NSWorkspace.shared.activateFileViewerSelecting([backupURL])
        }
    }

    public func exportStatsInteractive(format: StatsExportFormat) {
        flushTodayStatsForExport()

        let panel = NSSavePanel()
        panel.title = format == .json ? "Export Standoo Stats (JSON)" : "Export Standoo Stats (CSV)"
        panel.allowedContentTypes = [format == .json ? .json : .commaSeparatedText]
        panel.nameFieldStringValue = "standoo-stats-\(Self.exportDateStamp()).\(format.fileExtension)"
        panel.canCreateDirectories = true

        NSApp.activate()
        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        do {
            try statsStore.exportStats(
                to: destinationURL,
                format: format,
                targetIntervalMinutes: settings.workIntervalMinutes
            )
            NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
        } catch {
            presentLifecycleAlert(
                style: .warning,
                title: "Could Not Export Stats",
                message: error.localizedDescription
            )
        }
    }

    @discardableResult
    public func clearStatsDayInteractive(dateKey: String) -> Bool {
        let confirm = NSAlert()
        confirm.alertStyle = .warning
        confirm.messageText = "Clear Stats for \(dateKey)?"
        confirm.informativeText =
            "This permanently removes recorded screen time, app usage, website domains, and break history for \(dateKey)."
        confirm.addButton(withTitle: "Clear Day")
        confirm.addButton(withTitle: "Cancel")

        NSApp.activate()
        guard confirm.runModal() == .alertFirstButtonReturn else { return false }

        do {
            try clearStatsDay(dateKey: dateKey)
            return true
        } catch {
            presentLifecycleAlert(
                style: .warning,
                title: "Could Not Clear Day Stats",
                message: error.localizedDescription
            )
            return false
        }
    }

    @discardableResult
    public func clearAllStatsInteractive() -> Bool {
        let confirm = NSAlert()
        confirm.alertStyle = .warning
        confirm.messageText = "Clear All Recorded Stats?"
        confirm.informativeText =
            "This permanently deletes all saved daily Screen Score history, app usage, website domains, and break history from your Mac."
        confirm.addButton(withTitle: "Clear All Stats")
        confirm.addButton(withTitle: "Cancel")

        NSApp.activate()
        guard confirm.runModal() == .alertFirstButtonReturn else { return false }

        do {
            try clearAllRecordedStats()
            return true
        } catch {
            presentLifecycleAlert(
                style: .warning,
                title: "Could Not Clear Stats",
                message: error.localizedDescription
            )
            return false
        }
    }

    private func presentLifecycleAlert(style: NSAlert.Style, title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }

    private static func exportDateStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        return formatter.string(from: Date())
    }
}
