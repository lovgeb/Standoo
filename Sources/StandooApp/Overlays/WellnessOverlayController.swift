import AppKit
import StandooCore
import SwiftUI

/// LookAway 2.5-inspired glass orb & capsule wellness nudges with optional edge screen ripple,
/// persistent tick-off orb folding, and combined reminder presentation.
@MainActor
public final class WellnessOverlayController {
    private var panel: AccessibleOverlayPanel?
    private var ripplePanel: AccessibleOverlayPanel?
    private var orbPanel: AccessibleOverlayPanel?
    private let dismissTimer = PausableDismissTimer()
    private var activeReminders: [DueWellnessReminder] = []
    private var foldedCheckOffReminders: [DueWellnessReminder] = []
    private var lastConfig: WellnessConfig = .default

    public var onCheckOff: ((String) -> Void)?

    public init() {}

    public func show(reminders: [DueWellnessReminder], config: WellnessConfig) {
        guard !reminders.isEmpty else { return }
        lastConfig = config

        // If an earlier persistent reminder was still waiting, fold it into the top orb.
        let existingPersistent = activeReminders.filter { $0.staysUntilCheckedOff }
        for item in existingPersistent where !foldedCheckOffReminders.contains(where: { $0.sourceId == item.sourceId }) {
            foldedCheckOffReminders.append(item)
        }
        if !foldedCheckOffReminders.isEmpty {
            showFoldedOrb()
        }

        activeReminders = reminders
        dismissTimer.cancel()

        if config.rippleScreenOnReminder {
            playScreenRipple()
        }

        renderActivePanel()

        let titles = reminders.map { "\($0.title): \($0.message)" }.joined(separator: " ")
        AccessibilityAnnouncer.shared.announce(
            "Wellness reminder. \(titles)",
            priority: .medium
        )

        let hasPersistent = reminders.contains { $0.staysUntilCheckedOff }
        if !hasPersistent && config.autoDismissEnabled {
            dismissTimer.start(duration: TimeInterval(max(3, config.displayDurationSeconds))) { [weak self] in
                self?.dismissCurrent(foldPersistent: false)
            }
        }
    }

    public func hideAll() {
        dismissTimer.cancel()
        if let panel = panel {
            OverlayFocusCoordinator.shared.releaseFocus(for: panel)
            panel.orderOut(nil)
        }
        ripplePanel?.orderOut(nil)
        activeReminders.removeAll()
    }

    @discardableResult
    public func focusIfVisible() -> Bool {
        if let panel = panel, panel.isVisible {
            OverlayFocusCoordinator.shared.activateAndFocus(panel: panel, setInitialFocus: true)
            return true
        }
        if let orb = orbPanel, orb.isVisible {
            OverlayFocusCoordinator.shared.activateAndFocus(panel: orb, setInitialFocus: true)
            return true
        }
        return false
    }

    private func renderActivePanel() {
        guard !activeReminders.isEmpty else {
            if let panel = panel {
                OverlayFocusCoordinator.shared.releaseFocus(for: panel)
                panel.orderOut(nil)
            }
            return
        }
        let primary = activeReminders[0]
        let dims = panelSize(for: primary.size, count: activeReminders.count)
        let targetPanel = ensurePanel(size: dims)
        targetPanel.onEscape = { [weak self] in
            self?.dismissCurrent(foldPersistent: true)
        }
        targetPanel.onKeyStatusChanged = { [weak self] isKey in
            if isKey {
                self?.dismissTimer.pause(reason: "focus")
            } else {
                self?.dismissTimer.resume(reason: "focus")
            }
        }

        let view = WellnessBannerView(
            reminders: activeReminders,
            onCheckOff: { [weak self] sourceId in
                self?.checkOff(sourceId: sourceId)
            },
            onDismiss: { [weak self] in
                self?.dismissCurrent(foldPersistent: true)
            },
            onHoverChanged: { [weak self] hovering in
                if hovering {
                    self?.dismissTimer.pause(reason: "hover")
                } else {
                    self?.dismissTimer.resume(reason: "hover")
                }
            }
        )
        targetPanel.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            let frame = computeFrame(size: dims, position: primary.position, in: screen.visibleFrame)
            targetPanel.setFrame(frame, display: true)
        }
        targetPanel.fadeIn(duration: 0.28)
    }

    private func checkOff(sourceId: String) {
        onCheckOff?(sourceId)
        activeReminders.removeAll { $0.sourceId == sourceId }
        foldedCheckOffReminders.removeAll { $0.sourceId == sourceId }
        if activeReminders.isEmpty {
            dismissTimer.cancel()
            if let panel = panel {
                OverlayFocusCoordinator.shared.releaseFocus(for: panel)
                panel.orderOut(nil)
            }
        } else {
            renderActivePanel()
        }
        if foldedCheckOffReminders.isEmpty {
            if let orb = orbPanel {
                OverlayFocusCoordinator.shared.releaseFocus(for: orb)
                orb.orderOut(nil)
            }
        } else {
            showFoldedOrb()
        }
    }

    private func dismissCurrent(foldPersistent: Bool) {
        dismissTimer.cancel()
        if foldPersistent {
            for item in activeReminders where item.staysUntilCheckedOff {
                if !foldedCheckOffReminders.contains(where: { $0.sourceId == item.sourceId }) {
                    foldedCheckOffReminders.append(item)
                }
            }
            if !foldedCheckOffReminders.isEmpty {
                showFoldedOrb()
            }
        }
        if let panel = panel {
            OverlayFocusCoordinator.shared.releaseFocus(for: panel)
            panel.orderOut(nil)
        }
        activeReminders.removeAll()
    }

    private func showFoldedOrb() {
        guard let first = foldedCheckOffReminders.first else {
            if let orb = orbPanel {
                OverlayFocusCoordinator.shared.releaseFocus(for: orb)
                orb.orderOut(nil)
            }
            return
        }
        let p = ensureOrbPanel()
        p.onEscape = { [weak p] in
            if let p = p {
                OverlayFocusCoordinator.shared.releaseFocus(for: p)
            }
        }
        let count = foldedCheckOffReminders.count
        let view = Button { [weak self] in
            guard let self = self else { return }
            let pending = self.foldedCheckOffReminders
            self.foldedCheckOffReminders.removeAll()
            if let orb = self.orbPanel {
                OverlayFocusCoordinator.shared.releaseFocus(for: orb)
                orb.orderOut(nil)
            }
            self.show(reminders: pending, config: self.lastConfig)
            if let panel = self.panel {
                OverlayFocusCoordinator.shared.activateAndFocus(panel: panel, setInitialFocus: true)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: first.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.accentMint)
                Text("\(count)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(.ultraThickMaterial))
            .overlay(Capsule().strokeBorder(DesignTokens.accentMint.opacity(0.55), lineWidth: 1))
        }
        .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule()))
        .accessibilityLabel("Reopen \(count) pending wellness reminder\(count == 1 ? "" : "s")")

        p.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            p.setFrame(NSRect(x: screen.visibleFrame.midX - 28, y: screen.visibleFrame.maxY - 38, width: 56, height: 28), display: true)
        }
        p.orderFrontRegardless()
    }

    private func playScreenRipple() {
        guard let screen = NSScreen.main else { return }
        if ripplePanel == nil {
            ripplePanel = OverlayPanelFactory.makeScreenSaverPanel(
                screen: screen,
                ignoresMouseEvents: true,
                allowsKeyFocus: false
            )
        }
        guard let rp = ripplePanel else { return }
        rp.setFrame(screen.frame, display: true)
        rp.contentView = NSHostingView(rootView: ScreenRippleView())
        rp.alphaValue = 1
        rp.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { [weak rp] in
            rp?.orderOut(nil)
        }
    }

    private func panelSize(for size: ReminderSize, count: Int) -> CGSize {
        let baseW: CGFloat
        let rowH: CGFloat
        switch size {
        case .small:
            baseW = 280
            rowH = 58
        case .medium:
            baseW = 340
            rowH = 68
        case .large:
            baseW = 410
            rowH = 82
        }
        return CGSize(width: baseW, height: rowH + CGFloat(max(0, count - 1)) * 52)
    }

    private func computeFrame(size: CGSize, position: ReminderPosition, in rect: NSRect) -> NSRect {
        let margin: CGFloat = 26
        let x: CGFloat
        let y: CGFloat
        switch position {
        case .topCenter:
            x = rect.midX - size.width * 0.5
            y = rect.maxY - size.height - margin
        case .center:
            x = rect.midX - size.width * 0.5
            y = rect.midY - size.height * 0.5
        case .bottomCenter:
            x = rect.midX - size.width * 0.5
            y = rect.minY + margin
        case .topRight:
            x = rect.maxX - size.width - margin
            y = rect.maxY - size.height - margin
        case .bottomRight:
            x = rect.maxX - size.width - margin
            y = rect.minY + margin
        }
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func ensurePanel(size: CGSize) -> AccessibleOverlayPanel {
        if let existing = panel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(size: size)
        panel = p
        return p
    }

    private func ensureOrbPanel() -> AccessibleOverlayPanel {
        if let existing = orbPanel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(size: CGSize(width: 56, height: 28))
        orbPanel = p
        return p
    }
}

private struct WellnessBannerView: View {
    let reminders: [DueWellnessReminder]
    let onCheckOff: (String) -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(reminders) { item in
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(DesignTokens.accentTeal.opacity(0.22))
                            .frame(width: 34, height: 34)
                        Image(systemName: item.symbolName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DesignTokens.accentMint)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.system(size: 13, weight: .semibold))
                        Text(item.message)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    if item.staysUntilCheckedOff {
                        Button("Done") {
                            onCheckOff(item.sourceId)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DesignTokens.accentTeal)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(DesignTokens.accentMint.opacity(0.32), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(8)
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
            .accessibilityLabel("Dismiss wellness reminder")
        }
        .onHover(perform: onHoverChanged)
    }
}

private struct ScreenRippleView: View {
    @State private var expand = false

    var body: some View {
        RoundedRectangle(cornerRadius: expand ? 10 : 28, style: .continuous)
            .stroke(DesignTokens.accentMint.opacity(expand ? 0.0 : 0.45), lineWidth: expand ? 2 : 12)
            .padding(expand ? 0 : 12)
            .ignoresSafeArea()
            .onAppear {
                withAnimation(.easeOut(duration: 0.95)) {
                    expand = true
                }
            }
    }
}
