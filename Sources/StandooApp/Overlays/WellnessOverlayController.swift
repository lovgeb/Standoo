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
        dismissWorkItem?.cancel()

        if config.rippleScreenOnReminder {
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
        let dims = panelSize(for: primary.size, count: activeReminders.count)
        let targetPanel = ensurePanel(size: dims)
        let view = WellnessBannerView(
            reminders: activeReminders,
            onCheckOff: { [weak self] sourceId in
                self?.checkOff(sourceId: sourceId)
            },
            onDismiss: { [weak self] in
                self?.dismissCurrent(foldPersistent: true)
            }
        )
        targetPanel.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            let frame = computeFrame(size: dims, position: primary.position, in: screen.visibleFrame)
            targetPanel.setFrame(frame, display: true)
        }
        targetPanel.alphaValue = 0
        targetPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            targetPanel.animator().alphaValue = 1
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
        let view = Button { [weak self] in
            guard let self = self else { return }
            let pending = self.foldedCheckOffReminders
            self.foldedCheckOffReminders.removeAll()
            self.orbPanel?.orderOut(nil)
            self.show(reminders: pending, config: self.lastConfig)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: first.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.accentMint)
                Text("\(foldedCheckOffReminders.count)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(.ultraThickMaterial))
            .overlay(Capsule().strokeBorder(DesignTokens.accentMint.opacity(0.55), lineWidth: 1))
        }
        .buttonStyle(.plain)

        p.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            p.setFrame(NSRect(x: screen.visibleFrame.midX - 28, y: screen.visibleFrame.maxY - 38, width: 56, height: 28), display: true)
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
            .buttonStyle(.plain)
        }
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
