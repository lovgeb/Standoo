import StandooCore
import SwiftUI

// MARK: - Minimum 24x24pt Hit Target (WCAG 2.2 SC 2.5.8)

struct MinimumHitTargetModifier: ViewModifier {
    var minSize: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .frame(minWidth: minSize, minHeight: minSize)
            .contentShape(Rectangle())
    }
}

extension View {
    func minimumHitTarget(minSize: CGFloat = 24) -> some View {
        modifier(MinimumHitTargetModifier(minSize: minSize))
    }

    func decorativeAccessibilityHidden() -> some View {
        accessibilityHidden(true)
    }

    func accessibleFocusRing(
        isFocused: Bool,
        cornerRadius: CGFloat = 8,
        color: Color = .accentColor,
        lineWidth: CGFloat = 2.5
    ) -> some View {
        modifier(
            FocusRingModifier(
                isFocused: isFocused,
                cornerRadius: cornerRadius,
                color: color,
                lineWidth: lineWidth
            )
        )
    }
}

// MARK: - Reusable Focus Ring Modifier (WCAG 2.2 SC 2.4.7, Technique G195)

struct FocusRingModifier: ViewModifier {
    let isFocused: Bool
    var cornerRadius: CGFloat = 8
    var color: Color = .accentColor
    var lineWidth: CGFloat = 2.5

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(color, lineWidth: isFocused ? lineWidth : 0)
                    .padding(-2)
                    .opacity(isFocused ? 1 : 0)
                    .allowsHitTesting(false)
            }
    }
}

// MARK: - Accessible Borderless Menu Wrapper (WCAG 2.2 SC 2.4.7, Failure F78)

struct AccessibleMenuButton<MenuContent: View, LabelContent: View>: View {
    let accessibilityLabel: String
    var cornerRadius: CGFloat = 8
    var ringColor: Color = .accentColor
    let content: () -> MenuContent
    let label: () -> LabelContent

    @FocusState private var isFocused: Bool

    init(
        accessibilityLabel: String,
        cornerRadius: CGFloat = 8,
        ringColor: Color = .accentColor,
        @ViewBuilder content: @escaping () -> MenuContent,
        @ViewBuilder label: @escaping () -> LabelContent
    ) {
        assert(
            !accessibilityLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            "AccessibleMenuButton requires a non-empty accessibilityLabel")
        self.accessibilityLabel = accessibilityLabel
        self.cornerRadius = cornerRadius
        self.ringColor = ringColor
        self.content = content
        self.label = label
    }

    var body: some View {
        Menu {
            content()
        } label: {
            label()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .focused($isFocused)
        .accessibleFocusRing(isFocused: isFocused, cornerRadius: cornerRadius, color: ringColor)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Decorative Symbol

struct DecorativeSymbol: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .decorativeAccessibilityHidden()
    }
}

// MARK: - Accessible Icon Button (WCAG 2.2 SC 1.1.1, SC 2.5.8, SC 4.1.2)

struct AccessibleIconButton<LabelContent: View>: View {
    let accessibilityLabel: String
    let helpText: String?
    let minHitTarget: CGFloat
    let action: () -> Void
    let label: () -> LabelContent

    init(
        accessibilityLabel: String,
        help: String? = nil,
        minHitTarget: CGFloat = 24,
        action: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> LabelContent
    ) {
        assert(
            !accessibilityLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            "AccessibleIconButton requires a non-empty accessibilityLabel")
        self.accessibilityLabel = accessibilityLabel
        self.helpText = help
        self.minHitTarget = minHitTarget
        self.action = action
        self.label = label
    }

    var body: some View {
        if let helpText {
            buttonCore.help(helpText)
        } else {
            buttonCore
        }
    }

    private var buttonCore: some View {
        Button(action: action) {
            label()
                .minimumHitTarget(minSize: minHitTarget)
        }
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Dismiss Icon Button (WCAG 2.2 SC 1.1.1, SC 2.5.8)

struct DismissIconButton: View {
    enum Style {
        case card
        case overlayCircle
    }

    let label: String
    let style: Style
    let action: () -> Void

    init(label: String = "Dismiss", style: Style = .card, action: @escaping () -> Void) {
        self.label = label
        self.style = style
        self.action = action
    }

    var body: some View {
        switch style {
        case .card:
            Button(action: action) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .minimumHitTarget(minSize: 24)
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
            .accessibilityLabel(label)
            .help(label)
        case .overlayCircle:
            Button(action: action) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background { Circle().fill(Color.primary.opacity(0.06)) }
                    .minimumHitTarget(minSize: 24)
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
            .accessibilityLabel(label)
            .help(label)
        }
    }
}

// MARK: - Synchronized Pausable Dismiss Progress Model (WCAG 2.2 SC 1.3.1, SC 2.2.1)

@MainActor
final class PausableTimerProgressModel: ObservableObject {
    @Published private(set) var progress: CGFloat = 1.0
    @Published private(set) var isPaused: Bool = false
    @Published private(set) var isActive: Bool = false

    private weak var timer: PausableDismissTimer?
    private var tickTimer: Timer?

    func bind(to timer: PausableDismissTimer) {
        self.timer = timer
        timer.onStateChange = { [weak self] _ in
            Task { @MainActor in
                self?.syncFromTimer()
            }
        }
        syncFromTimer()
    }

    func syncFromTimer() {
        guard let timer else {
            stopTicking()
            isActive = false
            isPaused = false
            progress = 0
            return
        }
        isActive = timer.isActive
        isPaused = timer.isPaused
        progress = timer.isActive ? CGFloat(timer.remainingFraction()) : 0
        if timer.isActive && !timer.isPaused {
            startTicking()
        } else {
            stopTicking()
        }
    }

    func reset() {
        stopTicking()
        isActive = false
        isPaused = false
        progress = 1.0
    }

    private func startTicking() {
        guard tickTimer == nil else { return }
        let t = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let timer = self.timer else { return }
                self.isActive = timer.isActive
                self.isPaused = timer.isPaused
                if timer.isActive {
                    self.progress = CGFloat(timer.remainingFraction())
                } else {
                    self.progress = 0
                    self.stopTicking()
                }
            }
        }
        t.tolerance = 0.015
        RunLoop.main.add(t, forMode: .common)
        tickTimer = t
    }

    private func stopTicking() {
        tickTimer?.invalidate()
        tickTimer = nil
    }
}

// MARK: - Hidden Label Toggle & Picker (WCAG 2.2 SC 1.3.1, SC 3.3.2, SC 4.1.2)

struct HiddenLabelToggle: View {
    let label: String
    @Binding var isOn: Bool

    init(_ label: String, isOn: Binding<Bool>) {
        assert(
            !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            "HiddenLabelToggle requires a non-empty semantic label")
        self.label = label
        self._isOn = isOn
    }

    var body: some View {
        Toggle(label, isOn: $isOn)
            .labelsHidden()
            .accessibilityLabel(label)
    }
}

struct HiddenLabelPicker<SelectionValue: Hashable, Content: View>: View {
    let label: String
    @Binding var selection: SelectionValue
    let content: () -> Content

    init(
        _ label: String,
        selection: Binding<SelectionValue>,
        @ViewBuilder content: @escaping () -> Content
    ) {
        assert(
            !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            "HiddenLabelPicker requires a non-empty semantic label")
        self.label = label
        self._selection = selection
        self.content = content
    }

    var body: some View {
        Picker(label, selection: $selection) {
            content()
        }
        .labelsHidden()
        .accessibilityLabel(label)
    }
}

// MARK: - Scoped Row Action Button (WCAG 2.2 SC 2.4.6)

struct ScopedRowActionButton: View {
    let title: String
    let accessibilityLabel: String
    let role: ButtonRole?
    let action: () -> Void

    init(
        _ title: String,
        accessibilityLabel: String,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.accessibilityLabel = accessibilityLabel
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(title, role: role, action: action)
            .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Accessible Step Indicator (WCAG 2.2 SC 1.1.1, SC 1.4.1)

struct AccessibleStepIndicator: View {
    let currentStep: Int  // 1-based
    let totalSteps: Int

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(1...max(1, totalSteps), id: \.self) { step in
                    if step == currentStep {
                        Capsule()
                            .fill(DesignTokens.ctaTeal)
                            .frame(width: 20, height: 8)
                    } else {
                        Circle()
                            .strokeBorder(DesignTokens.controlTrack, lineWidth: 1.5)
                            .background {
                                Circle().fill(DesignTokens.controlTrack.opacity(0.25))
                            }
                            .frame(width: 8, height: 8)
                    }
                }
            }
            .decorativeAccessibilityHidden()

            Text("Step \(currentStep) of \(totalSteps)")
                .font(DesignTokens.Typography.captionEmphasis)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(currentStep) of \(totalSteps)")
    }
}

// MARK: - Accessible Weekday Toggle & Picker (WCAG 2.2 SC 1.4.1, SC 2.5.8, SC 4.1.2)

struct AccessibleWeekdayToggle: View {
    let shortLabel: String
    let fullName: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Group {
            if isSelected {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text(shortLabel)
                            .font(DesignTokens.Typography.captionEmphasis)
                        Image(systemName: "checkmark")
                            .font(.caption2.weight(.bold))
                            .decorativeAccessibilityHidden()
                    }
                    .minimumHitTarget(minSize: 24)
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.ctaTeal)
            } else {
                Button(action: action) {
                    Text(shortLabel)
                        .font(DesignTokens.Typography.caption)
                        .minimumHitTarget(minSize: 24)
                }
                .buttonStyle(.bordered)
            }
        }
        .accessibilityLabel(fullName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }
}

struct AccessibleWeekdayPicker: View {
    private struct WeekdayOption {
        let code: Int
        let short: String
        let full: String
    }

    @Binding var selectedWeekdays: Set<Int>

    private static let weekdays: [WeekdayOption] = [
        WeekdayOption(code: 2, short: "M", full: "Monday"),
        WeekdayOption(code: 3, short: "T", full: "Tuesday"),
        WeekdayOption(code: 4, short: "W", full: "Wednesday"),
        WeekdayOption(code: 5, short: "T", full: "Thursday"),
        WeekdayOption(code: 6, short: "F", full: "Friday"),
        WeekdayOption(code: 7, short: "S", full: "Saturday"),
        WeekdayOption(code: 1, short: "S", full: "Sunday")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Days")
                .font(DesignTokens.Typography.subheadline)
            HStack(spacing: 6) {
                ForEach(Self.weekdays, id: \.code) { day in
                    let active = selectedWeekdays.contains(day.code)
                    AccessibleWeekdayToggle(
                        shortLabel: day.short,
                        fullName: day.full,
                        isSelected: active
                    ) {
                        if active {
                            selectedWeekdays.remove(day.code)
                        } else {
                            selectedWeekdays.insert(day.code)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Accessible Icon Picker (WCAG 2.2 SC 1.1.1, SC 1.4.1, SC 2.4.7, SC 4.1.2)

struct AccessibleIconPicker: View {
    let title: String
    let symbols: [String]
    @Binding var selection: String

    static func humanReadableName(for symbolName: String) -> String {
        switch symbolName {
        case "fork.knife": return "Lunch"
        case "figure.walk": return "Walk"
        case "figure.stand": return "Stand"
        case "cup.and.saucer.fill": return "Coffee"
        case "sunset.fill": return "Sunset"
        case "sun.max.fill": return "Sun"
        case "leaf.fill": return "Leaf"
        case "drop.fill": return "Water Drop"
        case "moon.stars.fill": return "Moon and Stars"
        case "figure.flexibility": return "Stretch"
        case "lungs.fill": return "Breathing"
        case "heart.fill": return "Heart"
        case "sparkles": return "Sparkles"
        default:
            return
                symbolName
                .replacingOccurrences(of: ".fill", with: "")
                .replacingOccurrences(of: ".", with: " ")
                .capitalized
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(DesignTokens.Typography.subheadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(symbols, id: \.self) { sym in
                        let isSelected = (selection == sym)
                        let name = Self.humanReadableName(for: sym)
                        Button {
                            selection = sym
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: sym)
                                    .font(.body)
                                    .foregroundStyle(isSelected ? DesignTokens.textTeal : .primary)
                                    .frame(minWidth: 34, minHeight: 34)
                                    .background {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isSelected ? DesignTokens.textTeal.opacity(0.18) : Color.primary.opacity(0.06))
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(
                                                isSelected ? DesignTokens.textTeal : DesignTokens.controlTrack,
                                                lineWidth: isSelected ? 2 : 1
                                            )
                                    }

                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(DesignTokens.textTeal)
                                        .background {
                                            Circle().fill(Color(nsColor: .windowBackgroundColor))
                                        }
                                        .offset(x: 4, y: -4)
                                        .decorativeAccessibilityHidden()
                                }
                            }
                            .padding(2)
                            .minimumHitTarget(minSize: 34)
                        }
                        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
                        .accessibilityLabel("\(name) icon")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityValue(isSelected ? "Selected" : "Not selected")
                    }
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 2)
            }
        }
    }
}

// MARK: - Accessible Status Icon (WCAG 2.2 SC 1.1.1, SC 1.4.1)

struct AccessibleStatusIcon: View {
    enum Status {
        case granted
        case notGranted
        case succeeded
        case failed

        var symbolName: String {
            switch self {
            case .granted, .succeeded: return "checkmark.circle.fill"
            case .notGranted: return "circle.dashed"
            case .failed: return "exclamationmark.triangle.fill"
            }
        }

        var label: String {
            switch self {
            case .granted: return "Granted"
            case .notGranted: return "Not granted"
            case .succeeded: return "Succeeded"
            case .failed: return "Failed"
            }
        }

        var color: Color {
            switch self {
            case .granted, .succeeded: return DesignTokens.textMint
            case .notGranted: return .secondary
            case .failed: return DesignTokens.textCoral
            }
        }
    }

    let status: Status
    var showsBadgeText: Bool = true

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.symbolName)
                .foregroundStyle(status.color)
                .decorativeAccessibilityHidden()
            if showsBadgeText {
                Text(status.label)
                    .font(DesignTokens.Typography.caption2Emphasis)
                    .foregroundStyle(status.color)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.label)
    }
}

// MARK: - Inline Form Validation Helper (WCAG 2.2 SC 3.3.1)

struct InlineValidationMessage: View {
    let message: String?

    var body: some View {
        if let message, !message.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(DesignTokens.textCoral)
                    .decorativeAccessibilityHidden()
                Text(message)
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(DesignTokens.textCoral)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
