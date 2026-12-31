import AppKit
import CoreGraphics
import Foundation

public final class IdleAndInputMonitor {
    public static let shared = IdleAndInputMonitor()

    public private(set) var isScreenLocked: Bool = false
    public private(set) var isSystemAsleep: Bool = false

    private var lastInternalShortcutDate: Date = .distantPast
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    private init() {
        registerObservers()
    }

    deinit {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        let distCenter = DistributedNotificationCenter.default()
        for observer in distributedObservers {
            distCenter.removeObserver(observer)
        }
    }

    /// Prevents Standoo's own global keyboard shortcuts from holding back a break as "typing".
    public func markInternalShortcutFired() {
        lastInternalShortcutDate = Date()
    }

    public func currentIdleSeconds() -> Double {
        let eventTypes: [CGEventType] = [
            .mouseMoved,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown,
            .leftMouseDragged,
            .rightMouseDragged,
            .scrollWheel,
            .keyDown,
            .flagsChanged
        ]
        var minIdle = Double.greatestFiniteMagnitude
        for type in eventTypes {
            let secs = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
            if secs >= 0 && secs < minIdle {
                minIdle = secs
            }
        }
        return minIdle.isFinite ? minIdle : 0
    }

    public func isCurrentlyTyping() -> Bool {
        if Date().timeIntervalSince(lastInternalShortcutDate) < 2.0 {
            return false
        }
        let keyIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        return keyIdle >= 0 && keyIdle < 2.2
    }

    public func isCurrentlyDragging() -> Bool {
        let pressed = NSEvent.pressedMouseButtons != 0
        let dragIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDragged)
        return pressed || (dragIdle >= 0 && dragIdle < 0.8)
    }

    private func registerObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.isSystemAsleep = true
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.isSystemAsleep = false
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.isSystemAsleep = true
            }
        )
        workspaceObservers.append(
            wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.isSystemAsleep = false
            }
        )

        let distCenter = DistributedNotificationCenter.default()
        distributedObservers.append(
            distCenter.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                self?.isScreenLocked = true
            }
        )
        distributedObservers.append(
            distCenter.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                self?.isScreenLocked = false
                self?.isSystemAsleep = false
            }
        )
    }
}
