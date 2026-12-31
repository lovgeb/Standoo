import AppKit
import StandooCore
import SwiftUI

struct AutomationsSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var executor = AutomationExecutor.shared
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var showingEditor = false
    @State private var copiedTag: String?

    private let appleScriptSample = "tell application \"Standoo\" to start break for 120 with message \"Stretch!\""
    private let urlSchemeSample = "standoo://start-stand-break"

    var body: some View {
        SettingsPageContainer(tab: .automations) {
            Button {
                showingEditor = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                    Text("Add Automation")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Color(red: 0.027, green: 0.102, blue: 0.098))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(DesignTokens.softGradient)
                        .shadow(color: DesignTokens.accentMint.opacity(0.30), radius: 8, x: 0, y: 3)
                )
            }
            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
        } content: {
            SettingsSectionCard(
                "Break Event Hooks",
                footer: "Shell scripts receive STANDOO_EVENT, STANDOO_BREAK_KIND, and STANDOO_DURATION_SECONDS."
            ) {
                if coordinator.settings.automations.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "bolt.horizontal")
                            .font(.system(size: 26, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("No automations configured")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        Text("Trigger Apple Shortcuts, AppleScripts, or Shell commands when breaks start or finish.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ForEach(Array(coordinator.settings.automations.enumerated()), id: \.element.id) { idx, rule in
                        if idx > 0 { SettingsRowDivider() }
                        HStack(spacing: 12) {
                            SettingsIconBadge(
                                symbol: kindIcon(rule.kind),
                                color: rule.isEnabled ? DesignTokens.accentCoral : .secondary,
                                size: 30,
                                isActive: rule.isEnabled
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                HStack(spacing: 6) {
                                    SettingsPillBadge(text: rule.trigger.displayName, color: DesignTokens.accentTeal)
                                    SettingsPillBadge(text: rule.kind.displayName, color: .secondary)
                                }
                            }
                            Spacer()
                            Button("Run") {
                                executor.testRun(rule: rule)
                            }
                            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))

                            Button {
                                coordinator.settings.automations.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)

                            Toggle("", isOn: $coordinator.settings.automations[idx].isEnabled)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .tint(DesignTokens.accentTeal)
                        }
                        .padding(.vertical, 10)
                    }
                }
            }

            SettingsSectionCard("Scripting & URL Scheme") {
                codeSnippetRow(title: "AppleScript", code: appleScriptSample, tag: "as")
                SettingsRowDivider()
                codeSnippetRow(
                    title: "URL Scheme",
                    code: "\(urlSchemeSample)  ·  standoo://pause?seconds=900  ·  standoo://postpone?seconds=300",
                    copyValue: urlSchemeSample,
                    tag: "url"
                )
            }

            if !executor.recentLogs.isEmpty {
                SettingsSectionCard("Recent Executions") {
                    ForEach(Array(executor.recentLogs.prefix(8).enumerated()), id: \.element.id) { idx, log in
                        if idx > 0 { SettingsRowDivider() }
                        HStack(spacing: 10) {
                            Image(systemName: log.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(log.succeeded ? DesignTokens.accentMint : DesignTokens.accentCoral)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(log.ruleName)
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                Text(log.message)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Text(log.timestamp, style: .time)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            NewAutomationSheet { rule in
                coordinator.settings.automations.append(rule)
                showingEditor = false
            } onCancel: {
                showingEditor = false
            }
        }
    }

    private func codeSnippetRow(title: String, code: String, copyValue: String? = nil, tag: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                Spacer()
                Button {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(copyValue ?? code, forType: .string)
                    copiedTag = tag
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        if copiedTag == tag { copiedTag = nil }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copiedTag == tag ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                        Text(copiedTag == tag ? "Copied" : "Copy")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(copiedTag == tag ? DesignTokens.accentMint : .secondary)
                }
                .buttonStyle(.plain)
            }
            Text(code)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.88))
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
        }
        .padding(.vertical, 10)
    }

    private func kindIcon(_ kind: AutomationKind) -> String {
        switch kind {
        case .shortcut: return "square.stack.3d.up.fill"
        case .appleScript: return "scroll.fill"
        case .shellScript: return "terminal.fill"
        }
    }
}

private struct NewAutomationSheet: View {
    @State private var name = "Pause Music on Break"
    @State private var trigger: AutomationTrigger = .breakStart
    @State private var kind: AutomationKind = .appleScript
    @State private var payload = "if application \"Spotify\" is running then tell application \"Spotify\" to pause"
    @Environment(\.colorScheme) private var colorScheme

    let onSave: (AutomationRule) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                SettingsIconBadge(symbol: "bolt.horizontal.fill", color: DesignTokens.accentCoral, size: 30, isActive: true)
                Text("Add Automation")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
            }

            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 12) {
                Picker("Trigger", selection: $trigger) {
                    ForEach(AutomationTrigger.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Action", selection: $kind) {
                    ForEach(AutomationKind.allCases) { Text($0.displayName).tag($0) }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(kind == .shortcut ? "Shortcut Name" : "Script Content")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                TextEditor(text: $payload)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 120)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75))
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(AutomationRule(name: name, trigger: trigger, kind: kind, payload: payload, isEnabled: true))
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.accentTeal)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || payload.trimmingCharacters(in: .whitespaces).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460)
    }
}
