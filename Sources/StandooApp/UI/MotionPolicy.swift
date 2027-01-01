import AppKit
import Combine
import Foundation
import StandooCore

/// Centralized motion policy combining macOS Reduce Motion and Standoo's in-app Pause Animations preference.
@MainActor
final class MotionPolicy: ObservableObject {
    static let shared = MotionPolicy()

    @Published private(set) var systemReduceMotion: Bool {
        didSet { updateEffectiveState() }
    }

    @Published var pauseAnimations: Bool = false {
        didSet { updateEffectiveState() }
    }

    @Published private(set) var shouldReduceMotion: Bool = false

    private var state: MotionPolicyState
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        let initialSystem = AccessibilityMotionMonitor.shared.isReduceMotionEnabled
            || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        self.state = MotionPolicyState(systemReduceMotion: initialSystem, pauseAnimations: false)
        self.systemReduceMotion = initialSystem
        self.shouldReduceMotion = self.state.shouldReduceMotion

        AccessibilityMotionMonitor.shared.$isReduceMotionEnabled
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if self.systemReduceMotion != enabled {
                    self.systemReduceMotion = enabled
                }
            }
            .store(in: &cancellables)
    }

    private func updateEffectiveState() {
        let next = MotionPolicyState(
            systemReduceMotion: systemReduceMotion,
            pauseAnimations: pauseAnimations
        )
        state = next
        if shouldReduceMotion != next.shouldReduceMotion {
            shouldReduceMotion = next.shouldReduceMotion
        }
    }

    /// Returns true if animations should be reduced or paused based on system setting, SwiftUI environment, or user preference.
    func shouldReduceMotion(environmentReduceMotion: Bool = false, pauseAnimations: Bool = false) -> Bool {
        state.resolvedShouldReduceMotion(
            environmentReduceMotion: environmentReduceMotion,
            pauseAnimationsOverride: pauseAnimations
        ) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
