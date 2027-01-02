import AppKit
import CoreGraphics
import Observation
import QuartzCore
import ScreenCaptureKit
import StandooCore
import SwiftUI

/// Reactive per-display view model bound once to each BreakOverlayView so 1-second timer ticks
/// mutate isolated countdown/control fields in place without re-evaluating static backdrops or curtains.
@MainActor
@Observable
final class BreakOverlayModel {
    // Static session metadata (only changes when a new break session starts).
    var sessionID: UUID
    var kind: BreakKind
    var title: String
    var subtitle: String
    var totalDuration: Int
    var isCustom: Bool
    var isPreview: Bool
    var isTriggeredByURL: Bool

    // 1 Hz dynamic tick fields (observed only by extracted countdown/control leaf views).
    var remainingSeconds: Int
    var progress: Double
    var canSkip: Bool
    var skipUnlockRemaining: Int
    var canEndEarly: Bool

    // Presentation, settings, and backdrop state.
    var settings: AppSettings
    var isSplitOpen: Bool
    var isRevealed: Bool
    var canPostpone: Bool
    var capturedDesktopImage: NSImage?
    var wallpaperImage: NSImage?
    var customBackdropImage: NSImage?
    var escapeConfirmArmed: Bool = false
    var lockFeedbackPulseCount: Int = 0
    var isPrimaryScreen: Bool

    init(
        session: ActiveBreakSession,
        settings: AppSettings,
        isPrimaryScreen: Bool,
        capturedDesktopImage: NSImage?,
        wallpaperImage: NSImage?,
        customBackdropImage: NSImage?,
        isSplitOpen: Bool,
        isRevealed: Bool,
        canPostpone: Bool
    ) {
        self.sessionID = session.id
        self.kind = session.kind
        self.title = session.title
        self.subtitle = session.subtitle
        self.totalDuration = session.totalDuration
        self.isCustom = session.isCustom
        self.isPreview = session.isPreview
        self.isTriggeredByURL = session.isTriggeredByURL

        self.remainingSeconds = session.remainingSeconds
        self.progress = session.progress
        self.canSkip = session.canSkip
        self.skipUnlockRemaining = session.skipUnlockRemaining
        self.canEndEarly = session.canEndEarly

        self.settings = settings
        self.isPrimaryScreen = isPrimaryScreen
        self.capturedDesktopImage = capturedDesktopImage
        self.wallpaperImage = wallpaperImage
        self.customBackdropImage = customBackdropImage
        self.isSplitOpen = isSplitOpen
        self.isRevealed = isRevealed
        self.canPostpone = canPostpone
    }

    func sync(
        session: ActiveBreakSession,
        settings: AppSettings,
        canPostpone: Bool,
        isPrimaryScreen: Bool,
        isSplitOpen: Bool,
        isRevealed: Bool
    ) {
        if self.sessionID != session.id { self.sessionID = session.id }
        if self.kind != session.kind { self.kind = session.kind }
        if self.title != session.title { self.title = session.title }
        if self.subtitle != session.subtitle { self.subtitle = session.subtitle }
        if self.totalDuration != session.totalDuration { self.totalDuration = session.totalDuration }
        if self.isCustom != session.isCustom { self.isCustom = session.isCustom }
        if self.isPreview != session.isPreview { self.isPreview = session.isPreview }
        if self.isTriggeredByURL != session.isTriggeredByURL { self.isTriggeredByURL = session.isTriggeredByURL }

        if self.remainingSeconds != session.remainingSeconds { self.remainingSeconds = session.remainingSeconds }
        let nextProgress = session.progress
        if self.progress != nextProgress { self.progress = nextProgress }
        if self.canSkip != session.canSkip { self.canSkip = session.canSkip }
        if self.skipUnlockRemaining != session.skipUnlockRemaining { self.skipUnlockRemaining = session.skipUnlockRemaining }
        if self.canEndEarly != session.canEndEarly { self.canEndEarly = session.canEndEarly }

        if self.settings != settings { self.settings = settings }
        if self.canPostpone != canPostpone { self.canPostpone = canPostpone }
        if self.isPrimaryScreen != isPrimaryScreen { self.isPrimaryScreen = isPrimaryScreen }
        if self.isSplitOpen != isSplitOpen { self.isSplitOpen = isSplitOpen }
        if self.isRevealed != isRevealed { self.isRevealed = isRevealed }
    }

    func syncBackdrops(
        capturedDesktopImage: NSImage?,
        wallpaperImage: NSImage?,
        customBackdropImage: NSImage?
    ) {
        if let captured = capturedDesktopImage, self.capturedDesktopImage !== captured {
            self.capturedDesktopImage = captured
        }
        if let wp = wallpaperImage, self.wallpaperImage !== wp {
            self.wallpaperImage = wp
        }
        if let custom = customBackdropImage, self.customBackdropImage !== custom {
            self.customBackdropImage = custom
        }
    }
}

@MainActor
public final class MultiDisplayOverlayController {
    private struct OverlayDisplayEntry {
        let panel: AccessibleOverlayPanel
        let host: NSHostingView<BreakOverlayView>
        let model: BreakOverlayModel
        let displayID: CGDirectDisplayID
    }

    private struct CapturedDisplayResult: Sendable {
        let displayID: CGDirectDisplayID
        let cgImage: CGImage
        let logicalSize: CGSize
    }

    private struct BackdropLoadRequest: Sendable {
        let displayID: CGDirectDisplayID
        let url: URL
        let maxPixelSize: Int
        let logicalSize: CGSize
    }

    private var entriesByDisplayID: [CGDirectDisplayID: OverlayDisplayEntry] = [:]
    private var closingPanels: [AccessibleOverlayPanel] = []
    private var capturedImages: [CGDirectDisplayID: NSImage] = [:]
    private var cachedWallpapers: [CGDirectDisplayID: NSImage] = [:]
    private var cachedWallpaperSignatures: [CGDirectDisplayID: String] = [:]
    private var cachedCustomBackdrop: NSImage?
    private var cachedCustomBackdropKey: String?
    private var primaryDisplayID: CGDirectDisplayID = 0
    private var currentSession: ActiveBreakSession?
    private var currentSettings: AppSettings = .default
    private var currentCanPostpone: Bool = true
    private var isSplitOpen: Bool = false
    private var isRevealed: Bool = false
    private var presentationGeneration: UInt64 = 0
    private var presentationTask: Task<Void, Never>?
    private var inFlightPresentationSessionID: UUID?
    private var backdropLoadTask: Task<Void, Never>?
    private var escapeConfirmWorkItem: DispatchWorkItem?
    private var localKeyMonitor: Any?
    nonisolated(unsafe) private var screenChangeObserver: NSObjectProtocol?

    public var onSkip: (() -> Void)?
    public var onEndEarly: (() -> Void)?
    public var onPostponeFive: (() -> Void)?
    public var onLockScreen: (() -> Void)?

    public init() {}

    deinit {
        if let obs = screenChangeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    public func show(session: ActiveBreakSession, settings: AppSettings, canPostpone: Bool) {
        // Immediately clean up any panels still fading out from a previous break.
        if !closingPanels.isEmpty {
            for panel in closingPanels {
                OverlayFocusCoordinator.shared.releaseFocus(for: panel)
                panel.orderOut(nil)
            }
            closingPanels.removeAll()
        }

        if !entriesByDisplayID.isEmpty, currentSession?.id == session.id {
            isRevealed = true
            isSplitOpen = (settings.breakScreenStyle == .splitScreen)
            update(session: session, settings: settings, canPostpone: canPostpone)
            return
        }

        if inFlightPresentationSessionID == session.id, presentationTask != nil {
            currentSession = session
            currentSettings = settings
            currentCanPostpone = canPostpone
            return
        }

        let generation = advancePresentationGenerationAndResetTasks()

        currentSession = session
        currentSettings = settings
        currentCanPostpone = canPostpone
        isSplitOpen = false
        isRevealed = false

        let screenCaptureAvailable = CGPreflightScreenCaptureAccess()
        let preloadRequirements = BackdropPreloadPolicy.requirements(
            for: settings,
            screenCaptureAvailable: screenCaptureAvailable
        )
        // Kick off asynchronous off-MainActor wallpaper & custom image downscaling only when required by the active style.
        let pendingBackdropTask = preloadBackdropsAsync(
            settings: settings,
            generation: generation,
            requirements: preloadRequirements
        )

        if settings.breakScreenStyle == .splitScreen && screenCaptureAvailable {
            let scaleFactors = currentDisplayScaleFactors()
            let prewarmTargets = currentSplitTextureTargets()
            let texturePreset = settings.splitTexture
            inFlightPresentationSessionID = session.id
            presentationTask = Task { @MainActor [weak self] in
                guard let self = self else { return }
                async let capturedTask = Self.captureAllDisplaysWithTimeout(
                    scaleFactors: scaleFactors,
                    timeoutNanoseconds: 1_500_000_000
                )
                async let prewarmTask: Void = SplitTextureCache.shared.prewarm(
                    preset: texturePreset,
                    sizes: prewarmTargets.sizes,
                    displayScales: prewarmTargets.scales
                )
                let captured = await capturedTask
                await prewarmTask
                guard let latestSession = self.consumeInFlightPresentation(sessionID: session.id, generation: generation) else {
                    return
                }
                self.capturedImages.removeAll()
                for item in captured {
                    self.capturedImages[item.displayID] = NSImage(cgImage: item.cgImage, size: item.logicalSize)
                }
                let missingCapturedDisplay = NSScreen.screens.contains { self.capturedImages[$0.displayID] == nil }
                if missingCapturedDisplay {
                    let fallbackRequirements = BackdropPreloadPolicy.requirements(
                        for: self.currentSettings,
                        screenCaptureAvailable: screenCaptureAvailable,
                        splitScreenCaptureFailed: true
                    )
                    self.backdropLoadTask?.cancel()
                    self.backdropLoadTask = nil
                    self.preloadBackdropsAsync(
                        settings: self.currentSettings,
                        generation: generation,
                        requirements: fallbackRequirements
                    )
                }
                self.presentWindows(session: latestSession, settings: self.currentSettings, generation: generation)
            }
        } else if settings.breakScreenStyle == .splitScreen {
            capturedImages.removeAll()
            let prewarmTargets = currentSplitTextureTargets()
            let texturePreset = settings.splitTexture
            let prewarmTask = Task.detached(priority: .userInitiated) {
                await SplitTextureCache.shared.prewarm(
                    preset: texturePreset,
                    sizes: prewarmTargets.sizes,
                    displayScales: prewarmTargets.scales
                )
            }
            inFlightPresentationSessionID = session.id
            presentationTask = Task { @MainActor [weak self] in
                guard let self = self else { return }
                await Self.awaitTaskWithBudget(prewarmTask, timeoutNanoseconds: 80_000_000)
                guard let latestSession = self.consumeInFlightPresentation(sessionID: session.id, generation: generation) else {
                    return
                }
                self.presentWindows(session: latestSession, settings: self.currentSettings, generation: generation)
            }
        } else if let waitTask = pendingBackdropTask, needsBackdropPreloadWait(for: settings) {
            capturedImages.removeAll()
            inFlightPresentationSessionID = session.id
            presentationTask = Task { @MainActor [weak self] in
                guard let self = self else { return }
                await Self.awaitTaskWithBudget(waitTask, timeoutNanoseconds: 80_000_000)
                guard let latestSession = self.consumeInFlightPresentation(sessionID: session.id, generation: generation) else {
                    return
                }
                self.presentWindows(session: latestSession, settings: self.currentSettings, generation: generation)
            }
        } else {
            capturedImages.removeAll()
            presentWindows(session: session, settings: settings, generation: generation)
        }
    }

    public func update(session: ActiveBreakSession, settings: AppSettings, canPostpone: Bool) {
        let previousSettings = currentSettings
        currentSession = session
        currentSettings = settings
        currentCanPostpone = canPostpone

        guard !entriesByDisplayID.isEmpty else {
            if inFlightPresentationSessionID == session.id, presentationTask != nil {
                return
            }
            show(session: session, settings: settings, canPostpone: canPostpone)
            return
        }

        if previousSettings.breakScreenStyle != settings.breakScreenStyle
            || previousSettings.coverBackground != settings.coverBackground
        {
            let screenCaptureAvailable = CGPreflightScreenCaptureAccess()
            let splitScreenCaptureFailed =
                settings.breakScreenStyle == .splitScreen
                && NSScreen.screens.contains { capturedImages[$0.displayID] == nil }
            let requirements = BackdropPreloadPolicy.requirements(
                for: settings,
                screenCaptureAvailable: screenCaptureAvailable,
                splitScreenCaptureFailed: splitScreenCaptureFailed
            )
            if requirements.requiresAnyPreload {
                backdropLoadTask?.cancel()
                backdropLoadTask = nil
                preloadBackdropsAsync(
                    settings: settings,
                    generation: presentationGeneration,
                    requirements: requirements
                )
            }
        }

        for (displayID, entry) in entriesByDisplayID {
            entry.model.sync(
                session: session,
                settings: settings,
                canPostpone: canPostpone,
                isPrimaryScreen: displayID == primaryDisplayID,
                isSplitOpen: isSplitOpen,
                isRevealed: isRevealed
            )
            entry.model.syncBackdrops(
                capturedDesktopImage: capturedImages[displayID],
                wallpaperImage: cachedWallpapers[displayID],
                customBackdropImage: cachedCustomBackdrop
            )
        }
    }

    public func hide(settings: AppSettings) {
        let hadActiveOverlay = !entriesByDisplayID.isEmpty || currentSession != nil
        let generation = advancePresentationGenerationAndResetTasks()
        currentSession = nil

        guard !entriesByDisplayID.isEmpty else {
            OverlayFocusCoordinator.shared.restorePreviousAppIfNeeded()
            if hadActiveOverlay {
                AccessibilityAnnouncer.shared.announce("Break ended.", priority: .high)
            }
            return
        }

        let closingEntries = Array(entriesByDisplayID.values)
        entriesByDisplayID.removeAll()

        for entry in closingEntries {
            OverlayFocusCoordinator.shared.releaseFocus(for: entry.panel)
        }
        closingPanels.append(contentsOf: closingEntries.map { $0.panel })

        AccessibilityAnnouncer.shared.announce("Break ended.", priority: .high)

        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)

        if settings.breakScreenStyle == .splitScreen {
            isSplitOpen = false
            isRevealed = false
            for entry in closingEntries {
                entry.model.isSplitOpen = false
                entry.model.isRevealed = false
                entry.model.escapeConfirmArmed = false
            }
            let delay: TimeInterval = reduceMotion ? 0.22 : 0.62
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                Self.finishDismissal(controller: self, closingEntries: closingEntries, generation: generation)
            }
            return
        }

        isRevealed = false
        for entry in closingEntries {
            entry.model.isRevealed = false
        }

        let fadeDuration: TimeInterval = reduceMotion ? 0.16 : 0.36
        NSAnimationContext.runAnimationGroup(
            { ctx in
                ctx.duration = fadeDuration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                for entry in closingEntries {
                    entry.panel.animator().alphaValue = 0.0
                }
            },
            completionHandler: { [weak self] in
                Task { @MainActor in
                    Self.finishDismissal(controller: self, closingEntries: closingEntries, generation: generation)
                }
            })
    }

    private func advancePresentationGenerationAndResetTasks() -> UInt64 {
        presentationGeneration &+= 1
        let generation = presentationGeneration

        teardownActiveListeners()
        presentationTask?.cancel()
        presentationTask = nil
        inFlightPresentationSessionID = nil
        backdropLoadTask?.cancel()
        backdropLoadTask = nil
        return generation
    }

    private func consumeInFlightPresentation(sessionID: UUID, generation: UInt64) -> ActiveBreakSession? {
        guard !Task.isCancelled,
            presentationGeneration == generation,
            let latestSession = currentSession,
            latestSession.id == sessionID
        else {
            return nil
        }
        presentationTask = nil
        inFlightPresentationSessionID = nil
        return latestSession
    }

    private static func finishDismissal(
        controller: MultiDisplayOverlayController?,
        closingEntries: [OverlayDisplayEntry],
        generation: UInt64
    ) {
        for entry in closingEntries {
            entry.panel.orderOut(nil)
        }
        guard let controller = controller else { return }
        controller.closingPanels.removeAll { panel in
            closingEntries.contains { $0.panel === panel }
        }
        guard controller.presentationGeneration == generation else { return }
        controller.capturedImages.removeAll()
    }

    private func presentWindows(session: ActiveBreakSession, settings: AppSettings, generation: UInt64) {
        guard presentationGeneration == generation, currentSession?.id == session.id else { return }

        for entry in entriesByDisplayID.values {
            OverlayFocusCoordinator.shared.releaseFocus(for: entry.panel)
            entry.panel.orderOut(nil)
        }
        entriesByDisplayID.removeAll()

        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first
        primaryDisplayID = primaryScreen?.displayID ?? 0
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)

        var primaryPanel: AccessibleOverlayPanel?

        for screen in screens {
            let displayID = screen.displayID
            let isPrimary = (displayID == primaryDisplayID)
            let entry = makeDisplayEntry(
                screen: screen,
                displayID: displayID,
                isPrimary: isPrimary,
                session: session,
                settings: settings
            )
            entriesByDisplayID[displayID] = entry
            if isPrimary {
                primaryPanel = entry.panel
            } else {
                entry.panel.orderFrontRegardless()
            }
        }

        if let primaryPanel = primaryPanel {
            OverlayFocusCoordinator.shared.activateAndFocus(panel: primaryPanel, setInitialFocus: true)
        }

        installActiveListeners()

        // Announce break start once per transition (not per display).
        let durationSummary = TimeFormatting.formatDurationSummary(session.remainingSeconds)
        let prefix = session.isPreview ? "Preview break started." : "\(session.title) started."
        AccessibilityAnnouncer.shared.announce(
            "\(prefix) \(durationSummary) remaining.",
            priority: .high
        )

        if settings.breakScreenStyle == .splitScreen {
            let stageDelay: TimeInterval = reduceMotion ? 0.01 : 0.045
            DispatchQueue.main.asyncAfter(deadline: .now() + stageDelay) { [weak self] in
                guard let self = self,
                    self.presentationGeneration == generation,
                    let active = self.currentSession
                else {
                    return
                }
                self.isSplitOpen = true
                self.isRevealed = true
                self.update(session: active, settings: self.currentSettings, canPostpone: self.currentCanPostpone)
            }
        } else {
            let activeEntries = Array(entriesByDisplayID.values)
            let fadeDuration: TimeInterval = reduceMotion ? 0.18 : 0.44
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = fadeDuration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                for entry in activeEntries {
                    entry.panel.animator().alphaValue = 1.0
                }
            }
            let revealDelay: TimeInterval = reduceMotion ? 0.0 : 0.035
            DispatchQueue.main.asyncAfter(deadline: .now() + revealDelay) { [weak self] in
                guard let self = self,
                    self.presentationGeneration == generation,
                    let active = self.currentSession
                else {
                    return
                }
                self.isRevealed = true
                self.update(session: active, settings: self.currentSettings, canPostpone: self.currentCanPostpone)
            }
        }
    }

    private func makeDisplayEntry(
        screen: NSScreen,
        displayID: CGDirectDisplayID,
        isPrimary: Bool,
        session: ActiveBreakSession,
        settings: AppSettings
    ) -> OverlayDisplayEntry {
        let panel = OverlayPanelFactory.makeScreenSaverPanel(
            screen: screen,
            ignoresMouseEvents: false,
            hasShadow: false,
            hidesOnDeactivate: false,
            allowsKeyFocus: isPrimary,
            ignoresCycle: !isPrimary
        )
        panel.alphaValue = settings.breakScreenStyle == .splitScreen ? 1.0 : 0.0
        if isPrimary {
            panel.onEscape = { [weak self] in
                self?.handleEscapePressed()
            }
        }

        let model = BreakOverlayModel(
            session: session,
            settings: settings,
            isPrimaryScreen: isPrimary,
            capturedDesktopImage: capturedImages[displayID],
            wallpaperImage: cachedWallpapers[displayID],
            customBackdropImage: cachedCustomBackdrop,
            isSplitOpen: isSplitOpen,
            isRevealed: isRevealed,
            canPostpone: currentCanPostpone
        )

        let view = BreakOverlayView(
            model: model,
            onSkip: { [weak self] in self?.onSkip?() },
            onEndEarly: { [weak self] in self?.onEndEarly?() },
            onPostponeFive: { [weak self] in self?.onPostponeFive?() },
            onLockScreen: { [weak self] in self?.onLockScreen?() }
        )
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        panel.contentView = host
        panel.setFrame(screen.frame, display: true)

        return OverlayDisplayEntry(panel: panel, host: host, model: model, displayID: displayID)
    }

    // MARK: - Keyboard & Screen Parameter Listeners

    private func installActiveListeners() {
        if localKeyMonitor == nil {
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self = self, self.currentSession != nil else { return event }
                if event.keyCode == 53 {
                    self.handleEscapePressed()
                    return nil
                }
                return event
            }
        }

        if screenChangeObserver == nil {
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
    }

    private func teardownActiveListeners() {
        escapeConfirmWorkItem?.cancel()
        escapeConfirmWorkItem = nil

        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }

        if let obs = screenChangeObserver {
            NotificationCenter.default.removeObserver(obs)
            screenChangeObserver = nil
        }
    }

    private func handleEscapePressed() {
        guard let session = currentSession else { return }
        IdleAndInputMonitor.shared.markInternalShortcutFired()

        if session.isPreview || session.isCustom || (currentSettings.skipDifficulty != .hardcore && session.canEndEarly) {
            disarmEscapeConfirmation()
            onEndEarly?()
            return
        }

        if currentSettings.skipDifficulty != .hardcore && session.canSkip {
            if let primary = entriesByDisplayID[primaryDisplayID], primary.model.escapeConfirmArmed {
                disarmEscapeConfirmation()
                onSkip?()
            } else {
                armEscapeConfirmation()
            }
            return
        }

        // Hardcore mode or locked Balanced countdown: pulse badge and announce lock state.
        if let primary = entriesByDisplayID[primaryDisplayID] {
            primary.model.lockFeedbackPulseCount &+= 1
        }
        if currentSettings.skipDifficulty == .hardcore {
            AccessibilityAnnouncer.shared.announce(
                "Break is locked in Hardcore mode. \(session.remainingSeconds) seconds remaining.",
                priority: .high
            )
        } else {
            AccessibilityAnnouncer.shared.announce(
                "Skip unlocks in \(session.skipUnlockRemaining) seconds.",
                priority: .high
            )
        }
    }

    private func armEscapeConfirmation() {
        escapeConfirmWorkItem?.cancel()
        if let primary = entriesByDisplayID[primaryDisplayID] {
            primary.model.escapeConfirmArmed = true
        }
        AccessibilityAnnouncer.shared.announce(
            "Press Escape again within 1.5 seconds to skip break.",
            priority: .medium
        )
        let work = DispatchWorkItem { [weak self] in
            self?.disarmEscapeConfirmation()
        }
        escapeConfirmWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func disarmEscapeConfirmation() {
        escapeConfirmWorkItem?.cancel()
        escapeConfirmWorkItem = nil
        if let primary = entriesByDisplayID[primaryDisplayID] {
            primary.model.escapeConfirmArmed = false
        }
    }

    private func handleScreenParametersChanged() {
        guard let session = currentSession, inFlightPresentationSessionID == nil else { return }

        let currentScreens = NSScreen.screens
        let connectedIDs = Set(currentScreens.map(\.displayID))
        let previousPrimaryDisplayID = primaryDisplayID

        var disconnectedEntries: [OverlayDisplayEntry] = []
        for (displayID, entry) in entriesByDisplayID where !connectedIDs.contains(displayID) {
            if displayID == previousPrimaryDisplayID {
                disarmEscapeConfirmation()
                entry.model.escapeConfirmArmed = false
            }
            entry.panel.onEscape = nil
            entry.panel.orderOut(nil)
            entriesByDisplayID.removeValue(forKey: displayID)
            disconnectedEntries.append(entry)
        }

        if currentScreens.isEmpty {
            // Transient empty screen list (e.g. lid close or dock switch): keep previousFrontmostApp until hide().
            for entry in disconnectedEntries {
                OverlayFocusCoordinator.shared.releaseFocus(for: entry.panel, restorePreviousApp: false)
            }
            return
        }

        if !connectedIDs.contains(primaryDisplayID), let fallbackScreen = currentScreens.first {
            primaryDisplayID = fallbackScreen.displayID
        }

        let primaryChanged = (primaryDisplayID != previousPrimaryDisplayID)
        var needsBackdropRefresh = false

        for screen in currentScreens {
            let displayID = screen.displayID
            let isPrimary = (displayID == primaryDisplayID)
            if let existing = entriesByDisplayID[displayID] {
                if existing.panel.frame != screen.frame
                    || existing.panel.backingScaleFactor != screen.backingScaleFactor
                {
                    needsBackdropRefresh = true
                }
                existing.panel.setFrame(screen.frame, display: true)
                existing.host.frame = NSRect(origin: .zero, size: screen.frame.size)
                existing.model.isPrimaryScreen = isPrimary
                existing.panel.allowsKeyFocus = isPrimary
                if isPrimary {
                    existing.panel.collectionBehavior.remove(.ignoresCycle)
                    existing.panel.onEscape = { [weak self] in self?.handleEscapePressed() }
                    if primaryChanged {
                        OverlayFocusCoordinator.shared.activateAndFocus(panel: existing.panel, setInitialFocus: true)
                    }
                } else {
                    existing.panel.collectionBehavior.insert(.ignoresCycle)
                    existing.panel.onEscape = nil
                    if displayID == previousPrimaryDisplayID {
                        disarmEscapeConfirmation()
                        existing.model.escapeConfirmArmed = false
                    }
                }
            } else {
                needsBackdropRefresh = true
                let entry = makeDisplayEntry(
                    screen: screen,
                    displayID: displayID,
                    isPrimary: isPrimary,
                    session: session,
                    settings: currentSettings
                )
                entry.panel.alphaValue = 1.0
                entriesByDisplayID[displayID] = entry
                if isPrimary {
                    OverlayFocusCoordinator.shared.activateAndFocus(panel: entry.panel, setInitialFocus: true)
                } else {
                    entry.panel.orderFrontRegardless()
                }
            }
        }

        // Release focus on disconnected or demoted panels AFTER promoting and focusing the fallback primary panel
        // so OverlayFocusCoordinator never empties activeFocusedPanelIDs prematurely.
        for entry in disconnectedEntries {
            OverlayFocusCoordinator.shared.releaseFocus(for: entry.panel)
        }
        if primaryChanged, let demoted = entriesByDisplayID[previousPrimaryDisplayID] {
            OverlayFocusCoordinator.shared.releaseFocus(for: demoted.panel)
        }

        if needsBackdropRefresh {
            let screenCaptureAvailable = CGPreflightScreenCaptureAccess()
            let splitScreenCaptureFailed =
                currentSettings.breakScreenStyle == .splitScreen
                && currentScreens.contains { capturedImages[$0.displayID] == nil }
            let requirements = BackdropPreloadPolicy.requirements(
                for: currentSettings,
                screenCaptureAvailable: screenCaptureAvailable,
                splitScreenCaptureFailed: splitScreenCaptureFailed
            )
            if requirements.requiresAnyPreload {
                backdropLoadTask?.cancel()
                backdropLoadTask = nil
                preloadBackdropsAsync(
                    settings: currentSettings,
                    generation: presentationGeneration,
                    requirements: requirements
                )
            }
        }
    }
}

// MARK: - Async Backdrop Preloading & Retina Concurrent Capture

extension MultiDisplayOverlayController {
    private func needsBackdropPreloadWait(for settings: AppSettings) -> Bool {
        guard settings.breakScreenStyle == .cover else { return false }
        switch settings.coverBackground {
        case .wallpaper:
            return NSScreen.screens.contains { cachedWallpapers[$0.displayID] == nil }
        case .customImage(let path):
            guard !path.isEmpty else { return false }
            return cachedCustomBackdrop == nil
        case .desktopBlur, .animated:
            return false
        }
    }

    @discardableResult
    private func preloadBackdropsAsync(
        settings: AppSettings,
        generation: UInt64,
        requirements: BackdropPreloadRequirements
    ) -> Task<Void, Never>? {
        guard requirements.requiresAnyPreload else {
            return nil
        }

        let screens = NSScreen.screens
        let connectedIDs = Set(screens.map(\.displayID))
        for cachedID in Array(cachedWallpapers.keys) where !connectedIDs.contains(cachedID) {
            cachedWallpapers.removeValue(forKey: cachedID)
            cachedWallpaperSignatures.removeValue(forKey: cachedID)
        }

        var screenRequests: [BackdropLoadRequest] = []
        var requestSignatures: [CGDirectDisplayID: String] = [:]
        if requirements.shouldPreloadWallpapers {
            for screen in screens {
                let id = screen.displayID
                guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
                    cachedWallpapers.removeValue(forKey: id)
                    cachedWallpaperSignatures.removeValue(forKey: id)
                    continue
                }
                let scale = max(1.0, screen.backingScaleFactor)
                let maxPx = Int(max(screen.frame.width, screen.frame.height) * scale)
                let sig = "\(url.path)|\(Int(screen.frame.width.rounded()))x\(Int(screen.frame.height.rounded()))@\(Int((scale * 100).rounded()))"
                if cachedWallpaperSignatures[id] == sig, cachedWallpapers[id] != nil {
                    continue
                }
                cachedWallpapers.removeValue(forKey: id)
                cachedWallpaperSignatures.removeValue(forKey: id)
                requestSignatures[id] = sig
                screenRequests.append(BackdropLoadRequest(displayID: id, url: url, maxPixelSize: maxPx, logicalSize: screen.frame.size))
            }
        }

        let customImageURL: URL?
        let customMaxPixel: Int
        let customKey: String?
        if requirements.shouldPreloadCustomImage, case .customImage(let path) = settings.coverBackground, !path.isEmpty {
            let maxScreenPx =
                screens.map {
                    Int(max($0.frame.width, $0.frame.height) * max(1.0, $0.backingScaleFactor))
                }.max() ?? 2560
            let candidateKey = "\(path)|\(maxScreenPx)"
            if cachedCustomBackdropKey == candidateKey, cachedCustomBackdrop != nil {
                customImageURL = nil
                customMaxPixel = maxScreenPx
                customKey = nil
            } else {
                cachedCustomBackdrop = nil
                cachedCustomBackdropKey = nil
                customImageURL = URL(fileURLWithPath: path)
                customMaxPixel = maxScreenPx
                customKey = candidateKey
            }
        } else {
            customImageURL = nil
            customMaxPixel = 2560
            customKey = nil
        }

        guard !screenRequests.isEmpty || customImageURL != nil else {
            return nil
        }

        let signaturesSnapshot = requestSignatures
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            var loadedWallpapers: [CapturedDisplayResult] = []
            for req in screenRequests {
                if Task.isCancelled { return }
                if let cgImage = await BackdropImageCache.shared.loadDownscaledImage(
                    for: req.url,
                    displayID: req.displayID,
                    maxPixelSize: req.maxPixelSize
                ) {
                    loadedWallpapers.append(
                        CapturedDisplayResult(displayID: req.displayID, cgImage: cgImage, logicalSize: req.logicalSize)
                    )
                }
            }

            var loadedCustom: CGImage?
            if let customURL = customImageURL, !Task.isCancelled {
                loadedCustom = await BackdropImageCache.shared.loadDownscaledImage(
                    for: customURL,
                    displayID: 0,
                    maxPixelSize: customMaxPixel
                )
            }

            if Task.isCancelled { return }
            let wallpapersSnapshot = loadedWallpapers
            let customSnapshot = loadedCustom
            await MainActor.run { [weak self] in
                guard let self = self, self.presentationGeneration == generation else { return }
                for item in wallpapersSnapshot {
                    let nsImage = NSImage(cgImage: item.cgImage, size: item.logicalSize)
                    self.cachedWallpapers[item.displayID] = nsImage
                    if let sig = signaturesSnapshot[item.displayID] {
                        self.cachedWallpaperSignatures[item.displayID] = sig
                    }
                    if let model = self.entriesByDisplayID[item.displayID]?.model, model.wallpaperImage !== nsImage {
                        model.wallpaperImage = nsImage
                    }
                }
                if let customCG = customSnapshot {
                    let customSize = NSSize(width: customCG.width, height: customCG.height)
                    let customNS = NSImage(cgImage: customCG, size: customSize)
                    self.cachedCustomBackdrop = customNS
                    self.cachedCustomBackdropKey = customKey
                    for entry in self.entriesByDisplayID.values where entry.model.customBackdropImage !== customNS {
                        entry.model.customBackdropImage = customNS
                    }
                }
            }
        }
        backdropLoadTask = task
        return task
    }

    private final class OneShotContinuation<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Never>?
        private var hasResumed = false

        init(_ continuation: CheckedContinuation<T, Never>) {
            self.continuation = continuation
        }

        func resume(returning value: T) {
            let pending: CheckedContinuation<T, Never>?
            lock.lock()
            if hasResumed {
                pending = nil
            } else {
                hasResumed = true
                pending = continuation
                continuation = nil
            }
            lock.unlock()
            pending?.resume(returning: value)
        }
    }

    private nonisolated static func awaitTaskWithBudget(
        _ task: Task<Void, Never>,
        timeoutNanoseconds: UInt64
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let oneShot = OneShotContinuation<Void>(continuation)
            let timeoutTask = Task.detached {
                try? await Task.sleep(nanoseconds: timeoutNanoseconds)
                oneShot.resume(returning: ())
            }
            Task.detached {
                await task.value
                timeoutTask.cancel()
                oneShot.resume(returning: ())
            }
        }
    }

    private nonisolated static func captureAllDisplaysWithTimeout(
        scaleFactors: [CGDirectDisplayID: CGFloat],
        timeoutNanoseconds: UInt64
    ) async -> [CapturedDisplayResult] {
        await withCheckedContinuation { (continuation: CheckedContinuation<[CapturedDisplayResult], Never>) in
            let oneShot = OneShotContinuation<[CapturedDisplayResult]>(continuation)
            let timeoutTask = Task.detached {
                try? await Task.sleep(nanoseconds: timeoutNanoseconds)
                oneShot.resume(returning: [])
            }
            Task.detached {
                let captured = await captureAllDisplaysOffMainActor(scaleFactors: scaleFactors)
                timeoutTask.cancel()
                oneShot.resume(returning: captured)
            }
        }
    }

    private func currentDisplayScaleFactors() -> [CGDirectDisplayID: CGFloat] {
        var map: [CGDirectDisplayID: CGFloat] = [:]
        for screen in NSScreen.screens {
            map[screen.displayID] = max(1.0, screen.backingScaleFactor)
        }
        return map
    }

    private func currentSplitTextureTargets() -> (sizes: [CGSize], scales: [CGFloat]) {
        var sizes: [CGSize] = []
        var scales: [CGFloat] = []
        for screen in NSScreen.screens {
            let bandHeight = CGFloat(SplitTextureSizing.bandHeight(for: Double(screen.frame.height)))
            sizes.append(CGSize(width: screen.frame.width, height: bandHeight))
            scales.append(max(1.0, screen.backingScaleFactor))
        }
        return (sizes, scales)
    }

    /// Captures all connected displays concurrently off `@MainActor` via ScreenCaptureKit
    /// at native Retina pixel resolution with per-display error isolation.
    private nonisolated static func captureAllDisplaysOffMainActor(
        scaleFactors: [CGDirectDisplayID: CGFloat]
    ) async -> [CapturedDisplayResult] {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let myPID = ProcessInfo.processInfo.processIdentifier
            let ownWindows = content.windows.filter { $0.owningApplication?.processID == myPID }
            let displays = content.displays

            return await withTaskGroup(of: CapturedDisplayResult?.self) { group in
                for display in displays {
                    let scale = scaleFactors[display.displayID] ?? 1.0
                    group.addTask {
                        do {
                            let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
                            let config = SCStreamConfiguration()
                            config.width = max(1, Int((Double(display.width) * Double(scale)).rounded()))
                            config.height = max(1, Int((Double(display.height) * Double(scale)).rounded()))
                            config.showsCursor = false
                            let cgImage = try await SCScreenshotManager.captureImage(
                                contentFilter: filter,
                                configuration: config
                            )
                            let logicalSize = CGSize(width: display.width, height: display.height)
                            return CapturedDisplayResult(
                                displayID: display.displayID,
                                cgImage: cgImage,
                                logicalSize: logicalSize
                            )
                        } catch {
                            return nil
                        }
                    }
                }

                var results: [CapturedDisplayResult] = []
                for await item in group {
                    if let item = item {
                        results.append(item)
                    }
                }
                return results
            }
        } catch {
            return []
        }
    }
}
