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

private struct URLSchemeExample {
    let tag: String
    let label: String
    let url: String
}

struct AutomationsSettingsView: View {
    @Bindable var coordinator: AppCoordinator
    let executor = AutomationExecutor.shared
    private let a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(SettingsUndoBuffer.self) private var undoBuffer: SettingsUndoBuffer?
    @State private var sheetMode: AutomationSheetMode?
    @State private var copiedTag: String?
    @State private var expandedLogIDs: Set<UUID> = []
    @State private var expandedRuleLogIDs: Set<UUID> = []

    private let appleScriptSample = "tell application \"Standoo\" to start break for 120 with message \"Stretch!\""
    private let urlSchemeExamples: [URLSchemeExample] = [
        URLSchemeExample(tag: "url-stand", label: "Start Stand-Up Break", url: "standoo://start-stand-break"),
        URLSchemeExample(tag: "url-pause", label: "Pause for 15 Minutes", url: "standoo://pause?seconds=900"),
        URLSchemeExample(tag: "url-postpone", label: "Postpone Break by 5 Minutes", url: "standoo://postpone?seconds=300")
    ]

    private var showsUnconfirmedURLAutomationWarning: Bool {
        coordinator.settings.enableURLSchemeControl
            && !coordinator.settings.confirmPrivilegedURLActions
            && coordinator.settings.allowUnconfirmedURLSideEffects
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
                        automationRuleRow(ruleBinding: $rule, index: idx)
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

                if !coordinator.settings.confirmPrivilegedURLActions {
                    SettingsRowDivider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DesignTokens.accentAmber)
                                .padding(.top, 1)
                            Text(
                                "With confirmation disabled, external standoo:// break URLs suppress break automations "
                                    + "and screen locking by default unless you opt in below."
                            )
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(DesignTokens.accentAmber.opacity(colorScheme == .dark ? 0.14 : 0.10))
                        }

                        SettingsToggleRow(
                            title: "Allow automations & screen lock for unconfirmed URLs",
                            subtitle: "Enable for unattended Raycast, Alfred, or Stream Deck workflows.",
                            icon: "bolt.shield",
                            iconColor: DesignTokens.accentAmber,
                            isOn: $coordinator.settings.allowUnconfirmedURLSideEffects
                        )
                        .disabled(!coordinator.settings.enableURLSchemeControl)
                        .opacity(coordinator.settings.enableURLSchemeControl ? 1.0 : 0.5)
                    }
                    .padding(.vertical, 6)
                }

                SettingsRowDivider()
                SettingsToggleRow(
                    title: "Allow URL-Triggered Break Automations & Mac Lock",
                    subtitle: "Run configured break-start/end automations and Mac lock when a break is started via standoo://.",
                    icon: "bolt.shield",
                    iconColor: DesignTokens.accentAmber,
                    isOn: $coordinator.settings.allowUnconfirmedURLSideEffects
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
                VStack(alignment: .leading, spacing: 8) {
                    Text("URL Scheme Commands")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                    ForEach(urlSchemeExamples, id: \.tag) { item in
                        urlSnippetRow(label: item.label, url: item.url, tag: item.tag)
                    }
                }
                .padding(.vertical, 10)
            }

            if !executor.recentLogs.isEmpty {
                SettingsSectionCard("Recent Executions") {
                    ForEach(Array(executor.recentLogs.prefix(8).enumerated()), id: \.element.id) { idx, log in
                        if idx > 0 { SettingsRowDivider() }
                        recentLogRow(log)
                    }
                }
            }
        }
        .sheet(item: $sheetMode) { mode in
            let existing: AutomationRule? = {
                if case .edit(let rule) = mode { return rule }
                return nil
            }()
            NewAutomationSheet(
                existing: existing,
                settings: coordinator.settings,
                executor: executor
            ) { saved in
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

    private func automationRuleRow(ruleBinding: Binding<AutomationRule>, index: Int) -> some View {
        let ruleSnapshot = ruleBinding.wrappedValue
        let isRunning = executor.isRunning(ruleID: ruleSnapshot.id)
        let latestLog = executor.recentLogs.first { $0.ruleID == ruleSnapshot.id }
        let isExpanded = expandedRuleLogIDs.contains(ruleSnapshot.id)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                SettingsIconBadge(
                    symbol: kindIcon(ruleSnapshot.kind),
                    color: ruleSnapshot.isEnabled ? DesignTokens.accentCoral : .secondary,
                    size: 30,
                    isActive: ruleSnapshot.isEnabled
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(ruleSnapshot.name)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    HStack(spacing: 6) {
                        SettingsPillBadge(text: ruleSnapshot.trigger.displayName, color: DesignTokens.accentTeal)
                        SettingsPillBadge(text: ruleSnapshot.kind.displayName, color: .secondary)
                    }
                }
                Spacer()

                Button {
                    executor.testRun(rule: ruleSnapshot, settings: coordinator.settings)
                } label: {
                    HStack(spacing: 5) {
                        if isRunning {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.72)
                        }
                        Text(isRunning ? "Running" : "Run")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background {
                        Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
                    }
                }
                .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
                .minimumHitTarget()
                .disabled(isRunning)
                .accessibilityLabel(isRunning ? "Running \(ruleSnapshot.name)" : "Run \(ruleSnapshot.name)")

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
                    deleteAutomation(ruleSnapshot, at: index)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))

                HiddenLabelToggle("Enable \(ruleSnapshot.name)", isOn: ruleBinding.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(DesignTokens.accentTeal)
            }

            if let latestLog, !latestLog.succeeded {
                VStack(alignment: .leading, spacing: 4) {
                    Text(latestLog.message)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DesignTokens.accentCoral)
                        .lineLimit(isExpanded ? nil : 2)
                        .textSelection(.enabled)
                    if isTruncatable(latestLog.message) {
                        Button(isExpanded ? "Show less" : "Show full error") {
                            if isExpanded {
                                expandedRuleLogIDs.remove(ruleSnapshot.id)
                            } else {
                                expandedRuleLogIDs.insert(ruleSnapshot.id)
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(DesignTokens.accentTeal)
                    }
                }
                .padding(.leading, 42)
            }
        }
        .padding(.vertical, 10)
        .contextMenu {
            Button("Run") { executor.testRun(rule: ruleSnapshot, settings: coordinator.settings) }
                .disabled(isRunning)
            Button("Edit") { sheetMode = .edit(ruleSnapshot) }
            Button("Delete", role: .destructive) {
                deleteAutomation(ruleSnapshot, at: index)
            }
        }
    }

    private func recentLogRow(_ log: AutomationRunLog) -> some View {
        let isExpanded = expandedLogIDs.contains(log.id)
        return HStack(alignment: .top, spacing: 10) {
            AccessibleStatusIcon(status: log.succeeded ? .succeeded : .failed, showsBadgeText: false)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(log.ruleName)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                Text(log.message)
                    .font(.system(size: 11, design: isExpanded ? .monospaced : .default))
                    .foregroundStyle(.secondary)
                    .lineLimit(isExpanded ? nil : 2)
                    .textSelection(.enabled)
                if isTruncatable(log.message) {
                    Button(isExpanded ? "Show less" : "Show more") {
                        if isExpanded {
                            expandedLogIDs.remove(log.id)
                        } else {
                            expandedLogIDs.insert(log.id)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(DesignTokens.accentTeal)
                }
            }
            Spacer()
            Text(log.timestamp, style: .time)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
    }

    private func isTruncatable(_ message: String) -> Bool {
        message.count > 90 || message.contains("\n")
    }

    private func urlSnippetRow(label: String, url: String, tag: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(url)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.90))
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            copyButton(value: url, tag: tag, accessibilityName: label)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
        }
    }

    private func codeSnippetRow(title: String, code: String, copyValue: String? = nil, tag: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                Spacer()
                copyButton(value: copyValue ?? code, tag: tag, accessibilityName: title)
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

    private func copyButton(value: String, tag: String, accessibilityName: String) -> some View {
        Button {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(value, forType: .string)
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
        .accessibilityLabel(copiedTag == tag ? "Copied \(accessibilityName)" : "Copy \(accessibilityName)")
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
    private static let shellVariables = [
        "STANDOO_EVENT",
        "STANDOO_BREAK_KIND",
        "STANDOO_DURATION_SECONDS"
    ]

    private let existingID: UUID?
    private let draftTestID = UUID()
    private let preservedIsEnabled: Bool
    private let initialSnapshot: DraftSnapshot
    private let settings: AppSettings
    private let executor: AutomationExecutor

    @State private var name: String
    @State private var trigger: AutomationTrigger
    @State private var kind: AutomationKind
    @State private var payload: String
    @State private var showDiscardAlert = false
    @State private var isTesting = false
    @State private var testResult: AutomationExecutionResult?
    @State private var isTestOutputExpanded = false
    @Environment(\.colorScheme) private var colorScheme

    let onSave: (AutomationRule) -> Void
    let onCancel: () -> Void

    private struct DraftSnapshot: Equatable {
        let name: String
        let trigger: AutomationTrigger
        let kind: AutomationKind
        let payload: String
    }

    private static func starterTemplate(for kind: AutomationKind) -> String {
        switch kind {
        case .appleScript:
            return "if application \"Spotify\" is running then tell application \"Spotify\" to pause"
        case .shellScript:
            return "#!/bin/zsh\necho \"Standoo event: $STANDOO_EVENT ($STANDOO_BREAK_KIND, ${STANDOO_DURATION_SECONDS}s)\""
        case .shortcut:
            return ""
        }
    }

    private static func matchesAnyStarterTemplate(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        for kind in AutomationKind.allCases where trimmed == starterTemplate(for: kind).trimmingCharacters(in: .whitespacesAndNewlines) {
            return true
        }
        return false
    }

    init(
        existing: AutomationRule?,
        settings: AppSettings,
        executor: AutomationExecutor,
        onSave: @escaping (AutomationRule) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.existingID = existing?.id
        self.preservedIsEnabled = existing?.isEnabled ?? true
        self.settings = settings
        self.executor = executor
        let initialName = existing?.name ?? "Pause Music on Break"
        let initialTrigger = existing?.trigger ?? .breakStart
        let initialKind = existing?.kind ?? .appleScript
        let initialPayload = existing?.payload ?? Self.starterTemplate(for: initialKind)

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
                .onChange(of: kind) { _, newKind in
                    if !isEditing && Self.matchesAnyStarterTemplate(payload) {
                        payload = Self.starterTemplate(for: newKind)
                    }
                    testResult = nil
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(kind == .shortcut ? "Shortcut Name" : "Script Content")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                    if kind == .shortcut {
                        TextField("Exact Apple Shortcut name (e.g. Pause Focus Music)", text: $payload)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Shortcut Name")
                    } else {
                        if kind == .shellScript {
                            HStack(spacing: 6) {
                                Text("Insert env:")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                ForEach(Self.shellVariables, id: \.self) { variable in
                                    Button("$\(variable)") {
                                        insertShellVariable(variable)
                                    }
                                    .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(DesignTokens.accentTeal)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background {
                                        Capsule(style: .continuous).fill(DesignTokens.accentTeal.opacity(0.12))
                                    }
                                }
                            }
                        }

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
                            .accessibilityLabel("Script Content")
                    }
                }

                if let testResult {
                    testResultBanner(testResult)
                }

                InlineValidationMessage(message: validationError)

                HStack {
                    Button {
                        runDraftTest()
                    } label: {
                        HStack(spacing: 5) {
                            if isTesting {
                                ProgressView()
                                    .controlSize(.small)
                                    .scaleEffect(0.75)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            Text(isTesting ? "Testing…" : "Test Run")
                        }
                    }
                    .disabled(isPayloadBlank || isTesting)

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
        .frame(minWidth: 480, idealWidth: 520, maxHeight: 620)
        .alert("Discard unsaved changes?", isPresented: $showDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive, action: onCancel)
        }
    }

    private func insertShellVariable(_ variable: String) {
        let token = "$\(variable)"
        if payload.isEmpty || payload.hasSuffix(" ") || payload.hasSuffix("\n") {
            payload += token
        } else {
            payload += " \(token)"
        }
    }

    private func runDraftTest() {
        guard !isPayloadBlank, !isTesting else { return }
        isTesting = true
        testResult = nil
        isTestOutputExpanded = false

        let draftRule = AutomationRule(
            id: existingID ?? draftTestID,
            name: isNameBlank ? "Unsaved Draft" : name,
            trigger: trigger,
            kind: kind,
            payload: payload,
            isEnabled: true
        )
        executor.testRun(rule: draftRule, settings: settings) { result in
            isTesting = false
            testResult = result
        }
    }

    private func testResultBanner(_ result: AutomationExecutionResult) -> some View {
        let accent = result.succeeded ? DesignTokens.accentMint : DesignTokens.accentCoral
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: result.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                Text(result.succeeded ? "Test run succeeded" : "Test run failed")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                Spacer()
                Button(isTestOutputExpanded ? "Hide Output" : "Show Output") {
                    isTestOutputExpanded.toggle()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(DesignTokens.accentTeal)
            }

            Text(result.message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(isTestOutputExpanded ? nil : 2)
                .textSelection(.enabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(accent.opacity(colorScheme == .dark ? 0.14 : 0.09))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(accent.opacity(0.28), lineWidth: 0.75)
        }
    }
}
