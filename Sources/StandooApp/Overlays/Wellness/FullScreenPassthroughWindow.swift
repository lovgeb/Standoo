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

    public var edgeInsets: EdgeInsets {
        EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing)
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

/// Cursor trajectory sample window (`-0.7 s`) mirroring LookAway `CursorPositionService` (REA 01 §3.2.5).
@MainActor
public final class CursorTrajectoryTracker {
    public struct Sample: Sendable {
        public let location: CGPoint
        public let timestamp: TimeInterval
    }

    public private(set) var samples: [Sample] = []
    private let windowDuration: TimeInterval = 0.7

    public init() {}

    public func record(location: CGPoint, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        samples.append(Sample(location: location, timestamp: now))
        let cutoff = now - windowDuration
        if let firstValid = samples.firstIndex(where: { $0.timestamp >= cutoff }) {
            if firstValid > 0 {
                samples.removeFirst(firstValid)
            }
        } else {
            samples.removeAll(keepingCapacity: true)
        }
    }

    public var averageSpeed: CGFloat {
        guard samples.count >= 2, let first = samples.first, let last = samples.last else { return 0 }
        let dt = last.timestamp - first.timestamp
        guard dt > 0.001 else { return 0 }
        let dist = hypot(last.location.x - first.location.x, last.location.y - first.location.y)
        return dist / CGFloat(dt)
    }

    public func reset() {
        samples.removeAll(keepingCapacity: true)
    }
}

/// Non-activating borderless full-screen passthrough overlay window.
/// Matches LookAway REA 01 §2.1: level 999 (normal) / 998 (darkening),
/// `collectionBehavior` = canJoinAllSpaces | ignoresCycle | fullScreenAuxiliary | stationary.
@MainActor
public final class FullScreenPassthroughWindow: NSPanel {
    public nonisolated static let overlayLevel = NSWindow.Level(rawValue: 999)
    public nonisolated static let darkeningLevel = NSWindow.Level(rawValue: 998)
    public nonisolated static let screenEdgeGlowLevel = NSWindow.Level(rawValue: 100)

    public init(screen: NSScreen, level: NSWindow.Level = FullScreenPassthroughWindow.overlayLevel) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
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

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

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
    public let cursorTracker = CursorTrajectoryTracker()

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
        cursorTracker.reset()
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

    public func clearRegions() {
        regions.removeAll()
        let previouslyHovered = hoveredSourceIDs
        hoveredSourceIDs.removeAll()
        window?.ignoresMouseEvents = true
        for sourceId in previouslyHovered {
            onHoverChanged?(sourceId, false)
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
        cursorTracker.record(location: mouseScreen)

        guard !regions.isEmpty else {
            if !window.ignoresMouseEvents {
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

        let shouldCapture = !nowHovered.isEmpty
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

/// Manages a transient edge-glow passthrough window when hovering a display
/// in Settings (REA 05 / Motion Spec Ch. 6: `level = 100`, `0.15 s` fade).
@MainActor
public final class ScreenEdgeGlowController {
    private var glowWindow: FullScreenPassthroughWindow?
    private var hideWorkItem: DispatchWorkItem?

    public init() {}

    public func show<Content: View>(on screen: NSScreen, content: Content) {
        hideWorkItem?.cancel()
        let window: FullScreenPassthroughWindow
        if let existing = glowWindow {
            window = existing
            window.reposition(for: screen)
        } else {
            window = FullScreenPassthroughWindow(screen: screen, level: FullScreenPassthroughWindow.screenEdgeGlowLevel)
            glowWindow = window
        }

        let host = NSHostingView(rootView: content)
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        window.contentView = host
        window.alphaValue = 0
        window.bringToFrontPreservingLevel()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1.0
        }
    }

    public func hide() {
        hideWorkItem?.cancel()
        guard let window = glowWindow else { return }
        NSAnimationContext.runAnimationGroup(
            { ctx in
                ctx.duration = 0.15
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                window.animator().alphaValue = 0.0
            },
            completionHandler: { [weak self] in
                Task { @MainActor in
                    window.orderOut(nil)
                    if self?.glowWindow === window {
                        self?.glowWindow = nil
                    }
                }
            })
    }
}
