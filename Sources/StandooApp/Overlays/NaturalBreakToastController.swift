import AppKit
import StandooCore
import SwiftUI

@MainActor
public final class NaturalBreakToastController {
    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    public var onUndo: (() -> Void)?

    public init() {}

    public func show(decision: NaturalBreakDecision) {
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
        p.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            let w: CGFloat = 330
            let h: CGFloat = 66
            p.setFrame(NSRect(x: screen.visibleFrame.maxX - w - 20, y: screen.visibleFrame.maxY - h - 20, width: w, height: h), display: true)
        }
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            p.animator().alphaValue = 1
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

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: decision.action == .restartedSession ? "arrow.counterclockwise.circle.fill" : "play.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(DesignTokens.accentMint)
            VStack(alignment: .leading, spacing: 2) {
                Text(decision.headline)
                    .font(.system(size: 12, weight: .semibold))
                Text("Away for \(TimeFormatting.formatDurationSummary(decision.idleDurationSeconds))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(decision.undoLabel, action: onUndo)
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }
}
