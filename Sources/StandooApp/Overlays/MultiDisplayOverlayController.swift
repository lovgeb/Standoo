import AppKit
import CoreGraphics
import ScreenCaptureKit
import StandooCore
import SwiftUI

@MainActor
public final class MultiDisplayOverlayController {
    private var windows: [NSWindow] = []
    private var hostingViews: [NSHostingView<BreakOverlayView>] = []
    private var capturedImages: [CGDirectDisplayID: NSImage] = [:]
    private var currentSession: ActiveBreakSession?
    private var isSplitOpen: Bool = false

    public var onSkip: (() -> Void)?
    public var onEndEarly: (() -> Void)?
    public var onPostponeFive: (() -> Void)?
    public var onLockScreen: (() -> Void)?

    public init() {}

    public func show(session: ActiveBreakSession, settings: AppSettings) {
        currentSession = session
        isSplitOpen = false

        if windows.isEmpty {
            if settings.breakScreenStyle == .splitScreen && CGPreflightScreenCaptureAccess() {
                Task { @MainActor in
                    await self.captureDisplaysViaScreenCaptureKit()
                    self.presentWindows(session: session, settings: settings)
                }
            } else {
                presentWindows(session: session, settings: settings)
            }
        } else {
            update(session: session, settings: settings)
        }
    }

    public func update(session: ActiveBreakSession, settings: AppSettings) {
        currentSession = session
        guard !windows.isEmpty else {
            show(session: session, settings: settings)
            return
        }
        let screens = NSScreen.screens
        for (idx, host) in hostingViews.enumerated() {
            let displayID = idx < screens.count ? screenID(for: screens[idx]) : 0
            host.rootView = makeOverlayView(
                session: session,
                settings: settings,
                isPrimary: idx == 0,
                desktopImage: capturedImages[displayID],
                splitOpen: isSplitOpen
            )
        }
    }

    public func hide(settings: AppSettings) {
        guard !windows.isEmpty else { return }

        if settings.breakScreenStyle == .splitScreen, let session = currentSession {
            isSplitOpen = false
            let screens = NSScreen.screens
            for (idx, host) in hostingViews.enumerated() {
                let displayID = idx < screens.count ? screenID(for: screens[idx]) : 0
                host.rootView = makeOverlayView(
                    session: session,
                    settings: settings,
                    isPrimary: idx == 0,
                    desktopImage: capturedImages[displayID],
                    splitOpen: false
                )
            }
            let closingWindows = windows
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                closingWindows.forEach { $0.orderOut(nil) }
                self?.windows.removeAll()
                self?.hostingViews.removeAll()
                self?.capturedImages.removeAll()
                self?.currentSession = nil
            }
            return
        }

        let closingWindows = windows
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            for win in closingWindows {
                win.animator().alphaValue = 0.0
            }
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                closingWindows.forEach { $0.orderOut(nil) }
                self?.windows.removeAll()
                self?.hostingViews.removeAll()
                self?.capturedImages.removeAll()
                self?.currentSession = nil
            }
        })
    }

    private func presentWindows(session: ActiveBreakSession, settings: AppSettings) {
        guard currentSession?.id == session.id else { return }
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        hostingViews.removeAll()

        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first

        for screen in screens {
            let isPrimary = (screen == primaryScreen)
            let displayID = screenID(for: screen)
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
            panel.alphaValue = settings.breakScreenStyle == .splitScreen ? 1.0 : 0.0

            let view = makeOverlayView(
                session: session,
                settings: settings,
                isPrimary: isPrimary,
                desktopImage: capturedImages[displayID],
                splitOpen: false
            )
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(origin: .zero, size: screen.frame.size)
            panel.contentView = host
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()

            windows.append(panel)
            hostingViews.append(host)
        }

        if settings.breakScreenStyle == .splitScreen {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                guard let self = self, let active = self.currentSession else { return }
                self.isSplitOpen = true
                self.update(session: active, settings: settings)
            }
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                for win in windows {
                    win.animator().alphaValue = 1.0
                }
            }
        }
    }

    private func makeOverlayView(
        session: ActiveBreakSession,
        settings: AppSettings,
        isPrimary: Bool,
        desktopImage: NSImage?,
        splitOpen: Bool
    ) -> BreakOverlayView {
        BreakOverlayView(
            session: session,
            settings: settings,
            isPrimaryScreen: isPrimary,
            capturedDesktopImage: desktopImage,
            isSplitOpen: splitOpen,
            onSkip: { [weak self] in self?.onSkip?() },
            onEndEarly: { [weak self] in self?.onEndEarly?() },
            onPostponeFive: { [weak self] in self?.onPostponeFive?() },
            onLockScreen: { [weak self] in self?.onLockScreen?() }
        )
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
            // Gracefully fall back to blurred desktop wallpaper / dark glass curtains.
        }
    }
}
