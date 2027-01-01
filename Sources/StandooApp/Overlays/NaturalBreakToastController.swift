import AppKit
import QuartzCore
import StandooCore
import SwiftUI

@MainActor
public final class NaturalBreakToastController {
    private var panel: AccessibleOverlayPanel?
    private let dismissTimer = PausableDismissTimer()
    private let progressModel = PausableTimerProgressModel()
    private var token: UUID = UUID()

    private let shadowPadding: CGFloat = 18
    private let minCardWidth: CGFloat = 348
    private let minCardHeight: CGFloat = 68

    public var onUndo: (() -> Void)?

    public init() {}

    public func show(decision: NaturalBreakDecision, settings: AppSettings = .default) {
        dismissTimer.cancel()
        token = UUID()

        let duration: TimeInterval? = settings.autoDismissNotifications
            ? TimeInterval(max(3, settings.naturalBreakToastDurationSeconds))
            : nil

        let p = ensurePanel()
        p.onEscape = { [weak self] in
            self?.hide()
        }
        p.onKeyStatusChanged = { [weak self] isKey in
            if isKey {
                self?.dismissTimer.pause(reason: "focus")
            } else {
                self?.dismissTimer.resume(reason: "focus")
            }
        }

        let view = NaturalBreakToastView(
            decision: decision,
            progressModel: progressModel,
            onUndo: { [weak self] in
                self?.onUndo?()
                self?.hide()
            },
            onDismiss: { [weak self] in
                self?.hide()
            },
            onHoverChanged: { [weak self] hovering in
                if hovering {
                    self?.dismissTimer.pause(reason: "hover")
                } else {
                    self?.dismissTimer.resume(reason: "hover")
                }
            }
        )

        let host = NSHostingView(rootView: view)
        p.contentView = host

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)
        if let screen = activeScreen() {
            let minTotalSize = CGSize(
                width: minCardWidth + shadowPadding * 2,
                height: minCardHeight + shadowPadding * 2
            )
            let measured = PanelSizingHelper.clampedSize(for: host, minSize: minTotalSize, screen: screen)
            let totalW = measured.width
            let totalH = measured.height
            host.frame = NSRect(origin: .zero, size: measured)

            let x = screen.visibleFrame.maxX - (totalW - shadowPadding * 2) - 16 - shadowPadding
            let targetY = screen.visibleFrame.maxY - (totalH - shadowPadding * 2) - 16 - shadowPadding
            let startX = reduceMotion ? x : x + 22

            p.setFrame(NSRect(x: startX, y: targetY, width: totalW, height: totalH), display: true)
            p.alphaValue = 0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = reduceMotion ? 0.16 : 0.34
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                p.animator().alphaValue = 1
                if !reduceMotion {
                    p.animator().setFrame(NSRect(x: x, y: targetY, width: totalW, height: totalH), display: true)
                }
            }
        }

        let awaySummary = TimeFormatting.formatDurationSummary(decision.idleDurationSeconds)
        AccessibilityAnnouncer.shared.announce(
            "\(decision.headline). Away for \(awaySummary). \(decision.undoLabel) available.",
            priority: .medium
        )

        progressModel.bind(to: dismissTimer)
        dismissTimer.start(duration: duration) { [weak self] in
            self?.hide()
        }
    }

    public func hide() {
        dismissTimer.cancel()
        progressModel.stop()
        guard let p = panel, p.isVisible else { return }
        OverlayFocusCoordinator.shared.releaseFocus(for: p)

        let hideToken = UUID()
        token = hideToken
        let reduceMotion = AccessibilityMotionMonitor.shared.isReduceMotionEnabled
        let targetFrame = p.frame.offsetBy(dx: reduceMotion ? 0 : 18, dy: 0)

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduceMotion ? 0.14 : 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            p.animator().alphaValue = 0
            if !reduceMotion {
                p.animator().setFrame(targetFrame, display: false)
            }
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self = self, self.token == hideToken else { return }
                self.panel?.orderOut(nil)
            }
        })
    }

    @discardableResult
    public func focusIfVisible() -> Bool {
        guard let panel = panel, panel.isVisible else { return false }
        OverlayFocusCoordinator.shared.activateAndFocus(panel: panel, setInitialFocus: true)
        return true
    }

    private func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func ensurePanel() -> AccessibleOverlayPanel {
        if let existing = panel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(
            size: CGSize(width: minCardWidth + shadowPadding * 2, height: minCardHeight + shadowPadding * 2)
        )
        p.hasShadow = false
        panel = p
        return p
    }
}

private struct NaturalBreakToastView: View {
    let decision: NaturalBreakDecision
    @ObservedObject var progressModel: PausableTimerProgressModel
    let onUndo: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    private var iconName: String {
        decision.action == .restartedSession
            ? "arrow.counterclockwise.circle.fill"
            : "play.circle.fill"
    }

    private var accent: Color {
        decision.action == .restartedSession
            ? DesignTokens.accentMint
            : DesignTokens.accentTeal
    }

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.18))
                    .frame(width: 34, height: 34)
                Image(systemName: iconName)
                    .scaledFont(size: 17, weight: .medium)
                    .foregroundStyle(accent)
                    .decorativeAccessibilityHidden()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(decision.headline)
                    .scaledFont(size: 12.5, weight: .semibold, design: .rounded)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Away for \(TimeFormatting.formatDurationSummary(decision.idleDurationSeconds))")
                    .scaledFont(size: 11)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button(action: onUndo) {
                Text(decision.undoLabel)
                    .scaledFont(size: 11, weight: .semibold, design: .rounded)
                    .foregroundStyle(Color.primary.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.09)))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule()))
            .minimumHitTarget(minSize: 24)

            DismissIconButton(
                accessibilityLabel: "Dismiss natural break notification",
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
                        .fill(accent.opacity(0.65))
                        .frame(width: max(0, (geo.size.width - 28) * progressModel.remainingFraction), height: 2)
                        .padding(.horizontal, 14)
                }
                .frame(height: 2)
                .padding(.bottom, 3)
            }
        }
        .opticalGlass(.regular, cornerRadius: 16, interactive: true, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: true)
        .padding(18)
        .onHover(perform: onHoverChanged)
    }
}
