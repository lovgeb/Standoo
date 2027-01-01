import AppKit
import QuartzCore
import StandooCore
import SwiftUI

@MainActor
public final class PreBreakHUDController {
    private var hudPanel: AccessibleOverlayPanel?
    private var hudHost: NSHostingView<PreBreakBannerView>?
    private var cursorPanel: AccessibleOverlayPanel?
    private var cursorHost: NSHostingView<CursorCountdownBadgeView>?
    private var overtimePanel: AccessibleOverlayPanel?
    private var overtimeHost: NSHostingView<OvertimeNudgeView>?
    private let preBreakDismissTimer = PausableDismissTimer()
    private let overtimeDismissTimer = PausableDismissTimer()
    private let preBreakProgressModel = PausableTimerProgressModel()
    private let overtimeProgressModel = PausableTimerProgressModel()
    private var cursorTimer: Timer?
    private var hudToken: UUID = UUID()
    private var overtimeToken: UUID = UUID()

    // Outer padding prevents optical glass shadows/glows from clipping against borderless NSPanel bounds
    private let hudShadowPadding: CGFloat = 18
    private let minHudContentWidth: CGFloat = 456
    private let minHudContentHeight: CGFloat = 66

    private let minCursorPanelSize = CGSize(width: 96, height: 42)
    private let minOvertimeContentWidth: CGFloat = 376
    private let minOvertimeContentHeight: CGFloat = 64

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
        let token = UUID()
        hudToken = token

        let panel = ensureHUDPanel()
        let wasVisible = panel.isVisible && panel.alphaValue > 0.05
        let duration: TimeInterval? = settings.autoDismissNotifications
            ? TimeInterval(max(3, visibleSeconds))
            : nil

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
            progressModel: preBreakProgressModel,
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

        let host: NSHostingView<PreBreakBannerView>
        if let existingHost = hudHost {
            existingHost.rootView = view
            host = existingHost
        } else {
            let newHost = NSHostingView(rootView: view)
            hudHost = newHost
            panel.contentView = newHost
            host = newHost
        }

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)
        if let screen = activeScreen() {
            let minTotalSize = CGSize(
                width: minHudContentWidth + hudShadowPadding * 2,
                height: minHudContentHeight + hudShadowPadding * 2
            )
            let measured = PanelSizingHelper.clampedSize(for: host, minSize: minTotalSize, screen: screen)
            let totalW = measured.width
            let totalH = measured.height
            host.frame = NSRect(origin: .zero, size: measured)

            let x = screen.visibleFrame.midX - totalW * 0.5
            let targetY = screen.visibleFrame.maxY - (totalH - hudShadowPadding * 2) - 16 - hudShadowPadding

            if wasVisible {
                panel.setFrame(NSRect(x: x, y: targetY, width: totalW, height: totalH), display: true)
            } else {
                let startY = reduceMotion ? targetY : targetY + 14
                panel.setFrame(NSRect(x: x, y: startY, width: totalW, height: totalH), display: true)
                panel.alphaValue = 0
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = reduceMotion ? 0.16 : 0.34
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                    panel.animator().alphaValue = 1
                    if !reduceMotion {
                        panel.animator().setFrame(NSRect(x: x, y: targetY, width: totalW, height: totalH), display: true)
                    }
                }
            }
        }

        let summary = TimeFormatting.formatDurationSummary(secondsRemaining)
        let focusHint = settings.hotKeys.focusActiveHUD.isEnabled
            ? " Press \(settings.hotKeys.focusActiveHUD.displayLabel) to focus actions."
            : ""
        AccessibilityAnnouncer.shared.announce(
            "\(nextKind.displayTitle) in \(summary).\(focusHint)",
            priority: .medium
        )

        preBreakProgressModel.bind(to: preBreakDismissTimer)
        preBreakDismissTimer.start(duration: duration) { [weak self] in
            self?.hidePreBreakBanner()
        }
        if NSWorkspace.shared.isVoiceOverEnabled && panel.isKeyWindow {
            preBreakDismissTimer.pause(reason: "focus")
        }
    }

    public func hidePreBreakBanner() {
        preBreakDismissTimer.cancel()
        preBreakProgressModel.stop()
        guard let panel = hudPanel, panel.isVisible else { return }
        OverlayFocusCoordinator.shared.releaseFocus(for: panel)

        let token = UUID()
        hudToken = token
        let reduceMotion = AccessibilityMotionMonitor.shared.isReduceMotionEnabled
        let targetFrame = panel.frame.offsetBy(dx: 0, dy: reduceMotion ? 0 : 10)

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduceMotion ? 0.14 : 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().alphaValue = 0
            if !reduceMotion {
                panel.animator().setFrame(targetFrame, display: false)
            }
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self = self, self.hudToken == token else { return }
                self.hudPanel?.orderOut(nil)
            }
        })
    }

    public func updateCursorCountdown(secondsRemaining: Int?, pauseAnimations: Bool = false) {
        guard let seconds = secondsRemaining else {
            cursorTimer?.invalidate()
            cursorTimer = nil
            cursorPanel?.orderOut(nil)
            return
        }

        let panel = ensureCursorPanel()
        let badgeView = CursorCountdownBadgeView(secondsRemaining: seconds, pauseAnimations: pauseAnimations)
        let host: NSHostingView<CursorCountdownBadgeView>
        if let existingHost = cursorHost {
            existingHost.rootView = badgeView
            host = existingHost
        } else {
            let newHost = NSHostingView(rootView: badgeView)
            cursorHost = newHost
            panel.contentView = newHost
            host = newHost
        }
        let measured = PanelSizingHelper.clampedSize(for: host, minSize: minCursorPanelSize, screen: activeScreen())
        host.frame = NSRect(origin: .zero, size: measured)
        if panel.frame.size != measured {
            panel.setContentSize(measured)
        }
        positionNearCursor(panel)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                panel.animator().alphaValue = 1
            }
        }

        if cursorTimer == nil {
            cursorTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, let p = self.cursorPanel, p.isVisible else { return }
                    self.positionNearCursor(p)
                }
            }
            cursorTimer?.tolerance = 0.008
            if let timer = cursorTimer {
                RunLoop.main.add(timer, forMode: .common)
            }
        }
    }

    public func showOvertimeNudge(overtimeSeconds: Int, settings: AppSettings = .default) {
        overtimeDismissTimer.cancel()
        let token = UUID()
        overtimeToken = token

        let duration: TimeInterval? = settings.autoDismissNotifications
            ? TimeInterval(max(3, settings.overtimeNudgeDurationSeconds))
            : nil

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
            progressModel: overtimeProgressModel,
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

        let host: NSHostingView<OvertimeNudgeView>
        if let existingHost = overtimeHost {
            existingHost.rootView = view
            host = existingHost
        } else {
            let newHost = NSHostingView(rootView: view)
            overtimeHost = newHost
            panel.contentView = newHost
            host = newHost
        }

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)
        if let screen = activeScreen() {
            let minTotalSize = CGSize(
                width: minOvertimeContentWidth + hudShadowPadding * 2,
                height: minOvertimeContentHeight + hudShadowPadding * 2
            )
            let measured = PanelSizingHelper.clampedSize(for: host, minSize: minTotalSize, screen: screen)
            let totalW = measured.width
            let totalH = measured.height
            host.frame = NSRect(origin: .zero, size: measured)

            let x = screen.visibleFrame.maxX - (totalW - hudShadowPadding * 2) - 16 - hudShadowPadding
            let targetY = screen.visibleFrame.maxY - (totalH - hudShadowPadding * 2) - 16 - hudShadowPadding
            let startX = reduceMotion ? x : x + 22

            panel.setFrame(NSRect(x: startX, y: targetY, width: totalW, height: totalH), display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = reduceMotion ? 0.16 : 0.34
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().alphaValue = 1
                if !reduceMotion {
                    panel.animator().setFrame(NSRect(x: x, y: targetY, width: totalW, height: totalH), display: true)
                }
            }
        }

        let summary = TimeFormatting.formatDurationSummary(overtimeSeconds)
        AccessibilityAnnouncer.shared.announce(
            "Overtime: plus \(summary). You've been focused longer than planned. Take a break or dismiss.",
            priority: .high
        )

        overtimeProgressModel.bind(to: overtimeDismissTimer)
        overtimeDismissTimer.start(duration: duration) { [weak self] in
            self?.hideOvertimeNudge()
        }
    }

    public func hideOvertimeNudge() {
        overtimeDismissTimer.cancel()
        overtimeProgressModel.stop()
        guard let panel = overtimePanel, panel.isVisible else { return }
        OverlayFocusCoordinator.shared.releaseFocus(for: panel)

        let token = UUID()
        overtimeToken = token
        let reduceMotion = AccessibilityMotionMonitor.shared.isReduceMotionEnabled

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduceMotion ? 0.14 : 0.24
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self = self, self.overtimeToken == token else { return }
                self.overtimePanel?.orderOut(nil)
            }
        })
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
        let w = max(minCursorPanelSize.width, panel.frame.width)
        let h = max(minCursorPanelSize.height, panel.frame.height)
        var x = loc.x + 14
        var y = loc.y - h - 6

        if let screen = NSScreen.screens.first(where: { $0.frame.contains(loc) }) ?? NSScreen.main {
            let vf = screen.visibleFrame
            if x + w > vf.maxX {
                x = loc.x - w - 10
            }
            if y < vf.minY {
                y = loc.y + 12
            }
            x = max(vf.minX, min(x, vf.maxX - w))
            y = max(vf.minY, min(y, vf.maxY - h))
        }
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func ensureHUDPanel() -> AccessibleOverlayPanel {
        if let existing = hudPanel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(
            size: CGSize(width: minHudContentWidth + hudShadowPadding * 2, height: minHudContentHeight + hudShadowPadding * 2)
        )
        p.hasShadow = false
        hudPanel = p
        return p
    }

    private func ensureCursorPanel() -> AccessibleOverlayPanel {
        if let existing = cursorPanel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(
            size: minCursorPanelSize,
            ignoresMouseEvents: true,
            allowsKeyFocus: false
        )
        p.level = .screenSaver
        p.hasShadow = false
        cursorPanel = p
        return p
    }

    private func ensureOvertimePanel() -> AccessibleOverlayPanel {
        if let existing = overtimePanel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(
            size: CGSize(width: minOvertimeContentWidth + hudShadowPadding * 2, height: minOvertimeContentHeight + hudShadowPadding * 2)
        )
        p.hasShadow = false
        overtimePanel = p
        return p
    }
}

// MARK: - Spatial Pre-Break Banner

private struct PreBreakBannerView: View {
    let nextKind: BreakKind
    let secondsRemaining: Int
    @ObservedObject var progressModel: PausableTimerProgressModel
    let allowAdvanceSkip: Bool
    let capabilities: PreBreakCapabilities
    let onStartNow: () -> Void
    let onPostponeFive: () -> Void
    let onSecondaryAction: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @State private var glowPulse: Bool = false

    private var accent: Color {
        switch nextKind {
        case .standUp: return DesignTokens.accentIndigo
        case .long: return DesignTokens.accentTeal
        case .planned: return DesignTokens.accentAmber
        case .short, .custom: return DesignTokens.accentMint
        }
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

    var body: some View {
        ZStack {
            if !a11y.isReduceMotionEnabled {
                Capsule(style: .continuous)
                    .fill(accent.opacity(glowPulse ? 0.24 : 0.10))
                    .blur(radius: 14)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                HStack(spacing: 11) {
                    ZStack {
                        Circle()
                            .fill(accent.opacity(0.20))
                            .frame(width: 36, height: 36)
                        Circle()
                            .strokeBorder(accent.opacity(0.45), lineWidth: 1)
                            .frame(width: 36, height: 36)
                        Image(systemName: nextKind.symbolName)
                            .scaledFont(size: 15, weight: .semibold)
                            .foregroundStyle(accent)
                            .decorativeAccessibilityHidden()
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 5) {
                            Text(nextKind.displayTitle)
                                .scaledFont(size: 13, weight: .semibold, design: .rounded)
                            Text("in")
                                .scaledFont(size: 12)
                                .foregroundStyle(.secondary)
                            Text(TimeFormatting.formatCountdown(secondsRemaining))
                                .scaledFont(size: 13, weight: .bold, design: .rounded)
                                .monospacedDigit()
                                .foregroundStyle(accent)
                                .contentTransition(.identity)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            "\(nextKind.displayTitle) in \(TimeFormatting.formatDurationSummary(secondsRemaining))"
                        )
                        Text("Finish your thought before stepping back")
                            .scaledFont(size: 11)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        hudPillButton(
                            title: "Start",
                            accessibilityLabel: "Start break now",
                            primary: true,
                            disabled: false,
                            helpText: "Start break now",
                            action: onStartNow
                        )
                        hudPillButton(
                            title: "+5m",
                            accessibilityLabel: "Postpone break by 5 minutes",
                            primary: false,
                            disabled: !capabilities.canPostponeToday,
                            helpText: postponeHelpText,
                            action: onPostponeFive
                        )
                        hudPillButton(
                            title: allowAdvanceSkip ? "Skip" : "+15m",
                            accessibilityLabel: allowAdvanceSkip ? "Skip upcoming break" : "Postpone break by 15 minutes",
                            primary: false,
                            disabled: allowAdvanceSkip ? !capabilities.canAdvanceSkipToday : !capabilities.canPostponeToday,
                            helpText: allowAdvanceSkip ? advanceSkipHelpText : postponeHelpText,
                            action: onSecondaryAction
                        )
                    }

                    DismissIconButton(
                        accessibilityLabel: "Dismiss pre-break banner",
                        style: .overlayCircle,
                        action: onDismiss
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
            .overlay(alignment: .bottom) {
                if progressModel.isActive {
                    GeometryReader { geo in
                        Capsule(style: .continuous)
                            .fill(accent.opacity(0.55))
                            .frame(width: max(0, (geo.size.width - 44) * progressModel.remainingFraction), height: 2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 22)
                    }
                    .frame(height: 2)
                    .padding(.bottom, 3)
                }
            }
            .opticalGlassCapsule(.regular, interactive: true, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: true)
        }
        .padding(18)
        .onHover(perform: onHoverChanged)
        .onAppear {
            if !a11y.isReduceMotionEnabled {
                withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                    glowPulse = true
                }
            }
        }
    }

    private func hudPillButton(
        title: String,
        accessibilityLabel: String,
        primary: Bool,
        disabled: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                .foregroundStyle(primary ? Color.black.opacity(0.86) : Color.primary.opacity(0.90))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(primary ? accent : Color.primary.opacity(0.09))
                )
        }
        .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule()))
        .minimumHitTarget(minSize: 24)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
        .help(helpText)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Ultra-Clean Cursor Countdown Badge

private struct CursorCountdownBadgeView: View {
    let secondsRemaining: Int
    var pauseAnimations: Bool = false
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared

    private var ringProgress: CGFloat {
        let clamped = max(0, min(15, secondsRemaining))
        return CGFloat(clamped) / 15.0
    }

    private var reduceMotion: Bool {
        a11y.isReduceMotionEnabled || pauseAnimations
    }

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.16), lineWidth: 2)
                    .frame(width: 18, height: 18)
                Circle()
                    .trim(from: 0, to: ringProgress)
                    .stroke(DesignTokens.accentMint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 18, height: 18)
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: secondsRemaining)
                Image(systemName: "eye")
                    .scaledFont(size: 8.5, weight: .bold)
                    .foregroundStyle(DesignTokens.accentMint)
                    .decorativeAccessibilityHidden()
            }
            Text(secondsRemaining > 0 ? "\(secondsRemaining)s" : "Now")
                .scaledFont(size: 11.5, weight: .bold, design: .rounded)
                .monospacedDigit()
                .contentTransition(.identity)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .opticalGlassCapsule(.regular, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: false)
        .padding(6)
    }
}

// MARK: - Overtime Nudge Card

private struct OvertimeNudgeView: View {
    let overtimeSeconds: Int
    @ObservedObject var progressModel: PausableTimerProgressModel
    let onTakeBreak: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @State private var pulse: Bool = false

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(DesignTokens.accentAmber.opacity(pulse ? 0.28 : 0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: "timer")
                    .scaledFont(size: 15, weight: .semibold)
                    .foregroundStyle(DesignTokens.accentAmber)
                    .decorativeAccessibilityHidden()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Overtime +\(TimeFormatting.formatDurationSummary(overtimeSeconds))")
                    .scaledFont(size: 12.5, weight: .semibold, design: .rounded)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                Text("You've been focused longer than planned.")
                    .scaledFont(size: 11)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button(action: onTakeBreak) {
                Text("Break")
                    .scaledFont(size: 11.5, weight: .semibold, design: .rounded)
                    .foregroundStyle(Color.black.opacity(0.86))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(Capsule(style: .continuous).fill(DesignTokens.accentAmber))
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule(), ringColor: DesignTokens.accentAmber))
            .minimumHitTarget(minSize: 24)
            .accessibilityLabel("Take a break now")

            DismissIconButton(
                accessibilityLabel: "Dismiss overtime nudge",
                style: .overlayCircle,
                action: onDismiss
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if progressModel.isActive {
                GeometryReader { geo in
                    Capsule(style: .continuous)
                        .fill(DesignTokens.accentAmber.opacity(0.60))
                        .frame(width: max(0, (geo.size.width - 28) * progressModel.remainingFraction), height: 2)
                        .padding(.horizontal, 14)
                }
                .frame(height: 2)
                .padding(.bottom, 3)
            }
        }
        .opticalGlass(
            .tinted(DesignTokens.accentAmber),
            cornerRadius: 16,
            interactive: true,
            showsSpecularRim: true,
            showsDropShadow: true,
            showsAmbientGlow: false
        )
        .padding(18)
        .onHover(perform: onHoverChanged)
        .onAppear {
            if !a11y.isReduceMotionEnabled {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
        }
    }
}
