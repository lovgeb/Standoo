import Foundation

public struct MeetingHardwareSnapshot: Equatable {
    public var activeMicUIDs: [String]
    public var activeMicProcessBundleIDs: Set<String>
    public var hasUnattributedMicProcess: Bool
    public var isCameraActive: Bool

    public init(
        activeMicUIDs: [String] = [],
        activeMicProcessBundleIDs: Set<String> = [],
        hasUnattributedMicProcess: Bool = false,
        isCameraActive: Bool = false
    ) {
        self.activeMicUIDs = activeMicUIDs
        self.activeMicProcessBundleIDs = activeMicProcessBundleIDs
        self.hasUnattributedMicProcess = hasUnattributedMicProcess
        self.isCameraActive = isCameraActive
    }
}

public protocol MeetingHardwareBackend: AnyObject {
    func setAudioMonitoringEnabled(_ enabled: Bool)
    func setCameraMonitoringEnabled(_ enabled: Bool)
    func setDeviceListObservationEnabled(_ enabled: Bool)
    func refreshHardwareState()
}

/// Pure-Foundation coordinator for event-driven meeting hardware listener gating,
/// cached snapshot storage, and hot-plug/wake refresh lifecycle.
public final class MeetingMonitorStateController {
    private let lock = NSLock()
    private weak var backend: MeetingHardwareBackend?
    private var snapshot = MeetingHardwareSnapshot()
    private var pauseDuringMeetings: Bool = false
    private var pauseOnCameraOnly: Bool = false
    private var deviceListObserverCount: Int = 0

    public init(backend: MeetingHardwareBackend? = nil) {
        self.backend = backend
    }

    public func attachBackend(_ backend: MeetingHardwareBackend) {
        lock.lock()
        self.backend = backend
        lock.unlock()
    }

    public var currentSnapshot: MeetingHardwareSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    public var isAudioMonitoringActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pauseDuringMeetings
    }

    public var isCameraMonitoringActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pauseDuringMeetings && pauseOnCameraOnly
    }

    public func configure(pauseDuringMeetings: Bool, pauseOnCameraOnly: Bool) {
        lock.lock()
        let prevAudio = self.pauseDuringMeetings
        let prevCamera = self.pauseDuringMeetings && self.pauseOnCameraOnly
        self.pauseDuringMeetings = pauseDuringMeetings
        self.pauseOnCameraOnly = pauseOnCameraOnly
        let nextAudio = pauseDuringMeetings
        let nextCamera = pauseDuringMeetings && pauseOnCameraOnly
        if !nextAudio {
            snapshot.activeMicUIDs = []
            snapshot.activeMicProcessBundleIDs = []
            snapshot.hasUnattributedMicProcess = false
        }
        if !nextCamera {
            snapshot.isCameraActive = false
        }
        let shouldObserveDeviceList = nextAudio || deviceListObserverCount > 0
        let backendRef = backend
        lock.unlock()

        if prevAudio != nextAudio {
            backendRef?.setAudioMonitoringEnabled(nextAudio)
        }
        if prevCamera != nextCamera {
            backendRef?.setCameraMonitoringEnabled(nextCamera)
        }
        backendRef?.setDeviceListObservationEnabled(shouldObserveDeviceList)
    }

    public func beginObservingDeviceList() {
        lock.lock()
        deviceListObserverCount += 1
        let shouldEnable = pauseDuringMeetings || deviceListObserverCount > 0
        let backendRef = backend
        lock.unlock()

        backendRef?.setDeviceListObservationEnabled(shouldEnable)
    }

    public func endObservingDeviceList() {
        lock.lock()
        deviceListObserverCount = max(0, deviceListObserverCount - 1)
        let shouldEnable = pauseDuringMeetings || deviceListObserverCount > 0
        let backendRef = backend
        lock.unlock()

        backendRef?.setDeviceListObservationEnabled(shouldEnable)
    }

    public func updateAudioState(
        activeMicUIDs: [String],
        activeMicProcessBundleIDs: Set<String> = [],
        hasUnattributedMicProcess: Bool = false
    ) {
        lock.lock()
        if pauseDuringMeetings {
            snapshot.activeMicUIDs = activeMicUIDs
            snapshot.activeMicProcessBundleIDs = activeMicProcessBundleIDs
            snapshot.hasUnattributedMicProcess = hasUnattributedMicProcess
        } else {
            snapshot.activeMicUIDs = []
            snapshot.activeMicProcessBundleIDs = []
            snapshot.hasUnattributedMicProcess = false
        }
        lock.unlock()
    }

    public func updateCameraState(isCameraActive: Bool) {
        lock.lock()
        if pauseDuringMeetings && pauseOnCameraOnly {
            snapshot.isCameraActive = isCameraActive
        } else {
            snapshot.isCameraActive = false
        }
        lock.unlock()
    }

    public func handleWakeOrHotPlug() {
        lock.lock()
        let shouldRefresh = pauseDuringMeetings || deviceListObserverCount > 0
        let backendRef = backend
        lock.unlock()

        if shouldRefresh {
            backendRef?.refreshHardwareState()
        }
    }
}

/// Pure-Foundation, lock-protected cache and refresh-coalescing controller for audio input device lists.
/// Enables O(1) non-blocking snapshot reads while deduplicating concurrent background refreshes.
public final class AudioDeviceCacheController<Device: Equatable>: @unchecked Sendable {
    public struct ReadResult: Equatable {
        public let devices: [Device]
        public let shouldScheduleRefresh: Bool

        public init(devices: [Device], shouldScheduleRefresh: Bool) {
            self.devices = devices
            self.shouldScheduleRefresh = shouldScheduleRefresh
        }
    }

    private let lock = NSLock()
    private var cachedDevices: [Device] = []
    private var isRefreshPending: Bool = false
    private var hasLoadedOnce: Bool = false

    public init() {}

    /// Returns cached devices immediately in O(1) time. When not yet populated and no refresh is already pending,
    /// sets the pending flag and instructs the caller to schedule a single asynchronous refresh.
    public func readCachedOrRequestRefresh() -> ReadResult {
        lock.lock()
        defer { lock.unlock() }

        let shouldSchedule = !hasLoadedOnce && cachedDevices.isEmpty && !isRefreshPending
        if shouldSchedule {
            isRefreshPending = true
        }
        return ReadResult(devices: cachedDevices, shouldScheduleRefresh: shouldSchedule)
    }

    /// Marks a refresh as scheduled if one is not already pending.
    /// Returns `true` if the caller should proceed with scanning; `false` if a pending scan already covers it.
    public func markRefreshScheduledIfNeeded() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if isRefreshPending {
            return false
        }
        isRefreshPending = true
        return true
    }

    /// Clears the pending flag when the background refresh actually starts running,
    /// allowing any subsequent request after scan start to schedule a follow-up scan.
    public func beginRefresh() {
        lock.lock()
        isRefreshPending = false
        lock.unlock()
    }

    /// Stores a fresh device snapshot and returns `true` only when the list changed.
    public func updateDevices(_ devices: [Device]) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let changed = (cachedDevices != devices)
        cachedDevices = devices
        hasLoadedOnce = true
        return changed
    }

    /// Returns the latest cached snapshot under lock.
    public func latestDevices() -> [Device] {
        lock.lock()
        defer { lock.unlock() }
        return cachedDevices
    }
}
