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
    let executor = AutomationExecutor.shared
    private let a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(SettingsUndoBuffer.self) private var undoBuffer: SettingsUndoBuffer?
    @State private var sheetMode: AutomationSheetMode?
    @State private var copiedTag: String?

    private let appleScriptSample = "tell application \"Standoo\" to start break for 120 with message \"Stretch!\""
    private let urlSchemeSample = "standoo://start-stand-break"

    private var showsUnconfirmedURLAutomationWarning: Bool {
        coordinator.settings.enableURLSchemeControl
            && !coordinator.settings.confirmPrivilegedURLActions
            && coordinator.settings.allowURLTriggeredAutomations
    }

    var body: some View {
        SettingsPageContainer(tab: .automations) {
            SettingsPrimaryActionButton(title: "Add Automation", icon: "plus") {
                sheetMode = .create
            }
        } content: {
            SettingsSectionCard(
                "Break Event Hooks",
                footer: "Shell scripts receive STANDOO_EVENT, STANDOO_BREAK_KIND, and STANDOO_DURATION_SECONDS."
            ) {
                if coordinator.settings.automations.isEmpty {
                    SettingsEmptyStateCard(
                        icon: "bolt.horizontal",
                        iconColor: DesignTokens.accentCoral,
                        title: "No automations configured",
                        subtitle: "Trigger Apple Shortcuts, AppleScripts, or Shell commands when breaks start or finish.",
                        actionTitle: "Add Automation",
                        actionIcon: "plus"
                    ) {
                        sheetMode = .create
                    }
                } else {
                    ForEach(Array($coordinator.settings.automations.enumerated()), id: \.element.id) { idx, $rule in
                        if idx > 0 { SettingsRowDivider() }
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
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                HStack(spacing: 6) {
                                    SettingsPillBadge(text: rule.trigger.displayName, color: DesignTokens.accentTeal)
                                    SettingsPillBadge(text: rule.kind.displayName, color: .secondary)
                                }
                            }
                            Spacer()
                            ScopedRowActionButton("Run", accessibilityLabel: "Run \(ruleSnapshot.name)") {
                                executor.testRun(rule: ruleSnapshot, settings: coordinator.settings)
                            }
                            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background {
                                Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                            }
                            .minimumHitTarget()

                            ScopedRowActionButton("Edit", accessibilityLabel: "Edit \(ruleSnapshot.name)") {
                                sheetMode = .edit(ruleSnapshot)
                            }
                            .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background {
                                Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                            }
                            .minimumHitTarget()

                            AccessibleIconButton(
                                accessibilityLabel: "Delete \(ruleSnapshot.name)",
                                help: "Delete \(ruleSnapshot.name)",
                                minHitTarget: 24
                            ) {
                                deleteAutomation(ruleSnapshot, at: idx)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))

                            HiddenLabelToggle("Enable \(ruleSnapshot.name)", isOn: $rule.isEnabled)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .tint(DesignTokens.accentTeal)
                        }
                        .padding(.vertical, 10)
                        .contextMenu {
                            Button("Run") { executor.testRun(rule: ruleSnapshot, settings: coordinator.settings) }
                            Button("Edit") { sheetMode = .edit(ruleSnapshot) }
                            Button("Delete", role: .destructive) {
                                deleteAutomation(ruleSnapshot, at: idx)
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
                SettingsToggleRow(
                    title: "Allow URL-Triggered Break Automations & Mac Lock",
                    subtitle: "Run configured break-start/end automations and Mac lock when a break is started via standoo://.",
                    icon: "bolt.shield",
                    iconColor: DesignTokens.accentAmber,
                    isOn: $coordinator.settings.allowURLTriggeredAutomations
                )
                .disabled(!coordinator.settings.enableURLSchemeControl)
                .opacity(coordinator.settings.enableURLSchemeControl ? 1.0 : 0.5)
                if showsUnconfirmedURLAutomationWarning {
                    SettingsRowDivider()
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DesignTokens.accentAmber)
                            .padding(.top, 1)
                        Text(
                            "Confirmation is off while URL-triggered automations are allowed. "
                                + "Any app or link that opens a standoo:// URL can run your break scripts or lock your Mac without prompting."
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }
                SettingsRowDivider()
                codeSnippetRow(title: "AppleScript", code: appleScriptSample, tag: "as")
                SettingsRowDivider()
                codeSnippetRow(
                    title: "URL Scheme",
                    code: "\(urlSchemeSample)  ·  standoo://pause?minutes=15  ·  standoo://postpone?minutes=5  ·  standoo://toggle-pause",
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
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
            }
            Text(code)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.88))
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                }
        }
        .padding(.vertical, 10)
    }

    private func deleteAutomation(_ rule: AutomationRule, at index: Int) {
        coordinator.settings.automations.removeAll { $0.id == rule.id }
        undoBuffer?.register(message: "Deleted \"\(rule.name)\"") {
            guard !coordinator.settings.automations.contains(where: { $0.id == rule.id }) else { return }
            let insertionIndex = min(index, coordinator.settings.automations.count)
            coordinator.settings.automations.insert(rule, at: insertionIndex)
        }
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
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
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
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $payload)
                        .font(DesignTokens.Typography.monospacedCode)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .frame(minHeight: 115)
                        .background {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
                        }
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
                        onSave(
                            AutomationRule(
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
