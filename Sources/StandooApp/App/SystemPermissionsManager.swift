import AppKit
import ApplicationServices
import CoreGraphics
import EventKit
import Foundation
import Observation
import StandooCore

public enum AutomationPermissionState: Equatable {
    case granted
    case denied
    case notDetermined
    case targetNotRunning
    case unknown
}

public enum AutomationAggregateState: Equatable {
    case granted
    case denied
    case notDetermined
    case noneConfigured
}

@MainActor
@Observable
public final class SystemPermissionsManager {
    public private(set) var screenRecordingGranted: Bool = false
    public private(set) var calendarState: CalendarPermissionState = .notDetermined
    public private(set) var automationStatuses: [String: AutomationPermissionState] = [:]
    public private(set) var deniedAutomationBundleIDs: Set<String> = []
    public private(set) var launchAtLoginStatus: LaunchAtLoginStatus = .notRegistered
    public var launchAtLoginMessage: String?

    @ObservationIgnored private let probeQueue = DispatchQueue(label: "com.lovgeb.Standoo.permissionsProbe", qos: .utility)
    @ObservationIgnored private var browserPreferencesProvider: (() -> [BrowserTrackingPreference])?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    public init() {
        refreshSyncStatuses()
        observeSystemNotifications()
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func bind(browserPreferencesProvider: @escaping () -> [BrowserTrackingPreference]) {
        self.browserPreferencesProvider = browserPreferencesProvider
        refreshAll()
    }

    public var aggregateAutomationState: AutomationAggregateState {
        if !deniedAutomationBundleIDs.isEmpty || automationStatuses.values.contains(.denied) {
            return .denied
        }
        if automationStatuses.values.contains(.granted) {
            return .granted
        }
        if automationStatuses.isEmpty {
            return .noneConfigured
        }
        return .notDetermined
    }

    public func refreshAll(browserPreferences: [BrowserTrackingPreference]? = nil) {
        refreshSyncStatuses()
        let browsers = browserPreferences ?? browserPreferencesProvider?() ?? []
        refreshAutomationStatuses(for: browsers)
    }

    public func refreshSyncStatuses() {
        screenRecordingGranted = CGPreflightScreenCaptureAccess()
        calendarState = CalendarMonitor.shared.permissionState
        launchAtLoginStatus = LaunchAtLoginManager.currentStatus()
        if let statusMsg = launchAtLoginStatus.statusDescription {
            launchAtLoginMessage = statusMsg
        } else if launchAtLoginStatus == .enabled {
            launchAtLoginMessage = nil
        }
    }

    public static let screenRecordingRelaunchShortGuidance =
        "Relaunch Standoo after allowing in System Settings"
    public static let screenRecordingRelaunchGuidance =
        "macOS requires relaunching Standoo after enabling Screen Recording in System Settings."

    public func requestScreenRecordingAccess() {
        _ = CGRequestScreenCaptureAccess()
        screenRecordingGranted = CGPreflightScreenCaptureAccess()
        if !screenRecordingGranted {
            openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        }
    }

    public func requestCalendarAccess(onGranted: (() -> Void)? = nil) {
        refreshSyncStatuses()
        switch calendarState {
        case .notDetermined:
            CalendarMonitor.shared.requestAccess { [weak self] _ in
                Task { @MainActor in
                    let updatedState = CalendarMonitor.shared.permissionState
                    self?.calendarState = updatedState
                    if updatedState == .granted {
                        onGranted?()
                    }
                }
            }
        case .denied, .restricted:
            openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        case .granted:
            onGranted?()
        }
    }

    @discardableResult
    public func setLaunchAtLogin(_ enabled: Bool) -> Bool {
        let result = LaunchAtLoginManager.setEnabled(enabled)
        switch result {
        case .success(let status):
            launchAtLoginStatus = status
            launchAtLoginMessage = status.statusDescription
            return status.isEffectivelyEnabled
        case .failure(let error):
            launchAtLoginStatus = LaunchAtLoginManager.currentStatus()
            launchAtLoginMessage = error.errorDescription
            return launchAtLoginStatus.isEffectivelyEnabled
        }
    }

    public func recordAutomationDenied(bundleID: String) {
        deniedAutomationBundleIDs.insert(bundleID)
        automationStatuses[bundleID] = .denied
    }

    public func recordAutomationSucceeded(bundleID: String) {
        deniedAutomationBundleIDs.remove(bundleID)
        automationStatuses[bundleID] = .granted
    }

    public func retryAutomation(for bundleID: String? = nil) {
        if let bundleID {
            deniedAutomationBundleIDs.remove(bundleID)
            ActiveUsageTracker.shared.resetBackoff(for: bundleID)
        } else {
            deniedAutomationBundleIDs.removeAll()
            ActiveUsageTracker.shared.resetAllBackoffs()
        }
        refreshAll()
    }

    public func refreshAutomationStatuses(for browsers: [BrowserTrackingPreference]) {
        let targetBundleIDs = Array(
            Set(browsers.filter { $0.isEnabled }.map { $0.bundleIdentifier })
                .union(deniedAutomationBundleIDs)
        )
        guard !targetBundleIDs.isEmpty else {
            automationStatuses = [:]
            return
        }

        let deniedSnapshot = deniedAutomationBundleIDs
        probeQueue.async { [weak self] in
            var results: [String: AutomationPermissionState] = [:]
            for bundleID in targetBundleIDs {
                let probed = Self.probeAutomationPermission(bundleIdentifier: bundleID)
                if probed == .denied || (probed != .granted && deniedSnapshot.contains(bundleID)) {
                    results[bundleID] = .denied
                } else {
                    results[bundleID] = probed
                }
            }
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.automationStatuses = results
                for (bid, state) in results {
                    if state == .granted {
                        self.deniedAutomationBundleIDs.remove(bid)
                    } else if state == .denied {
                        self.deniedAutomationBundleIDs.insert(bid)
                    }
                }
            }
        }
    }

    public func openSystemSettings(_ urlString: String) {
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    private func observeSystemNotifications() {
        let activeObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                ActiveUsageTracker.shared.resetAllBackoffs()
                self?.refreshAll()
            }
        }
        let calObs = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.calendarState = CalendarMonitor.shared.permissionState
            }
        }
        observers = [activeObs, calObs]
    }

    /// Runs off the main thread with askUserIfNeeded = false so Settings never prompts unexpectedly.
    private nonisolated static func probeAutomationPermission(bundleIdentifier: String) -> AutomationPermissionState {
        let descriptor = NSAppleEventDescriptor(bundleIdentifier: bundleIdentifier)
        guard let aeDesc = descriptor.aeDesc else {
            return .unknown
        }
        let status = AEDeterminePermissionToAutomateTarget(
            aeDesc,
            AEEventClass(typeWildCard),
            AEEventID(typeWildCard),
            false
        )
        switch status {
        case 0:  // noErr
            return .granted
        case -1743:  // errAEEventNotPermitted
            return .denied
        case -1744:  // errAEEventWouldRequireUserConsent
            return .notDetermined
        case -600:  // procNotFound
            return .targetNotRunning
        default:
            return .unknown
        }
    }
}
