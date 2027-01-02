import AppKit
import StandooCore
import SwiftUI

@MainActor
public final class StatusBarController: NSObject, NSPopoverDelegate {
    private var statusItem: NSStatusItem
    private let popover = NSPopover()
    private unowned let coordinator: AppCoordinator
    private var lastDisplayState: StatusBarDisplayState?
    private var lastAccessibilityLabel: String?
    private var lastAccessibilityValue: String?
    private var imageCache: [String: NSImage] = [:]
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
        popover.animates = !MotionPolicy.shared.shouldReduceMotion(pauseAnimations: coordinator.settings.pauseAnimations)
        popover.contentSize = NSSize(width: 348, height: 500)
        popover.delegate = self
    }

    private func updatePopoverSize() {
        guard let view = popover.contentViewController?.view else { return }
        popover.contentSize = PanelSizingHelper.clampedSize(
            for: view,
            minSize: CGSize(width: 348, height: 420)
        )
    }

    public func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.animates = !MotionPolicy.shared.shouldReduceMotion(pauseAnimations: coordinator.settings.pauseAnimations)
            if popover.contentViewController == nil {
                let hostingController = NSHostingController(rootView: QuickLookPopoverView(coordinator: coordinator))
                hostingController.sizingOptions = .intrinsicContentSize
                popover.contentViewController = hostingController
            }
            updatePopoverSize()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate()
        }
    }

    public func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    public func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }

    public func updateDisplay() {
        guard let button = statusItem.button else { return }
        let state = coordinator.engineState
        let seconds = coordinator.secondsUntilNextBreak
        let newState = StatusBarDisplayState.compute(
            mode: coordinator.settings.menuBarDisplayMode,
            state: state,
            secondsUntilNextBreak: seconds
        )

        if newState != lastDisplayState {
            let previous = lastDisplayState
            if previous == nil || newState.symbolName != previous?.symbolName {
                if let symbolName = newState.symbolName {
                    button.image = cachedSymbolImage(named: symbolName)
                } else {
                    button.image = nil
                }
            }
            if previous == nil || newState.title != previous?.title {
                if newState.title.isEmpty {
                    button.title = ""
                } else {
                    setAttributedTitle(newState.title, on: button)
                }
            }
            if previous == nil || newState.appearsDisabled != previous?.appearsDisabled {
                button.appearsDisabled = newState.appearsDisabled
            }
            lastDisplayState = newState
        }

        let a11y = StatusBarAccessibilityFormatter.format(state: state, secondsUntilNextBreak: seconds)
        if a11y.label != lastAccessibilityLabel {
            button.setAccessibilityLabel(a11y.label)
            lastAccessibilityLabel = a11y.label
        }
        if a11y.value != lastAccessibilityValue {
            button.setAccessibilityValue(a11y.value)
            lastAccessibilityValue = a11y.value
        }
    }

    private func cachedSymbolImage(named symbolName: String) -> NSImage? {
        if let cached = imageCache[symbolName] {
            return cached
        }
        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
        guard
            let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
        else {
            return nil
        }
        image.isTemplate = true
        imageCache[symbolName] = image
        return image
    }

    private func setAttributedTitle(_ string: String, on button: NSStatusBarButton) {
        button.attributedTitle = NSAttributedString(
            string: string,
            attributes: [.font: monoTitleFont]
        )
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isContextClick =
            event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)
        if isContextClick {
            popover.performClose(nil)
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        let presentation = coordinator.timerPresentation()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(withTitle: "Standoo · \(presentation.headerStatusText)", action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())

        let startNext = makeItem("Take Next Break Now", action: #selector(menuStartNext))
        startNext.isEnabled = presentation.canStartBreakNow
        menu.addItem(startNext)

        let startStand = makeItem("Start Stand-Up Break", action: #selector(menuStartStand))
        startStand.isEnabled = presentation.canStartBreakNow
        menu.addItem(startStand)

        if coordinator.settings.longBreakEnabled {
            let startLong = makeItem("Start Long Break", action: #selector(menuStartLong))
            startLong.isEnabled = presentation.canStartBreakNow
            menu.addItem(startLong)
        }

        let wellnessMenu = NSMenu()
        wellnessMenu.addItem(makeItem("Blink Cue", action: #selector(menuTriggerBlink)))
        wellnessMenu.addItem(makeItem("Posture Cue", action: #selector(menuTriggerPosture)))
        wellnessMenu.addItem(makeItem("Stand-Up Cue", action: #selector(menuTriggerStandUp)))
        let wellnessParent = NSMenuItem(title: "Wellness Nudges", action: nil, keyEquivalent: "")
        wellnessParent.submenu = wellnessMenu
        menu.addItem(wellnessParent)

        let customMenu = NSMenu()
        customMenu.autoenablesItems = false
        for mins in [2, 5, 10, 15, 20] {
            let item = NSMenuItem(title: "\(mins) minutes", action: #selector(menuCustomBreak(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mins * 60
            item.isEnabled = presentation.canStartBreakNow
            customMenu.addItem(item)
        }
        let customParent = NSMenuItem(title: "Take a break for", action: nil, keyEquivalent: "")
        customParent.isEnabled = presentation.canStartBreakNow
        customParent.submenu = customMenu
        menu.addItem(customParent)

        menu.addItem(.separator())

        let p5 = makeItem(
            MenuBarStateFormatter.contextMenuPostponeTitle(
                minutes: 5,
                remaining: coordinator.postponesRemainingToday
            ),
            action: #selector(menuPostpone5)
        )
        p5.isEnabled = presentation.canPostpone && coordinator.canPostponeCurrentBreak
        p5.toolTip = MenuBarStateFormatter.postponeHelpText(
            minutes: 5,
            remaining: coordinator.postponesRemainingToday,
            isStateEligible: presentation.canPostpone,
            remainingInCycle: coordinator.postponesRemainingInCurrentCycle,
            maxPerBreak: coordinator.maxPostponesPerBreak
        )
        menu.addItem(p5)

        if coordinator.settings.allowAdvanceSkip {
            let skip = makeItem(
                MenuBarStateFormatter.contextMenuAdvanceSkipTitle(
                    remaining: coordinator.advanceSkipsRemainingToday
                ),
                action: #selector(menuAdvanceSkip)
            )
            skip.isEnabled = presentation.canAdvanceSkip && coordinator.canAdvanceSkipToday
            skip.toolTip = MenuBarStateFormatter.advanceSkipHelpText(
                remaining: coordinator.advanceSkipsRemainingToday,
                isStateEligible: presentation.canAdvanceSkip,
                isHardcoreLocked: coordinator.settings.skipDifficulty == .hardcore
            )
            menu.addItem(skip)
        }

        if let decision = coordinator.lastNaturalBreakDecision {
            menu.addItem(makeItem(decision.undoLabel, action: #selector(menuUndoNatural)))
        }

        menu.addItem(.separator())
        if presentation.showsResume {
            menu.addItem(makeItem("Resume Standoo", action: #selector(menuResume)))
        } else {
            let pause30 = makeItem("Pause for 30m", action: #selector(menuPause30))
            pause30.isEnabled = presentation.canPause
            menu.addItem(pause30)

            let pauseIndef = makeItem("Pause Indefinitely", action: #selector(menuPauseIndef))
            pauseIndef.isEnabled = presentation.canPause
            menu.addItem(pauseIndef)
        }

        let restartItem = makeItem("Restart Cycle", action: #selector(menuRestart))
        restartItem.isEnabled = presentation.canRestartCycle
        menu.addItem(restartItem)

        menu.addItem(.separator())
        menu.addItem(makeItem("Stats & Screen Score…", action: #selector(menuOpenStats)))
        menu.addItem(makeItem("Settings…", action: #selector(menuOpenSettings), key: ","))
        menu.addItem(.separator())
        if let updateVersion = coordinator.updater.availableUpdateVersion {
            menu.addItem(makeItem("Download Standoo v\(updateVersion.description)…", action: #selector(menuOpenUpdate)))
        } else {
            menu.addItem(makeItem("Check for Updates…", action: #selector(menuCheckForUpdates)))
        }
        menu.addItem(makeItem("Export Diagnostics…", action: #selector(menuExportDiagnostics)))
        menu.addItem(makeItem("Send Feedback…", action: #selector(menuSendFeedback)))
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
    @objc private func menuCheckForUpdates() { coordinator.checkForUpdates(userInitiated: true) }
    @objc private func menuOpenUpdate() { coordinator.updater.openAvailableUpdate() }
    @objc private func menuExportDiagnostics() { coordinator.exportDiagnostics() }
    @objc private func menuSendFeedback() { coordinator.openFeedbackPage() }
    @objc private func menuQuit() { coordinator.quitApp() }
}
