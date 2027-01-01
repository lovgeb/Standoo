import AppKit
import Combine
import StandooCore
import SwiftUI

/// Orchestrates LookAway-grade full-screen passthrough wellness overlays across all displays:
/// - `FullScreenPassthroughWindow` (level 999 / 998 darkening, Space-change re-pinning)
/// - 60 Hz weak-lock `PointerHitTestCoordinator` toggling `ignoresMouseEvents` only over orbs/cards
/// - `MomentPlacementEngine` dual-round autoscale & 24 pt horizontal collision avoidance
/// - `MomentBackdropView` L6 smooth-max radial dimming cutout with multi-orb light morphing
/// - Symmetric multi-Hold docking (`0.45 s` drain stagger) & `ScreenEdgeGlowController`
/// - Exact choreographies: Blink, Posture, Stand-Up, Custom Fold/Hold
/// - VoiceOver live announcements (`AccessibilityAnnouncer`) and `pauseAnimations` awareness.
@MainActor
public final class WellnessOverlayController {
    private struct ActiveEntry: Identifiable {
        let id: String
        let reminder: DueWellnessReminder
        let hold: ReminderHold?
        var isDocked: Bool
        var isHovered: Bool
    }

    private final class OverlayState: ObservableObject {
        @Published var entries: [ActiveEntry] = []
        @Published var placements: [String: MomentPlacementEngine.PlacedItem] = [:]
        @Published var rippleTrigger: Int = 0
        @Published var showBackdrop: Bool = false
        @Published var soundVolume: Double = 0.65
        @Published var playsAudio: Bool = true
        @Published var pauseAnimations: Bool = false
        @Published var isDarkeningActive: Bool = false
        @Published var isKeyboardFocused: Bool = false
    }

    private var overlayWindows: [CGDirectDisplayID: FullScreenPassthroughWindow] = [:]
    private var hitTester = PointerHitTestCoordinator()
    private let placementEngine = MomentPlacementEngine()
    private let spaceObserver = SpaceChangeObserver()
    private let edgeGlowController = ScreenEdgeGlowController()
    private var cancellables: Set<AnyCancellable> = []

    private let state = OverlayState()
    private var lastConfig: WellnessConfig = .default
    private var darkeningRestoreWorkItem: DispatchWorkItem?
    private var cleanupWorkItem: DispatchWorkItem?

    public var onCheckOff: ((String) -> Void)?

    public init() {
        spaceObserver.spaceDidChange
            .sink { [weak self] in
                self?.handleSpaceChange()
            }
            .store(in: &cancellables)
    }

    /// Presents one or more due wellness reminders using MomentPlacement + full-screen passthrough orchestration.
    public func show(
        reminders: [DueWellnessReminder],
        config: WellnessConfig,
        soundVolume: Double = 0.65,
        playsAudio: Bool = true,
        pauseAnimations: Bool = false
    ) {
        let deduplicated = ReminderGathering.deduplicate(reminders)
        guard !deduplicated.isEmpty else { return }

        lastConfig = config
        state.soundVolume = soundVolume
        state.playsAudio = playsAudio
        state.pauseAnimations = pauseAnimations
        cleanupWorkItem?.cancel()

        // Dock any currently active persistent custom reminder before adding new ones.
        for idx in state.entries.indices {
            if state.entries[idx].reminder.staysUntilCheckedOff && !state.entries[idx].isDocked {
                state.entries[idx].isDocked = true
                state.entries[idx].hold?.isMinimized = true
            }
        }

        // Merge incoming reminders idempotently by sourceId.
        for reminder in deduplicated {
            if let existingIdx = state.entries.firstIndex(where: { $0.id == reminder.sourceId }) {
                let existing = state.entries[existingIdx]
                state.entries[existingIdx] = ActiveEntry(
                    id: reminder.sourceId,
                    reminder: reminder,
                    hold: existing.hold,
                    isDocked: false,
                    isHovered: existing.isHovered
                )
            } else {
                let hold: ReminderHold? = reminder.staysUntilCheckedOff
                    ? ReminderHold(
                        id: reminder.sourceId,
                        duration: MomentTimingConstants.customTotalHoldAnchor,
                        onRelease: { [weak self] ticked in
                            if ticked {
                                self?.onCheckOff?(reminder.sourceId)
                            }
                        }
                    )
                    : nil
                state.entries.append(
                    ActiveEntry(
                        id: reminder.sourceId,
                        reminder: reminder,
                        hold: hold,
                        isDocked: false,
                        isHovered: false
                    )
                )
            }
        }

        recomputeSymmetricParkingSlots()
        ensureWindowsAndPresent()
        recomputePlacements()

        if config.rippleScreenOnReminder {
            state.rippleTrigger &+= 1
        }
        state.showBackdrop = true

        let announcement = deduplicated.map { reminder in
            WellnessAnnouncementFormatter.arrivalAnnouncement(
                title: reminder.title,
                message: reminder.message,
                ergonomicCue: reminder.ergonomicCue,
                interactiveHint: reminder.staysUntilCheckedOff
                    ? "Use focus overlay shortcut to check off or press Escape to dismiss."
                    : nil
            )
        }.joined(separator: " ")
        AccessibilityAnnouncer.shared.announce(announcement, priority: .medium)
    }

    @discardableResult
    public func focusIfVisible() -> Bool {
        guard !state.entries.isEmpty else { return false }
        if let firstWindow = overlayWindows.values.first(where: { $0.isVisible }) {
            firstWindow.allowsKeyFocus = true
            firstWindow.ignoresMouseEvents = false
            OverlayFocusCoordinator.shared.activateAndFocus(panel: firstWindow, setInitialFocus: true)
            let details = state.entries.map { entry in
                WellnessAnnouncementFormatter.arrivalAnnouncement(
                    title: entry.reminder.title,
                    message: entry.reminder.message,
                    ergonomicCue: entry.reminder.ergonomicCue
                )
            }.joined(separator: " ")
            AccessibilityAnnouncer.shared.announce("Focused wellness reminder. \(details)", priority: .high)
            return true
        }
        return false
    }

    /// Triggers a display edge glow highlight (e.g., when hovering a monitor tile in Settings).
    public func highlightDisplay(_ screen: NSScreen) {
        edgeGlowController.show(
            on: screen,
            content: ScreenEdgeGlowView(
                cornerRadius: 12,
                lineWidth: 20,
                blurRadius: 22,
                glowOpacity: 0.88,
                isActive: true
            )
        )
    }

    public func hideDisplayHighlight() {
        edgeGlowController.hide()
    }

    /// Lowers overlay level briefly when MomentDarkening takes precedence (`level 998`, restores after `6.0 s`).
    public func beginDarkeningDefer() {
        state.isDarkeningActive = true
        for window in overlayWindows.values {
            window.level = FullScreenPassthroughWindow.darkeningLevel
        }
        darkeningRestoreWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.endDarkeningDefer()
        }
        darkeningRestoreWorkItem = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + MomentTimingConstants.darkeningRestoreSeconds,
            execute: work
        )
    }

    public func endDarkeningDefer() {
        darkeningRestoreWorkItem?.cancel()
        darkeningRestoreWorkItem = nil
        state.isDarkeningActive = false
        for window in overlayWindows.values {
            window.level = FullScreenPassthroughWindow.overlayLevel
        }
    }

    public func hideAll() {
        cleanupWorkItem?.cancel()
        darkeningRestoreWorkItem?.cancel()
        hitTester.detach()
        for entry in state.entries {
            entry.hold?.cancelPending()
        }
        state.entries.removeAll()
        state.placements.removeAll()
        state.showBackdrop = false
        state.isKeyboardFocused = false
        for window in overlayWindows.values {
            window.allowsKeyFocus = false
            OverlayFocusCoordinator.shared.releaseFocus(for: window)
            window.orderOut(nil)
        }
    }

    private func handleSpaceChange() {
        guard !state.entries.isEmpty else { return }
        for screen in NSScreen.screens {
            let id = screenID(for: screen)
            if let window = overlayWindows[id] {
                window.reposition(for: screen)
                window.bringToFrontPreservingLevel()
            }
        }
        recomputePlacements()
    }

    private func ensureWindowsAndPresent() {
        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first
        let validIDs = Set(screens.map { screenID(for: $0) })

        for (id, win) in overlayWindows where !validIDs.contains(id) {
            win.orderOut(nil)
            overlayWindows.removeValue(forKey: id)
        }

        guard let targetScreen = primaryScreen else { return }
        let targetID = screenID(for: targetScreen)
        let window: FullScreenPassthroughWindow
        if let existing = overlayWindows[targetID] {
            window = existing
            window.reposition(for: targetScreen)
        } else {
            let level = state.isDarkeningActive
                ? FullScreenPassthroughWindow.darkeningLevel
                : FullScreenPassthroughWindow.overlayLevel
            window = FullScreenPassthroughWindow(screen: targetScreen, level: level)
            window.onEscape = { [weak self] in
                self?.hideAll()
            }
            window.onKeyStatusChanged = { [weak self, weak window] isKey in
                guard let self else { return }
                self.state.isKeyboardFocused = isKey
                for entry in self.state.entries {
                    entry.hold?.setPointerOver(isKey || entry.isHovered)
                }
                if !isKey, let window {
                    window.allowsKeyFocus = false
                    OverlayFocusCoordinator.shared.releaseFocus(for: window)
                }
            }
            let rootView = WellnessStageHostView(
                state: state,
                onCheckOff: { [weak self] sourceId in
                    self?.completeEntry(sourceId: sourceId, checkOff: true)
                },
                onDismiss: { [weak self] sourceId in
                    self?.completeEntry(sourceId: sourceId, checkOff: false)
                },
                onRegionUpdated: { [weak self] sourceId, frame in
                    self?.hitTester.updateRegion(
                        PointerHitTestCoordinator.InteractiveRegion(
                            sourceId: sourceId,
                            frameInView: frame,
                            hitPadding: 10
                        )
                    )
                }
            )
            let host = NSHostingView(rootView: rootView)
            host.frame = NSRect(origin: .zero, size: targetScreen.frame.size)
            window.contentView = host
            overlayWindows[targetID] = window
        }

        // Preserve screenshot visibility (`sharingType = .readOnly`) for previews and when no active capture is running.
        let isPreviewOnly = state.entries.allSatisfy { $0.id.hasPrefix("preview.") }
        let shouldExcludeFromCapture = !isPreviewOnly
            && lastConfig.muteDuringScreenRecording
            && SoundEngine.shared.isScreenCaptureActive
        window.setExcludedFromScreenCapture(shouldExcludeFromCapture)
        window.bringToFrontPreservingLevel()

        hitTester.attach(window: window) { [weak self] sourceId, isHovered in
            self?.handleHoverChange(sourceId: sourceId, isHovered: isHovered)
        }
    }

    private func handleHoverChange(sourceId: String, isHovered: Bool) {
        guard let idx = state.entries.firstIndex(where: { $0.id == sourceId }) else { return }
        state.entries[idx].isHovered = isHovered
        state.entries[idx].hold?.setPointerOver(isHovered)

        let hasActiveCustom = isHovered && state.entries[idx].reminder.kind == .custom
        for i in state.entries.indices where state.entries[i].reminder.kind == .custom {
            let stepped = hasActiveCustom && state.entries[i].id != sourceId
            state.entries[i].hold?.isSteppedAside = stepped
        }
    }

    private func completeEntry(sourceId: String, checkOff: Bool) {
        if checkOff {
            onCheckOff?(sourceId)
        }
        hitTester.removeRegion(sourceId: sourceId)
        if let idx = state.entries.firstIndex(where: { $0.id == sourceId }) {
            state.entries[idx].hold?.cancelPending()
            state.entries.remove(at: idx)
        }
        recomputeSymmetricParkingSlots()
        recomputePlacements()

        if state.entries.isEmpty {
            state.showBackdrop = false
            state.isKeyboardFocused = false
            cleanupWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.state.entries.isEmpty else { return }
                self.hitTester.detach()
                for window in self.overlayWindows.values {
                    window.allowsKeyFocus = false
                    OverlayFocusCoordinator.shared.releaseFocus(for: window)
                    window.orderOut(nil)
                }
            }
            cleanupWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
        }
    }

    private func recomputeSymmetricParkingSlots() {
        let dockedIndices = state.entries.indices.filter { state.entries[$0].reminder.kind == .custom }
        let count = dockedIndices.count
        for (order, entryIndex) in dockedIndices.enumerated() {
            state.entries[entryIndex].hold?.parkedSlot = MomentOrchestratorHelpers.parkedSlot(
                index: order,
                count: count
            )
        }
    }

    private func recomputePlacements() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let insets = ScreenSafeInsets.detect(for: screen)
        // Guarantee menu bar/notch clearance + at least 16pt top breathing room so chromatic orb rims never clip at y = 0.
        let menuBarInset = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        let topClearance = max(insets.top, menuBarInset) + 16.0
        let safeRect = CGRect(
            x: insets.leading,
            y: topClearance,
            width: max(320, screen.frame.width - insets.leading - insets.trailing),
            height: max(240, screen.frame.height - topClearance - insets.bottom)
        )

        let specs = state.entries.map { entry in
            MomentPlacementEngine.ItemSpec(
                sourceId: entry.id,
                kind: entry.reminder.kind,
                anchor: MomentAnchor(from: entry.reminder.position),
                size: entry.reminder.size
            )
        }
        let result = placementEngine.place(specs: specs, in: safeRect)
        var map: [String: MomentPlacementEngine.PlacedItem] = [:]
        for item in result.items {
            map[item.sourceId] = item
        }
        state.placements = map
    }

    private func screenID(for screen: NSScreen) -> CGDirectDisplayID {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value ?? 0
    }

    // MARK: - SwiftUI Full-Screen Overlay Stage

    private struct WellnessStageHostView: View {
        @ObservedObject var state: OverlayState
        let onCheckOff: (String) -> Void
        let onDismiss: (String) -> Void
        let onRegionUpdated: (String, CGRect) -> Void

        var body: some View {
            GeometryReader { geo in
                let lights = buildLights(in: geo.size)
                ZStack {
                    MomentBackdropView(
                        lights: lights,
                        maxOpacity: 0.42,
                        isVisible: state.showBackdrop && !state.entries.isEmpty,
                        ambientDimOpacity: 0.14
                    )

                    if state.rippleTrigger > 0 {
                        ScreenEdgeGlowView(
                            cornerRadius: 18,
                            lineWidth: 16,
                            blurRadius: 20,
                            glowOpacity: 0.45,
                            isActive: state.showBackdrop
                        )
                    }

                    ForEach(state.entries) { entry in
                        let placed = state.placements[entry.id]
                        let scaleFactor = placed?.scaleFactor ?? MomentScaleTable.builtInScale(for: entry.reminder.size)
                        let defaultTopY = max(140, geo.size.height * 0.18)
                        let rawCenter = placed.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
                            ?? CGPoint(x: geo.size.width * 0.5, y: defaultTopY)
                        // Ensure top chromatic halo and orb rim clear the menu bar gracefully
                        let minTopCenterY = (placed?.frame.height ?? 120) * 0.5 + 88
                        let center = CGPoint(x: rawCenter.x, y: max(minTopCenterY, rawCenter.y))

                        reminderView(for: entry, scale: scaleFactor)
                            .background(
                                GeometryReader { itemGeo in
                                    Color.clear
                                        .onAppear {
                                            onRegionUpdated(entry.id, itemGeo.frame(in: .global))
                                        }
                                        .onChange(of: itemGeo.frame(in: .global)) { _, newFrame in
                                            onRegionUpdated(entry.id, newFrame)
                                        }
                                }
                            )
                            .position(center)
                    }
                }
            }
            .ignoresSafeArea()
        }

        private func buildLights(in size: CGSize) -> [MomentLight] {
            var lights: [MomentLight] = []
            for entry in state.entries {
                guard let placed = state.placements[entry.id] else { continue }
                let capsuleLights = MomentBackdropView.lightsForCapsule(
                    rect: placed.frame,
                    in: size,
                    idPrefix: entry.id,
                    isHeld: entry.hold != nil && !entry.isDocked
                )
                lights.append(contentsOf: capsuleLights)
            }
            return lights
        }

        @ViewBuilder
        private func reminderView(for entry: ActiveEntry, scale: CGFloat) -> some View {
            let visualScale = max(0.65, min(1.25, scale * 1.15))
            let pauseInteraction = entry.isHovered || state.isKeyboardFocused
            let livePlaying = !state.pauseAnimations && !MotionPolicy.shared.shouldReduceMotion
            switch entry.reminder.kind {
            case .blink:
                BlinkChoreographyView(
                    forPreview: false,
                    isPlaying: livePlaying,
                    scale: visualScale,
                    message: entry.reminder.message,
                    isHoveringExternal: pauseInteraction,
                    playsAudio: state.playsAudio,
                    soundVolume: state.soundVolume,
                    onFinished: { onDismiss(entry.id) }
                )
            case .posture:
                PostureChoreographyView(
                    forPreview: false,
                    isPlaying: livePlaying,
                    scale: visualScale,
                    message: entry.reminder.message,
                    isHoveringExternal: pauseInteraction,
                    playsAudio: state.playsAudio,
                    soundVolume: state.soundVolume,
                    onFinished: { onDismiss(entry.id) }
                )
            case .standUp:
                StandUpChoreographyView(
                    forPreview: false,
                    isPlaying: livePlaying,
                    scale: visualScale,
                    message: entry.reminder.message,
                    ergonomicCue: entry.reminder.ergonomicCue,
                    showsCheckOff: entry.reminder.staysUntilCheckedOff,
                    isHoveringExternal: pauseInteraction,
                    playsAudio: state.playsAudio,
                    soundVolume: state.soundVolume,
                    onCheckOff: { onCheckOff(entry.id) },
                    onFinished: { onDismiss(entry.id) }
                )
            case .custom:
                CustomReminderFoldView(
                    title: entry.reminder.title,
                    message: entry.reminder.message,
                    symbolName: entry.reminder.symbolName,
                    staysUntilCheckedOff: entry.reminder.staysUntilCheckedOff,
                    forPreview: false,
                    isPlaying: livePlaying,
                    scale: max(0.7, min(1.1, scale)),
                    parkedSlot: entry.hold?.parkedSlot ?? entry.reminder.parkedSlot,
                    isSteppedAside: entry.hold?.isSteppedAside ?? entry.reminder.isSteppedAside,
                    isHoveringExternal: pauseInteraction,
                    playsAudio: state.playsAudio,
                    soundVolume: state.soundVolume,
                    hold: entry.hold,
                    onCheckOff: { onCheckOff(entry.id) },
                    onDismiss: { onDismiss(entry.id) }
                )
            }
        }
    }
}
