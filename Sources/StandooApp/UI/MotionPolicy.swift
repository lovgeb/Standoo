import AppKit
import Foundation
import Observation

/// Centralized motion policy combining macOS Reduce Motion and Standoo's in-app Pause Animations preference.
@MainActor
@Observable
final class MotionPolicy {
    static let shared = MotionPolicy()

    private(set) var systemReduceMotion: Bool

    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        self.systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        self.observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        }
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    /// Returns true if animations should be reduced or paused based on system setting, SwiftUI environment, or user preference.
    func shouldReduceMotion(environmentReduceMotion: Bool = false, pauseAnimations: Bool = false) -> Bool {
        environmentReduceMotion || systemReduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || pauseAnimations
    }
}
