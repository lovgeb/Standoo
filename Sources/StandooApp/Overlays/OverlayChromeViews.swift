import StandooCore
import SwiftUI

/// Observable bridge binding a `PausableDismissTimer`'s progress snapshots to SwiftUI HUD views.
@MainActor
final class PausableDismissProgressModel: ObservableObject {
    @Published private(set) var snapshot: PausableDismissProgressSnapshot = .inactive

    func bind(to timer: PausableDismissTimer) {
        snapshot = timer.progressSnapshot()
        timer.onStateChange = { [weak self] nextSnapshot in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.snapshot = nextSnapshot
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.snapshot = nextSnapshot
                }
            }
        }
    }
}

/// Shared 20x20 circular close button used across floating HUD cards.
struct OverlayDismissButton: View {
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .background {
                    Circle().fill(Color.primary.opacity(0.06))
                }
        }
        .buttonStyle(AccessibleOverlayButtonStyle(shape: Circle()))
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Shared pause-aware bottom auto-dismiss progress bar synchronized directly with `PausableDismissTimer`.
/// Halts immediately while hovered or keyboard-focused and reflects the 3-second minimum grace period on resume.
struct OverlayAutoDismissBar: View {
    @ObservedObject var progressModel: PausableDismissProgressModel
    let color: Color
    let opacity: Double
    let horizontalInset: CGFloat
    var pauseAnimations: Bool = false

    private let a11y = AccessibilityMotionMonitor.shared

    private var shouldReduceMotion: Bool {
        a11y.isReduceMotionEnabled || pauseAnimations
    }

    var body: some View {
        let snapshot = progressModel.snapshot
        if snapshot.isActive {
            let interval: TimeInterval = shouldReduceMotion ? 0.5 : (1.0 / 30.0)
            TimelineView(.animation(minimumInterval: interval, paused: snapshot.isPaused)) { context in
                let fraction = CGFloat(snapshot.fractionRemaining(at: context.date))
                GeometryReader { geo in
                    Capsule(style: .continuous)
                        .fill(color.opacity(opacity))
                        .frame(width: max(0, (geo.size.width - horizontalInset * 2) * fraction), height: 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, horizontalInset)
                }
                .frame(height: 2)
                .padding(.bottom, 3)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
