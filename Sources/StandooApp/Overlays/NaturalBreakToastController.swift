import AppKit
import StandooCore
import SwiftUI

@MainActor
public final class NaturalBreakToastController {
    private var panel: AccessibleOverlayPanel?
    private var host: NSHostingView<NaturalBreakToastView>?
    private let dismissTimer = PausableDismissTimer()
    private let dismissProgressModel = PausableDismissProgressModel()
    private var token: UUID = UUID()
    private var lastPauseAnimations: Bool = false

    private let shadowPadding: CGFloat = 18
    private let cardWidth: CGFloat = 348
    private let cardHeight: CGFloat = 68

    public var onUndo: (() -> Void)?

    public init() {
        dismissProgressModel.bind(to: dismissTimer)
    }

    public func show(decision: NaturalBreakDecision, settings: AppSettings = .default) {
        dismissTimer.cancel()
        token = UUID()
        lastPauseAnimations = settings.pauseAnimations

        let duration: TimeInterval? =
            settings.autoDismissNotifications
            ? TimeInterval(max(3, settings.naturalBreakToastDurationSeconds))
            : nil

        let p = ensurePanel()
        p.onEscape = { [weak self] in
            self?.hide()
        }
        OverlayPanelFactory.bindDismissTimer(dismissTimer, to: p)

        let view = NaturalBreakToastView(
            decision: decision,
            progressModel: dismissProgressModel,
            pauseAnimations: settings.pauseAnimations,
            onUndo: { [weak self] in
                self?.onUndo?()
                self?.hide()
            },
            onDismiss: { [weak self] in
                self?.hide()
            },
            onHoverChanged: OverlayPanelFactory.makeHoverPauseHandler(for: dismissTimer)
        )

        if let existingHost = host {
            existingHost.rootView = view
        } else {
            let newHost = NSHostingView(rootView: view)
            newHost.frame = NSRect(
                x: 0,
                y: 0,
                width: cardWidth + shadowPadding * 2,
                height: cardHeight + shadowPadding * 2
            )
            host = newHost
            p.contentView = newHost
        }

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)
        if let screen = OverlayPanelFactory.activeScreen() {
            let targetFrame = FloatingHUDLayoutCoordinator.shared.registerTopRight(
                panel: p,
                contentWidth: cardWidth,
                contentHeight: cardHeight,
                shadowPadding: shadowPadding,
                screen: screen
            )
            OverlayPanelFactory.presentFloatingPanel(
                p,
                targetFrame: targetFrame,
                entryOffset: CGPoint(x: 22, y: 0),
                reduceMotion: reduceMotion,
                animateIfVisible: false
            )
        }

        let awaySummary = TimeFormatting.formatDurationSummary(decision.idleDurationSeconds)
        AccessibilityAnnouncer.shared.announce(
            "\(decision.headline). Away for \(awaySummary). \(decision.undoLabel) available.",
            priority: .medium
        )

        dismissTimer.start(duration: duration) { [weak self] in
            self?.hide()
        }
    }

    public func hide() {
        dismissTimer.cancel()
        guard let p = panel, p.isVisible else { return }

        let hideToken = UUID()
        token = hideToken
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: lastPauseAnimations)
        FloatingHUDLayoutCoordinator.shared.unregisterTopRight(panel: p, reduceMotion: reduceMotion)

        OverlayPanelFactory.dismissFloatingPanel(
            p,
            exitOffset: CGPoint(x: 18, y: 0),
            reduceMotion: reduceMotion
        ) { [weak self] in
            self?.token == hideToken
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
        let p = OverlayPanelFactory.makeFloatingPanel(
            size: CGSize(width: cardWidth + shadowPadding * 2, height: cardHeight + shadowPadding * 2)
        )
        p.hasShadow = false
        panel = p
        return p
    }
}

private struct NaturalBreakToastView: View {
    let decision: NaturalBreakDecision
    let progressModel: PausableDismissProgressModel
    let pauseAnimations: Bool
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
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(accent)
                    .decorativeAccessibilityHidden()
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
                    .foregroundStyle(Color.primary.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background {
                        Capsule(style: .continuous).fill(Color.primary.opacity(0.09))
                    }
                    .overlay {
                        Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                    }
            }
            .buttonStyle(AccessibleOverlayButtonStyle(shape: Capsule()))

            OverlayDismissButton(
                accessibilityLabel: "Dismiss natural break notification",
                action: onDismiss
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            OverlayAutoDismissBar(
                progressModel: progressModel,
                color: accent,
                opacity: 0.65,
                horizontalInset: 14,
                pauseAnimations: pauseAnimations
            )
        }
        .opticalGlass(.regular, cornerRadius: 16, interactive: true, showsSpecularRim: true, showsDropShadow: true, showsAmbientGlow: true)
        .padding(18)
        .onHover(perform: onHoverChanged)
    }
}
