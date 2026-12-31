import AppKit
import StandooCore
import SwiftUI

@MainActor
public final class PreBreakHUDController {
    private var hudPanel: NSPanel?
    private var cursorPanel: NSPanel?
    private var overtimePanel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private var overtimeDismissWorkItem: DispatchWorkItem?
    private var cursorTimer: Timer?
    private var lastCursorSize: CGSize = CGSize(width: 76, height: 30)

    public var onStartNow: (() -> Void)?
    public var onPostpone: ((Int) -> Void)?
    public var onAdvanceSkip: (() -> Void)?

    public init() {}

    public func showPreBreakBanner(
        nextKind: BreakKind,
        secondsRemaining: Int,
        visibleSeconds: Int,
        settings: AppSettings
    ) {
        dismissWorkItem?.cancel()
        let panel = ensureHUDPanel()
        let view = PreBreakBannerView(
            nextKind: nextKind,
            secondsRemaining: secondsRemaining,
            allowAdvanceSkip: settings.allowAdvanceSkip,
            onStartNow: { [weak self] in
                self?.hidePreBreakBanner()
                self?.onStartNow?()
            },
            onPostponeFive: { [weak self] in
                self?.hidePreBreakBanner()
                self?.onPostpone?(300)
            },
            onSecondaryAction: { [weak self] in
                self?.hidePreBreakBanner()
                if settings.allowAdvanceSkip {
                    self?.onAdvanceSkip?()
                } else {
                    self?.onPostpone?(900)
                }
            },
            onDismiss: { [weak self] in
                self?.hidePreBreakBanner()
            }
        )
        let host = NSHostingView(rootView: view)
        panel.contentView = host
        if let screen = NSScreen.main {
            let size = PanelSizingHelper.clampedSize(
                for: host,
                minSize: CGSize(width: 390, height: 68),
                screen: screen
            )
            let x = screen.visibleFrame.midX - size.width * 0.5
            let y = screen.visibleFrame.maxY - size.height - 20
            panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        }
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)
        if reduceMotion {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                panel.animator().alphaValue = 1
            }
        }

        let work = DispatchWorkItem { [weak self] in
            self?.hidePreBreakBanner()
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(max(3, visibleSeconds)), execute: work)
    }

    public func hidePreBreakBanner() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        hudPanel?.orderOut(nil)
    }

    public func updateCursorCountdown(secondsRemaining: Int?, pauseAnimations: Bool = false) {
        guard let seconds = secondsRemaining else {
            cursorTimer?.invalidate()
            cursorTimer = nil
            cursorPanel?.orderOut(nil)
            return
        }

        let panel = ensureCursorPanel()
        let host = NSHostingView(rootView: CursorCountdownBadgeView(secondsRemaining: seconds))
        panel.contentView = host
        lastCursorSize = PanelSizingHelper.clampedSize(
            for: host,
            minSize: CGSize(width: 76, height: 30)
        )

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: pauseAnimations)
        if reduceMotion {
            cursorTimer?.invalidate()
            cursorTimer = nil
            anchorCursorBadge(panel)
            panel.orderFrontRegardless()
            return
        }

        positionNearCursor(panel)
        panel.orderFrontRegardless()

        if cursorTimer == nil {
            cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, let p = self.cursorPanel, p.isVisible else { return }
                    if MotionPolicy.shared.shouldReduceMotion(pauseAnimations: pauseAnimations) {
                        self.cursorTimer?.invalidate()
                        self.cursorTimer = nil
                        self.anchorCursorBadge(p)
                        return
                    }
                    self.positionNearCursor(p)
                }
            }
        }
    }

    public func showOvertimeNudge(overtimeSeconds: Int, pauseAnimations: Bool = false) {
        overtimeDismissWorkItem?.cancel()
        let panel = ensureOvertimePanel()
        let view = OvertimeNudgeView(
            overtimeSeconds: overtimeSeconds,
            onTakeBreak: { [weak self] in
                self?.overtimePanel?.orderOut(nil)
                self?.onStartNow?()
            },
            onDismiss: { [weak self] in
                self?.overtimePanel?.orderOut(nil)
            }
        )
        let host = NSHostingView(rootView: view)
        panel.contentView = host
        if let screen = NSScreen.main {
            let size = PanelSizingHelper.clampedSize(
                for: host,
                minSize: CGSize(width: 340, height: 58),
                screen: screen
            )
            let x = screen.visibleFrame.maxX - size.width - 20
            let y = screen.visibleFrame.maxY - size.height - 20
            panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        let work = DispatchWorkItem { [weak self] in
            self?.overtimePanel?.orderOut(nil)
        }
        overtimeDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 9.0, execute: work)
    }

    private func positionNearCursor(_ panel: NSPanel) {
        let loc = NSEvent.mouseLocation
        let w = lastCursorSize.width
        let h = lastCursorSize.height
        panel.setFrame(NSRect(x: loc.x + 18, y: loc.y - h - 12, width: w, height: h), display: false)
    }

    private func anchorCursorBadge(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let w = lastCursorSize.width
        let h = lastCursorSize.height
        let x = screen.visibleFrame.maxX - w - 20
        let y = screen.visibleFrame.maxY - h - 20
        panel.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
    }

    private func ensureHUDPanel() -> NSPanel {
        if let existing = hudPanel { return existing }
        let p = makeFloatingPanel(width: 390, height: 68)
        hudPanel = p
        return p
    }

    private func ensureCursorPanel() -> NSPanel {
        if let existing = cursorPanel { return existing }
        let p = makeFloatingPanel(width: 76, height: 30)
        p.ignoresMouseEvents = true
        cursorPanel = p
        return p
    }

    private func ensureOvertimePanel() -> NSPanel {
        if let existing = overtimePanel { return existing }
        let p = makeFloatingPanel(width: 340, height: 58)
        overtimePanel = p
        return p
    }

    private func makeFloatingPanel(width: CGFloat, height: CGFloat) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        return panel
    }
}

private struct PreBreakBannerView: View {
    let nextKind: BreakKind
    let secondsRemaining: Int
    let allowAdvanceSkip: Bool
    let onStartNow: () -> Void
    let onPostponeFive: () -> Void
    let onSecondaryAction: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var useSolidSurface: Bool {
        reduceTransparency || colorSchemeContrast == .increased
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(DesignTokens.textTeal.opacity(0.20))
                    .frame(width: 36, height: 36)
                Image(systemName: nextKind.symbolName)
                    .font(DesignTokens.Typography.calloutEmphasis)
                    .foregroundStyle(DesignTokens.textMint)
            }
            .decorativeAccessibilityHidden()

            VStack(alignment: .leading, spacing: 2) {
                Text("\(nextKind.displayTitle) in \(TimeFormatting.formatDurationSummary(secondsRemaining))")
                    .font(DesignTokens.Typography.subheadlineEmphasis)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Wrap up your thought before stepping back")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Button("Now", action: onStartNow)
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.ctaTeal)
                    .controlSize(.small)
                    .minimumHitTarget()
                    .accessibilityLabel("Start \(nextKind.displayTitle) now")
                Button("+5m", action: onPostponeFive)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .minimumHitTarget()
                    .accessibilityLabel("Postpone break by 5 minutes")
                Button(allowAdvanceSkip ? "Skip" : "+15m", action: onSecondaryAction)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .minimumHitTarget()
                    .accessibilityLabel(allowAdvanceSkip ? "Skip next break" : "Postpone break by 15 minutes")
            }
            DismissIconButton(label: "Dismiss pre-break banner", action: onDismiss)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            if useSolidSurface {
                Capsule().fill(Color(nsColor: .windowBackgroundColor))
            } else {
                Capsule().fill(.regularMaterial)
            }
        }
        .overlay(
            Capsule().strokeBorder(
                useSolidSurface ? DesignTokens.controlTrack : Color.primary.opacity(0.16),
                lineWidth: useSolidSurface ? 1.5 : 1
            )
        )
    }
}

private struct CursorCountdownBadgeView: View {
    let secondsRemaining: Int

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "eye")
                .font(DesignTokens.Typography.caption2Emphasis)
                .foregroundStyle(DesignTokens.textMint)
                .decorativeAccessibilityHidden()
            Text(secondsRemaining > 0 ? "\(secondsRemaining)s" : "Now")
                .font(DesignTokens.Typography.captionEmphasis)
                .monospacedDigit()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(.ultraThickMaterial))
        .overlay(Capsule().strokeBorder(DesignTokens.textMint.opacity(0.55), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(secondsRemaining > 0 ? "Break in \(secondsRemaining) seconds" : "Break starting now")
    }
}

private struct OvertimeNudgeView: View {
    let overtimeSeconds: Int
    let onTakeBreak: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var useSolidSurface: Bool {
        reduceTransparency || colorSchemeContrast == .increased
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer")
                .font(DesignTokens.Typography.calloutEmphasis)
                .foregroundStyle(DesignTokens.textAmber)
                .decorativeAccessibilityHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text("Overtime: +\(TimeFormatting.formatDurationSummary(overtimeSeconds))")
                    .font(DesignTokens.Typography.captionEmphasis)
                    .fixedSize(horizontal: false, vertical: true)
                Text("You've been focused longer than planned.")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Break", action: onTakeBreak)
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.ctaAmber)
                .controlSize(.small)
                .minimumHitTarget()
                .accessibilityLabel("Take a break now")
            DismissIconButton(label: "Dismiss overtime nudge", action: onDismiss)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            if useSolidSurface {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .windowBackgroundColor))
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    useSolidSurface ? DesignTokens.textAmber : DesignTokens.textAmber.opacity(0.45),
                    lineWidth: useSolidSurface ? 1.5 : 1
                )
        )
    }
}
