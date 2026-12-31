import AppKit
import QuartzCore
import StandooCore
import SwiftUI

@MainActor
public final class PreBreakHUDController {
    private var hudPanel: NSPanel?
    private var hudHost: NSHostingView<PreBreakBannerView>?
    private var cursorPanel: NSPanel?
    private var cursorHost: NSHostingView<CursorCountdownBadgeView>?
    private var overtimePanel: NSPanel?
    private var overtimeHost: NSHostingView<OvertimeNudgeView>?
    private var dismissWorkItem: DispatchWorkItem?
    private var overtimeDismissWorkItem: DispatchWorkItem?
    private var cursorTimer: Timer?
    private var hudToken: UUID = UUID()
    private var overtimeToken: UUID = UUID()
    private var hudPresentationID: UUID = UUID()
    private var overtimePresentationID: UUID = UUID()

    // Outer padding prevents optical glass shadows/glows from clipping against borderless NSPanel bounds
    private let hudShadowPadding: CGFloat = 18
    private let hudContentWidth: CGFloat = 438
    private let hudContentHeight: CGFloat = 66

    private let cursorPanelSize = CGSize(width: 96, height: 42)
    private let overtimeContentWidth: CGFloat = 368
    private let overtimeContentHeight: CGFloat = 64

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
        let token = UUID()
        hudToken = token

        let panel = ensureHUDPanel()
        let wasVisible = panel.isVisible && panel.alphaValue > 0.05
        if !wasVisible {
            hudPresentationID = UUID()
        }
        let effectiveVisible = max(3, visibleSeconds)

        let view = PreBreakBannerView(
            nextKind: nextKind,
            secondsRemaining: secondsRemaining,
            visibleSeconds: effectiveVisible,
            allowAdvanceSkip: settings.allowAdvanceSkip,
            presentationID: hudPresentationID,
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

        if let screen = activeScreen() {
            let x = screen.visibleFrame.midX - totalW * 0.5
            let targetY = screen.visibleFrame.maxY - hudContentHeight - 16 - hudShadowPadding
            let reduceMotion = AccessibilityMotionMonitor.shared.isReduceMotionEnabled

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

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.hudToken == token else { return }
            self.hidePreBreakBanner()
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(effectiveVisible), execute: work)
    }

    public func hidePreBreakBanner() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        guard let panel = hudPanel, panel.isVisible else { return }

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

    public func updateCursorCountdown(secondsRemaining: Int?) {
        guard let seconds = secondsRemaining else {
            cursorTimer?.invalidate()
            cursorTimer = nil
            cursorPanel?.orderOut(nil)
            return
        }

        let panel = ensureCursorPanel()
        let badgeView = CursorCountdownBadgeView(secondsRemaining: seconds)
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

    public func showOvertimeNudge(overtimeSeconds: Int) {
        overtimeDismissWorkItem?.cancel()
        let token = UUID()
        overtimeToken = token

        let panel = ensureOvertimePanel()
        overtimePresentationID = UUID()
        let view = OvertimeNudgeView(
            overtimeSeconds: overtimeSeconds,
            autoDismissSeconds: 9.0,
            presentationID: overtimePresentationID,
            onTakeBreak: { [weak self] in
                self?.hideOvertimeNudge()
                self?.onStartNow?()
            },
            onDismiss: { [weak self] in
                self?.hideOvertimeNudge()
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

        if let screen = activeScreen() {
            let x = screen.visibleFrame.maxX - overtimeContentWidth - 16 - hudShadowPadding
            let targetY = screen.visibleFrame.maxY - overtimeContentHeight - 16 - hudShadowPadding
            let reduceMotion = AccessibilityMotionMonitor.shared.isReduceMotionEnabled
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

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.overtimeToken == token else { return }
            self.hideOvertimeNudge()
        }
        overtimeDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 9.0, execute: work)
    }

    private func hideOvertimeNudge() {
        overtimeDismissWorkItem?.cancel()
        overtimeDismissWorkItem = nil
        guard let panel = overtimePanel, panel.isVisible else { return }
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

    private func ensureHUDPanel() -> NSPanel {
        if let existing = hudPanel { return existing }
        let p = makeFloatingPanel(
            width: hudContentWidth + hudShadowPadding * 2,
            height: hudContentHeight + hudShadowPadding * 2
        )
        hudPanel = p
        return p
    }

    private func ensureCursorPanel() -> NSPanel {
        if let existing = cursorPanel { return existing }
        let p = makeFloatingPanel(width: cursorPanelSize.width, height: cursorPanelSize.height)
        p.level = .screenSaver
        p.ignoresMouseEvents = true
        cursorPanel = p
        return p
    }

    private func ensureOvertimePanel() -> NSPanel {
        if let existing = overtimePanel { return existing }
        let p = makeFloatingPanel(
            width: overtimeContentWidth + hudShadowPadding * 2,
            height: overtimeContentHeight + hudShadowPadding * 2
        )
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
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        return panel
    }
}

// MARK: - Spatial Pre-Break Banner

private struct PreBreakBannerView: View {
    let nextKind: BreakKind
    let secondsRemaining: Int
    let visibleSeconds: Int
    let allowAdvanceSkip: Bool
    let presentationID: UUID
    let onStartNow: () -> Void
    let onPostponeFive: () -> Void
    let onSecondaryAction: () -> Void
    let onDismiss: () -> Void

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
    @State private var glowPulse: Bool = false
    @State private var dismissProgress: CGFloat = 1.0

    private var accent: Color {
        switch nextKind {
        case .standUp: return DesignTokens.accentIndigo
        case .long: return DesignTokens.accentTeal
        case .planned: return DesignTokens.accentAmber
        case .short, .custom: return DesignTokens.accentMint
        }
    }

    var body: some View {
        ZStack {
            // Subtle breathing ambient halo behind the floating pill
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
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(accent)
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
                                .contentTransition(a11y.isReduceMotionEnabled ? .identity : .numericText(countsDown: true))
                        }
                        Text("Finish your thought before stepping back")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        hudPillButton(title: "Start", primary: true, action: onStartNow)
                        hudPillButton(title: "+5m", primary: false, action: onPostponeFive)
                        hudPillButton(title: allowAdvanceSkip ? "Skip" : "+15m", primary: false, action: onSecondaryAction)
                    }

                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.pressShrink)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
            .overlay(alignment: .bottom) {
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
            .opticalGlassCapsule(.regular, interactive: true, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: true)
        }
        .padding(18)
        .onAppear {
            if !a11y.isReduceMotionEnabled {
                withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                    glowPulse = true
                }
            }
            dismissProgress = 1.0
            withAnimation(.linear(duration: Double(visibleSeconds))) {
                dismissProgress = 0.0
            }
        }
        .onChange(of: presentationID) { _, _ in
            dismissProgress = 1.0
            withAnimation(.linear(duration: Double(visibleSeconds))) {
                dismissProgress = 0.0
            }
        }
    }

    private func hudPillButton(title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(primary ? Color.black.opacity(0.86) : .primary.opacity(0.90))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(primary ? accent : Color.primary.opacity(0.09))
                )
        }
        .buttonStyle(.pressShrink)
    }
}

// MARK: - Ultra-Clean Cursor Countdown Badge

private struct CursorCountdownBadgeView: View {
    let secondsRemaining: Int
    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared

    private var ringProgress: CGFloat {
        // Normalize last 15s into crisp visual ring depletion
        let clamped = max(0, min(15, secondsRemaining))
        return CGFloat(clamped) / 15.0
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
                    .animation(a11y.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.35), value: secondsRemaining)
                Image(systemName: "eye")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(DesignTokens.accentMint)
            }
            Text(secondsRemaining > 0 ? "\(secondsRemaining)s" : "Now")
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(a11y.isReduceMotionEnabled ? .identity : .numericText(countsDown: true))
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
    let autoDismissSeconds: Double
    let presentationID: UUID
    let onTakeBreak: () -> Void
    let onDismiss: () -> Void

    @ObservedObject private var a11y = AccessibilityMotionMonitor.shared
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
                    .foregroundStyle(Color.black.opacity(0.86))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(Capsule(style: .continuous).fill(DesignTokens.accentAmber))
            }
            .buttonStyle(.pressShrink)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.pressShrink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            GeometryReader { geo in
                Capsule(style: .continuous)
                    .fill(DesignTokens.accentAmber.opacity(0.60))
                    .frame(width: max(0, (geo.size.width - 28) * remainingBar), height: 2)
                    .padding(.horizontal, 14)
            }
            .frame(height: 2)
            .padding(.bottom, 3)
        }
        .opticalGlass(.tinted(DesignTokens.accentAmber), cornerRadius: 16, interactive: true, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: false)
        .padding(18)
        .onAppear {
            if !a11y.isReduceMotionEnabled {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
            withAnimation(.linear(duration: autoDismissSeconds)) {
                remainingBar = 0.0
            }
        }
        .onChange(of: presentationID) { _, _ in
            remainingBar = 1.0
            withAnimation(.linear(duration: autoDismissSeconds)) {
                remainingBar = 0.0
            }
        }
    }
}
