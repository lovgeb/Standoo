import AppKit
import StandooCore
import SwiftUI

@MainActor
private final class PreBreakBannerModel: ObservableObject {
    @Published var nextKind: BreakKind = .short
    @Published var secondsRemaining: Int = 0
    @Published var allowAdvanceSkip: Bool = false
    @Published var capabilities: PreBreakCapabilities = .init(
        canPostponeToday: true,
        postponesRemainingToday: 0,
        canAdvanceSkipToday: true,
        advanceSkipsRemainingToday: 0
    )
    @Published var pauseAnimations: Bool = false
    let progressModel = PausableDismissProgressModel()
}

@MainActor
public final class PreBreakHUDController {
    private var hudPanel: AccessibleOverlayPanel?
    private var hudHost: NSHostingView<PreBreakBannerView>?
    private let bannerModel = PreBreakBannerModel()
    private var cursorPanel: AccessibleOverlayPanel?
    private var cursorHost: NSHostingView<CursorCountdownBadgeView>?
    private var overtimePanel: AccessibleOverlayPanel?
    private var overtimeHost: NSHostingView<OvertimeNudgeView>?
    private static let cursorEventMask: NSEvent.EventTypeMask = [
        .mouseMoved,
        .leftMouseDragged,
        .rightMouseDragged,
        .otherMouseDragged
    ]

    private let preBreakDismissTimer = PausableDismissTimer()
    private let overtimeDismissTimer = PausableDismissTimer()
    private let overtimeProgressModel = PausableDismissProgressModel()
    private nonisolated(unsafe) var globalCursorMonitor: Any?
    private nonisolated(unsafe) var localCursorMonitor: Any?
    private var cursorStationaryFilter = PointerStationaryFilter()
    private var hudToken: UUID = UUID()
    private var overtimeToken: UUID = UUID()
    private var lastHUDPauseAnimations: Bool = false
    private var lastOvertimePauseAnimations: Bool = false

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

    public init() {
        bannerModel.progressModel.bind(to: preBreakDismissTimer)
        overtimeProgressModel.bind(to: overtimeDismissTimer)
    }

    deinit {
        if let globalCursorMonitor {
            NSEvent.removeMonitor(globalCursorMonitor)
        }
        if let localCursorMonitor {
            NSEvent.removeMonitor(localCursorMonitor)
        }
    }

    public func showPreBreakBanner(
        nextKind: BreakKind,
        secondsRemaining: Int,
        visibleSeconds: Int,
        settings: AppSettings,
        capabilities: PreBreakCapabilities
    ) {
        preBreakDismissTimer.cancel()
        hudToken = UUID()
        lastHUDPauseAnimations = settings.pauseAnimations

        let panel = ensureHUDPanel()
        let duration: TimeInterval? =
            settings.autoDismissNotifications
            ? TimeInterval(max(3, visibleSeconds))
            : nil

        panel.onEscape = { [weak self] in
            self?.hidePreBreakBanner()
        }
        OverlayPanelFactory.bindDismissTimer(preBreakDismissTimer, to: panel)

        bannerModel.nextKind = nextKind
        bannerModel.secondsRemaining = secondsRemaining
        bannerModel.allowAdvanceSkip = settings.allowAdvanceSkip
        bannerModel.capabilities = capabilities
        bannerModel.pauseAnimations = settings.pauseAnimations

        let totalW = hudContentWidth + hudShadowPadding * 2
        let totalH = hudContentHeight + hudShadowPadding * 2
        if hudHost == nil {
            let view = PreBreakBannerView(
                model: bannerModel,
                onStartNow: { [weak self] in
                    self?.hidePreBreakBanner()
                    self?.onStartNow?()
                },
                onPostponeFive: { [weak self] in
                    guard self?.onPostpone?(300) == true else { return }
                    self?.hidePreBreakBanner()
                },
                onSecondaryAction: { [weak self] in
                    guard let self = self else { return }
                    if self.bannerModel.allowAdvanceSkip {
                        guard self.onAdvanceSkip?() == true else { return }
                        self.hidePreBreakBanner()
                    } else {
                        guard self.onPostpone?(900) == true else { return }
                        self.hidePreBreakBanner()
                    }
                },
                onDismiss: { [weak self] in
                    self?.hidePreBreakBanner()
                },
                onHoverChanged: OverlayPanelFactory.makeHoverPauseHandler(for: preBreakDismissTimer)
            )
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: totalW, height: totalH)
            hudHost = host
            panel.contentView = host
        }

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)
        if let screen = OverlayPanelFactory.activeScreen() {
            let x = screen.visibleFrame.midX - totalW * 0.5
            let targetY = screen.visibleFrame.maxY - hudContentHeight - 16 - hudShadowPadding
            let targetFrame = NSRect(x: x, y: targetY, width: totalW, height: totalH)
            OverlayPanelFactory.presentFloatingPanel(
                panel,
                targetFrame: targetFrame,
                entryOffset: CGPoint(x: 0, y: 14),
                reduceMotion: reduceMotion,
                animateIfVisible: false
            )
        }

        let summary = TimeFormatting.formatDurationSummary(secondsRemaining)
        let focusHint =
            settings.hotKeys.focusActiveHUD.isEnabled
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

    /// Updates the displayed pre-break countdown live every second while the banner is visible,
    /// without restarting the auto-dismiss timer, recreating the panel, or re-announcing via VoiceOver.
    public func updatePreBreakCountdown(nextKind: BreakKind, secondsRemaining: Int) {
        guard let panel = hudPanel, panel.isVisible else { return }
        bannerModel.nextKind = nextKind
        bannerModel.secondsRemaining = secondsRemaining
    }

    public func hidePreBreakBanner() {
        preBreakDismissTimer.cancel()
        guard let panel = hudPanel, panel.isVisible else { return }

        let token = UUID()
        hudToken = token
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: lastHUDPauseAnimations)

        OverlayPanelFactory.dismissFloatingPanel(
            panel,
            exitOffset: CGPoint(x: 0, y: 10),
            reduceMotion: reduceMotion
        ) { [weak self] in
            self?.hudToken == token
        }
    }

    public func updateCursorCountdown(secondsRemaining: Int?, pauseAnimations: Bool = false) {
        guard let seconds = secondsRemaining else {
            stopCursorTracking()
            cursorPanel?.orderOut(nil)
            return
        }

        let panel = ensureCursorPanel()
        let wasVisible = panel.isVisible
        let badgeView = CursorCountdownBadgeView(secondsRemaining: seconds, pauseAnimations: pauseAnimations)
        if let existingHost = cursorHost {
            existingHost.rootView = badgeView
        } else {
            let host = NSHostingView(rootView: badgeView)
            host.frame = NSRect(origin: .zero, size: cursorPanelSize)
            cursorHost = host
            panel.contentView = host
        }
        positionNearCursor(panel, force: !wasVisible)
        if !wasVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                panel.animator().alphaValue = 1
            }
        }

        startCursorTrackingIfNeeded()
    }

    public func showOvertimeNudge(overtimeSeconds: Int, settings: AppSettings = .default) {
        overtimeDismissTimer.cancel()
        overtimeToken = UUID()
        lastOvertimePauseAnimations = settings.pauseAnimations

        let duration: TimeInterval? =
            settings.autoDismissNotifications
            ? TimeInterval(max(3, settings.overtimeNudgeDurationSeconds))
            : nil

        let panel = ensureOvertimePanel()
        panel.onEscape = { [weak self] in
            self?.hideOvertimeNudge()
        }
        OverlayPanelFactory.bindDismissTimer(overtimeDismissTimer, to: panel)

        let view = OvertimeNudgeView(
            overtimeSeconds: overtimeSeconds,
            progressModel: overtimeProgressModel,
            pauseAnimations: settings.pauseAnimations,
            onTakeBreak: { [weak self] in
                self?.hideOvertimeNudge()
                self?.onStartNow?()
            },
            onDismiss: { [weak self] in
                self?.hideOvertimeNudge()
            },
            onHoverChanged: OverlayPanelFactory.makeHoverPauseHandler(for: overtimeDismissTimer)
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
        if let screen = OverlayPanelFactory.activeScreen() {
            let targetFrame = FloatingHUDLayoutCoordinator.shared.registerTopRight(
                panel: panel,
                contentWidth: overtimeContentWidth,
                contentHeight: overtimeContentHeight,
                shadowPadding: hudShadowPadding,
                screen: screen
            )
            OverlayPanelFactory.presentFloatingPanel(
                panel,
                targetFrame: targetFrame,
                entryOffset: CGPoint(x: 22, y: 0),
                reduceMotion: reduceMotion
            )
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

        let token = UUID()
        overtimeToken = token
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: lastOvertimePauseAnimations)
        FloatingHUDLayoutCoordinator.shared.unregisterTopRight(panel: panel, reduceMotion: reduceMotion)

        OverlayPanelFactory.dismissFloatingPanel(
            panel,
            exitOffset: .zero,
            reduceMotion: reduceMotion
        ) { [weak self] in
            self?.overtimeToken == token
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

    private func startCursorTrackingIfNeeded() {
        if globalCursorMonitor == nil {
            globalCursorMonitor = NSEvent.addGlobalMonitorForEvents(matching: Self.cursorEventMask) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleCursorPointerMoved()
                }
            }
        }
        if localCursorMonitor == nil {
            localCursorMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.cursorEventMask) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handleCursorPointerMoved()
                }
                return event
            }
        }
    }

    private func stopCursorTracking() {
        if let globalCursorMonitor {
            NSEvent.removeMonitor(globalCursorMonitor)
            self.globalCursorMonitor = nil
        }
        if let localCursorMonitor {
            NSEvent.removeMonitor(localCursorMonitor)
            self.localCursorMonitor = nil
        }
        cursorStationaryFilter.reset()
    }

    private func handleCursorPointerMoved() {
        guard let panel = cursorPanel, panel.isVisible else { return }
        positionNearCursor(panel, force: false)
    }

    private func positionNearCursor(_ panel: NSPanel, force: Bool = false) {
        let loc = NSEvent.mouseLocation
        guard cursorStationaryFilter.shouldProcessPointerMove(x: Double(loc.x), y: Double(loc.y), force: force) else {
            return
        }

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

        if cursorStationaryFilter.shouldUpdateOrigin(x: Double(x), y: Double(y), force: force) {
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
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
    @ObservedObject var model: PreBreakBannerModel
    let onStartNow: () -> Void
    let onPostponeFive: () -> Void
    let onSecondaryAction: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared
    @State private var glowPulse: Bool = false

    private var ctaFill: Color {
        switch model.nextKind {
        case .planned: return DesignTokens.ctaAmber
        case .standUp, .long, .short, .custom: return DesignTokens.ctaTeal
        }
    }

    private var accent: Color {
        switch model.nextKind {
        case .standUp: return DesignTokens.accentIndigo
        case .long: return DesignTokens.accentTeal
        case .planned: return DesignTokens.accentAmber
        case .short, .custom: return DesignTokens.accentMint
        }
    }

    private var postponeHelpText: String {
        if model.capabilities.canPostponeCurrentBreak {
            let todayLeft = model.capabilities.postponesRemainingToday
            let cycleLeft = model.capabilities.postponesRemainingInCurrentCycle
            return "\(todayLeft) postpone(s) remaining today (\(cycleLeft) left for this break)"
        }
        if model.capabilities.postponesRemainingToday == 0 {
            return "Daily postpone limit reached"
        }
        return "Per-break postpone limit reached (max \(model.capabilities.maxPostponesPerBreak) per break)"
    }

    private var advanceSkipHelpText: String {
        if model.capabilities.isAdvanceSkipLockedByHardcore {
            return "Skipping is locked in Hardcore mode"
        }
        if model.capabilities.canAdvanceSkipToday {
            return "\(model.capabilities.advanceSkipsRemainingToday) advance skip(s) remaining today"
        }
        return "Daily advance skip limit reached"
    }

    var body: some View {
        ZStack {
            if !motionPolicy.shouldReduceMotion(pauseAnimations: model.pauseAnimations) {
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
                        Image(systemName: model.nextKind.symbolName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(accent)
                            .decorativeAccessibilityHidden()
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 5) {
                            Text(model.nextKind.displayTitle)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Text("in")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Text(TimeFormatting.formatCountdown(model.secondsRemaining))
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
                            disabled: !model.capabilities.canPostponeCurrentBreak,
                            helpText: postponeHelpText,
                            action: onPostponeFive
                        )
                        hudPillButton(
                            title: model.allowAdvanceSkip ? "Skip" : "+15m",
                            primary: false,
                            disabled: model.allowAdvanceSkip ? !model.capabilities.canAdvanceSkipToday : !model.capabilities.canPostponeCurrentBreak,
                            helpText: model.allowAdvanceSkip ? advanceSkipHelpText : postponeHelpText,
                            action: onSecondaryAction
                        )
                    }

                    OverlayDismissButton(
                        accessibilityLabel: "Dismiss pre-break banner",
                        action: onDismiss
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
            .overlay(alignment: .bottom) {
                OverlayAutoDismissBar(
                    progressModel: model.progressModel,
                    color: accent,
                    opacity: 0.55,
                    horizontalInset: 22,
                    pauseAnimations: model.pauseAnimations
                )
            }
            .opticalGlassCapsule(.regular, interactive: true, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: true)
        }
        .padding(18)
        .onHover(perform: onHoverChanged)
        .onAppear {
            if !motionPolicy.shouldReduceMotion(pauseAnimations: model.pauseAnimations) {
                withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                    glowPulse = true
                }
            }
        }
        .onChange(of: motionPolicy.shouldReduceMotion) { _, reduced in
            if reduced {
                glowPulse = false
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
    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared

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
    @ObservedObject var progressModel: PausableDismissProgressModel
    let pauseAnimations: Bool
    let onTakeBreak: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    private let a11y = AccessibilityMotionMonitor.shared
    private let motionPolicy = MotionPolicy.shared
    @State private var pulse: Bool = false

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

            OverlayDismissButton(
                accessibilityLabel: "Dismiss overtime nudge",
                action: onDismiss
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            OverlayAutoDismissBar(
                progressModel: progressModel,
                color: DesignTokens.accentAmber,
                opacity: 0.60,
                horizontalInset: 14,
                pauseAnimations: pauseAnimations
            )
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
            if !motionPolicy.shouldReduceMotion(pauseAnimations: pauseAnimations) {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
        }
        .onChange(of: motionPolicy.shouldReduceMotion) { _, reduced in
            if reduced {
                pulse = false
            }
        }
    }
}
