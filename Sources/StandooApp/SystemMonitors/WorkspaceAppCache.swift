import AppKit
import Foundation

public struct WorkspaceAppSnapshot: Equatable, Sendable {
    public let frontmostPID: pid_t?
    public let frontmostBundleID: String?
    public let frontmostAppName: String?
    public let runningBundleIDs: Set<String>
    public let pidToBundleID: [pid_t: String]

    public init(
        frontmostPID: pid_t? = nil,
        frontmostBundleID: String? = nil,
        frontmostAppName: String? = nil,
        runningBundleIDs: Set<String> = [],
        pidToBundleID: [pid_t: String] = [:]
    ) {
        self.frontmostPID = frontmostPID
        self.frontmostBundleID = frontmostBundleID
        self.frontmostAppName = frontmostAppName
        self.runningBundleIDs = runningBundleIDs
        self.pidToBundleID = pidToBundleID
    }
}

/// Shared `@MainActor` cache of running and frontmost macOS applications driven by
/// `NSWorkspace.shared.notificationCenter` so monitors never poll `runningApplications` every tick.
@MainActor
public final class WorkspaceAppCache {
    public static let shared = WorkspaceAppCache()

    public private(set) var snapshot: WorkspaceAppSnapshot

    private nonisolated static let snapshotLock = NSLock()
    private nonisolated(unsafe) static var _threadSafeSnapshot = WorkspaceAppSnapshot()

    public nonisolated static var threadSafeSnapshot: WorkspaceAppSnapshot {
        snapshotLock.lock()
        defer { snapshotLock.unlock() }
        return _threadSafeSnapshot
    }

    private var frontmostPID: pid_t?
    private var frontmostBundleID: String?
    private var frontmostAppName: String?
    private var pidToBundleID: [pid_t: String] = [:]
    private var frontmostChangeObservers: [(WorkspaceAppSnapshot) -> Void] = []
    private nonisolated(unsafe) var workspaceObservers: [NSObjectProtocol] = []

    private init() {
        self.snapshot = WorkspaceAppSnapshot()
        resync()
        registerObservers()
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
    }

    public func addFrontmostChangeObserver(_ observer: @escaping (WorkspaceAppSnapshot) -> Void) {
        frontmostChangeObservers.append(observer)
    }

    public func resync() {
        var map: [pid_t: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let bid = app.bundleIdentifier {
                map[app.processIdentifier] = bid
            }
        }
        pidToBundleID = map

        let front = NSWorkspace.shared.frontmostApplication
        frontmostPID = front?.processIdentifier
        frontmostBundleID = front?.bundleIdentifier
        frontmostAppName = front?.localizedName
        if let front, let bid = front.bundleIdentifier {
            pidToBundleID[front.processIdentifier] = bid
        }
        rebuildSnapshot()
    }

    private func registerObservers() {
        let center = NSWorkspace.shared.notificationCenter

        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                let bid = app.bundleIdentifier
                Task { @MainActor [weak self] in
                    self?.handleDidLaunch(pid: pid, bundleID: bid)
                }
            }
        )

        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                Task { @MainActor [weak self] in
                    self?.handleDidTerminate(pid: pid)
                }
            }
        )

        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                let bid = app.bundleIdentifier
                let name = app.localizedName
                Task { @MainActor [weak self] in
                    self?.handleDidActivate(pid: pid, bundleID: bid, name: name)
                }
            }
        )

        workspaceObservers.append(
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.resync()
                }
            }
        )
    }

    private func handleDidLaunch(pid: pid_t, bundleID: String?) {
        if let bundleID {
            pidToBundleID[pid] = bundleID
            rebuildSnapshot()
        }
    }

    private func handleDidTerminate(pid: pid_t) {
        pidToBundleID.removeValue(forKey: pid)
        let frontChanged = (frontmostPID == pid)
        if frontChanged {
            let front = NSWorkspace.shared.frontmostApplication
            frontmostPID = front?.processIdentifier
            frontmostBundleID = front?.bundleIdentifier
            frontmostAppName = front?.localizedName
        }
        rebuildSnapshot()
        if frontChanged {
            notifyFrontmostChanged()
        }
    }

    private func handleDidActivate(pid: pid_t, bundleID: String?, name: String?) {
        let changed = (frontmostPID != pid || frontmostBundleID != bundleID)
        frontmostPID = pid
        frontmostBundleID = bundleID
        frontmostAppName = name
        if let bundleID {
            pidToBundleID[pid] = bundleID
        }
        rebuildSnapshot()
        if changed {
            notifyFrontmostChanged()
        }
    }

    private func rebuildSnapshot() {
        let next = WorkspaceAppSnapshot(
            frontmostPID: frontmostPID,
            frontmostBundleID: frontmostBundleID,
            frontmostAppName: frontmostAppName,
            runningBundleIDs: Set(pidToBundleID.values),
            pidToBundleID: pidToBundleID
        )
        snapshot = next
        Self.snapshotLock.lock()
        Self._threadSafeSnapshot = next
        Self.snapshotLock.unlock()
    }

    private func notifyFrontmostChanged() {
        let current = snapshot
        for observer in frontmostChangeObservers {
            observer(current)
        }
    }
}
