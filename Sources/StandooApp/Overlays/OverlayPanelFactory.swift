import AppKit

/// Centralized factory for floating HUD and full-screen break overlay panels.
@MainActor
enum OverlayPanelFactory {
    static func makeFloatingPanel(
        size: CGSize,
        ignoresMouseEvents: Bool = false,
        allowsKeyFocus: Bool = true
    ) -> AccessibleOverlayPanel {
        let panel = AccessibleOverlayPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = ignoresMouseEvents
        panel.allowsKeyFocus = !ignoresMouseEvents && allowsKeyFocus
        panel.allowsMainFocus = false
        panel.becomesKeyOnlyIfNeeded = true
        return panel
    }

    static func makeScreenSaverPanel(
        screen: NSScreen,
        ignoresMouseEvents: Bool = false,
        hasShadow: Bool = true,
        hidesOnDeactivate: Bool = true,
        allowsKeyFocus: Bool = false,
        ignoresCycle: Bool = true
    ) -> AccessibleOverlayPanel {
        let panel = AccessibleOverlayPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        panel.level = .screenSaver
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        if ignoresCycle {
            behavior.insert(.ignoresCycle)
        }
        panel.collectionBehavior = behavior
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = hasShadow
        panel.ignoresMouseEvents = ignoresMouseEvents
        panel.hidesOnDeactivate = hidesOnDeactivate
        panel.allowsKeyFocus = !ignoresMouseEvents && allowsKeyFocus
        panel.allowsMainFocus = false
        return panel
    }
}

@MainActor
extension NSPanel {
    func fadeIn(duration: TimeInterval = 0.25) {
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            self.animator().alphaValue = 1
        }
    }
}
