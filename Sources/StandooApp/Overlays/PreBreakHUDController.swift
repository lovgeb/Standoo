import AppKit
import StandooCore
import SwiftUI

@MainActor
public final class PreBreakHUDController {
    private var hudPanel: AccessibleOverlayPanel?
    private var cursorPanel: AccessibleOverlayPanel?
    private var overtimePanel: AccessibleOverlayPanel?
    private let preBreakDismissTimer = PausableDismissTimer()
    private let overtimeDismissTimer = PausableDismissTimer()
    private var cursorTimer: Timer?

    public var onStartNow: (() -> Void)?
    public var onPostpone: ((Int) -> Bool)?
    public var onAdvanceSkip: (() -> Bool)?

    public init() {}

    public func showPreBreakBanner(
        nextKind: BreakKind,
        secondsRemaining: Int,
        visibleSeconds: Int,
        settings: AppSettings,
        capabilities: PreBreakCapabilities
    ) {
        preBreakDismissTimer.cancel()
        let panel = ensureHUDPanel()
        panel.onEscape = { [weak self] in
            self?.hidePreBreakBanner()
        }
        panel.onKeyStatusChanged = { [weak self] isKey in
            if isKey {
                self?.preBreakDismissTimer.pause(reason: "focus")
            } else {
                self?.preBreakDismissTimer.resume(reason: "focus")
            }
        }

        let view = PreBreakBannerView(
            nextKind: nextKind,
            secondsRemaining: secondsRemaining,
            allowAdvanceSkip: settings.allowAdvanceSkip,
            capabilities: capabilities,
            onStartNow: { [weak self] in
                self?.hidePreBreakBanner()
                self?.onStartNow?()
            },
            onPostponeFive: { [weak self] in
                guard self?.onPostpone?(300) == true else { return }
                self?.hidePreBreakBanner()
            },
            onSecondaryAction: { [weak self] in
                if settings.allowAdvanceSkip {
                    guard self?.onAdvanceSkip?() == true else { return }
                    self?.hidePreBreakBanner()
                } else {
                    guard self?.onPostpone?(900) == true else { return }
                    self?.hidePreBreakBanner()
                }
            },
            onDismiss: { [weak self] in
                self?.hidePreBreakBanner()
            },
            onHoverChanged: { [weak self] hovering in
                if hovering {
                    self?.preBreakDismissTimer.pause(reason: "hover")
                } else {
                    self?.preBreakDismissTimer.resume(reason: "hover")
                }
            }
        )
        panel.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            let width: CGFloat = 390
            let height: CGFloat = 68
            let x = screen.visibleFrame.midX - width * 0.5
            let y = screen.visibleFrame.maxY - height - 20
            panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }
        panel.fadeIn(duration: 0.25)

        let summary = TimeFormatting.formatDurationSummary(secondsRemaining)
        let focusHint = settings.hotKeys.focusActiveHUD.isEnabled
            ? " Press \(settings.hotKeys.focusActiveHUD.displayLabel) to focus actions."
            : ""
        AccessibilityAnnouncer.shared.announce(
            "\(nextKind.displayTitle) in \(summary).\(focusHint)",
            priority: .medium
        )

        let duration: TimeInterval? = settings.autoDismissNotifications ? TimeInterval(max(3, visibleSeconds)) : nil
        preBreakDismissTimer.start(duration: duration) { [weak self] in
            self?.hidePreBreakBanner()
        }
        if NSWorkspace.shared.isVoiceOverEnabled && panel.isKeyWindow {
            preBreakDismissTimer.pause(reason: "focus")
        }
    }

    public func hidePreBreakBanner() {
        preBreakDismissTimer.cancel()
        if let panel = hudPanel {
            OverlayFocusCoordinator.shared.releaseFocus(for: panel)
            panel.orderOut(nil)
        }
    }

    public func updateCursorCountdown(secondsRemaining: Int?, pauseAnimations: Bool = false) {
        guard let seconds = secondsRemaining else {
            cursorTimer?.invalidate()
            cursorTimer = nil
            cursorPanel?.orderOut(nil)
            return
        }

        let panel = ensureCursorPanel()
        panel.contentView = NSHostingView(rootView: CursorCountdownBadgeView(secondsRemaining: seconds))
        positionNearCursor(panel)
        panel.orderFrontRegardless()

        if cursorTimer == nil {
            cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, let p = self.cursorPanel, p.isVisible else { return }
                    self.positionNearCursor(p)
                }
            }
        }
    }

    public func showOvertimeNudge(overtimeSeconds: Int, settings: AppSettings = .default) {
        overtimeDismissTimer.cancel()
        let panel = ensureOvertimePanel()
        panel.onEscape = { [weak self] in
            self?.hideOvertimeNudge()
        }
        panel.onKeyStatusChanged = { [weak self] isKey in
            if isKey {
                self?.overtimeDismissTimer.pause(reason: "focus")
            } else {
                self?.overtimeDismissTimer.resume(reason: "focus")
            }
        }

        let view = OvertimeNudgeView(
            overtimeSeconds: overtimeSeconds,
            onTakeBreak: { [weak self] in
                self?.hideOvertimeNudge()
                self?.onStartNow?()
            },
            onDismiss: { [weak self] in
                self?.hideOvertimeNudge()
            },
            onHoverChanged: { [weak self] hovering in
                if hovering {
                    self?.overtimeDismissTimer.pause(reason: "hover")
                } else {
                    self?.overtimeDismissTimer.resume(reason: "hover")
                }
            }
        )
        panel.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            let width: CGFloat = 340
            let height: CGFloat = 58
            let x = screen.visibleFrame.maxX - width - 20
            let y = screen.visibleFrame.maxY - height - 20
            panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        }
        panel.orderFrontRegardless()

        let summary = TimeFormatting.formatDurationSummary(overtimeSeconds)
        AccessibilityAnnouncer.shared.announce(
            "Overtime: plus \(summary). You've been focused longer than planned. Take a break or dismiss.",
            priority: .high
        )

        let duration: TimeInterval? = settings.autoDismissNotifications
            ? TimeInterval(max(3, settings.overtimeNudgeDurationSeconds))
            : nil
        overtimeDismissTimer.start(duration: duration) { [weak self] in
            self?.hideOvertimeNudge()
        }
    }

    public func hideOvertimeNudge() {
        overtimeDismissTimer.cancel()
        if let panel = overtimePanel {
            OverlayFocusCoordinator.shared.releaseFocus(for: panel)
            panel.orderOut(nil)
        }
    }

    /// Promotes the topmost visible interactive HUD panel (pre-break banner or overtime nudge)
    /// to key status when the user invokes the global "Focus active HUD" shortcut.
    @discardableResult
    public func focusIfVisible() -> Bool {
        if let panel = hudPanel, panel.isVisible {
            OverlayFocusCoordinator.shared.activateAndFocus(panel: panel, setInitialFocus: true)
            return true
        }
        if let panel = overtimePanel, panel.isVisible {
            OverlayFocusCoordinator.shared.activateAndFocus(panel: panel, setInitialFocus: true)
            return true
        }
        return false
    }

    private func positionNearCursor(_ panel: NSPanel) {
        let loc = NSEvent.mouseLocation
        let w: CGFloat = 76
        let h: CGFloat = 30
        panel.setFrame(NSRect(x: loc.x + 18, y: loc.y - h - 12, width: w, height: h), display: false)
    }

    private func ensureHUDPanel() -> AccessibleOverlayPanel {
        if let existing = hudPanel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(size: CGSize(width: 390, height: 68))
        hudPanel = p
        return p
    }

    private func ensureCursorPanel() -> AccessibleOverlayPanel {
        if let existing = cursorPanel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(
            size: CGSize(width: 76, height: 30),
            ignoresMouseEvents: true,
            allowsKeyFocus: false
        )
        cursorPanel = p
        return p
    }

    private func ensureOvertimePanel() -> AccessibleOverlayPanel {
        if let existing = overtimePanel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(size: CGSize(width: 340, height: 58))
        overtimePanel = p
        return p
    }
}

private struct PreBreakBannerView: View {
    let nextKind: BreakKind
    let secondsRemaining: Int
    let allowAdvanceSkip: Bool
    let capabilities: PreBreakCapabilities
    let onStartNow: () -> Void
    let onPostponeFive: () -> Void
    let onSecondaryAction: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(DesignTokens.accentTeal.opacity(0.20))
                    .frame(width: 36, height: 36)
                Image(systemName: nextKind.symbolName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DesignTokens.accentMint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(nextKind.displayTitle) in \(TimeFormatting.formatDurationSummary(secondsRemaining))")
                    .font(.system(size: 13, weight: .semibold))
                Text("Wrap up your thought before stepping back")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Button("Now", action: onStartNow)
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.accentTeal)
                    .controlSize(.small)
                Button("+5m", action: onPostponeFive)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!capabilities.canPostponeToday)
                    .help(postponeHelpText)
                Button(allowAdvanceSkip ? "Skip" : "+15m", action: onSecondaryAction)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(allowAdvanceSkip ? !capabilities.canAdvanceSkipToday : !capabilities.canPostponeToday)
                    .help(allowAdvanceSkip ? advanceSkipHelpText : postponeHelpText)
            }
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(5)
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
            .accessibilityLabel("Dismiss pre-break banner")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            Capsule().fill(.regularMaterial)
        )
        .overlay(
            Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
        .onHover(perform: onHoverChanged)
    }

    private var postponeHelpText: String {
        if capabilities.canPostponeToday {
            return "\(capabilities.postponesRemainingToday) postpone(s) remaining today"
        }
        return "Daily postpone limit reached"
    }

    private var advanceSkipHelpText: String {
        if capabilities.canAdvanceSkipToday {
            return "\(capabilities.advanceSkipsRemainingToday) advance skip(s) remaining today"
        }
        return "Daily advance skip limit reached"
    }
}

private struct CursorCountdownBadgeView: View {
    let secondsRemaining: Int

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "eye")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DesignTokens.accentMint)
            Text(secondsRemaining > 0 ? "\(secondsRemaining)s" : "Now")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(.ultraThickMaterial))
        .overlay(Capsule().strokeBorder(DesignTokens.accentMint.opacity(0.45), lineWidth: 1))
    }
}

private struct OvertimeNudgeView: View {
    let overtimeSeconds: Int
    let onTakeBreak: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DesignTokens.accentAmber)
            VStack(alignment: .leading, spacing: 2) {
                Text("Overtime: +\(TimeFormatting.formatDurationSummary(overtimeSeconds))")
                    .font(.system(size: 12, weight: .semibold))
                Text("You've been focused longer than planned.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Break", action: onTakeBreak)
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.accentAmber)
                .controlSize(.small)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(5)
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
            .accessibilityLabel("Dismiss overtime nudge")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DesignTokens.accentAmber.opacity(0.35), lineWidth: 1))
        .onHover(perform: onHoverChanged)
    }
}
