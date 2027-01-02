import AppKit
import Foundation
import Observation
import StandooCore
import SwiftUI

/// Centralized motion policy combining macOS Reduce Motion and Standoo's in-app Pause Animations preference.
@MainActor
@Observable
final class MotionPolicy {
    static let shared = MotionPolicy()

    private(set) var systemReduceMotion: Bool {
        didSet { updateEffectiveState() }
    }

    var pauseAnimations: Bool = false {
        didSet { updateEffectiveState() }
    }

    private(set) var shouldReduceMotion: Bool = false

    @ObservationIgnored private var state: MotionPolicyState
    @ObservationIgnored private nonisolated(unsafe) var observer: NSObjectProtocol?

    private init() {
        let initialSystem = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let initialState = MotionPolicyState(systemReduceMotion: initialSystem, pauseAnimations: false)
        self.state = initialState
        self.systemReduceMotion = initialSystem
        self.shouldReduceMotion = initialState.shouldReduceMotion

        self.observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateSystemReduceMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            }
        }
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    func updateSystemReduceMotion(_ enabled: Bool) {
        if systemReduceMotion != enabled {
            systemReduceMotion = enabled
        }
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

// MARK: - Shared RepeatForever Motion Modifier (WCAG 2.2 SC 2.2.2)

/// Starts a repeating animation when motion is allowed and cancels it inside a
/// disabled-animation `Transaction` the moment motion is paused or reduced.
struct RepeatForeverMotionModifier: ViewModifier {
    @Binding var isActive: Bool
    let isEnabled: Bool
    let animation: Animation

    func body(content: Content) -> some View {
        content
            .onAppear {
                syncMotion(enabled: isEnabled)
            }
            .onChange(of: isEnabled) { _, enabled in
                syncMotion(enabled: enabled)
            }
            .onDisappear {
                resetWithoutAnimation()
            }
    }

    private func syncMotion(enabled: Bool) {
        if enabled {
            withAnimation(animation.repeatForever(autoreverses: true)) {
                isActive = true
            }
        } else {
            resetWithoutAnimation()
        }
    }

    private func resetWithoutAnimation() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isActive = false
        }
    }
}

extension View {
    func repeatForeverMotion(
        isActive: Binding<Bool>,
        isEnabled: Bool,
        animation: Animation
    ) -> some View {
        modifier(
            RepeatForeverMotionModifier(
                isActive: isActive,
                isEnabled: isEnabled,
                animation: animation
            )
        )
    }
}
