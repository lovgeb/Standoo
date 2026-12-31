import AppKit
import StandooCore
import SwiftUI

/// LookAway 2.5-inspired glass orb & capsule wellness nudges with optional edge screen ripple,
/// persistent tick-off orb folding, and combined reminder presentation.
@MainActor
public final class WellnessOverlayController {
    private var panel: NSPanel?
    private var ripplePanel: NSPanel?
    private var orbPanel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private var activeReminders: [DueWellnessReminder] = []
    private var foldedCheckOffReminders: [DueWellnessReminder] = []
    private var lastConfig: WellnessConfig = .default
    private var lastPauseAnimations: Bool = false

    public var onCheckOff: ((String) -> Void)?

    public init() {}

    public func show(reminders: [DueWellnessReminder], config: WellnessConfig, pauseAnimations: Bool = false) {
        guard !reminders.isEmpty else { return }
        lastConfig = config
        lastPauseAnimations = pauseAnimations

        // If an earlier persistent reminder was still waiting, fold it into the top orb.
        let existingPersistent = activeReminders.filter { $0.staysUntilCheckedOff }
        for item in existingPersistent where !foldedCheckOffReminders.contains(where: { $0.sourceId == item.sourceId }) {
            foldedCheckOffReminders.append(item)
        }
        if !foldedCheckOffReminders.isEmpty {
            showFoldedOrb()
        }

        activeReminders = reminders
        dismissWorkItem?.cancel()

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: pauseAnimations)
        if config.rippleScreenOnReminder && !reduceMotion {
            playScreenRipple()
        }

        renderActivePanel()

        let hasPersistent = reminders.contains { $0.staysUntilCheckedOff }
        if !hasPersistent {
            let work = DispatchWorkItem { [weak self] in
                self?.dismissCurrent(foldPersistent: false)
            }
            dismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(max(3, config.displayDurationSeconds)), execute: work)
        }
    }

    public func hideAll() {
        dismissWorkItem?.cancel()
        panel?.orderOut(nil)
        ripplePanel?.orderOut(nil)
        activeReminders.removeAll()
    }

    private func renderActivePanel() {
        guard !activeReminders.isEmpty else {
            panel?.orderOut(nil)
            return
        }
        let primary = activeReminders[0]
        let minDims = panelSize(for: primary.size, count: activeReminders.count)
        let targetPanel = ensurePanel(size: minDims)
        let view = WellnessBannerView(
            reminders: activeReminders,
            onCheckOff: { [weak self] sourceId in
                self?.checkOff(sourceId: sourceId)
            },
            onDismiss: { [weak self] in
                self?.dismissCurrent(foldPersistent: true)
            }
        )
        let host = NSHostingView(rootView: view)
        targetPanel.contentView = host
        if let screen = NSScreen.main {
            let dims = PanelSizingHelper.clampedSize(for: host, minSize: minDims, screen: screen)
            let frame = computeFrame(size: dims, position: primary.position, in: screen.visibleFrame)
            targetPanel.setFrame(frame, display: true)
        }
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: lastPauseAnimations)
        if reduceMotion {
            targetPanel.alphaValue = 1
            targetPanel.orderFrontRegardless()
        } else {
            targetPanel.alphaValue = 0
            targetPanel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.28
                targetPanel.animator().alphaValue = 1
            }
        }
    }

    private func checkOff(sourceId: String) {
        onCheckOff?(sourceId)
        activeReminders.removeAll { $0.sourceId == sourceId }
        foldedCheckOffReminders.removeAll { $0.sourceId == sourceId }
        if activeReminders.isEmpty {
            dismissWorkItem?.cancel()
            panel?.orderOut(nil)
        } else {
            renderActivePanel()
        }
        if foldedCheckOffReminders.isEmpty {
            orbPanel?.orderOut(nil)
        } else {
            showFoldedOrb()
        }
    }

    private func dismissCurrent(foldPersistent: Bool) {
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
        panel?.orderOut(nil)
        activeReminders.removeAll()
    }

    private func showFoldedOrb() {
        guard let first = foldedCheckOffReminders.first else {
            orbPanel?.orderOut(nil)
            return
        }
        let p = ensureOrbPanel()
        let pendingCount = foldedCheckOffReminders.count
        let orbLabel = pendingCount == 1
            ? "Expand 1 pending wellness reminder"
            : "Expand \(pendingCount) pending wellness reminders"
        let view = AccessibleIconButton(
            accessibilityLabel: orbLabel,
            help: orbLabel,
            minHitTarget: 28
        ) { [weak self] in
            guard let self = self else { return }
            let pending = self.foldedCheckOffReminders
            self.foldedCheckOffReminders.removeAll()
            self.orbPanel?.orderOut(nil)
            self.show(reminders: pending, config: self.lastConfig, pauseAnimations: self.lastPauseAnimations)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: first.symbolName)
                    .font(DesignTokens.Typography.captionEmphasis)
                    .foregroundStyle(DesignTokens.textMint)
                    .decorativeAccessibilityHidden()
                Text("\(pendingCount)")
                    .font(DesignTokens.Typography.captionEmphasis)
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(.ultraThickMaterial))
            .overlay(Capsule().strokeBorder(DesignTokens.textMint.opacity(0.55), lineWidth: 1))
        }
        .buttonStyle(AccessibleCardButtonStyle(cornerRadius: 14))

        let host = NSHostingView(rootView: view)
        p.contentView = host
        if let screen = NSScreen.main {
            let size = PanelSizingHelper.clampedSize(for: host, minSize: CGSize(width: 56, height: 28), screen: screen)
            p.setFrame(
                NSRect(
                    x: screen.visibleFrame.midX - size.width * 0.5,
                    y: screen.visibleFrame.maxY - size.height - 10,
                    width: size.width,
                    height: size.height
                ),
                display: true
            )
        }
        p.orderFrontRegardless()
    }

    private func playScreenRipple() {
        guard let screen = NSScreen.main else { return }
        if ripplePanel == nil {
            let rp = NSPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false,
                screen: screen
            )
            rp.level = .screenSaver
            rp.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            rp.isOpaque = false
            rp.backgroundColor = .clear
            rp.ignoresMouseEvents = true
            ripplePanel = rp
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

    private func ensurePanel(size: CGSize) -> NSPanel {
        if let existing = panel { return existing }
        let p = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        panel = p
        return p
    }

    private func ensureOrbPanel() -> NSPanel {
        if let existing = orbPanel { return existing }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 56, height: 28),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        orbPanel = p
        return p
    }
}

private struct WellnessBannerView: View {
    let reminders: [DueWellnessReminder]
    let onCheckOff: (String) -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var useSolidSurface: Bool {
        reduceTransparency || colorSchemeContrast == .increased
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(reminders) { item in
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(DesignTokens.textTeal.opacity(0.22))
                            .frame(width: 34, height: 34)
                        Image(systemName: item.symbolName)
                            .font(DesignTokens.Typography.calloutEmphasis)
                            .foregroundStyle(DesignTokens.textMint)
                    }
                    .decorativeAccessibilityHidden()

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(DesignTokens.Typography.subheadlineEmphasis)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.message)
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    if item.staysUntilCheckedOff {
                        Button("Done") {
                            onCheckOff(item.sourceId)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DesignTokens.ctaTeal)
                        .controlSize(.small)
                        .minimumHitTarget()
                        .accessibilityLabel("Mark \(item.title) as done")
                    }
                }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 34)
        .padding(.vertical, 12)
        .background {
            if useSolidSurface {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
            } else {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.regularMaterial)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    useSolidSurface ? DesignTokens.textMint : DesignTokens.textMint.opacity(0.40),
                    lineWidth: useSolidSurface ? 1.5 : 1
                )
        )
        .overlay(alignment: .topTrailing) {
            DismissIconButton(label: "Dismiss wellness reminder", action: onDismiss)
                .padding(6)
        }
    }
}

private struct ScreenRippleView: View {
    @State private var expand = false

    var body: some View {
        RoundedRectangle(cornerRadius: expand ? 10 : 28, style: .continuous)
            .stroke(DesignTokens.textMint.opacity(expand ? 0.0 : 0.45), lineWidth: expand ? 2 : 12)
            .padding(expand ? 0 : 12)
            .ignoresSafeArea()
            .decorativeAccessibilityHidden()
            .onAppear {
                withAnimation(.easeOut(duration: 0.95)) {
                    expand = true
                }
            }
    }
}
