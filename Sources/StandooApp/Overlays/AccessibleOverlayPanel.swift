import AppKit
import SwiftUI

/// Shared NSPanel subclass supporting configurable keyboard focus, Escape handling,
/// and key-status callbacks for pausing auto-dismiss timers while focused.
@MainActor
public class AccessibleOverlayPanel: NSPanel {
    public var allowsKeyFocus: Bool = false
    public var allowsMainFocus: Bool = false
    public var onEscape: (() -> Void)?
    public var onKeyDown: ((NSEvent) -> Bool)?
    public var onKeyStatusChanged: ((Bool) -> Void)?

    public override var canBecomeKey: Bool {
        allowsKeyFocus
    }

    public override var canBecomeMain: Bool {
        allowsMainFocus
    }

    public override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    public override func keyDown(with event: NSEvent) {
        // Key code 53 is Escape on macOS.
        if event.keyCode == 53, let onEscape = onEscape {
            onEscape()
            return
        }
        if let onKeyDown = onKeyDown, onKeyDown(event) {
            return
        }
        super.keyDown(with: event)
    }

    public override func becomeKey() {
        super.becomeKey()
        onKeyStatusChanged?(true)
    }

    public override func resignKey() {
        super.resignKey()
        onKeyStatusChanged?(false)
    }
}

/// Records the previously frontmost macOS application before Standoo takes focus for a break
/// overlay or user-focused HUD, and restores activation when the last focused panel closes.
@MainActor
final class OverlayFocusCoordinator {
    static let shared = OverlayFocusCoordinator()

    private var previousFrontmostApp: NSRunningApplication?
    private var activeFocusedPanelIDs: Set<ObjectIdentifier> = []

    private init() {}

    func recordPreviousFrontmostAppIfNeeded() {
        guard previousFrontmostApp == nil else { return }
        guard let frontmost = NSWorkspace.shared.frontmostApplication else { return }
        if frontmost.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousFrontmostApp = frontmost
        }
    }

    func activateAndFocus(panel: AccessibleOverlayPanel, setInitialFocus: Bool = true) {
        guard panel.allowsKeyFocus else { return }
        recordPreviousFrontmostAppIfNeeded()
        activeFocusedPanelIDs.insert(ObjectIdentifier(panel))

        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)

        if setInitialFocus {
            // Defer one runloop turn so NSHostingView finishes layout before first responder handoff.
            DispatchQueue.main.async { [weak panel] in
                guard let panel = panel, panel.isVisible else { return }
                let target = panel.initialFirstResponder ?? panel.contentView
                panel.makeFirstResponder(target)
            }
        }
    }

    func releaseFocus(for panel: AccessibleOverlayPanel) {
        let removed = activeFocusedPanelIDs.remove(ObjectIdentifier(panel))
        guard removed != nil, activeFocusedPanelIDs.isEmpty else { return }
        if let app = previousFrontmostApp, !app.isTerminated {
            _ = app.activate(options: [])
        }
        previousFrontmostApp = nil
    }
}

/// Focus-visible button style replacing `.buttonStyle(.plain)` across interactive overlays and HUDs
/// so keyboard users always see a high-contrast focus ring (WCAG 2.2 SC 2.4.7).
struct AccessibleOverlayButtonStyle<S: InsettableShape>: ButtonStyle {
    let shape: S
    let ringColor: Color

    init(shape: S, ringColor: Color = DesignTokens.accentMint) {
        self.shape = shape
        self.ringColor = ringColor
    }

    func makeBody(configuration: Configuration) -> some View {
        AccessibleOverlayButtonBody(
            configuration: configuration,
            shape: shape,
            ringColor: ringColor
        )
    }
}

private struct AccessibleOverlayButtonBody<S: InsettableShape>: View {
    let configuration: ButtonStyle.Configuration
    let shape: S
    let ringColor: Color

    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .overlay {
                if isFocused {
                    shape
                        .strokeBorder(Color.white.opacity(0.95), lineWidth: 3.0)
                        .padding(-3)
                        .overlay {
                            shape
                                .strokeBorder(ringColor, lineWidth: 2.0)
                                .padding(-1)
                        }
                }
            }
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: isFocused)
            .focusEffectDisabled()
    }
}
