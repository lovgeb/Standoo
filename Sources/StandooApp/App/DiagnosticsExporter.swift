import AppKit
import Foundation
import OSLog
import StandooCore
import UniformTypeIdentifiers

@MainActor
public enum DiagnosticsExporter {
    public static func exportInteractive(
        settings: AppSettings,
        permissions: SystemPermissionsManager,
        updater: UpdateController,
        engineStateLabel: String
    ) {
        let panel = NSSavePanel()
        panel.title = "Export Standoo Diagnostics"
        panel.message = "Diagnostic reports exclude custom automation commands, file paths, and browser URLs."
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "standoo-diagnostics-\(fileTimestamp()).txt"
        panel.canCreateDirectories = true

        NSApp.activate()
        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        let report = buildReport(
            settings: settings,
            permissions: permissions,
            updater: updater,
            engineStateLabel: engineStateLabel
        )
        do {
            try report.write(to: destinationURL, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Could Not Export Diagnostics"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    public static func buildReport(
        settings: AppSettings,
        permissions: SystemPermissionsManager,
        updater: UpdateController,
        engineStateLabel: String
    ) -> String {
        var sections: [String] = []
        let generatedAt = ISO8601DateFormatter().string(from: Date())
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString

        sections.append(
            """
            === Standoo Diagnostics Report ===
            Generated: \(generatedAt)
            App Version: \(updater.formattedVersionBadge)
            macOS: \(osVersion)
            Engine State: \(engineStateLabel)
            """)

        sections.append(
            """
            === Permissions ===
            Screen Recording: \(permissions.screenRecordingGranted ? "Granted" : "Not Granted")
            Calendar Access: \(permissions.calendarState)
            Browser Automation: \(permissions.aggregateAutomationState)
            Launch at Login: \(permissions.launchAtLoginStatus)
            """)

        let redacted = DiagnosticsRedactor.redactedSettings(settings)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let jsonData = try? encoder.encode(redacted) {
            if let jsonString = String(data: jsonData, encoding: .utf8) {
                sections.append(
                    """
                    === Settings (Redacted) ===
                    \(jsonString)
                    """)
            }
        }

        let logs = collectRecentLogs()
        sections.append(
            """
            === Recent Application Logs (Redacted) ===
            \(logs.isEmpty ? "(No recent process log entries found)" : logs)
            """)

        return sections.joined(separator: "\n\n") + "\n"
    }

    private static func collectRecentLogs(limit: Int = 250) -> String {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let since = store.position(date: Date().addingTimeInterval(-3600))
            let entries = try store.getEntries(at: since)
            var lines: [String] = []
            for entry in entries {
                guard let logEntry = entry as? OSLogEntryLog else { continue }
                let timestamp = ISO8601DateFormatter().string(from: logEntry.date)
                let message = DiagnosticsRedactor.redactLogText(logEntry.composedMessage)
                lines.append("[\(timestamp)] [\(logEntry.category)] \(message)")
                if lines.count >= limit {
                    break
                }
            }
            return lines.joined(separator: "\n")
        } catch {
            return "Could not read recent logs: \(error.localizedDescription)"
        }
    }

    private static func fileTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
