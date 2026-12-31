import AppKit
import StandooCore
import SwiftUI

@MainActor
public final class NaturalBreakToastController {
    private var panel: AccessibleOverlayPanel?
    private let dismissTimer = PausableDismissTimer()

    public var onUndo: (() -> Void)?

    public init() {}

    public func show(decision: NaturalBreakDecision, settings: AppSettings = .default) {
        dismissTimer.cancel()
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
        p.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            let w: CGFloat = 330
            let h: CGFloat = 66
            p.setFrame(
                NSRect(x: screen.visibleFrame.maxX - w - 20, y: screen.visibleFrame.maxY - h - 20, width: w, height: h),
                display: true
            )
        }
        p.fadeIn(duration: 0.25)

        let awaySummary = TimeFormatting.formatDurationSummary(decision.idleDurationSeconds)
        AccessibilityAnnouncer.shared.announce(
            "\(decision.headline). Away for \(awaySummary). \(decision.undoLabel) available.",
            priority: .medium
        )

        let duration: TimeInterval? = settings.autoDismissNotifications
            ? TimeInterval(max(3, settings.naturalBreakToastDurationSeconds))
            : nil
        dismissTimer.start(duration: duration) { [weak self] in
            self?.hide()
        }
    }

    public func hide() {
        dismissTimer.cancel()
        if let panel = panel {
            OverlayFocusCoordinator.shared.releaseFocus(for: panel)
            panel.orderOut(nil)
        }
    }

    @discardableResult
    public func focusIfVisible() -> Bool {
        guard let panel = panel, panel.isVisible else { return false }
        OverlayFocusCoordinator.shared.activateAndFocus(panel: panel, setInitialFocus: true)
        return true
    }

    private func ensurePanel() -> AccessibleOverlayPanel {
        if let existing = panel { return existing }
        let p = OverlayPanelFactory.makeFloatingPanel(size: CGSize(width: 330, height: 66))
        panel = p
        return p
    }
}

private struct NaturalBreakToastView: View {
    let decision: NaturalBreakDecision
    let onUndo: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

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
                    .padding(5)
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
            .accessibilityLabel("Dismiss natural break notification")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .onHover(perform: onHoverChanged)
    }
}
