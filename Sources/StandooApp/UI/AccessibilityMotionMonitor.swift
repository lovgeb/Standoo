import AppKit
import Observation
import SwiftUI

/// Tracks macOS accessibility motion and transparency preferences using both
/// NSWorkspace notifications and a 60.0s fallback polling timer (per LookAway v2.5.2).
@MainActor
@Observable
final class AccessibilityMotionMonitor {
    static let shared = AccessibilityMotionMonitor()

    private(set) var isReduceMotionEnabled: Bool
    private(set) var isReduceTransparencyEnabled: Bool
    private(set) var isIncreaseContrastEnabled: Bool
    private(set) var isDifferentiateWithoutColorEnabled: Bool

    static let fallbackPollingInterval: TimeInterval = 60.0
    private static let universalAccessSuite = "com.apple.universalaccess"
    private static let reduceTransparencyDefaultsKey = "reduceTransparency"

    @ObservationIgnored private nonisolated(unsafe) var workspaceObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var pollingTimer: Timer?

    init() {
        let initial = Self.readSystemPreferences()
        self.isReduceMotionEnabled = initial.reduceMotion
        self.isReduceTransparencyEnabled = initial.reduceTransparency
        self.isIncreaseContrastEnabled = initial.increaseContrast
        self.isDifferentiateWithoutColorEnabled = initial.differentiateWithoutColor

        startObservers()
    }

    deinit {
        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        pollingTimer?.invalidate()
    }

    /// Forces an immediate refresh from NSWorkspace and `com.apple.universalaccess`.
    func refreshNow() {
        let state = Self.readSystemPreferences()
        if isReduceMotionEnabled != state.reduceMotion {
            isReduceMotionEnabled = state.reduceMotion
        }
        MotionPolicy.shared.updateSystemReduceMotion(state.reduceMotion)
        if isReduceTransparencyEnabled != state.reduceTransparency {
            isReduceTransparencyEnabled = state.reduceTransparency
        }
        if isIncreaseContrastEnabled != state.increaseContrast {
            isIncreaseContrastEnabled = state.increaseContrast
        }
        if isDifferentiateWithoutColorEnabled != state.differentiateWithoutColor {
            isDifferentiateWithoutColorEnabled = state.differentiateWithoutColor
        }
    }

    func animation(_ standard: Animation, fallback: Animation? = nil) -> Animation? {
        MotionTokens.resolved(standard, reduceMotion: MotionPolicy.shared.shouldReduceMotion, fallback: fallback)
    }

    func spring(_ spec: MotionTokens.SpringSpec, fallback: Animation? = nil) -> Animation? {
        MotionTokens.resolved(spec, reduceMotion: MotionPolicy.shared.shouldReduceMotion, fallback: fallback)
    }

    /// Returns the indicator transition duration mirroring LookAway's 9-grid accessibility switch.
    var indicatorTransitionDuration: Double {
        MotionPolicy.shared.shouldReduceMotion ? 0.6 : 0.15
    }

    private func startObservers() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }

        let timer = Timer(
            timeInterval: Self.fallbackPollingInterval,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollingTimer = timer
    }

    private struct SystemPreferenceSnapshot: Sendable {
        let reduceMotion: Bool
        let reduceTransparency: Bool
        let increaseContrast: Bool
        let differentiateWithoutColor: Bool
    }

    private static func readSystemPreferences() -> SystemPreferenceSnapshot {
        let workspace = NSWorkspace.shared
        let uaDefaults = UserDefaults(suiteName: universalAccessSuite)
        let defaultsReduceTransparency = uaDefaults?.bool(forKey: reduceTransparencyDefaultsKey) ?? false

        return SystemPreferenceSnapshot(
            reduceMotion: workspace.accessibilityDisplayShouldReduceMotion,
            reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency || defaultsReduceTransparency,
            increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
            differentiateWithoutColor: workspace.accessibilityDisplayShouldDifferentiateWithoutColor
        )
    }
}
