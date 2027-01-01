import AppKit
import Combine
import Foundation
import SwiftUI

/// Screen safe-area insets computed from `screen.frame` vs `screen.visibleFrame`
/// (menu bar, notch, Dock) following LookAway REA 01 §2.4.
public struct ScreenSafeInsets: Equatable, Sendable {
    public var top: CGFloat
    public var bottom: CGFloat
    public var leading: CGFloat
    public var trailing: CGFloat

    public static let zero = ScreenSafeInsets(top: 0, bottom: 0, leading: 0, trailing: 0)

    public init(top: CGFloat, bottom: CGFloat, leading: CGFloat, trailing: CGFloat) {
        self.top = top
        self.bottom = bottom
        self.leading = leading
        self.trailing = trailing
    }

    public static func detect(for screen: NSScreen) -> ScreenSafeInsets {
        let frame = screen.frame
        let visible = screen.visibleFrame
        return ScreenSafeInsets(
            top: max(0, frame.maxY - visible.maxY),
            bottom: max(0, visible.minY - frame.minY),
            leading: max(0, visible.minX - frame.minX),
            trailing: max(0, frame.maxX - visible.maxX)
        )
    }
}

/// Observes macOS active Space changes so overlay windows can be re-ordered
/// across full-screen Spaces without flicker (REA 01 §2.3).
@MainActor
public final class SpaceChangeObserver {
    public let spaceDidChange = PassthroughSubject<Void, Never>()
    private nonisolated(unsafe) var token: NSObjectProtocol?

    public init() {
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.spaceDidChange.send()
            }
        }
    }

    deinit {
        if let token {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }
}

/// Non-activating borderless full-screen passthrough overlay window.
/// Matches LookAway REA 01 §2.1: level 999,
/// `collectionBehavior` = canJoinAllSpaces | ignoresCycle | fullScreenAuxiliary | stationary.
@MainActor
public final class FullScreenPassthroughWindow: AccessibleOverlayPanel {
    public nonisolated static let overlayLevel = NSWindow.Level(rawValue: 999)

    public init(screen: NSScreen, level: NSWindow.Level = FullScreenPassthroughWindow.overlayLevel) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.allowsKeyFocus = false
        self.allowsMainFocus = false
        self.level = level
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .ignoresCycle,
            .fullScreenAuxiliary,
            .stationary
        ]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        self.ignoresMouseEvents = true
        self.isMovable = false
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.animationBehavior = .none
        self.setFrame(screen.frame, display: false)
    }

    public func setExcludedFromScreenCapture(_ excluded: Bool) {
        self.sharingType = excluded ? .none : .readOnly
    }

    public func reposition(for screen: NSScreen) {
        if frame != screen.frame {
            setFrame(screen.frame, display: true)
        }
    }

    public func bringToFrontPreservingLevel() {
        orderFrontRegardless()
    }
}

/// 60 Hz dynamic pointer hit-testing arbiter with weak-lock ownership so only one
/// overlay coordinator mutates `ignoresMouseEvents` at a time (REA 01 §3.2.4).
@MainActor
public final class PointerHitTestCoordinator {
    private static weak var currentLockOwner: PointerHitTestCoordinator?

    public struct InteractiveRegion: Equatable {
        public let sourceId: String
        /// Frame in the SwiftUI root view's top-left-origin coordinate space.
        public let frameInView: CGRect
        public let hitPadding: CGFloat

        public init(sourceId: String, frameInView: CGRect, hitPadding: CGFloat = 4) {
            self.sourceId = sourceId
            self.frameInView = frameInView
            self.hitPadding = hitPadding
        }
    }

    public private(set) var hoveredSourceIDs: Set<String> = []

    private weak var window: FullScreenPassthroughWindow?
    private var regions: [String: InteractiveRegion] = [:]
    private var timer: Timer?
    private var onHoverChanged: ((_ sourceId: String, _ isHovered: Bool) -> Void)?

    public init() {}

    public func attach(
        window: FullScreenPassthroughWindow,
        onHoverChanged: @escaping (_ sourceId: String, _ isHovered: Bool) -> Void
    ) {
        self.window = window
        self.onHoverChanged = onHoverChanged
        Self.currentLockOwner = self
        startPolling()
    }

    public func detach() {
        timer?.invalidate()
        timer = nil
        if Self.currentLockOwner === self {
            Self.currentLockOwner = nil
        }
        window?.ignoresMouseEvents = true
        for sourceId in hoveredSourceIDs {
            onHoverChanged?(sourceId, false)
        }
        hoveredSourceIDs.removeAll()
        regions.removeAll()
        window = nil
        onHoverChanged = nil
    }

    public func updateRegion(_ region: InteractiveRegion) {
        regions[region.sourceId] = region
    }

    public func removeRegion(sourceId: String) {
        regions.removeValue(forKey: sourceId)
        if hoveredSourceIDs.remove(sourceId) != nil {
            onHoverChanged?(sourceId, false)
        }
        if hoveredSourceIDs.isEmpty {
            window?.ignoresMouseEvents = true
        }
    }

    private func startPolling() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateHitTest()
            }
        }
        t.tolerance = 0.002
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func evaluateHitTest() {
        guard Self.currentLockOwner === self || Self.currentLockOwner == nil else { return }
        if Self.currentLockOwner == nil {
            Self.currentLockOwner = self
        }
        guard let window, window.isVisible, let contentView = window.contentView else { return }

        let mouseScreen = NSEvent.mouseLocation

        guard !regions.isEmpty else {
            if !window.isKeyWindow && !window.ignoresMouseEvents {
                window.ignoresMouseEvents = true
            }
            return
        }

        let boundsHeight = contentView.bounds.height
        var nowHovered: Set<String> = []

        for (sourceId, region) in regions {
            let expanded = region.frameInView.insetBy(dx: -region.hitPadding, dy: -region.hitPadding)
            guard expanded.width > 0, expanded.height > 0 else { continue }
            // Flip SwiftUI top-left Y coordinate into AppKit bottom-left view space.
            let flipped = CGRect(
                x: expanded.minX,
                y: boundsHeight - expanded.maxY,
                width: expanded.width,
                height: expanded.height
            )
            let screenRect = window.convertToScreen(flipped)
            if screenRect.contains(mouseScreen) {
                nowHovered.insert(sourceId)
            }
        }

        let shouldCapture = !nowHovered.isEmpty || window.isKeyWindow
        if window.ignoresMouseEvents == shouldCapture {
            window.ignoresMouseEvents = !shouldCapture
        }

        let entered = nowHovered.subtracting(hoveredSourceIDs)
        let exited = hoveredSourceIDs.subtracting(nowHovered)
        hoveredSourceIDs = nowHovered

        for sourceId in entered {
            onHoverChanged?(sourceId, true)
        }
        for sourceId in exited {
            onHoverChanged?(sourceId, false)
        }
    }
}
