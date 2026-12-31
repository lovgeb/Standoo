import AppKit
import CoreGraphics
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
    private var currentCanPostpone: Bool = true
    private var isSplitOpen: Bool = false

    public var onSkip: (() -> Void)?
    public var onEndEarly: (() -> Void)?
    public var onPostponeFive: (() -> Void)?
    public var onLockScreen: (() -> Void)?

    public init() {}

    public func show(session: ActiveBreakSession, settings: AppSettings, canPostpone: Bool) {
        currentSession = session
        currentCanPostpone = canPostpone
        isSplitOpen = false

        if entries.isEmpty {
            cacheWallpapers()
            if settings.breakScreenStyle == .splitScreen && CGPreflightScreenCaptureAccess() {
                Task { @MainActor in
                    await self.captureDisplaysViaScreenCaptureKit()
                    self.presentWindows(session: session, settings: settings)
                }
            } else {
                presentWindows(session: session, settings: settings)
            }
        } else {
            update(session: session, settings: settings, canPostpone: canPostpone)
        }
    }

    public func update(session: ActiveBreakSession, settings: AppSettings, canPostpone: Bool) {
        currentSession = session
        currentCanPostpone = canPostpone
        guard !entries.isEmpty else {
            show(session: session, settings: settings, canPostpone: canPostpone)
            return
        }
        for entry in entries {
            entry.host.rootView = makeOverlayView(
                session: session,
                settings: settings,
                isPrimary: entry.displayID == primaryDisplayID,
                desktopImage: capturedImages[entry.displayID],
                wallpaperImage: cachedWallpapers[entry.displayID],
                splitOpen: isSplitOpen,
                canPostpone: canPostpone
            )
        }
    }

    public func hide(settings: AppSettings) {
        guard !entries.isEmpty else { return }
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)

        if reduceMotion {
            entries.forEach { $0.window.orderOut(nil) }
            entries.removeAll()
            capturedImages.removeAll()
            cachedWallpapers.removeAll()
            currentSession = nil
            isSplitOpen = false
            return
        }

        if settings.breakScreenStyle == .splitScreen, let session = currentSession {
            isSplitOpen = false
            for entry in entries {
                entry.host.rootView = makeOverlayView(
                    session: session,
                    settings: settings,
                    isPrimary: entry.displayID == primaryDisplayID,
                    desktopImage: capturedImages[entry.displayID],
                    wallpaperImage: cachedWallpapers[entry.displayID],
                    splitOpen: false,
                    canPostpone: currentCanPostpone
                )
            }
            let closingEntries = entries
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                closingEntries.forEach { $0.window.orderOut(nil) }
                self?.entries.removeAll()
                self?.capturedImages.removeAll()
                self?.cachedWallpapers.removeAll()
                self?.currentSession = nil
            }
            return
        }

        let closingEntries = entries
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            for entry in closingEntries {
                entry.window.animator().alphaValue = 0.0
            }
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                closingEntries.forEach { $0.window.orderOut(nil) }
                self?.entries.removeAll()
                self?.capturedImages.removeAll()
                self?.cachedWallpapers.removeAll()
                self?.currentSession = nil
            }
        })
    }

    private func presentWindows(session: ActiveBreakSession, settings: AppSettings) {
        guard currentSession?.id == session.id else { return }
        let reduceMotion = MotionPolicy.shared.shouldReduceMotion(pauseAnimations: settings.pauseAnimations)
        entries.forEach { $0.window.orderOut(nil) }
        entries.removeAll()

        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first
        primaryDisplayID = primaryScreen.map { screenID(for: $0) } ?? 0
        let initialSplitOpen = reduceMotion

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
            panel.alphaValue = (reduceMotion || settings.breakScreenStyle == .splitScreen) ? 1.0 : 0.0

            let view = makeOverlayView(
                session: session,
                settings: settings,
                isPrimary: isPrimary,
                desktopImage: capturedImages[displayID],
                wallpaperImage: cachedWallpapers[displayID],
                splitOpen: initialSplitOpen,
                canPostpone: currentCanPostpone
            )
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(origin: .zero, size: screen.frame.size)
            panel.contentView = host
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()

            entries.append(OverlayPanelEntry(window: panel, host: host, displayID: displayID))
        }

        if reduceMotion {
            isSplitOpen = true
            return
        }

        if settings.breakScreenStyle == .splitScreen {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                guard let self = self, let active = self.currentSession else { return }
                self.isSplitOpen = true
                self.update(session: active, settings: settings, canPostpone: self.currentCanPostpone)
            }
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                for entry in entries {
                    entry.window.animator().alphaValue = 1.0
                }
            }
        }
    }

    private func makeOverlayView(
        session: ActiveBreakSession,
        settings: AppSettings,
        isPrimary: Bool,
        desktopImage: NSImage?,
        wallpaperImage: NSImage?,
        splitOpen: Bool,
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
            // Gracefully fall back to cached desktop wallpaper / dark glass curtains.
        }
    }
}
