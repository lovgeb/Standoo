import AppKit
import Foundation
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
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Standoo Settings"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 780, height: 540)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.contentView = NSHostingView(rootView: SettingsRootView(coordinator: coordinator))
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func showOnboarding() {
        if let existing = onboardingWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Standoo"
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 640, height: 480)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.contentView = NSHostingView(rootView: OnboardingView(coordinator: coordinator) { [weak self] in
            self?.onboardingWindow?.close()
        })
        onboardingWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func windowWillClose(_ notification: Notification) {
        guard let closedWindow = notification.object as? NSWindow else { return }
        if closedWindow === settingsWindow {
            closedWindow.contentView = nil
            closedWindow.delegate = nil
            settingsWindow = nil
        } else if closedWindow === onboardingWindow {
            closedWindow.contentView = nil
            closedWindow.delegate = nil
            onboardingWindow = nil
        }
    }
}
