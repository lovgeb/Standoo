import AppKit
import CoreGraphics
import QuartzCore
import ScreenCaptureKit
import StandooCore
import SwiftUI

@MainActor
public final class MultiDisplayOverlayController {
    private struct OverlayPanelEntry {
        let window: NSWindow
        let host: NSHostingView<BreakOverlayView>
        let displayID: CGDirectDisplayID
    }

    private var entries: [OverlayPanelEntry] = []
    private var capturedImages: [CGDirectDisplayID: NSImage] = [:]
    private var cachedWallpapers: [CGDirectDisplayID: NSImage] = [:]
    private var primaryDisplayID: CGDirectDisplayID = 0
    private var currentSession: ActiveBreakSession?
    private var currentSettings: AppSettings?
    private var currentCanPostpone: Bool = true
    private var isSplitOpen: Bool = false
    private var isRevealed: Bool = false
    private var presentationToken: UUID = UUID()

    public var onSkip: (() -> Void)?
    public var onEndEarly: (() -> Void)?
    public var onPostponeFive: (() -> Void)?
    public var onLockScreen: (() -> Void)?

    public init() {}

    public func show(session: ActiveBreakSession, settings: AppSettings, canPostpone: Bool) {
        let token = UUID()
        presentationToken = token
        currentSession = session
        currentSettings = settings
        currentCanPostpone = canPostpone
        isSplitOpen = false
        isRevealed = false

        if entries.isEmpty {
            cacheWallpapers()
            if settings.breakScreenStyle == .splitScreen && CGPreflightScreenCaptureAccess() {
                Task { @MainActor [weak self] in
                    guard let self = self, self.presentationToken == token else { return }
                    await self.captureDisplaysViaScreenCaptureKit()
                    guard self.presentationToken == token else { return }
                    self.presentWindows(session: session, settings: settings, token: token)
                }
            } else {
                presentWindows(session: session, settings: settings, token: token)
            }
        } else {
            isRevealed = true
            isSplitOpen = (settings.breakScreenStyle == .splitScreen)
            update(session: session, settings: settings, canPostpone: canPostpone)
        }
    }

    public func update(session: ActiveBreakSession, settings: AppSettings, canPostpone: Bool) {
        currentSession = session
        currentSettings = settings
        currentCanPostpone = canPostpone
        guard !entries.isEmpty else {
            show(session: session, settings: settings, canPostpone: canPostpone)
            return
        }
        renderAllEntries(session: session, settings: settings)
    }

    public func hide(settings: AppSettings) {
        guard !entries.isEmpty else {
            currentSession = nil
            return
        }

        let closingToken = UUID()
        presentationToken = closingToken
        let closingEntries = entries
        let reduceMotion = AccessibilityMotionMonitor.shared.isReduceMotionEnabled

        if settings.breakScreenStyle == .splitScreen, let session = currentSession {
            isSplitOpen = false
            isRevealed = false
            renderAllEntries(session: session, settings: settings)

            let delay: TimeInterval = reduceMotion ? 0.22 : 0.62
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                closingEntries.forEach { $0.window.orderOut(nil) }
                guard let self = self, self.presentationToken == closingToken else { return }
                self.cleanupAfterClose()
            }
            return
        }

        if let session = currentSession {
            isRevealed = false
            renderAllEntries(session: session, settings: settings)
        }

        let fadeDuration: TimeInterval = reduceMotion ? 0.16 : 0.36
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = fadeDuration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for entry in closingEntries {
                entry.window.animator().alphaValue = 0.0
            }
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                closingEntries.forEach { $0.window.orderOut(nil) }
                guard let self = self, self.presentationToken == closingToken else { return }
                self.cleanupAfterClose()
            }
        })
    }

    private func cleanupAfterClose() {
        entries.removeAll()
        capturedImages.removeAll()
        cachedWallpapers.removeAll()
        currentSession = nil
        currentSettings = nil
        isSplitOpen = false
        isRevealed = false
    }

    private func presentWindows(session: ActiveBreakSession, settings: AppSettings, token: UUID) {
        guard presentationToken == token, currentSession?.id == session.id else { return }
        entries.forEach { $0.window.orderOut(nil) }
        entries.removeAll()

        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first
        primaryDisplayID = primaryScreen.map { screenID(for: $0) } ?? 0
        let reduceMotion = AccessibilityMotionMonitor.shared.isReduceMotionEnabled

        // Create and position all display panels simultaneously before reveal
        for screen in screens {
            let displayID = screenID(for: screen)
            let isPrimary = (displayID == primaryDisplayID)
            let panel = NSPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false,
                screen: screen
            )
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = false
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.alphaValue = settings.breakScreenStyle == .splitScreen ? 1.0 : 0.0

            let view = makeOverlayView(
                session: session,
                settings: settings,
                isPrimary: isPrimary,
                desktopImage: capturedImages[displayID],
                wallpaperImage: cachedWallpapers[displayID],
                splitOpen: false,
                revealed: false,
                canPostpone: currentCanPostpone
            )
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(origin: .zero, size: screen.frame.size)
            panel.contentView = host
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()

            entries.append(OverlayPanelEntry(window: panel, host: host, displayID: displayID))
        }

        if settings.breakScreenStyle == .splitScreen {
            // Brief staging tick so SwiftUI commits closed seam before spring split opens across all displays
            let stageDelay: TimeInterval = reduceMotion ? 0.01 : 0.045
            DispatchQueue.main.asyncAfter(deadline: .now() + stageDelay) { [weak self] in
                guard let self = self,
                      self.presentationToken == token,
                      let active = self.currentSession else { return }
                self.isSplitOpen = true
                self.isRevealed = true
                self.renderAllEntries(session: active, settings: settings)
            }
        } else {
            let fadeDuration: TimeInterval = reduceMotion ? 0.18 : 0.44
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = fadeDuration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                for entry in entries {
                    entry.window.animator().alphaValue = 1.0
                }
            }
            let revealDelay: TimeInterval = reduceMotion ? 0.0 : 0.035
            DispatchQueue.main.asyncAfter(deadline: .now() + revealDelay) { [weak self] in
                guard let self = self,
                      self.presentationToken == token,
                      let active = self.currentSession else { return }
                self.isRevealed = true
                self.renderAllEntries(session: active, settings: settings)
            }
        }
    }

    private func renderAllEntries(session: ActiveBreakSession, settings: AppSettings) {
        for entry in entries {
            entry.host.rootView = makeOverlayView(
                session: session,
                settings: settings,
                isPrimary: entry.displayID == primaryDisplayID,
                desktopImage: capturedImages[entry.displayID],
                wallpaperImage: cachedWallpapers[entry.displayID],
                splitOpen: isSplitOpen,
                revealed: isRevealed,
                canPostpone: currentCanPostpone
            )
        }
    }

    private func makeOverlayView(
        session: ActiveBreakSession,
        settings: AppSettings,
        isPrimary: Bool,
        desktopImage: NSImage?,
        wallpaperImage: NSImage?,
        splitOpen: Bool,
        revealed: Bool,
        canPostpone: Bool
    ) -> BreakOverlayView {
        BreakOverlayView(
            session: session,
            settings: settings,
            isPrimaryScreen: isPrimary,
            capturedDesktopImage: desktopImage,
            wallpaperImage: wallpaperImage,
            isSplitOpen: splitOpen,
            canPostpone: canPostpone,
            isRevealed: revealed,
            onSkip: { [weak self] in self?.onSkip?() },
            onEndEarly: { [weak self] in self?.onEndEarly?() },
            onPostponeFive: { [weak self] in self?.onPostponeFive?() },
            onLockScreen: { [weak self] in self?.onLockScreen?() }
        )
    }

    private func cacheWallpapers() {
        cachedWallpapers.removeAll()
        for screen in NSScreen.screens {
            let id = screenID(for: screen)
            if let url = NSWorkspace.shared.desktopImageURL(for: screen),
               let img = NSImage(contentsOf: url) {
                cachedWallpapers[id] = img
            }
        }
    }

    private func screenID(for screen: NSScreen) -> CGDirectDisplayID {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value ?? 0
    }

    /// Captures display images via ScreenCaptureKit (macOS 14+ SCScreenshotManager API).
    private func captureDisplaysViaScreenCaptureKit() async {
        capturedImages.removeAll()
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let myPID = ProcessInfo.processInfo.processIdentifier
            let ownWindows = content.windows.filter { $0.owningApplication?.processID == myPID }
            for display in content.displays {
                let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
                let config = SCStreamConfiguration()
                config.width = display.width
                config.height = display.height
                config.showsCursor = false
                let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                let size = NSSize(width: display.width, height: display.height)
                capturedImages[display.displayID] = NSImage(cgImage: cgImage, size: size)
            }
        } catch {
            // Gracefully fall back to cached desktop wallpaper / architectural glass curtains.
        }
    }
}
