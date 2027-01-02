import AppKit
import QuartzCore
import StandooCore

/// Centralized factory and presentation helpers for floating HUD and full-screen break overlay panels.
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

    /// Returns the display currently containing the mouse pointer, falling back to main or first screen.
    static func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Wires a panel's key-status changes to pause/resume the given dismiss timer under the `"focus"` reason.
    static func bindDismissTimer(_ timer: PausableDismissTimer, to panel: AccessibleOverlayPanel) {
        panel.onKeyStatusChanged = { [weak timer] isKey in
            if isKey {
                timer?.pause(reason: "focus")
            } else {
                timer?.resume(reason: "focus")
            }
        }
    }

    /// Returns a SwiftUI `.onHover` callback that pauses/resumes the given dismiss timer under `"hover"`.
    static func makeHoverPauseHandler(for timer: PausableDismissTimer) -> (Bool) -> Void {
        { [weak timer] hovering in
            if hovering {
                timer?.pause(reason: "hover")
            } else {
                timer?.resume(reason: "hover")
            }
        }
    }

    /// Presents a floating panel with the shared cubic-bezier slide-in animation (or updates its frame
    /// in place when already visible and `animateIfVisible` is false).
    static func presentFloatingPanel(
        _ panel: NSPanel,
        targetFrame: NSRect,
        entryOffset: CGPoint,
        reduceMotion: Bool,
        animateIfVisible: Bool = true
    ) {
        let wasVisible = panel.isVisible && panel.alphaValue > 0.05
        if wasVisible && !animateIfVisible {
            panel.setFrame(targetFrame, display: true)
            return
        }

        let startFrame =
            reduceMotion
            ? targetFrame
            : targetFrame.offsetBy(dx: entryOffset.x, dy: entryOffset.y)
        panel.setFrame(startFrame, display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduceMotion ? 0.16 : 0.34
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            panel.animator().alphaValue = 1
            if !reduceMotion && (entryOffset.x != 0 || entryOffset.y != 0) {
                panel.animator().setFrame(targetFrame, display: true)
            }
        }
    }

    /// Releases focus and fades out a floating panel with an optional exit offset, guarding `orderOut(nil)`
    /// behind `isTokenCurrent` so rapid re-presentation never hides a newer panel state.
    static func dismissFloatingPanel(
        _ panel: AccessibleOverlayPanel,
        exitOffset: CGPoint,
        reduceMotion: Bool,
        isTokenCurrent: @escaping @MainActor () -> Bool
    ) {
        OverlayFocusCoordinator.shared.releaseFocus(for: panel)
        let targetFrame =
            reduceMotion
            ? panel.frame
            : panel.frame.offsetBy(dx: exitOffset.x, dy: exitOffset.y)

        NSAnimationContext.runAnimationGroup(
            { ctx in
                ctx.duration = reduceMotion ? 0.14 : 0.24
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().alphaValue = 0
                if !reduceMotion && (exitOffset.x != 0 || exitOffset.y != 0) {
                    panel.animator().setFrame(targetFrame, display: false)
                }
            },
            completionHandler: { [weak panel] in
                Task { @MainActor in
                    guard isTokenCurrent() else { return }
                    panel?.orderOut(nil)
                }
            })
    }
}

/// Coordinates vertical slot allocation for concurrent top-right floating HUD cards
/// (overtime nudges and natural break toasts) and top-center pre-break banners so they
/// stack cleanly without overlap and stay anchored across display hot-plug or Dock resizes.
@MainActor
final class FloatingHUDLayoutCoordinator {
    static let shared = FloatingHUDLayoutCoordinator()

    private struct TopRightSlot {
        let id: ObjectIdentifier
        weak var panel: NSPanel?
        var contentWidth: CGFloat
        var contentHeight: CGFloat
        var shadowPadding: CGFloat
        var displayID: CGDirectDisplayID
    }

    private struct TopCenterSlot {
        let id: ObjectIdentifier
        weak var panel: NSPanel?
        var contentWidth: CGFloat
        var contentHeight: CGFloat
        var shadowPadding: CGFloat
        var displayID: CGDirectDisplayID
    }

    private var topRightSlots: [TopRightSlot] = []
    private var topCenterSlots: [TopCenterSlot] = []
    private let topInset: CGFloat = 16
    private let rightInset: CGFloat = 16
    private let slotGap: CGFloat = 10
    nonisolated(unsafe) private var screenChangeObserver: NSObjectProtocol?

    private init() {
        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleScreenParametersChanged()
            }
        }
    }

    deinit {
        if let observer = screenChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Registers (or updates) a top-right floating panel and returns its assigned target frame.
    func registerTopRight(
        panel: NSPanel,
        contentWidth: CGFloat,
        contentHeight: CGFloat,
        shadowPadding: CGFloat,
        screen: NSScreen
    ) -> NSRect {
        pruneDeallocatedSlots()
        let id = ObjectIdentifier(panel)
        let displayID = screen.displayID
        let slot = TopRightSlot(
            id: id,
            panel: panel,
            contentWidth: contentWidth,
            contentHeight: contentHeight,
            shadowPadding: shadowPadding,
            displayID: displayID
        )
        if let existingIndex = topRightSlots.firstIndex(where: { $0.id == id }) {
            topRightSlots[existingIndex] = slot
        } else {
            topRightSlots.append(slot)
        }
        return frameForSlot(id: id, screen: screen, displayID: displayID)
            ?? fallbackFrame(contentWidth: contentWidth, contentHeight: contentHeight, shadowPadding: shadowPadding, screen: screen)
    }

    /// Unregisters a top-right floating panel and smoothly reflows any remaining cards on that display.
    func unregisterTopRight(panel: NSPanel, reduceMotion: Bool) {
        let id = ObjectIdentifier(panel)
        guard let index = topRightSlots.firstIndex(where: { $0.id == id }) else { return }
        let removedDisplayID = topRightSlots[index].displayID
        topRightSlots.remove(at: index)
        pruneDeallocatedSlots()
        reflowTopRightSlots(on: removedDisplayID, reduceMotion: reduceMotion)
    }

    /// Registers (or updates) a top-center floating panel and returns its assigned target frame.
    func registerTopCenter(
        panel: NSPanel,
        contentWidth: CGFloat,
        contentHeight: CGFloat,
        shadowPadding: CGFloat,
        screen: NSScreen
    ) -> NSRect {
        pruneDeallocatedSlots()
        let id = ObjectIdentifier(panel)
        let displayID = screen.displayID
        let slot = TopCenterSlot(
            id: id,
            panel: panel,
            contentWidth: contentWidth,
            contentHeight: contentHeight,
            shadowPadding: shadowPadding,
            displayID: displayID
        )
        if let existingIndex = topCenterSlots.firstIndex(where: { $0.id == id }) {
            topCenterSlots[existingIndex] = slot
        } else {
            topCenterSlots.append(slot)
        }
        return topCenterFrame(for: slot, on: screen)
    }

    /// Unregisters a top-center floating panel on dismissal.
    func unregisterTopCenter(panel: NSPanel) {
        let id = ObjectIdentifier(panel)
        topCenterSlots.removeAll { $0.id == id }
        pruneDeallocatedSlots()
    }

    private func handleScreenParametersChanged() {
        pruneDeallocatedSlots()
        guard !topRightSlots.isEmpty || !topCenterSlots.isEmpty else { return }

        let connectedIDs = Set(NSScreen.screens.map(\.displayID))
        let fallbackScreen = OverlayPanelFactory.activeScreen()
        let fallbackDisplayID = fallbackScreen?.displayID
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion

        if let fallbackDisplayID {
            for index in topRightSlots.indices where !connectedIDs.contains(topRightSlots[index].displayID) {
                topRightSlots[index].displayID = fallbackDisplayID
            }
            for index in topCenterSlots.indices where !connectedIDs.contains(topCenterSlots[index].displayID) {
                topCenterSlots[index].displayID = fallbackDisplayID
            }
        }

        var reflowedDisplayIDs: Set<CGDirectDisplayID> = []
        for slot in topRightSlots {
            if reflowedDisplayIDs.insert(slot.displayID).inserted {
                reflowTopRightSlots(on: slot.displayID, reduceMotion: reduceMotion)
            }
        }

        let centerUpdates: [(NSPanel, NSRect)] = topCenterSlots.compactMap { slot in
            guard let panel = slot.panel, panel.isVisible, let targetScreen = screen(for: slot.displayID) else {
                return nil
            }
            return (panel, topCenterFrame(for: slot, on: targetScreen))
        }
        applyFrameUpdates(centerUpdates, reduceMotion: reduceMotion)
    }

    private func reflowTopRightSlots(on displayID: CGDirectDisplayID, reduceMotion: Bool) {
        guard let screen = screen(for: displayID) else { return }
        let matching = topRightSlots.filter { $0.displayID == displayID }
        guard !matching.isEmpty else { return }

        let updates: [(NSPanel, NSRect)] = topRightSlotFrames(for: matching, on: screen).compactMap { slot, frame in
            guard let panel = slot.panel, panel.isVisible else { return nil }
            return (panel, frame)
        }
        applyFrameUpdates(updates, reduceMotion: reduceMotion)
    }

    private func frameForSlot(id: ObjectIdentifier, screen: NSScreen, displayID: CGDirectDisplayID) -> NSRect? {
        let matching = topRightSlots.filter { $0.displayID == displayID }
        return topRightSlotFrames(for: matching, on: screen).first { $0.0.id == id }?.1
    }

    private func topRightSlotFrames(for matching: [TopRightSlot], on screen: NSScreen) -> [(TopRightSlot, NSRect)] {
        let layoutItems = matching.map {
            FloatingHUDSlotLayout.TopRightSlotItem(
                contentHeight: Double($0.contentHeight),
                shadowPadding: Double($0.shadowPadding)
            )
        }
        let originsY = FloatingHUDSlotLayout.topRightOriginY(
            visibleMaxY: Double(screen.visibleFrame.maxY),
            items: layoutItems,
            topInset: Double(topInset),
            gap: Double(slotGap)
        )
        return zip(matching, originsY).map { slot, originY in
            let x = screen.visibleFrame.maxX - slot.contentWidth - rightInset - slot.shadowPadding
            let totalW = slot.contentWidth + slot.shadowPadding * 2
            let totalH = slot.contentHeight + slot.shadowPadding * 2
            return (slot, NSRect(x: x, y: CGFloat(originY), width: totalW, height: totalH))
        }
    }

    private func topCenterFrame(for slot: TopCenterSlot, on screen: NSScreen) -> NSRect {
        let totalW = slot.contentWidth + slot.shadowPadding * 2
        let totalH = slot.contentHeight + slot.shadowPadding * 2
        let x = screen.visibleFrame.midX - totalW * 0.5
        let y = screen.visibleFrame.maxY - slot.contentHeight - topInset - slot.shadowPadding
        return NSRect(x: x, y: y, width: totalW, height: totalH)
    }

    private func applyFrameUpdates(_ updates: [(NSPanel, NSRect)], reduceMotion: Bool) {
        guard !updates.isEmpty else { return }

        if reduceMotion {
            for (panel, frame) in updates {
                panel.setFrame(frame, display: true)
            }
            return
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            for (panel, frame) in updates {
                panel.animator().setFrame(frame, display: true)
            }
        }
    }

    private func fallbackFrame(
        contentWidth: CGFloat,
        contentHeight: CGFloat,
        shadowPadding: CGFloat,
        screen: NSScreen
    ) -> NSRect {
        let x = screen.visibleFrame.maxX - contentWidth - rightInset - shadowPadding
        let y = screen.visibleFrame.maxY - contentHeight - topInset - shadowPadding
        return NSRect(
            x: x,
            y: y,
            width: contentWidth + shadowPadding * 2,
            height: contentHeight + shadowPadding * 2
        )
    }

    private func pruneDeallocatedSlots() {
        topRightSlots.removeAll { $0.panel == nil }
        topCenterSlots.removeAll { $0.panel == nil }
    }

    private func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { $0.displayID == displayID } ?? OverlayPanelFactory.activeScreen()
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (deviceDescription[key] as? NSNumber)?.uint32Value ?? 0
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
