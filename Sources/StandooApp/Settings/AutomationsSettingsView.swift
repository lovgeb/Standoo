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
    @State private var sheetMode: AutomationSheetMode?

    var body: some View {
        Form {
            Section("Break Event Hooks") {
                Text(
                    "Automatically run Apple Shortcuts, AppleScripts, or Shell scripts when breaks start or end. "
                        + "Shell scripts receive STANDOO_EVENT, STANDOO_BREAK_KIND, and STANDOO_DURATION_SECONDS."
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach($coordinator.settings.automations) { $rule in
                    let ruleID = rule.id
                    let ruleSnapshot = rule
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.name).font(.body.weight(.medium))
                            Text("\(rule.trigger.displayName) · \(rule.kind.displayName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        ScopedRowActionButton("Run", accessibilityLabel: "Run \(ruleSnapshot.name)") {
                            executor.testRun(rule: ruleSnapshot)
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        ScopedRowActionButton("Edit", accessibilityLabel: "Edit \(ruleSnapshot.name)") {
                            sheetMode = .edit(ruleSnapshot)
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        ScopedRowActionButton(
                            "Delete",
                            accessibilityLabel: "Delete \(ruleSnapshot.name)",
                            role: .destructive
                        ) {
                            coordinator.settings.automations.removeAll { $0.id == ruleID }
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        HiddenLabelToggle("Enable \(ruleSnapshot.name)", isOn: $rule.isEnabled)
                    }
                    .contextMenu {
                        Button("Run") {
                            executor.testRun(rule: ruleSnapshot)
                        }
                        Button("Edit") {
                            sheetMode = .edit(ruleSnapshot)
                        }
                        Button("Delete", role: .destructive) {
                            coordinator.settings.automations.removeAll { $0.id == ruleID }
                        }
                    }
                }
                .onDelete { offsets in
                    coordinator.settings.automations.remove(atOffsets: offsets)
                }

                Button {
                    sheetMode = .create
                } label: {
                    Label("Add Automation", systemImage: "plus")
                }
            }

            Section("Scripting & URL Scheme") {
                Toggle("Enable standoo:// URL Scheme Control", isOn: $coordinator.settings.enableURLSchemeControl)
                Toggle("Confirm Privileged URL Commands", isOn: $coordinator.settings.confirmPrivilegedURLActions)
                    .disabled(!coordinator.settings.enableURLSchemeControl)
                Text(
                    "When enabled, external apps and links can trigger Standoo via standoo:// URLs. "
                        + "Keep confirmation enabled to prevent unintended breaks, pauses, or automations."
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("AppleScript").font(.caption.weight(.semibold))
                    Text("tell application \"Standoo\" to start break for 120 with message \"Stretch!\"")
                        .font(DesignTokens.Typography.monospacedCode)
                        .textSelection(.enabled)
                    Text("URL Scheme").font(.caption.weight(.semibold)).padding(.top, 4)
                    Text("standoo://start-stand-break   ·   standoo://pause?seconds=900   ·   standoo://postpone?seconds=300")
                        .font(DesignTokens.Typography.monospacedCode)
                        .textSelection(.enabled)
                }
            }

            if !executor.recentLogs.isEmpty {
                Section("Recent Executions") {
                    ForEach(executor.recentLogs.prefix(8)) { log in
                        HStack {
                            AccessibleStatusIcon(status: log.succeeded ? .succeeded : .failed)
                            VStack(alignment: .leading) {
                                Text(log.ruleName).font(.caption.weight(.semibold))
                                Text(log.message).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            Text(log.timestamp, style: .time).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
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
            VStack(alignment: .leading, spacing: 12) {
                Text(isEditing ? "Edit Automation" : "Add Automation")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                TextField("Name", text: $name)
                Picker("Trigger", selection: $trigger) {
                    ForEach(AutomationTrigger.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Action Type", selection: $kind) {
                    ForEach(AutomationKind.allCases) { Text($0.displayName).tag($0) }
                }
                Text(kind == .shortcut ? "Shortcut Name:" : "Script Content:").font(.caption)
                TextEditor(text: $payload)
                    .font(DesignTokens.Typography.monospacedCode)
                    .frame(minHeight: 110)
                    .accessibilityLabel(kind == .shortcut ? "Shortcut Name" : "Script Content")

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
                }
            }
            .padding(20)
        }
        .frame(minWidth: 440, idealWidth: 480, maxHeight: 580)
        .alert("Discard unsaved changes?", isPresented: $showDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive, action: onCancel)
        }
    }
}
