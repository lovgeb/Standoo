import AppKit
import StandooCore
import SwiftUI

@MainActor
public final class StatusBarController: NSObject {
    private var statusItem: NSStatusItem
    private let popover = NSPopover()
    private unowned let coordinator: AppCoordinator
    private var lastSymbolName: String?
    private var lastSymbolTint: NSColor?
    private var warningBlinkPhase: Bool = false
    private let monoTitleFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .regular), weight: .medium)

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        configureButton()
        configurePopover()
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageLeading
        updateDisplay()
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 348, height: 500)
        popover.contentViewController = NSHostingController(rootView: QuickLookPopoverView(coordinator: coordinator))
    }

    public func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    public func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    public func updateDisplay() {
        guard let button = statusItem.button else { return }
        let mode = coordinator.settings.menuBarDisplayMode
        let state = coordinator.engineState
        let seconds = coordinator.secondsUntilNextBreak
        let reduceMotion = AccessibilityMotionMonitor.shared.isReduceMotionEnabled

        let symbolName: String
        var symbolTint: NSColor? = nil
        switch state {
        case .stopped:
            symbolName = "eye.slash"
        case .manualPaused:
            symbolName = "pause.circle"
        case .smartPaused:
            symbolName = "moon.zzz"
        case .onBreak(let session):
            symbolName = session.kind.symbolName
            symbolTint = NSColor(red: 0.44, green: 0.89, blue: 0.78, alpha: 1.0)
        case .idleAway, .outsideOfficeHours:
            symbolName = "eye.circle"
        case .preBreakWarning:
            if !reduceMotion {
                warningBlinkPhase.toggle()
            } else {
                warningBlinkPhase = false
            }
            symbolName = warningBlinkPhase ? "eye.fill" : "eye.trianglebadge.exclamationmark"
            symbolTint = NSColor(red: 0.94, green: 0.68, blue: 0.30, alpha: 1.0)
        case .running, .holdingForInput:
            symbolName = "eye"
        }

        if mode == .timeOnly {
            button.image = nil
            lastSymbolName = nil
            lastSymbolTint = nil
            setAttributedTitle(TimeFormatting.formatCompactMenuBar(seconds), on: button)
        } else {
            if lastSymbolName != symbolName || lastSymbolTint != symbolTint {
                let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
                let baseImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Standoo")?
                    .withSymbolConfiguration(config)
                if let tint = symbolTint, !AccessibilityMotionMonitor.shared.isDifferentiateWithoutColorEnabled {
                    let colored = baseImage?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [tint]))
                    colored?.isTemplate = false
                    button.image = colored
                } else {
                    baseImage?.isTemplate = true
                    button.image = baseImage
                }
                lastSymbolName = symbolName
                lastSymbolTint = symbolTint
            }

            if mode == .iconAndTime {
                switch state {
                case .running, .preBreakWarning, .holdingForInput, .onBreak:
                    setAttributedTitle(" " + TimeFormatting.formatCompactMenuBar(seconds), on: button)
                case .manualPaused:
                    setAttributedTitle(" Paused", on: button)
                case .stopped:
                    button.title = ""
                case .smartPaused:
                    setAttributedTitle(" Smart", on: button)
                case .idleAway:
                    setAttributedTitle(" Away", on: button)
                case .outsideOfficeHours:
                    button.title = ""
                }
            } else {
                button.title = ""
            }
        }
        button.appearsDisabled = (state == .stopped || state == .outsideOfficeHours)
    }

    private func setAttributedTitle(_ string: String, on button: NSStatusBarButton) {
        button.attributedTitle = NSAttributedString(
            string: string,
            attributes: [.font: monoTitleFont]
        )
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            popover.performClose(nil)
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Standoo · \(coordinator.engineState.statusLabel)", action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())

        menu.addItem(makeItem("Take Next Break Now", action: #selector(menuStartNext)))
        menu.addItem(makeItem("Start Stand-Up Break", action: #selector(menuStartStand)))
        menu.addItem(makeItem("Start Long Break", action: #selector(menuStartLong)))

        let wellnessMenu = NSMenu()
        wellnessMenu.addItem(makeItem("Blink Cue", action: #selector(menuTriggerBlink)))
        wellnessMenu.addItem(makeItem("Posture Cue", action: #selector(menuTriggerPosture)))
        wellnessMenu.addItem(makeItem("Stand-Up Cue", action: #selector(menuTriggerStandUp)))
        let wellnessParent = NSMenuItem(title: "Wellness Nudges", action: nil, keyEquivalent: "")
        wellnessParent.submenu = wellnessMenu
        menu.addItem(wellnessParent)

        let customMenu = NSMenu()
        for mins in [2, 5, 10, 15, 20] {
            let item = NSMenuItem(title: "\(mins) minutes", action: #selector(menuCustomBreak(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mins * 60
            customMenu.addItem(item)
        }
        let customParent = NSMenuItem(title: "Take a break for", action: nil, keyEquivalent: "")
        customParent.submenu = customMenu
        menu.addItem(customParent)

        menu.addItem(.separator())

        let p5 = makeItem("Postpone +5m", action: #selector(menuPostpone5))
        p5.isEnabled = coordinator.canPostponeToday
        menu.addItem(p5)

        if coordinator.settings.allowAdvanceSkip {
            let skip = makeItem("Skip Next Break (-4 Score)", action: #selector(menuAdvanceSkip))
            skip.isEnabled = coordinator.canAdvanceSkipToday
            menu.addItem(skip)
        }

        if let decision = coordinator.lastNaturalBreakDecision {
            menu.addItem(makeItem(decision.undoLabel, action: #selector(menuUndoNatural)))
        }

        menu.addItem(.separator())
        switch coordinator.engineState {
        case .manualPaused, .stopped:
            menu.addItem(makeItem("Resume Standoo", action: #selector(menuResume)))
        default:
            menu.addItem(makeItem("Pause for 30m", action: #selector(menuPause30)))
            menu.addItem(makeItem("Pause Indefinitely", action: #selector(menuPauseIndef)))
        }
        menu.addItem(makeItem("Restart Cycle", action: #selector(menuRestart)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Stats & Screen Score…", action: #selector(menuOpenStats)))
        menu.addItem(makeItem("Settings…", action: #selector(menuOpenSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit Standoo", action: #selector(menuQuit), key: "q"))

        if let button = statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        }
    }

    private func makeItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func menuStartNext() { coordinator.startNextBreakNow() }
    @objc private func menuStartStand() { coordinator.startStandBreakNow() }
    @objc private func menuStartLong() { coordinator.startLongBreakNow() }
    @objc private func menuTriggerBlink() { coordinator.previewBuiltInWellness(.blink) }
    @objc private func menuTriggerPosture() { coordinator.previewBuiltInWellness(.posture) }
    @objc private func menuTriggerStandUp() { coordinator.previewBuiltInWellness(.standUp) }
    @objc private func menuCustomBreak(_ sender: NSMenuItem) { coordinator.startCustomBreak(seconds: sender.tag, message: nil) }
    @objc private func menuPostpone5() { coordinator.postponeBreak(by: 300) }
    @objc private func menuAdvanceSkip() { coordinator.skipOrAdvanceSkip() }
    @objc private func menuUndoNatural() { coordinator.undoNaturalBreakDecision() }
    @objc private func menuResume() { coordinator.resumeManual() }
    @objc private func menuPause30() { coordinator.pauseManual(for: 1800) }
    @objc private func menuPauseIndef() { coordinator.pauseManual(for: nil) }
    @objc private func menuRestart() { coordinator.restartCycle() }
    @objc private func menuOpenStats() { coordinator.openSettings(tab: .stats) }
    @objc private func menuOpenSettings() { coordinator.openSettings(tab: .screenBreaks) }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
