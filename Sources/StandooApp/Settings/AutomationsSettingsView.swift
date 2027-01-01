import AppKit
import StandooCore
import SwiftUI

private enum AutomationSheetMode: Identifiable {
    case create
    case edit(AutomationRule)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let rule): return rule.id.uuidString
        }
    }
}

struct AutomationsSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject var executor = AutomationExecutor.shared
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var sheetMode: AutomationSheetMode?
    @State private var copiedTag: String?

    private let appleScriptSample = "tell application \"Standoo\" to start break for 120 with message \"Stretch!\""
    private let urlSchemeSample = "standoo://start-stand-break"

    var body: some View {
        SettingsPageContainer(tab: .automations) {
            Button {
                sheetMode = .create
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .scaledFont(size: 11, weight: .bold)
                        .decorativeAccessibilityHidden()
                    Text("Add Automation")
                        .scaledFont(size: 12.5, weight: .semibold, design: .rounded)
                }
                .foregroundStyle(Color(red: 0.027, green: 0.102, blue: 0.098))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(DesignTokens.softGradient)
                        .shadow(color: DesignTokens.accentMint.opacity(0.24), radius: 7, x: 0, y: 3)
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
                            .scaledFont(size: 26, weight: .light)
                            .foregroundStyle(.secondary)
                            .decorativeAccessibilityHidden()
                        Text("No automations configured")
                            .scaledFont(size: 13.5, weight: .semibold, design: .rounded)
                        Text("Trigger Apple Shortcuts, AppleScripts, or Shell commands when breaks start or finish.")
                            .scaledFont(size: 12)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ForEach(Array($coordinator.settings.automations.enumerated()), id: \.element.id) { idx, $rule in
                        if idx > 0 { SettingsRowDivider() }
                        let ruleID = rule.id
                        let ruleSnapshot = rule
                        HStack(spacing: 12) {
                            SettingsIconBadge(
                                symbol: kindIcon(rule.kind),
                                color: rule.isEnabled ? DesignTokens.accentCoral : .secondary,
                                size: 30,
                                isActive: rule.isEnabled
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name)
                                    .scaledFont(size: 13, weight: .semibold, design: .rounded)
                                HStack(spacing: 6) {
                                    SettingsPillBadge(text: rule.trigger.displayName, color: DesignTokens.accentTeal)
                                    SettingsPillBadge(text: rule.kind.displayName, color: .secondary)
                                }
                            }
                            Spacer()
                            ScopedRowActionButton("Run", accessibilityLabel: "Run \(ruleSnapshot.name)") {
                                AccessibilityAnnouncer.shared.announce("Running automation \(ruleSnapshot.name).", priority: .medium)
                                executor.testRun(rule: ruleSnapshot)
                            }
                            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                            .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                            .minimumHitTarget()

                            ScopedRowActionButton("Edit", accessibilityLabel: "Edit \(ruleSnapshot.name)") {
                                sheetMode = .edit(ruleSnapshot)
                            }
                            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                            .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                            .minimumHitTarget()

                            AccessibleIconButton(
                                accessibilityLabel: "Delete \(ruleSnapshot.name)",
                                help: "Delete \(ruleSnapshot.name)",
                                minHitTarget: 24
                            ) {
                                coordinator.settings.automations.removeAll { $0.id == ruleID }
                            } label: {
                                Image(systemName: "trash")
                                    .scaledFont(size: 12)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)

                            HiddenLabelToggle("Enable \(ruleSnapshot.name)", isOn: $rule.isEnabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .tint(DesignTokens.accentTeal)
                        }
                        .padding(.vertical, 10)
                        .contextMenu {
                            Button("Run") { executor.testRun(rule: ruleSnapshot) }
                            Button("Edit") { sheetMode = .edit(ruleSnapshot) }
                            Button("Delete", role: .destructive) {
                                coordinator.settings.automations.removeAll { $0.id == ruleID }
                            }
                        }
                    }
                }
            }

            SettingsSectionCard(
                "Scripting & URL Scheme",
                footer: "When enabled, external apps and links can trigger Standoo via standoo:// URLs. "
                    + "Keep confirmation enabled to prevent unintended breaks, pauses, or automations."
            ) {
                SettingsToggleRow(
                    title: "Enable standoo:// URL Scheme Control",
                    icon: "link",
                    iconColor: DesignTokens.accentTeal,
                    isOn: $coordinator.settings.enableURLSchemeControl
                )
                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Confirm Privileged URL Commands",
                    icon: "checkmark.shield",
                    iconColor: DesignTokens.accentIndigo,
                    isOn: $coordinator.settings.confirmPrivilegedURLActions
                )
                .disabled(!coordinator.settings.enableURLSchemeControl)
                .opacity(coordinator.settings.enableURLSchemeControl ? 1.0 : 0.5)
                SettingsRowDivider()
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
                            AccessibleStatusIcon(status: log.succeeded ? .succeeded : .failed, showsBadgeText: false)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(log.ruleName)
                                    .scaledFont(size: 12.5, weight: .semibold, design: .rounded)
                                Text(log.message)
                                    .scaledFont(size: 11)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Text(log.timestamp, style: .time)
                                .scaledFont(size: 11, design: .monospaced)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        .onChange(of: executor.recentLogs.first?.id) { _, _ in
            guard let latest = executor.recentLogs.first else { return }
            let outcome = latest.succeeded ? "succeeded" : "failed"
            AccessibilityAnnouncer.shared.announce(
                "Automation \(latest.ruleName) \(outcome). \(latest.message)",
                priority: latest.succeeded ? .medium : .high
            )
        }
        .sheet(item: $sheetMode) { mode in
            let existing: AutomationRule? = {
                if case .edit(let rule) = mode { return rule }
                return nil
            }()
            NewAutomationSheet(existing: existing) { saved in
                if let idx = coordinator.settings.automations.firstIndex(where: { $0.id == saved.id }) {
                    coordinator.settings.automations[idx] = saved
                } else {
                    coordinator.settings.automations.append(saved)
                }
                sheetMode = nil
            } onCancel: {
                sheetMode = nil
            }
        }
    }

    private func codeSnippetRow(title: String, code: String, copyValue: String? = nil, tag: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .scaledFont(size: 12, weight: .semibold, design: .rounded)
                Spacer()
                Button {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(copyValue ?? code, forType: .string)
                    copiedTag = tag
                    AccessibilityAnnouncer.shared.announce("Copied \(title) to clipboard.", priority: .medium)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        if copiedTag == tag { copiedTag = nil }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copiedTag == tag ? "checkmark" : "doc.on.doc")
                            .scaledFont(size: 10, weight: .semibold)
                        Text(copiedTag == tag ? "Copied" : "Copy")
                            .scaledFont(size: 10.5, weight: .semibold, design: .rounded)
                    }
                    .foregroundStyle(copiedTag == tag ? DesignTokens.accentMint : .secondary)
                }
                .buttonStyle(.plain)
                .minimumHitTarget(minSize: 24)
                .accessibilityLabel(copiedTag == tag ? "Copied \(title)" : "Copy \(title)")
            }
            Text(code)
                .scaledFont(size: 11, design: .monospaced)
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
    private let existingID: UUID?
    private let preservedIsEnabled: Bool
    private let initialSnapshot: DraftSnapshot

    @State private var name: String
    @State private var trigger: AutomationTrigger
    @State private var kind: AutomationKind
    @State private var payload: String
    @State private var showDiscardAlert = false
    @Environment(\.colorScheme) private var colorScheme

    let onSave: (AutomationRule) -> Void
    let onCancel: () -> Void

    private struct DraftSnapshot: Equatable {
        let name: String
        let trigger: AutomationTrigger
        let kind: AutomationKind
        let payload: String
    }

    init(
        existing: AutomationRule?,
        onSave: @escaping (AutomationRule) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.existingID = existing?.id
        self.preservedIsEnabled = existing?.isEnabled ?? true
        let initialName = existing?.name ?? "Pause Music on Break"
        let initialTrigger = existing?.trigger ?? .breakStart
        let initialKind = existing?.kind ?? .appleScript
        let initialPayload = existing?.payload ?? "if application \"Spotify\" is running then tell application \"Spotify\" to pause"

        _name = State(initialValue: initialName)
        _trigger = State(initialValue: initialTrigger)
        _kind = State(initialValue: initialKind)
        _payload = State(initialValue: initialPayload)

        self.initialSnapshot = DraftSnapshot(
            name: initialName,
            trigger: initialTrigger,
            kind: initialKind,
            payload: initialPayload
        )
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var currentSnapshot: DraftSnapshot {
        DraftSnapshot(name: name, trigger: trigger, kind: kind, payload: payload)
    }

    private var isEditing: Bool { existingID != nil }

    private var isNameBlank: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isPayloadBlank: Bool {
        payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var validationError: String? {
        let payloadField = kind == .shortcut ? "Shortcut Name" : "Script Content"
        if isNameBlank && isPayloadBlank {
            return "Enter a Name and \(payloadField) before saving."
        } else if isNameBlank {
            return "Enter a Name for this automation before saving."
        } else if isPayloadBlank {
            return "Enter \(payloadField) before saving."
        }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    SettingsIconBadge(symbol: "bolt.horizontal.fill", color: DesignTokens.accentCoral, size: 30, isActive: true)
                    Text(isEditing ? "Edit Automation" : "Add Automation")
                        .scaledFont(size: 16, weight: .semibold, design: .rounded)
                        .accessibilityAddTraits(.isHeader)
                }

                TextField("Name", text: $name)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 12) {
                    Picker("Trigger", selection: $trigger) {
                        ForEach(AutomationTrigger.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("Action Type", selection: $kind) {
                        ForEach(AutomationKind.allCases) { Text($0.displayName).tag($0) }
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(kind == .shortcut ? "Shortcut Name" : "Script Content")
                        .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $payload)
                        .font(DesignTokens.Typography.monospacedCode)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .frame(minHeight: 115)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
                        )
                        .accessibilityLabel(kind == .shortcut ? "Shortcut Name" : "Script Content")
                }

                InlineValidationMessage(message: validationError)

                HStack {
                    Spacer()
                    Button("Cancel") {
                        if currentSnapshot != initialSnapshot {
                            showDiscardAlert = true
                        } else {
                            onCancel()
                        }
                    }
                    .keyboardShortcut(.cancelAction)

                    Button("Save") {
                        onSave(AutomationRule(
                            id: existingID ?? UUID(),
                            name: name,
                            trigger: trigger,
                            kind: kind,
                            payload: payload,
                            isEnabled: preservedIsEnabled
                        ))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.ctaTeal)
                    .disabled(isNameBlank || isPayloadBlank)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(22)
        }
        .frame(minWidth: 440, idealWidth: 480, maxHeight: 580)
        .alert("Discard unsaved changes?", isPresented: $showDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive, action: onCancel)
        }
    }
}
