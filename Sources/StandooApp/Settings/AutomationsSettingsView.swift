import StandooCore
import SwiftUI

struct AutomationsSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @ObservedObject var executor = AutomationExecutor.shared
    @State private var showingEditor = false

    var body: some View {
        Form {
            Section("Break Event Hooks") {
                Text("Automatically run Apple Shortcuts, AppleScripts, or Shell scripts when breaks start or end. Shell scripts receive STANDOO_EVENT, STANDOO_BREAK_KIND, and STANDOO_DURATION_SECONDS.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach($coordinator.settings.automations) { $rule in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.name).font(.body.weight(.medium))
                            Text("\(rule.trigger.displayName) · \(rule.kind.displayName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        ScopedRowActionButton("Run", accessibilityLabel: "Run \(rule.name)") {
                            executor.testRun(rule: rule)
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        ScopedRowActionButton(
                            "Delete",
                            accessibilityLabel: "Delete \(rule.name)",
                            role: .destructive
                        ) {
                            let targetID = rule.id
                            coordinator.settings.automations.removeAll { $0.id == targetID }
                        }
                        .controlSize(.small)
                        .minimumHitTarget()
                        HiddenLabelToggle("Enable \(rule.name)", isOn: $rule.isEnabled)
                    }
                }
                .onDelete { offsets in
                    coordinator.settings.automations.remove(atOffsets: offsets)
                }

                Button {
                    showingEditor = true
                } label: {
                    Label("Add Automation", systemImage: "plus")
                }
            }

            Section("Scripting & URL Scheme") {
                Toggle("Enable standoo:// URL Scheme Control", isOn: $coordinator.settings.enableURLSchemeControl)
                Toggle("Confirm Privileged URL Commands", isOn: $coordinator.settings.confirmPrivilegedURLActions)
                    .disabled(!coordinator.settings.enableURLSchemeControl)
                Text("When enabled, external apps and links can trigger Standoo via standoo:// URLs. Keep confirmation enabled to prevent unintended breaks, pauses, or automations.")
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
        .sheet(isPresented: $showingEditor) {
            NewAutomationSheet { rule in
                coordinator.settings.automations.append(rule)
                showingEditor = false
            } onCancel: {
                showingEditor = false
            }
        }
    }
}

private struct NewAutomationSheet: View {
    @State private var name = "Pause Music on Break"
    @State private var trigger: AutomationTrigger = .breakStart
    @State private var kind: AutomationKind = .appleScript
    @State private var payload = "if application \"Spotify\" is running then tell application \"Spotify\" to pause"

    let onSave: (AutomationRule) -> Void
    let onCancel: () -> Void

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
                Text("Add Automation")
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
                    Button("Cancel", action: onCancel)
                    Button("Save") {
                        onSave(AutomationRule(name: name, trigger: trigger, kind: kind, payload: payload, isEnabled: true))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.ctaTeal)
                    .disabled(isNameBlank || isPayloadBlank)
                }
            }
            .padding(20)
        }
        .frame(minWidth: 440, idealWidth: 480, maxHeight: 580)
    }
}
