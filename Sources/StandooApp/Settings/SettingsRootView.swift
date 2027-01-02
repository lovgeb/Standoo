import StandooCore
import SwiftUI

struct SettingsRootView: View {
    @Bindable var coordinator: AppCoordinator
    private let a11y = AccessibilityMotionMonitor.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var hoveredSidebarTab: SettingsTab?
    @State private var undoBuffer = SettingsUndoBuffer()

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                sidebarHeader
                    .padding(.horizontal, 14)
                    .padding(.top, 22)
                    .padding(.bottom, 6)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        sidebarSection("OVERVIEW", tabs: [.stats])
                        sidebarSection("BREAKS & WELLNESS", tabs: [.screenBreaks, .plannedBreaks, .breakScreen, .wellness])
                        sidebarSection("SMART TIMING", tabs: [.smartPause, .officeHours])
                        sidebarSection("SYSTEM", tabs: [.soundsAndShortcuts, .automations, .general])
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 2)
                    .padding(.bottom, 8)
                }

                sidebarFooter
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
            }
            .background {
                sidebarBackdrop
            }
            .navigationSplitViewColumnWidth(min: 214, ideal: 232, max: 262)
        } detail: {
            ZStack {
                detailBackdrop

                Group {
                    switch coordinator.selectedSettingsTab {
                    case .stats:
                        StatsDashboardView(coordinator: coordinator)
                    case .screenBreaks:
                        ScreenBreaksSettingsView(coordinator: coordinator)
                    case .plannedBreaks:
                        PlannedBreaksSettingsView(coordinator: coordinator)
                    case .breakScreen:
                        BreakScreenSettingsView(coordinator: coordinator)
                    case .wellness:
                        WellnessSettingsView(coordinator: coordinator)
                    case .smartPause:
                        SmartPauseSettingsView(coordinator: coordinator)
                    case .officeHours:
                        OfficeHoursSettingsView(coordinator: coordinator)
                    case .soundsAndShortcuts:
                        SoundsAndShortcutsSettingsView(coordinator: coordinator)
                    case .automations:
                        AutomationsSettingsView(coordinator: coordinator)
                    case .general:
                        GeneralSettingsView(coordinator: coordinator)
                    }
                }
                .id(coordinator.selectedSettingsTab)
                .transition(
                    a11y.isReduceMotionEnabled
                        ? .opacity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 6)),
                            removal: .opacity
                        )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .animation(
                a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.16) : MotionTokens.customA11yContainer,
                value: coordinator.selectedSettingsTab
            )
            .overlay(alignment: .bottom) {
                if let pending = undoBuffer.current {
                    SettingsUndoBanner(
                        message: pending.message,
                        onUndo: { undoBuffer.performUndo() },
                        onDismiss: { undoBuffer.dismiss() }
                    )
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
                    .transition(
                        a11y.isReduceMotionEnabled
                            ? .opacity
                            : .move(edge: .bottom).combined(with: .opacity)
                    )
                }
            }
            .animation(
                a11y.isReduceMotionEnabled ? .easeInOut(duration: 0.16) : MotionTokens.settingsGridAndStep,
                value: undoBuffer.current?.id
            )
        }
        .environment(undoBuffer)
        .frame(minWidth: 820, minHeight: 560)
    }

    private var sidebarHeader: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(DesignTokens.standooAuroraGradient)
                    .frame(width: 30, height: 30)
                    .shadow(color: DesignTokens.accentTeal.opacity(0.32), radius: 6, x: 0, y: 2)
                Image(systemName: "eye.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Standoo")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Text(coordinator.engineState.statusLabel)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
    }

    private var sidebarFooter: some View {
        let display = ScreenScoreDisplayState(
            score: coordinator.currentScore,
            completedBreaksToday: coordinator.todayCompletedBreaks
        )
        return Button {
            coordinator.selectedSettingsTab = .stats
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.10), lineWidth: 2.5)
                    Circle()
                        .trim(from: 0, to: display.ringProgress)
                        .stroke(display.ringTint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(display.scoreText)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Screen Score")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    Text(display.breaksTodayText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
            }
        }
        .buttonStyle(.pressShrink(scale: 0.96, reduceMotion: a11y.isReduceMotionEnabled))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.accessibilitySummary)
        .accessibilityAddTraits(.isButton)
    }

    private func sidebarSection(_ title: String, tabs: [SettingsTab]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionLabel(title)
                .padding(.horizontal, 8)
                .padding(.bottom, 1)
            ForEach(tabs) { tab in
                sidebarRow(for: tab)
            }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .tracking(0.6)
            .foregroundStyle(.secondary.opacity(0.85))
    }

    private func sidebarRow(for tab: SettingsTab) -> some View {
        let isSelected = coordinator.selectedSettingsTab == tab
        let isHovered = hoveredSidebarTab == tab
        return Button {
            withAnimation(MotionPolicy.shared.shouldReduceMotion ? nil : MotionTokens.settingsGridAndStep) {
                coordinator.selectedSettingsTab = tab
            }
        } label: {
            HStack(spacing: 9) {
                SettingsIconBadge(
                    symbol: tab.symbolName,
                    color: tab.accentColor,
                    size: 22,
                    isActive: isSelected || isHovered
                )
                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.84))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? (colorScheme == .dark
                                ? Color.white.opacity(0.10)
                                : Color.white.opacity(0.76))
                            : (isHovered
                                ? (colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.035))
                                : Color.clear)
                    )
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    tab.accentColor.opacity(colorScheme == .dark ? 0.28 : 0.22),
                                    Color.white.opacity(colorScheme == .dark ? 0.08 : 0.42)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.65
                        )
                }
            }
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 8))
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering in
            hoveredSidebarTab = hovering ? tab : (hoveredSidebarTab == tab ? nil : hoveredSidebarTab)
        }
    }

    @ViewBuilder
    private var sidebarBackdrop: some View {
        if a11y.isReduceTransparencyEnabled {
            OpticalCapabilities.opaqueFaceColor(for: colorScheme)
                .ignoresSafeArea()
        } else {
            VisualEffectBlur(material: .sidebar, blendingMode: .behindWindow, state: .followsWindowActiveState)
                .overlay(
                    colorScheme == .dark ? Color.black.opacity(0.28) : Color.clear
                )
                .overlay(
                    LinearGradient(
                        colors: [
                            DesignTokens.accentTeal.opacity(colorScheme == .dark ? 0.06 : 0.04),
                            Color.clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var detailBackdrop: some View {
        ZStack {
            DesignTokens.settingsDetailBackdrop

            // Very calm peripheral corner ambient washes
            RadialGradient(
                colors: [
                    coordinator.selectedSettingsTab.accentColor.opacity(colorScheme == .dark ? 0.12 : 0.07),
                    .clear
                ],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 520
            )
            RadialGradient(
                colors: [
                    DesignTokens.accentTeal.opacity(colorScheme == .dark ? 0.08 : 0.04),
                    .clear
                ],
                center: .bottomLeading,
                startRadius: 20,
                endRadius: 480
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Shared Calm Optical Settings Primitives

struct SettingsPageContainer<Trailing: View, Content: View>: View {
    let tab: SettingsTab
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPageHeader(tab: tab, trailing: trailing)
                content()
            }
            .frame(maxWidth: 780, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 26)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

extension SettingsPageContainer where Trailing == EmptyView {
    init(tab: SettingsTab, @ViewBuilder content: @escaping () -> Content) {
        self.tab = tab
        self.trailing = { EmptyView() }
        self.content = content
    }
}

struct SettingsPageHeader<Trailing: View>: View {
    let tab: SettingsTab
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            SettingsIconBadge(symbol: tab.symbolName, color: tab.accentColor, size: 42, isActive: true)

            VStack(alignment: .leading, spacing: 3) {
                Text(tab.title)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                Text(tab.subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            trailing()
        }
        .padding(.bottom, 2)
    }
}

struct SettingsIconBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 26
    var isActive: Bool = true
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    isActive
                        ? LinearGradient(
                            colors: [color.opacity(colorScheme == .dark ? 0.34 : 0.20), color.opacity(colorScheme == .dark ? 0.16 : 0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        : LinearGradient(
                            colors: [color.opacity(0.14), color.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                )
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(
                    color.opacity(isActive ? (colorScheme == .dark ? 0.42 : 0.28) : 0.14),
                    lineWidth: 0.75
                )
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(isActive ? color : color.opacity(0.82))
        }
        .frame(width: size, height: size)
    }
}

struct SettingsSectionCard<HeaderTrailing: View, Content: View>: View {
    let title: String?
    let footer: String?
    @ViewBuilder let headerTrailing: () -> HeaderTrailing
    @ViewBuilder let content: () -> Content

    init(
        _ title: String? = nil,
        footer: String? = nil,
        @ViewBuilder headerTrailing: @escaping () -> HeaderTrailing,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.footer = footer
        self.headerTrailing = headerTrailing
        self.content = content
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    private let a11y = AccessibilityMotionMonitor.shared

    private var useSolidHighContrast: Bool {
        DesignTokens.usesSolidHighContrastSurface(
            reduceTransparency: reduceTransparency,
            colorSchemeContrast: colorSchemeContrast,
            monitor: a11y
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if title != nil || HeaderTrailing.self != EmptyView.self {
                HStack(alignment: .firstTextBaseline) {
                    if let title {
                        Text(title)
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary.opacity(0.92))
                    }
                    Spacer()
                    headerTrailing()
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background {
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                if useSolidHighContrast {
                    shape.fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    shape
                        .fill(colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.72))
                        .background {
                            shape.fill(.regularMaterial)
                        }
                }
            }
            .overlay {
                Group {
                    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                    if useSolidHighContrast {
                        shape.strokeBorder(DesignTokens.controlTrack, lineWidth: 1.5)
                    } else {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.16), Color.white.opacity(0.05)]
                                    : [Color.white.opacity(0.92), Color.black.opacity(0.07)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                    }
                }
                .allowsHitTesting(false)
            }
            .shadow(
                color: useSolidHighContrast ? .clear : .black.opacity(colorScheme == .dark ? 0.22 : 0.05),
                radius: useSolidHighContrast ? 0 : 10,
                x: 0,
                y: useSolidHighContrast ? 0 : 4
            )

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension SettingsSectionCard where HeaderTrailing == EmptyView {
    init(
        _ title: String? = nil,
        footer: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.footer = footer
        self.headerTrailing = { EmptyView() }
        self.content = content
    }
}

struct SettingsRowDivider: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
            .frame(height: 0.75)
    }
}

struct SettingsRow<Control: View>: View {
    let title: String
    var subtitle: String?
    var subtitleColor: Color = .secondary
    var icon: String?
    var iconColor: Color = DesignTokens.accentTeal
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let icon {
                SettingsIconBadge(symbol: icon, color: iconColor, size: 26, isActive: true)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(subtitleColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 16)

            control()
        }
        .padding(.vertical, 10)
    }
}

struct SettingsToggleRow: View {
    let title: String
    var subtitle: String?
    var icon: String?
    var iconColor: Color = DesignTokens.accentTeal
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title, subtitle: subtitle, icon: icon, iconColor: iconColor) {
            HiddenLabelToggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(DesignTokens.accentTeal)
        }
    }
}

struct SettingsStepperRow: View {
    let title: String
    var subtitle: String?
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1
    var formatValue: (Int) -> String = { "\($0)" }

    @Environment(\.colorScheme) private var colorScheme
    private let a11y = AccessibilityMotionMonitor.shared

    var body: some View {
        SettingsRow(title: title, subtitle: subtitle) {
            HStack(spacing: 2) {
                Button {
                    value = max(range.lowerBound, value - step)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10.5, weight: .bold))
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressShrink(scale: 0.88, reduceMotion: a11y.isReduceMotionEnabled))
                .disabled(value <= range.lowerBound)
                .opacity(value <= range.lowerBound ? 0.35 : 1.0)
                .accessibilityLabel("Decrease \(title)")

                Text(formatValue(value))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(a11y.isReduceMotionEnabled ? .identity : .numericText())
                    .frame(minWidth: 52)
                    .animation(a11y.isReduceMotionEnabled ? nil : MotionTokens.editorOption, value: value)

                Button {
                    value = min(range.upperBound, value + step)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .bold))
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressShrink(scale: 0.88, reduceMotion: a11y.isReduceMotionEnabled))
                .disabled(value >= range.upperBound)
                .opacity(value >= range.upperBound ? 0.35 : 1.0)
                .accessibilityLabel("Increase \(title)")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .background {
                Capsule(style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
            }
        }
    }
}

struct SettingsPillBadge: View {
    let text: String
    var color: Color = DesignTokens.accentTeal
    var icon: String?
    var onDarkSurface: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    private var usesDarkBacking: Bool {
        onDarkSurface || colorScheme == .dark
    }

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background {
            Capsule(style: .continuous)
                .fill(DesignTokens.pillBacking(for: colorScheme, onDarkSurface: onDarkSurface))
        }
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(color.opacity(usesDarkBacking ? 0.36 : 0.45), lineWidth: 0.75)
        }
    }
}

// MARK: - Shared Undo Buffer & Banner

@MainActor
@Observable
final class SettingsUndoBuffer {
    struct PendingAction: Identifiable {
        let id = UUID()
        let message: String
        let restore: () -> Void
    }

    private(set) var current: PendingAction?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    func register(message: String, durationSeconds: Double = 6.0, restore: @escaping () -> Void) {
        dismissTask?.cancel()
        current = PendingAction(message: message, restore: restore)
        AccessibilityAnnouncer.shared.announce("\(message). Press Command Z to undo.", priority: .high)
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(durationSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }

    func performUndo() {
        guard let pending = current else { return }
        dismissTask?.cancel()
        dismissTask = nil
        current = nil
        pending.restore()
        AccessibilityAnnouncer.shared.announce("Undid change.", priority: .high)
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        current = nil
    }
}

private struct SettingsUndoBanner: View {
    let message: String
    let onUndo: () -> Void
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private let a11y = AccessibilityMotionMonitor.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DesignTokens.accentTeal)
                .decorativeAccessibilityHidden()

            Text(message)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .lineLimit(2)

            Spacer(minLength: 8)

            Button("Undo") {
                onUndo()
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignTokens.ctaTeal)
            .controlSize(.small)
            .keyboardShortcut("z", modifiers: .command)
            .accessibilityLabel("Undo change")

            AccessibleIconButton(
                accessibilityLabel: "Dismiss undo banner",
                help: "Dismiss",
                minHitTarget: 24
            ) {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 460)
        .background {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            if a11y.isReduceTransparencyEnabled {
                shape.fill(OpticalCapabilities.opaqueFaceColor(for: colorScheme))
            } else {
                shape
                    .fill(colorScheme == .dark ? Color.black.opacity(0.68) : Color.white.opacity(0.92))
                    .background {
                        shape.fill(.regularMaterial)
                    }
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(DesignTokens.accentTeal.opacity(0.32), lineWidth: 1)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.36 : 0.14), radius: 14, x: 0, y: 6)
    }
}

// MARK: - Shared Technical Details, Primary CTA & Empty State Helpers

struct TechnicalDetailsDisclosure: View {
    let details: String
    var label: String = "Technical details"
    @State private var isExpanded: Bool = false

    init(_ details: String, label: String = "Technical details") {
        self.details = details
        self.label = label
    }

    var body: some View {
        DisclosureGroup(label, isExpanded: $isExpanded) {
            Text(details)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
    }
}

struct SettingsPrimaryActionButton: View {
    enum Size {
        case regular
        case compact
    }

    let title: String
    var icon: String?
    var size: Size = .regular
    var accessibilityLabel: String?
    let action: () -> Void

    private let a11y = AccessibilityMotionMonitor.shared

    var body: some View {
        Button(action: action) {
            HStack(spacing: size == .regular ? 7 : 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: size == .regular ? 11 : 10, weight: .bold))
                        .decorativeAccessibilityHidden()
                }
                Text(title)
                    .font(.system(size: size == .regular ? 12.5 : 11.5, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(DesignTokens.ctaInk)
            .padding(.horizontal, size == .regular ? 14 : 11)
            .padding(.vertical, size == .regular ? 8 : 5.5)
            .background {
                Capsule(style: .continuous)
                    .fill(DesignTokens.ctaTeal)
                    .shadow(
                        color: DesignTokens.ctaTeal.opacity(size == .regular ? 0.28 : 0.20),
                        radius: size == .regular ? 7 : 5,
                        x: 0,
                        y: size == .regular ? 3 : 2
                    )
            }
        }
        .buttonStyle(.pressShrink(scale: 0.94, reduceMotion: a11y.isReduceMotionEnabled))
        .accessibilityLabel(accessibilityLabel ?? title)
    }
}

struct SettingsEmptyStateCard: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    var actionTitle: String?
    var actionIcon: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            SettingsIconBadge(symbol: icon, color: iconColor, size: 42, isActive: true)
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            if let actionTitle, let action {
                SettingsPrimaryActionButton(
                    title: actionTitle,
                    icon: actionIcon,
                    size: .compact,
                    action: action
                )
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 16)
    }
}

struct SettingsActionButton: View {
    enum Role {
        case neutral
        case tinted(Color = DesignTokens.accentTeal)
        case destructive
    }

    enum Size {
        case regular
        case compact
    }

    let title: String
    var icon: String?
    var role: Role = .neutral
    var size: Size = .compact
    var accessibilityLabel: String?
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private let a11y = AccessibilityMotionMonitor.shared

    private var buttonRole: ButtonRole? {
        if case .destructive = role {
            return .destructive
        }
        return nil
    }

    private var foregroundColor: Color {
        switch role {
        case .neutral:
            return .primary
        case .tinted(let tint):
            return tint
        case .destructive:
            return DesignTokens.accentCoral
        }
    }

    private var backgroundFill: Color {
        switch role {
        case .neutral:
            return DesignTokens.subtleSurface(for: colorScheme)
        case .tinted(let tint):
            return tint.opacity(0.16)
        case .destructive:
            return DesignTokens.accentCoral.opacity(0.14)
        }
    }

    var body: some View {
        Button(role: buttonRole, action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: size == .regular ? 10.5 : 9.5, weight: .bold))
                        .decorativeAccessibilityHidden()
                }
                Text(title)
                    .font(.system(size: size == .regular ? 12 : 11.5, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, size == .regular ? 12 : 10)
            .padding(.vertical, size == .regular ? 6 : 5)
            .background {
                Capsule(style: .continuous).fill(backgroundFill)
            }
            .minimumHitTarget(minSize: 24)
        }
        .buttonStyle(.pressShrink(scale: 0.95, reduceMotion: a11y.isReduceMotionEnabled))
        .accessibilityLabel(accessibilityLabel ?? title)
    }
}

struct SettingsCompactStepper: View {
    enum Style {
        case field
        case inlineCapsule
    }

    let label: String
    var prefix: String?
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1
    var style: Style = .field
    var formatValue: (Int) -> String = { "\($0)" }

    @Environment(\.colorScheme) private var colorScheme
    private let a11y = AccessibilityMotionMonitor.shared

    private var isAtLowerBound: Bool {
        value <= range.lowerBound
    }

    private var isAtUpperBound: Bool {
        value >= range.upperBound
    }

    var body: some View {
        switch style {
        case .field:
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    decrementButton
                    Spacer(minLength: 4)
                    valueText
                    Spacer(minLength: 4)
                    incrementButton
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(DesignTokens.subtleSurface(for: colorScheme))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
                }
            }
            .frame(maxWidth: .infinity)
        case .inlineCapsule:
            HStack(spacing: 4) {
                if let prefix, !prefix.isEmpty {
                    Text(prefix)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                decrementButton
                valueText
                    .frame(minWidth: 44)
                incrementButton
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background {
                Capsule(style: .continuous).fill(DesignTokens.subtleSurface(for: colorScheme))
            }
            .overlay {
                Capsule(style: .continuous).strokeBorder(DesignTokens.hairlineBorder(for: colorScheme), lineWidth: 0.75)
            }
        }
    }

    private var valueText: some View {
        Text(formatValue(value))
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(a11y.isReduceMotionEnabled ? .identity : .numericText())
            .animation(a11y.isReduceMotionEnabled ? nil : MotionTokens.editorOption, value: value)
    }

    private var decrementButton: some View {
        Button {
            value = max(range.lowerBound, value - step)
        } label: {
            Image(systemName: "minus")
                .font(.system(size: 9.5, weight: .bold))
                .minimumHitTarget(minSize: 24)
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
        .disabled(isAtLowerBound)
        .opacity(isAtLowerBound ? 0.35 : 1.0)
        .accessibilityLabel("Decrease \(label)")
    }

    private var incrementButton: some View {
        Button {
            value = min(range.upperBound, value + step)
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 9.5, weight: .bold))
                .minimumHitTarget(minSize: 24)
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 6))
        .disabled(isAtUpperBound)
        .opacity(isAtUpperBound ? 0.35 : 1.0)
        .accessibilityLabel("Increase \(label)")
    }
}
