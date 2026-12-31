import AppKit
import QuartzCore
import StandooCore
import SwiftUI

@MainActor
public final class NaturalBreakToastController {
    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private var token: UUID = UUID()

    private let shadowPadding: CGFloat = 18
    private let cardWidth: CGFloat = 348
    private let cardHeight: CGFloat = 68
    private let autoDismissSeconds: Double = 8.0

    public var onUndo: (() -> Void)?

    public init() {}

    public func show(decision: NaturalBreakDecision) {
        dismissWorkItem?.cancel()
        let currentToken = UUID()
        token = currentToken

        let p = ensurePanel()
        let view = NaturalBreakToastView(
            decision: decision,
            autoDismissSeconds: autoDismissSeconds,
            onUndo: { [weak self] in
                self?.onUndo?()
                self?.hide()
            },
            onDismiss: { [weak self] in
                self?.hide()
            }
        )

        let totalW = cardWidth + shadowPadding * 2
        let totalH = cardHeight + shadowPadding * 2
        p.contentView = NSHostingView(rootView: view)

        if let screen = activeScreen() {
            let x = screen.visibleFrame.maxX - cardWidth - 16 - shadowPadding
            let targetY = screen.visibleFrame.maxY - cardHeight - 16 - shadowPadding
            let reduceMotion = AccessibilityMotionMonitor.shared.isReduceMotionEnabled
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

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.token == currentToken else { return }
            self.hide()
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + autoDismissSeconds, execute: work)
    }

    public func hide() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        guard let p = panel, p.isVisible else { return }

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

    private func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel { return existing }
        let p = NSPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: cardWidth + shadowPadding * 2,
                height: cardHeight + shadowPadding * 2
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        panel = p
        return p
    }
}

private struct NaturalBreakToastView: View {
    let decision: NaturalBreakDecision
    let autoDismissSeconds: Double
    let onUndo: () -> Void
    let onDismiss: () -> Void

    @State private var remainingBar: CGFloat = 1.0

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
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(decision.headline)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                Text("Away for \(TimeFormatting.formatDurationSummary(decision.idleDurationSeconds))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 4)

            Button(action: onUndo) {
                Text(decision.undoLabel)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.09)))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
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
                    .fill(accent.opacity(0.65))
                    .frame(width: max(0, (geo.size.width - 28) * remainingBar), height: 2)
                    .padding(.horizontal, 14)
            }
            .frame(height: 2)
            .padding(.bottom, 3)
        }
        .opticalGlass(.regular, cornerRadius: 16, interactive: true, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: true)
        .padding(18)
        .onAppear {
            withAnimation(.linear(duration: autoDismissSeconds)) {
                remainingBar = 0.0
            }
        }
    }
}
