import AppKit
import Combine
import Observation
import StandooCore
import SwiftUI

/// Orchestrates LookAway-grade full-screen passthrough wellness overlays on the active display:
/// - Single active-display `FullScreenPassthroughWindow` (level 999, Space & display-change tracking)
/// - Event-driven weak-lock `PointerHitTestCoordinator` toggling `ignoresMouseEvents` only over tight orb/card bounds
/// - `MomentPlacementEngine` dual-round autoscale & 24 pt horizontal collision avoidance
/// - `MomentBackdropView` L6 smooth-max radial dimming cutout & `ScreenEdgeGlowView` ripple (auto-clearing when docked)
/// - Centralized auto-dismiss, hover-pause, Escape dismissal, and two-phase check-off teardown
/// - Exact choreographies: Blink, Posture, Stand-Up, Custom Fold/Hold
/// - VoiceOver live announcements (`AccessibilityAnnouncer`) and `MotionPolicy` reduced-motion awareness.
@MainActor
public final class WellnessOverlayController {
    fileprivate struct ActiveEntry: Identifiable {
        let id: String
        let presentationID = UUID()
        let reminder: DueWellnessReminder
        let hold: ReminderHold?
        let playsAudio: Bool
        var lifecycle: WellnessEntryLifecycleState
        var exitRequested: Bool
        var timerScheduledAt: Date?
    }

    @Observable
    fileprivate final class OverlayState {
        var entries: [ActiveEntry] = []
        var placements: [String: MomentPlacementEngine.PlacedItem] = [:]
        var rippleTrigger: Int = 0
        var isRippleEnabled: Bool = false
        var soundVolume: Double = 0.65
        var playsAudio: Bool = true
        var pauseAnimations: Bool = false
        var isKeyboardFocused: Bool = false

        var presentationSnapshots: [WellnessOverlayPresentationPolicy.EntrySnapshot] {
            entries.map {
                WellnessOverlayPresentationPolicy.EntrySnapshot(
                    isDocked: $0.lifecycle.isDocked,
                    isExiting: $0.lifecycle.isExiting
                )
            }
        }

        var shouldShowBackdrop: Bool {
            WellnessOverlayPresentationPolicy.shouldShowBackdrop(entries: presentationSnapshots)
        }

        var shouldShowRipple: Bool {
            WellnessOverlayPresentationPolicy.shouldShowEdgeGlow(
                rippleEnabled: isRippleEnabled,
                entries: presentationSnapshots
            )
        }
    }

    private var overlayWindow: FullScreenPassthroughWindow?
    private var activeDisplayID: CGDirectDisplayID?
    private var hitTester = PointerHitTestCoordinator()
    private let placementEngine = MomentPlacementEngine()
    private let spaceObserver = SpaceChangeObserver()
    private var cancellables: Set<AnyCancellable> = []

    private let state = OverlayState()
    private var lastConfig: WellnessConfig = .default
    private var cachedInteractiveBounds: [String: CGRect] = [:]
    private var autoDismissWorkItems: [String: DispatchWorkItem] = [:]
    private var exitFallbackWorkItems: [String: DispatchWorkItem] = [:]
    private var cleanupWorkItem: DispatchWorkItem?
    private nonisolated(unsafe) var escapeKeyMonitor: Any?

    public var onCheckOff: ((String) -> Void)?

    public init() {
        spaceObserver.spaceDidChange
            .sink { [weak self] in
                self?.handleSpaceChange()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.handleScreenParametersChange()
            }
            .store(in: &cancellables)
    }

    deinit {
        if let escapeKeyMonitor {
            NSEvent.removeMonitor(escapeKeyMonitor)
        }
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
        cleanupWorkItem = nil

        // Dock any currently active persistent custom reminder before adding new ones.
        for idx in state.entries.indices {
            if state.entries[idx].reminder.staysUntilCheckedOff && !state.entries[idx].lifecycle.isDocked {
                state.entries[idx].lifecycle.setDocked(true)
                state.entries[idx].hold?.isMinimized = true
            }
        }

        let systemReduceMotion = MotionPolicy.shared.systemReduceMotion
        let audioSourceID = WellnessAudioBatchPolicy.selectAudioSourceID(
            for: deduplicated,
            playsAudio: playsAudio
        )

        // Merge incoming reminders idempotently by sourceId.
        for reminder in deduplicated {
            let plan = WellnessDismissalPolicy.plan(
                staysUntilCheckedOff: reminder.staysUntilCheckedOff,
                config: config,
                systemReduceMotion: systemReduceMotion,
                pauseAnimations: pauseAnimations
            )
            var lifecycle = WellnessEntryLifecycleState(
                staysUntilCheckedOff: reminder.staysUntilCheckedOff,
                plan: plan
            )
            if state.isKeyboardFocused {
                _ = lifecycle.handleKeyboardFocusChanged(true)
            }
            let entryPlaysAudio = reminder.sourceId == audioSourceID
            cancelTimers(for: reminder.sourceId)

            if let existingIdx = state.entries.firstIndex(where: { $0.id == reminder.sourceId }) {
                let existing = state.entries[existingIdx]
                existing.hold?.isMinimized = false
                existing.hold?.setPointerOver(lifecycle.isInteractionPaused)
                state.entries[existingIdx] = ActiveEntry(
                    id: reminder.sourceId,
                    reminder: reminder,
                    hold: existing.hold,
                    playsAudio: entryPlaysAudio,
                    lifecycle: lifecycle,
                    exitRequested: false,
                    timerScheduledAt: nil
                )
            } else {
                let hold: ReminderHold? =
                    reminder.staysUntilCheckedOff
                    ? ReminderHold(
                        id: reminder.sourceId,
                        duration: MomentTimingConstants.customTotalHoldAnchor
                    )
                    : nil
                hold?.setPointerOver(lifecycle.isInteractionPaused)
                state.entries.append(
                    ActiveEntry(
                        id: reminder.sourceId,
                        reminder: reminder,
                        hold: hold,
                        playsAudio: entryPlaysAudio,
                        lifecycle: lifecycle,
                        exitRequested: false,
                        timerScheduledAt: nil
                    )
                )
            }

            if plan.shouldAutoDismiss && !lifecycle.isInteractionPaused {
                scheduleAutoDismiss(for: reminder.sourceId, after: plan.displayDurationSeconds)
            }
        }

        state.isRippleEnabled = config.rippleScreenOnReminder
        if config.rippleScreenOnReminder {
            state.rippleTrigger &+= 1
        } else {
            state.rippleTrigger = 0
        }

        recomputeSymmetricParkingSlots()
        guard let targetScreen = ensureWindowAndPresent() else { return }
        recomputePlacements(for: targetScreen)
        installEscapeKeyMonitorIfNeeded()

        let announcement = deduplicated.map { reminder in
            WellnessAnnouncementFormatter.arrivalAnnouncement(
                title: reminder.title,
                message: reminder.message,
                ergonomicCue: reminder.ergonomicCue,
                interactiveHint: reminder.staysUntilCheckedOff
                    ? WellnessAnnouncementFormatter.persistentReminderInteractiveHint
                    : nil
            )
        }.joined(separator: " ")
        AccessibilityAnnouncer.shared.announce(announcement, priority: .medium)
    }

    @discardableResult
    public func focusIfVisible() -> Bool {
        guard !state.entries.isEmpty, let window = overlayWindow, window.isVisible else { return false }
        window.allowsKeyFocus = true
        window.ignoresMouseEvents = false
        OverlayFocusCoordinator.shared.activateAndFocus(panel: window, setInitialFocus: true)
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

    public func hideAll() {
        cleanupWorkItem?.cancel()
        cleanupWorkItem = nil
        for work in autoDismissWorkItems.values {
            work.cancel()
        }
        autoDismissWorkItems.removeAll()
        for work in exitFallbackWorkItems.values {
            work.cancel()
        }
        exitFallbackWorkItems.removeAll()
        removeEscapeKeyMonitor()
        cachedInteractiveBounds.removeAll()
        hitTester.detach()
        for entry in state.entries {
            entry.hold?.cancelPending()
        }
        state.entries.removeAll()
        state.placements.removeAll()
        state.isRippleEnabled = false
        state.rippleTrigger = 0
        state.isKeyboardFocused = false
        if let window = overlayWindow {
            window.allowsKeyFocus = false
            OverlayFocusCoordinator.shared.releaseFocus(for: window)
            window.orderOut(nil)
        }
    }

    private func handleSpaceChange() {
        guard !state.entries.isEmpty else { return }
        guard let targetScreen = resolveTargetScreen() else {
            hideAll()
            return
        }
        if let window = overlayWindow {
            let targetID = screenID(for: targetScreen)
            if activeDisplayID != targetID {
                hitTester.detach(clearRegions: false)
                activeDisplayID = targetID
            }
            window.reposition(for: targetScreen)
            window.contentView?.frame = NSRect(origin: .zero, size: targetScreen.frame.size)
            window.bringToFrontPreservingLevel()
            hitTester.attach(window: window) { [weak self] sourceId, isHovered in
                self?.handleHoverChange(sourceId: sourceId, isHovered: isHovered)
            }
            replayCachedHitTestRegions()
        }
        recomputePlacements(for: targetScreen)
    }

    private func handleScreenParametersChange() {
        guard !state.entries.isEmpty else {
            if let window = overlayWindow, NSScreen.screens.isEmpty {
                window.orderOut(nil)
            }
            return
        }
        guard let targetScreen = resolveTargetScreen() else {
            hideAll()
            return
        }
        if let window = overlayWindow {
            let targetID = screenID(for: targetScreen)
            let displayChanged = activeDisplayID != targetID
            if displayChanged {
                hitTester.detach(clearRegions: false)
                activeDisplayID = targetID
            }
            window.reposition(for: targetScreen)
            window.contentView?.frame = NSRect(origin: .zero, size: targetScreen.frame.size)
            window.bringToFrontPreservingLevel()
            if displayChanged {
                hitTester.attach(window: window) { [weak self] sourceId, isHovered in
                    self?.handleHoverChange(sourceId: sourceId, isHovered: isHovered)
                }
                replayCachedHitTestRegions()
            } else {
                hitTester.evaluateNow()
            }
        }
        recomputePlacements(for: targetScreen)
    }

    private func resolveTargetScreen() -> NSScreen? {
        if let active = OverlayPanelFactory.activeScreen() {
            return active
        }
        if let activeID = activeDisplayID, let matched = NSScreen.screens.first(where: { screenID(for: $0) == activeID }) {
            return matched
        }
        return NSScreen.screens.first
    }

    @discardableResult
    private func ensureWindowAndPresent() -> NSScreen? {
        guard let targetScreen = OverlayPanelFactory.activeScreen() else {
            hideAll()
            return nil
        }
        let targetID = screenID(for: targetScreen)
        let window: FullScreenPassthroughWindow

        if let existing = overlayWindow {
            window = existing
            if activeDisplayID != targetID {
                hitTester.detach(clearRegions: false)
                activeDisplayID = targetID
            }
            window.reposition(for: targetScreen)
            window.contentView?.frame = NSRect(origin: .zero, size: targetScreen.frame.size)
        } else {
            window = FullScreenPassthroughWindow(screen: targetScreen, level: FullScreenPassthroughWindow.overlayLevel)
            window.onEscape = { [weak self] in
                self?.handleEscapeKey()
            }
            window.onKeyStatusChanged = { [weak self, weak window] isKey in
                self?.handleKeyStatusChanged(isKey, window: window)
            }
            let rootView = WellnessStageHostView(
                state: state,
                onCheckOff: { [weak self] sourceId in
                    self?.acknowledgeCheckOff(sourceId: sourceId)
                },
                onDismiss: { [weak self] sourceId in
                    self?.removeEntry(sourceId: sourceId)
                },
                onDockedChanged: { [weak self] sourceId, isDocked in
                    self?.handleDockedChange(sourceId: sourceId, isDocked: isDocked)
                },
                onEscape: { [weak self] in
                    self?.handleEscapeKey()
                },
                onRegionsUpdated: { [weak self] boundsMap in
                    self?.updateHitTestRegions(boundsMap)
                }
            )
            let host = NSHostingView(rootView: rootView)
            host.frame = NSRect(origin: .zero, size: targetScreen.frame.size)
            window.contentView = host
            overlayWindow = window
            activeDisplayID = targetID
        }

        // Preserve screenshot visibility (`sharingType = .readOnly`) for previews and when no active capture is running.
        let isPreviewOnly = state.entries.allSatisfy { $0.id.hasPrefix("preview.") }
        let shouldExcludeFromCapture =
            !isPreviewOnly
            && lastConfig.muteDuringScreenRecording
            && SoundEngine.shared.isScreenCaptureActive
        window.setExcludedFromScreenCapture(shouldExcludeFromCapture)
        window.bringToFrontPreservingLevel()

        hitTester.attach(window: window) { [weak self] sourceId, isHovered in
            self?.handleHoverChange(sourceId: sourceId, isHovered: isHovered)
        }
        replayCachedHitTestRegions()
        return targetScreen
    }

    private func updateHitTestRegions(_ boundsMap: [String: CGRect]) {
        let activeIDs = Set(state.entries.map(\.id))
        cachedInteractiveBounds = cachedInteractiveBounds.filter { activeIDs.contains($0.key) }
        for (sourceId, frame) in boundsMap where activeIDs.contains(sourceId) {
            cachedInteractiveBounds[sourceId] = frame
            hitTester.updateRegion(
                PointerHitTestCoordinator.InteractiveRegion(
                    sourceId: sourceId,
                    frameInView: frame,
                    hitPadding: 4
                )
            )
        }
    }

    private func replayCachedHitTestRegions() {
        let activeIDs = Set(state.entries.map(\.id))
        cachedInteractiveBounds = cachedInteractiveBounds.filter { activeIDs.contains($0.key) }
        for (sourceId, frame) in cachedInteractiveBounds {
            hitTester.updateRegion(
                PointerHitTestCoordinator.InteractiveRegion(
                    sourceId: sourceId,
                    frameInView: frame,
                    hitPadding: 4
                )
            )
        }
        hitTester.evaluateNow()
    }

    private func applyLifecycleAction(_ action: WellnessDismissalAction, for sourceId: String) {
        switch action {
        case .pauseTimer:
            autoDismissWorkItems[sourceId]?.cancel()
            autoDismissWorkItems.removeValue(forKey: sourceId)
            if let idx = state.entries.firstIndex(where: { $0.id == sourceId }) {
                state.entries[idx].timerScheduledAt = nil
            }
        case .resumeTimer(let remaining):
            scheduleAutoDismiss(for: sourceId, after: remaining)
        case .triggerExit:
            requestExit(sourceId: sourceId)
        case .none, .acknowledgeCheckOffOnce:
            break
        }
    }

    private func handleKeyStatusChanged(_ isKey: Bool, window: FullScreenPassthroughWindow?) {
        state.isKeyboardFocused = isKey
        let now = Date()
        for idx in state.entries.indices {
            let sourceId = state.entries[idx].id
            let elapsed = state.entries[idx].timerScheduledAt.map { now.timeIntervalSince($0) } ?? 0
            let action = state.entries[idx].lifecycle.handleKeyboardFocusChanged(
                isKey,
                elapsedSinceSchedule: elapsed
            )
            state.entries[idx].hold?.setPointerOver(state.entries[idx].lifecycle.isInteractionPaused)
            applyLifecycleAction(action, for: sourceId)
        }
        if !isKey, let window {
            window.allowsKeyFocus = false
            OverlayFocusCoordinator.shared.releaseFocus(for: window)
            hitTester.evaluateNow(isKeyWindowOverride: false)
        }
    }

    private func handleHoverChange(sourceId: String, isHovered: Bool) {
        guard let idx = state.entries.firstIndex(where: { $0.id == sourceId }) else { return }
        let elapsed = state.entries[idx].timerScheduledAt.map { Date().timeIntervalSince($0) } ?? 0
        let action = state.entries[idx].lifecycle.handleHoverChanged(isHovered, elapsedSinceSchedule: elapsed)
        state.entries[idx].hold?.setPointerOver(state.entries[idx].lifecycle.isInteractionPaused)
        applyLifecycleAction(action, for: sourceId)

        let hasActiveCustom = isHovered && state.entries[idx].reminder.kind == .custom
        for i in state.entries.indices where state.entries[i].reminder.kind == .custom {
            let stepped = hasActiveCustom && state.entries[i].id != sourceId
            state.entries[i].hold?.isSteppedAside = stepped
        }
    }

    private func handleDockedChange(sourceId: String, isDocked: Bool) {
        guard let idx = state.entries.firstIndex(where: { $0.id == sourceId }) else { return }
        state.entries[idx].lifecycle.setDocked(isDocked)
        state.entries[idx].hold?.isMinimized = isDocked
        recomputeSymmetricParkingSlots()
    }

    private func scheduleAutoDismiss(for sourceId: String, after delay: TimeInterval) {
        autoDismissWorkItems[sourceId]?.cancel()
        if let idx = state.entries.firstIndex(where: { $0.id == sourceId }) {
            state.entries[idx].timerScheduledAt = Date()
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.autoDismissWorkItems.removeValue(forKey: sourceId)
            guard let idx = self.state.entries.firstIndex(where: { $0.id == sourceId }) else { return }
            self.state.entries[idx].timerScheduledAt = nil
            let action = self.state.entries[idx].lifecycle.handleAutoDismissTimerFired()
            if action == .triggerExit {
                self.requestExit(sourceId: sourceId)
            }
        }
        autoDismissWorkItems[sourceId] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, delay), execute: work)
    }

    private func requestExit(sourceId: String) {
        guard let idx = state.entries.firstIndex(where: { $0.id == sourceId }) else { return }
        autoDismissWorkItems[sourceId]?.cancel()
        autoDismissWorkItems.removeValue(forKey: sourceId)
        state.entries[idx].timerScheduledAt = nil
        _ = state.entries[idx].lifecycle.handleManualDismiss()
        state.entries[idx].exitRequested = true

        // Safety fallback in case the view is already unmounted or misses its exit callback.
        exitFallbackWorkItems[sourceId]?.cancel()
        let fallback = DispatchWorkItem { [weak self] in
            self?.removeEntry(sourceId: sourceId)
        }
        exitFallbackWorkItems[sourceId] = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: fallback)
    }

    private func handleEscapeKey() {
        dismissNonPersistentEntries()
        let onlyPersistentOrExiting = state.entries.allSatisfy {
            $0.reminder.staysUntilCheckedOff || $0.lifecycle.isExiting
        }
        guard onlyPersistentOrExiting, let window = overlayWindow else { return }
        if window.isKeyWindow || window.allowsKeyFocus || state.isKeyboardFocused {
            handleKeyStatusChanged(false, window: window)
        }
    }

    private func dismissNonPersistentEntries() {
        let dismissibleIDs = state.entries
            .filter { !$0.reminder.staysUntilCheckedOff && !$0.lifecycle.isExiting }
            .map(\.id)
        for sourceId in dismissibleIDs {
            requestExit(sourceId: sourceId)
        }
    }

    /// Phase 1 of check-off: notifies `AppCoordinator` once while keeping the view mounted for its celebration + exit.
    private func acknowledgeCheckOff(sourceId: String) {
        guard let idx = state.entries.firstIndex(where: { $0.id == sourceId }) else { return }
        let action = state.entries[idx].lifecycle.handleCheckOff()
        guard action == .acknowledgeCheckOffOnce else { return }
        autoDismissWorkItems[sourceId]?.cancel()
        autoDismissWorkItems.removeValue(forKey: sourceId)
        state.entries[idx].timerScheduledAt = nil
        onCheckOff?(sourceId)
    }

    /// Phase 2 (and standard dismissal): unmounts the entry after its exit animation finishes.
    private func removeEntry(sourceId: String) {
        cancelTimers(for: sourceId)
        cachedInteractiveBounds.removeValue(forKey: sourceId)
        hitTester.removeRegion(sourceId: sourceId)
        if let idx = state.entries.firstIndex(where: { $0.id == sourceId }) {
            state.entries[idx].hold?.cancelPending()
            state.entries.remove(at: idx)
        }
        recomputeSymmetricParkingSlots()
        if let screen = resolveTargetScreen() {
            recomputePlacements(for: screen)
        }

        if state.entries.isEmpty {
            removeEscapeKeyMonitor()
            state.isKeyboardFocused = false
            cleanupWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.state.entries.isEmpty else { return }
                self.cachedInteractiveBounds.removeAll()
                self.hitTester.detach()
                if let window = self.overlayWindow {
                    window.allowsKeyFocus = false
                    OverlayFocusCoordinator.shared.releaseFocus(for: window)
                    window.orderOut(nil)
                }
            }
            cleanupWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
        }
    }

    private func cancelTimers(for sourceId: String) {
        autoDismissWorkItems[sourceId]?.cancel()
        autoDismissWorkItems.removeValue(forKey: sourceId)
        exitFallbackWorkItems[sourceId]?.cancel()
        exitFallbackWorkItems.removeValue(forKey: sourceId)
    }

    private func installEscapeKeyMonitorIfNeeded() {
        guard escapeKeyMonitor == nil else { return }
        escapeKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53 else { return event }
            guard let window = self.overlayWindow, window.isVisible, !self.state.entries.isEmpty else {
                return event
            }
            if let keyWindow = NSApp.keyWindow, keyWindow !== window {
                return event
            }
            self.handleEscapeKey()
            return nil
        }
    }

    private func removeEscapeKeyMonitor() {
        if let monitor = escapeKeyMonitor {
            NSEvent.removeMonitor(monitor)
            escapeKeyMonitor = nil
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

    private func recomputePlacements(for screen: NSScreen) {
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
        let state: OverlayState
        let onCheckOff: (String) -> Void
        let onDismiss: (String) -> Void
        let onDockedChanged: (String, Bool) -> Void
        let onEscape: () -> Void
        let onRegionsUpdated: ([String: CGRect]) -> Void

        var body: some View {
            GeometryReader { geo in
                let lights = buildLights(in: geo.size)
                ZStack {
                    MomentBackdropView(
                        lights: lights,
                        maxOpacity: 0.42,
                        isVisible: state.shouldShowBackdrop,
                        ambientDimOpacity: 0.14
                    )

                    if state.isRippleEnabled && state.rippleTrigger > 0 {
                        ScreenEdgeGlowView(
                            cornerRadius: 18,
                            lineWidth: 16,
                            blurRadius: 20,
                            glowOpacity: 0.45,
                            isActive: state.shouldShowRipple
                        )
                    }

                    ForEach(state.entries) { entry in
                        let placed = state.placements[entry.id]
                        let scaleFactor = placed?.scaleFactor ?? MomentScaleTable.builtInScale(for: entry.reminder.size)
                        let defaultTopY = max(140, geo.size.height * 0.18)
                        let rawCenter =
                            placed.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
                            ?? CGPoint(x: geo.size.width * 0.5, y: defaultTopY)
                        // Ensure top chromatic halo and orb rim clear the menu bar gracefully
                        let minTopCenterY = (placed?.frame.height ?? 120) * 0.5 + 88
                        let customScale = max(0.7, min(1.1, scaleFactor))
                        let parkedOffsetX: CGFloat =
                            (entry.reminder.kind == .custom && entry.lifecycle.isDocked)
                            ? CGFloat(
                                WellnessOverlayPresentationPolicy.dockedHorizontalOffset(
                                    parkedSlot: entry.hold?.parkedSlot ?? entry.reminder.parkedSlot,
                                    scale: Double(customScale)
                                )
                            )
                            : 0
                        let center = CGPoint(
                            x: rawCenter.x + parkedOffsetX,
                            y: max(minTopCenterY, rawCenter.y)
                        )

                        reminderView(for: entry, scale: scaleFactor)
                            .id("\(entry.id)-\(entry.presentationID)")
                            .position(center)
                    }
                }
                .coordinateSpace(name: wellnessStageCoordinateSpaceName)
                .onPreferenceChange(WellnessInteractiveBoundsKey.self) { boundsMap in
                    onRegionsUpdated(boundsMap)
                }
            }
            .ignoresSafeArea()
            .onExitCommand(perform: onEscape)
        }

        private func buildLights(in size: CGSize) -> [MomentLight] {
            var lights: [MomentLight] = []
            for entry in state.entries where !entry.lifecycle.isDocked && !entry.lifecycle.isExiting {
                guard let placed = state.placements[entry.id] else { continue }
                let capsuleLights = MomentBackdropView.lightsForCapsule(
                    rect: placed.frame,
                    in: size,
                    idPrefix: entry.id,
                    isHeld: entry.hold != nil && !entry.lifecycle.isDocked
                )
                lights.append(contentsOf: capsuleLights)
            }
            return lights
        }

        @ViewBuilder
        private func reminderView(for entry: ActiveEntry, scale: CGFloat) -> some View {
            let visualScale = max(0.65, min(1.25, scale * 1.15))
            let entryPlaysAudio = state.playsAudio && entry.playsAudio && entry.reminder.sound != .none
            let pauseInteraction = entry.lifecycle.isInteractionPaused || state.isKeyboardFocused
            let baseConfig = WellnessChoreographyConfiguration(
                forPreview: false,
                isPlaying: true,
                pauseAnimations: state.pauseAnimations,
                scale: visualScale,
                isHoveringExternal: pauseInteraction,
                sound: entry.reminder.sound,
                playsAudio: entryPlaysAudio,
                soundVolume: state.soundVolume,
                interactiveBoundsID: entry.id,
                managesAutoDismissExternally: true,
                exitRequested: entry.exitRequested
            )
            switch entry.reminder.kind {
            case .blink:
                BlinkChoreographyView(
                    config: baseConfig,
                    message: entry.reminder.message,
                    onFinished: { onDismiss(entry.id) }
                )
            case .posture:
                PostureChoreographyView(
                    config: baseConfig,
                    message: entry.reminder.message,
                    onFinished: { onDismiss(entry.id) }
                )
            case .standUp:
                StandUpChoreographyView(
                    config: baseConfig,
                    message: entry.reminder.message,
                    ergonomicCue: entry.reminder.ergonomicCue,
                    showsCheckOff: entry.reminder.staysUntilCheckedOff,
                    onCheckOff: { onCheckOff(entry.id) },
                    onFinished: { onDismiss(entry.id) }
                )
            case .custom:
                CustomReminderFoldView(
                    config: baseConfig.withScale(max(0.7, min(1.1, scale))),
                    title: entry.reminder.title,
                    message: entry.reminder.message,
                    symbolName: entry.reminder.symbolName,
                    staysUntilCheckedOff: entry.reminder.staysUntilCheckedOff,
                    parkedSlot: entry.hold?.parkedSlot ?? entry.reminder.parkedSlot,
                    isSteppedAside: entry.hold?.isSteppedAside ?? entry.reminder.isSteppedAside,
                    hold: entry.hold,
                    isExternallyDocked: entry.lifecycle.isDocked,
                    onDockedChanged: { isDocked in
                        onDockedChanged(entry.id, isDocked)
                    },
                    onCheckOff: { onCheckOff(entry.id) },
                    onDismiss: { onDismiss(entry.id) }
                )
            }
        }
    }
}
