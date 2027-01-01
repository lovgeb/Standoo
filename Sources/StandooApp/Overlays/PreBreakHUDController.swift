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
    private var cursorTimer: Timer?
    private var hudToken: UUID = UUID()
    private var overtimeToken: UUID = UUID()
    private var hudPresentationID: UUID = UUID()
    private var overtimePresentationID: UUID = UUID()

    // Outer padding prevents optical glass shadows/glows from clipping against borderless NSPanel bounds
    private let hudShadowPadding: CGFloat = 18
    private let hudContentWidth: CGFloat = 456
    private let hudContentHeight: CGFloat = 66

    private let cursorPanelSize = CGSize(width: 96, height: 42)
    private let overtimeContentWidth: CGFloat = 376
    private let overtimeContentHeight: CGFloat = 64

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
        if !wasVisible {
            hudPresentationID = UUID()
        }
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
            autoDismissSeconds: duration,
            allowAdvanceSkip: settings.allowAdvanceSkip,
            capabilities: capabilities,
            presentationID: hudPresentationID,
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

        let totalW = hudContentWidth + hudShadowPadding * 2
        let totalH = hudContentHeight + hudShadowPadding * 2
        if let existingHost = hudHost {
            existingHost.rootView = view
        } else {
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: totalW, height: totalH)
            hudHost = host
            panel.contentView = host
        }

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)
        if let screen = activeScreen() {
            let x = screen.visibleFrame.midX - totalW * 0.5
            let targetY = screen.visibleFrame.maxY - hudContentHeight - 16 - hudShadowPadding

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

        preBreakDismissTimer.start(duration: duration) { [weak self] in
            self?.hidePreBreakBanner()
        }
        if NSWorkspace.shared.isVoiceOverEnabled && panel.isKeyWindow {
            preBreakDismissTimer.pause(reason: "focus")
        }
    }

    public func hidePreBreakBanner() {
        preBreakDismissTimer.cancel()
        guard let panel = hudPanel, panel.isVisible else { return }
        OverlayFocusCoordinator.shared.releaseFocus(for: panel)

        let token = UUID()
        hudToken = token
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion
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
        if let existingHost = cursorHost {
            existingHost.rootView = badgeView
        } else {
            let host = NSHostingView(rootView: badgeView)
            host.frame = NSRect(origin: .zero, size: cursorPanelSize)
            cursorHost = host
            panel.contentView = host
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
        overtimePresentationID = UUID()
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
            autoDismissSeconds: duration,
            presentationID: overtimePresentationID,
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

        let totalW = overtimeContentWidth + hudShadowPadding * 2
        let totalH = overtimeContentHeight + hudShadowPadding * 2
        if let existingHost = overtimeHost {
            existingHost.rootView = view
        } else {
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: totalW, height: totalH)
            overtimeHost = host
            panel.contentView = host
        }

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)
        if let screen = activeScreen() {
            let x = screen.visibleFrame.maxX - overtimeContentWidth - 16 - hudShadowPadding
            let targetY = screen.visibleFrame.maxY - overtimeContentHeight - 16 - hudShadowPadding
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

        overtimeDismissTimer.start(duration: duration) { [weak self] in
            self?.hideOvertimeNudge()
        }
    }

    public func hideOvertimeNudge() {
        overtimeDismissTimer.cancel()
        guard let panel = overtimePanel, panel.isVisible else { return }
        OverlayFocusCoordinator.shared.releaseFocus(for: panel)

        let token = UUID()
        overtimeToken = token
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion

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
        let w = cursorPanelSize.width
        let h = cursorPanelSize.height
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
            size: CGSize(width: hudContentWidth + hudShadowPadding * 2, height: hudContentHeight + hudShadowPadding * 2)
        )
        p.hasShadow = false
        hudPanel = p
        return p
    }

    private func ensureCursorPanel() -> AccessibleOverlayPanel {
        if let existing = cursorPanel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(
            size: cursorPanelSize,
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
            size: CGSize(width: overtimeContentWidth + hudShadowPadding * 2, height: overtimeContentHeight + hudShadowPadding * 2)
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
    let autoDismissSeconds: TimeInterval?
    let allowAdvanceSkip: Bool
    let capabilities: PreBreakCapabilities
    let presentationID: UUID
    let onStartNow: () -> Void
    let onPostponeFive: () -> Void
    let onSecondaryAction: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @ObservedObject private var motionPolicy = MotionPolicy.shared
    @State private var glowPulse: Bool = false
    @State private var dismissProgress: CGFloat = 1.0

    private var ctaFill: Color {
        switch nextKind {
        case .planned: return DesignTokens.ctaAmber
        case .standUp, .long, .short, .custom: return DesignTokens.ctaTeal
        }
    }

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
            if !motionPolicy.shouldReduceMotion {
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
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(accent)
                            .decorativeAccessibilityHidden()
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 5) {
                            Text(nextKind.displayTitle)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Text("in")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Text(TimeFormatting.formatCountdown(secondsRemaining))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(accent)
                                .contentTransition(.identity)
                        }
                        Text("Finish your thought before stepping back")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        hudPillButton(title: "Start", primary: true, disabled: false, helpText: "Start break now", action: onStartNow)
                        hudPillButton(
                            title: "+5m",
                            primary: false,
                            disabled: !capabilities.canPostponeToday,
                            helpText: postponeHelpText,
                            action: onPostponeFive
                        )
                        hudPillButton(
                            title: allowAdvanceSkip ? "Skip" : "+15m",
                            primary: false,
                            disabled: allowAdvanceSkip ? !capabilities.canAdvanceSkipToday : !capabilities.canPostponeToday,
                            helpText: allowAdvanceSkip ? advanceSkipHelpText : postponeHelpText,
                            action: onSecondaryAction
                        )
                    }

                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
                    .accessibilityLabel("Dismiss pre-break banner")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
            .overlay(alignment: .bottom) {
                if autoDismissSeconds != nil {
                    GeometryReader { geo in
                        Capsule(style: .continuous)
                            .fill(accent.opacity(0.55))
                            .frame(width: max(0, (geo.size.width - 44) * dismissProgress), height: 2)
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
            if !motionPolicy.shouldReduceMotion {
                withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                    glowPulse = true
                }
            }
            restartDismissBar()
        }
        .onChange(of: motionPolicy.shouldReduceMotion) { _, reduced in
            if reduced {
                glowPulse = false
            }
        }
        .onChange(of: presentationID) { _, _ in
            restartDismissBar()
        }
    }

    private func restartDismissBar() {
        dismissProgress = 1.0
        if let duration = autoDismissSeconds {
            withAnimation(.linear(duration: duration)) {
                dismissProgress = 0.0
            }
        }
    }

    private func hudPillButton(
        title: String,
        primary: Bool,
        disabled: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(primary ? DesignTokens.ctaInk : Color.primary.opacity(0.90))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(primary ? ctaFill : Color.primary.opacity(0.09))
                )
        }
        .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule()))
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
        .help(helpText)
    }
}

// MARK: - Ultra-Clean Cursor Countdown Badge

private struct CursorCountdownBadgeView: View {
    let secondsRemaining: Int
    var pauseAnimations: Bool = false
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @ObservedObject private var motionPolicy = MotionPolicy.shared

    private var ringProgress: CGFloat {
        let clamped = max(0, min(15, secondsRemaining))
        return CGFloat(clamped) / 15.0
    }

    private var reduceMotion: Bool {
        motionPolicy.shouldReduceMotion || pauseAnimations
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
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(DesignTokens.accentMint)
                    .decorativeAccessibilityHidden()
            }
            Text(secondsRemaining > 0 ? "\(secondsRemaining)s" : "Now")
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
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
    let autoDismissSeconds: TimeInterval?
    let presentationID: UUID
    let onTakeBreak: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @ObservedObject private var motionPolicy = MotionPolicy.shared
    @State private var pulse: Bool = false
    @State private var remainingBar: CGFloat = 1.0

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(DesignTokens.accentAmber.opacity(pulse ? 0.28 : 0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: "timer")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DesignTokens.accentAmber)
                    .decorativeAccessibilityHidden()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Overtime +\(TimeFormatting.formatDurationSummary(overtimeSeconds))")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("You've been focused longer than planned.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button(action: onTakeBreak) {
                Text("Break")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(DesignTokens.ctaInk)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(Capsule(style: .continuous).fill(DesignTokens.ctaAmber))
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule(), ringColor: DesignTokens.accentAmber))

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
            .accessibilityLabel("Dismiss overtime nudge")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if autoDismissSeconds != nil {
                GeometryReader { geo in
                    Capsule(style: .continuous)
                        .fill(DesignTokens.accentAmber.opacity(0.60))
                        .frame(width: max(0, (geo.size.width - 28) * remainingBar), height: 2)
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
            if !motionPolicy.shouldReduceMotion {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
            restartBar()
        }
        .onChange(of: motionPolicy.shouldReduceMotion) { _, reduced in
            if reduced {
                pulse = false
            }
        }
        .onChange(of: presentationID) { _, _ in
            restartBar()
        }
    }

    private func restartBar() {
        remainingBar = 1.0
        if let duration = autoDismissSeconds {
            withAnimation(.linear(duration: duration)) {
                remainingBar = 0.0
            }
        }
    }
}
