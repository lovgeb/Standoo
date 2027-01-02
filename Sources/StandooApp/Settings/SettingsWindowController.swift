import AppKit
import SwiftUI

public enum SettingsTab: String, CaseIterable, Identifiable {
    case stats
    case screenBreaks
    case plannedBreaks
    case breakScreen
    case wellness
    case smartPause
    case officeHours
    case soundsAndShortcuts
    case automations
    case general

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .stats: return "Stats & Score"
        case .screenBreaks: return "Screen Breaks"
        case .plannedBreaks: return "Planned Breaks"
        case .breakScreen: return "Break Screen"
        case .wellness: return "Wellness"
        case .smartPause: return "Smart Pause"
        case .officeHours: return "Office Hours"
        case .soundsAndShortcuts: return "Sounds & Keys"
        case .automations: return "Automations"
        case .general: return "General"
        }
    }

    public var subtitle: String {
        switch self {
        case .stats: return "Your daily Screen Score, rhythm trends, and local app insights."
        case .screenBreaks: return "Tune your 20-20-20 cadence, stand-up breaks, and skip discipline."
        case .plannedBreaks: return "Protect fixed moments like lunch, afternoon walks, and end of day."
        case .breakScreen: return "Choose full-screen break backgrounds or a split-screen view."
        case .wellness: return "Gentle peripheral cues for blinking, posture, standing, and custom habits."
        case .smartPause: return "Stay uninterrupted during meetings, video, recordings, and deep focus."
        case .officeHours: return "Restrict reminders to your working hours, including overnight shifts."
        case .soundsAndShortcuts: return "Break chimes, volume controls, and global keyboard shortcuts."
        case .automations: return "Connect Shortcuts, AppleScript, shell hooks, and URL commands."
        case .general: return "Menu bar appearance, optional permissions, local storage, and walkthrough."
        }
    }

    public var symbolName: String {
        switch self {
        case .stats: return "chart.bar.xaxis"
        case .screenBreaks: return "eye"
        case .plannedBreaks: return "calendar.badge.clock"
        case .breakScreen: return "rectangle.inset.filled"
        case .wellness: return "figure.stand"
        case .smartPause: return "brain.head.profile"
        case .officeHours: return "clock"
        case .soundsAndShortcuts: return "speaker.wave.2"
        case .automations: return "bolt.horizontal"
        case .general: return "gearshape"
        }
    }

    var accentColor: Color {
        switch self {
        case .stats: return DesignTokens.accentMint
        case .screenBreaks: return DesignTokens.accentTeal
        case .plannedBreaks: return DesignTokens.accentIndigo
        case .breakScreen: return DesignTokens.accentOrchid
        case .wellness: return Color(red: 0.91, green: 0.43, blue: 0.56)
        case .smartPause: return DesignTokens.accentAmber
        case .officeHours: return Color(red: 0.36, green: 0.62, blue: 0.96)
        case .soundsAndShortcuts: return DesignTokens.accentWarmAmber
        case .automations: return DesignTokens.accentCoral
        case .general: return Color.secondary
        }
    }

    public static func from(query: String?) -> SettingsTab {
        guard let q = query?.lowercased() else { return .screenBreaks }
        switch q {
        case "stats", "score": return .stats
        case "breaks", "screenbreaks": return .screenBreaks
        case "planned", "plannedbreaks": return .plannedBreaks
        case "appearance", "screen", "breakscreen": return .breakScreen
        case "wellness", "blink", "posture", "stand": return .wellness
        case "smartpause", "smart": return .smartPause
        case "officehours", "hours": return .officeHours
        case "sounds", "shortcuts", "keys": return .soundsAndShortcuts
        case "automations", "scripts": return .automations
        case "general", "permissions": return .general
        default: return .screenBreaks
        }
    }
}

@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private unowned let coordinator: AppCoordinator

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        super.init()
    }

    public func showSettings(tab: SettingsTab = .screenBreaks) {
        coordinator.selectedSettingsTab = tab
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Standoo Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: 820, height: 560)
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.delegate = self
        window.center()
        window.contentView = NSHostingView(rootView: SettingsRootView(coordinator: coordinator))
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    public func showOnboarding(reopenedFromSettings: Bool = false) {
        if let existing = onboardingWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 580),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Standoo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 640, height: 480)
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)
        window.delegate = self
        window.center()
        window.contentView = NSHostingView(
            rootView: OnboardingView(coordinator: coordinator, reopenedFromSettings: reopenedFromSettings) { [weak self] in
                self?.onboardingWindow?.close()
            }
        )
        onboardingWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    public func windowWillClose(_ notification: Notification) {
        guard let closedWindow = notification.object as? NSWindow else { return }
        if closedWindow === settingsWindow {
            closedWindow.contentView = nil
            closedWindow.delegate = nil
            settingsWindow = nil
        } else if closedWindow === onboardingWindow {
            SoundEngine.shared.stopAll()
            closedWindow.contentView = nil
            closedWindow.delegate = nil
            onboardingWindow = nil
            coordinator.completeOnboarding()
        }
    }
}
