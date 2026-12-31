import AppKit
import StandooCore
import SwiftUI

@MainActor
public final class NaturalBreakToastController {
    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    public var onUndo: (() -> Void)?

    public init() {}

    public func show(decision: NaturalBreakDecision, pauseAnimations: Bool = false) {
        dismissWorkItem?.cancel()
        let p = ensurePanel()
        let view = NaturalBreakToastView(
            decision: decision,
            onUndo: { [weak self] in
                self?.onUndo?()
                self?.hide()
            },
            onDismiss: { [weak self] in
                self?.hide()
            }
        )
        let host = NSHostingView(rootView: view)
        p.contentView = host
        if let screen = NSScreen.main {
            let size = PanelSizingHelper.clampedSize(
                for: host,
                minSize: CGSize(width: 330, height: 66),
                screen: screen
            )
            p.setFrame(
                NSRect(
                    x: screen.visibleFrame.maxX - size.width - 20,
                    y: screen.visibleFrame.maxY - size.height - 20,
                    width: size.width,
                    height: size.height
                ),
                display: true
            )
        }
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: pauseAnimations)
        if reduceMotion {
            p.alphaValue = 1
            p.orderFrontRegardless()
        } else {
            p.alphaValue = 0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                p.animator().alphaValue = 1
            }
        }

        let work = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0, execute: work)
    }

    public func hide() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel { return existing }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 330, height: 66),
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
}

private struct NaturalBreakToastView: View {
    let decision: NaturalBreakDecision
    let onUndo: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var useSolidSurface: Bool {
        reduceTransparency || colorSchemeContrast == .increased
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: decision.action == .restartedSession ? "arrow.counterclockwise.circle.fill" : "play.circle.fill")
                .font(.title3)
                .foregroundStyle(DesignTokens.textMint)
                .decorativeAccessibilityHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(decision.headline)
                    .font(DesignTokens.Typography.captionEmphasis)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Away for \(TimeFormatting.formatDurationSummary(decision.idleDurationSeconds))")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(decision.undoLabel, action: onUndo)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .minimumHitTarget()
            DismissIconButton(label: "Dismiss natural break toast", action: onDismiss)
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
                    useSolidSurface ? DesignTokens.controlTrack : Color.primary.opacity(0.14),
                    lineWidth: useSolidSurface ? 1.5 : 1
                )
        )
    }
}
