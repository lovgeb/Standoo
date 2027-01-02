import AppKit
import Combine
import CoreAudio
import CoreMediaIO
import StandooCore

public struct AudioInputDeviceInfo: Identifiable, Equatable, Sendable {
    public let uid: String
    public let name: String

    public var id: String { uid }
}

public struct MeetingDetectionStatus {
    public let isMicActive: Bool
    public let activeMicUIDs: [String]
    public let activeMicNamesByUID: [String: String]
    public let activeMicProcessBundleIDs: Set<String>
    public let hasUnattributedMicProcess: Bool
    public let isCameraActive: Bool
    public let activeMeetingAppName: String?
    public let activeMeetingBundleID: String?

    public init(
        isMicActive: Bool,
        activeMicUIDs: [String],
        activeMicNamesByUID: [String: String] = [:],
        activeMicProcessBundleIDs: Set<String> = [],
        hasUnattributedMicProcess: Bool = false,
        isCameraActive: Bool,
        activeMeetingAppName: String?,
        activeMeetingBundleID: String?
    ) {
        self.isMicActive = isMicActive
        self.activeMicUIDs = activeMicUIDs
        self.activeMicNamesByUID = activeMicNamesByUID
        self.activeMicProcessBundleIDs = activeMicProcessBundleIDs
        self.hasUnattributedMicProcess = hasUnattributedMicProcess
        self.isCameraActive = isCameraActive
        self.activeMeetingAppName = activeMeetingAppName
        self.activeMeetingBundleID = activeMeetingBundleID
    }
}

public final class MeetingMonitor: MeetingHardwareBackend {
    public static let shared = MeetingMonitor()

    public static let knownMeetingBundleIDs: [String: String] = [
        "us.zoom.xos": "Zoom",
        "com.microsoft.teams": "Microsoft Teams",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.apple.FaceTime": "FaceTime",
        "com.cisco.webexmeetingsapp": "Webex",
        "com.tencent.meeting": "Tencent Meeting",
        "com.alibaba.DingTalkMac": "DingTalk",
        "com.electron.lark": "Lark",
        "com.bytedance.feishu": "Feishu",
        "com.tinyspeck.slackmacgap": "Slack",
        "com.hnc.Discord": "Discord",
        "com.skype.skype": "Skype",
        "co.around.mac": "Around",
        "app.tuple.app": "Tuple"
    ]

    public static let knownMeetingApps: [(bundleID: String, name: String)] =
        knownMeetingBundleIDs
        .map { (bundleID: $0.key, name: $0.value) }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    private let halQueue = DispatchQueue(label: "com.lovgeb.Standoo.meetingMonitor.hal", qos: .utility)
    private let stateController = MeetingMonitorStateController()
    private let processResolver = ProcessBundleResolver()
    private let deviceCacheController = AudioDeviceCacheController<AudioInputDeviceInfo>()
    private let audioDevicesSubject = CurrentValueSubject<[AudioInputDeviceInfo], Never>([])

    // Accessed exclusively on halQueue (never while holding any lock).
    private var isAudioMonitoringEnabled = false
    private var isCameraMonitoringEnabled = false
    private var isDeviceListObservationEnabled = false
    private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
    private var deviceRunningListeners: [AudioDeviceID: (address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)] = [:]
    private var processListListenerBlock: AudioObjectPropertyListenerBlock?
    private var processInputListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var cmioDevicesListenerBlock: CMIOObjectPropertyListenerBlock?
    private var cmioDeviceRunningListeners: [CMIOObjectID: CMIOObjectPropertyListenerBlock] = [:]

    private var wakeObserver: NSObjectProtocol?

    public var audioInputDevicesPublisher: AnyPublisher<[AudioInputDeviceInfo], Never> {
        audioDevicesSubject.eraseToAnyPublisher()
    }

    private init() {
        stateController.attachBackend(self)
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.stateController.handleWakeOrHotPlug()
        }
    }

    deinit {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        halQueue.sync {
            removeAllAudioListenersOnHALQueue()
            removeAllCameraListenersOnHALQueue()
        }
    }

    public func configureMonitoring(pauseDuringMeetings: Bool, pauseOnCameraOnly: Bool) {
        stateController.configure(
            pauseDuringMeetings: pauseDuringMeetings,
            pauseOnCameraOnly: pauseOnCameraOnly
        )
    }

    public func beginObservingAudioDevices() {
        stateController.beginObservingDeviceList()
    }

    public func endObservingAudioDevices() {
        stateController.endObservingDeviceList()
    }

    /// Reads cached hardware state in O(1) with zero synchronous CoreAudio or CoreMediaIO IPC.
    @MainActor
    public func detectStatus(excludedBundleIDs: Set<String> = []) -> MeetingDetectionStatus {
        detectStatus(workspace: WorkspaceAppCache.shared.snapshot, excludedBundleIDs: excludedBundleIDs)
    }

    public func detectStatus(
        workspace: WorkspaceAppSnapshot,
        excludedBundleIDs: Set<String> = []
    ) -> MeetingDetectionStatus {
        let hw = stateController.currentSnapshot
        var matchedAppName: String?
        var matchedBundleID: String?

        let activeKnownMicBid = hw.activeMicProcessBundleIDs
            .sorted()
            .first(where: { !excludedBundleIDs.contains($0) && Self.knownMeetingBundleIDs[$0] != nil })
        if let capturingBid = activeKnownMicBid, let name = Self.knownMeetingBundleIDs[capturingBid] {
            matchedAppName = name
            matchedBundleID = capturingBid
        } else if let frontBid = workspace.frontmostBundleID {
            if !excludedBundleIDs.contains(frontBid), let name = Self.knownMeetingBundleIDs[frontBid] {
                matchedAppName = name
                matchedBundleID = frontBid
            } else {
                matchedAppName = nil
                matchedBundleID = nil
            }
        } else {
            for bid in workspace.runningBundleIDs.sorted() where !excludedBundleIDs.contains(bid) {
                if let name = Self.knownMeetingBundleIDs[bid] {
                    matchedAppName = name
                    matchedBundleID = bid
                    break
                }
            }
        }

        var micNamesByUID: [String: String] = [:]
        if !hw.activeMicUIDs.isEmpty {
            let activeSet = Set(hw.activeMicUIDs)
            for device in deviceCacheController.latestDevices() where activeSet.contains(device.uid) {
                micNamesByUID[device.uid] = device.name
            }
        }

        return MeetingDetectionStatus(
            isMicActive: !hw.activeMicUIDs.isEmpty,
            activeMicUIDs: hw.activeMicUIDs,
            activeMicNamesByUID: micNamesByUID,
            activeMicProcessBundleIDs: hw.activeMicProcessBundleIDs,
            hasUnattributedMicProcess: hw.hasUnattributedMicProcess,
            isCameraActive: hw.isCameraActive,
            activeMeetingAppName: matchedAppName,
            activeMeetingBundleID: matchedBundleID
        )
    }

    public func listAudioInputDevices() -> [AudioInputDeviceInfo] {
        let decision = deviceCacheController.readCachedOrRequestRefresh()
        if decision.shouldScheduleRefresh {
            scheduleAudioDeviceListRefreshOnHALQueue()
        }
        return decision.devices
    }

    private func scheduleAudioDeviceListRefreshOnHALQueue() {
        halQueue.async { [weak self] in
            guard let self else { return }
            self.deviceCacheController.beginRefresh()
            let fresh = self.queryAudioInputDevicesOnCurrentThread()
            self.publishInputDevices(fresh)
        }
    }

    // MARK: - MeetingHardwareBackend

    public func setAudioMonitoringEnabled(_ enabled: Bool) {
        halQueue.async { [weak self] in
            guard let self else { return }
            self.isAudioMonitoringEnabled = enabled
            if enabled {
                self.ensureDevicesListenerOnHALQueue()
                self.refreshAudioDevicesAndListenersOnHALQueue()
                self.refreshProcessListenersOnHALQueue()
                self.recomputeAudioStateOnHALQueue()
            } else {
                self.removeAudioRunningListenersOnHALQueue()
                self.removeProcessListenersOnHALQueue()
                if !self.isDeviceListObservationEnabled {
                    self.removeDevicesListenerOnHALQueue()
                }
                self.stateController.updateAudioState(
                    activeMicUIDs: [],
                    activeMicProcessBundleIDs: [],
                    hasUnattributedMicProcess: false
                )
            }
        }
    }

    public func setCameraMonitoringEnabled(_ enabled: Bool) {
        halQueue.async { [weak self] in
            guard let self else { return }
            self.isCameraMonitoringEnabled = enabled
            if enabled {
                self.ensureCMIODevicesListenerOnHALQueue()
                self.refreshCameraListenersOnHALQueue()
                self.recomputeCameraStateOnHALQueue()
            } else {
                self.removeAllCameraListenersOnHALQueue()
                self.stateController.updateCameraState(isCameraActive: false)
            }
        }
    }

    public func setDeviceListObservationEnabled(_ enabled: Bool) {
        halQueue.async { [weak self] in
            guard let self else { return }
            self.isDeviceListObservationEnabled = enabled
            if enabled {
                self.ensureDevicesListenerOnHALQueue()
                self.refreshAudioDevicesAndListenersOnHALQueue()
            } else if !self.isAudioMonitoringEnabled {
                self.removeDevicesListenerOnHALQueue()
            }
        }
    }

    public func refreshHardwareState() {
        halQueue.async { [weak self] in
            guard let self else { return }
            if self.isDeviceListObservationEnabled || self.isAudioMonitoringEnabled {
                self.refreshAudioDevicesAndListenersOnHALQueue()
            }
            if self.isAudioMonitoringEnabled {
                self.refreshProcessListenersOnHALQueue()
                self.recomputeAudioStateOnHALQueue()
            }
            if self.isCameraMonitoringEnabled {
                self.refreshCameraListenersOnHALQueue()
                self.recomputeCameraStateOnHALQueue()
            }
        }
    }

    // MARK: - CoreAudio Listener Management (halQueue only)

    private func ensureDevicesListenerOnHALQueue() {
        guard devicesListenerBlock == nil else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.refreshAudioDevicesAndListenersOnHALQueue()
            if self.isAudioMonitoringEnabled {
                self.recomputeAudioStateOnHALQueue()
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            halQueue,
            block
        )
        if status == noErr {
            devicesListenerBlock = block
        }
    }

    private func removeDevicesListenerOnHALQueue() {
        guard let block = devicesListenerBlock else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            halQueue,
            block
        )
        devicesListenerBlock = nil
    }

    private func refreshAudioDevicesAndListenersOnHALQueue() {
        let inputDevices = queryAudioInputDevicesOnCurrentThread()
        publishInputDevices(inputDevices)

        guard isAudioMonitoringEnabled else {
            removeAudioRunningListenersOnHALQueue()
            return
        }

        let currentInputIDs = Set(allAudioDeviceIDs().filter { deviceHasInputStreams($0) })

        for (deviceID, entry) in deviceRunningListeners where !currentInputIDs.contains(deviceID) {
            var addr = entry.address
            _ = AudioObjectRemovePropertyListenerBlock(deviceID, &addr, halQueue, entry.block)
            deviceRunningListeners.removeValue(forKey: deviceID)
        }

        for deviceID in currentInputIDs where deviceRunningListeners[deviceID] == nil {
            var inputAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            let useInputScope = AudioObjectHasProperty(deviceID, &inputAddr)
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: useInputScope ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.recomputeAudioStateOnHALQueue()
            }
            if AudioObjectAddPropertyListenerBlock(deviceID, &address, halQueue, block) == noErr {
                deviceRunningListeners[deviceID] = (address: address, block: block)
            }
        }
    }

    private func removeAudioRunningListenersOnHALQueue() {
        for (deviceID, entry) in deviceRunningListeners {
            var addr = entry.address
            _ = AudioObjectRemovePropertyListenerBlock(deviceID, &addr, halQueue, entry.block)
        }
        deviceRunningListeners.removeAll()
    }

    private func refreshProcessListenersOnHALQueue() {
        guard #available(macOS 14.2, *) else { return }

        if processListListenerBlock == nil {
            var listAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                guard let self, self.isAudioMonitoringEnabled else { return }
                self.refreshProcessListenersOnHALQueue()
                self.recomputeAudioStateOnHALQueue()
            }
            if AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &listAddr,
                halQueue,
                block
            ) == noErr {
                processListListenerBlock = block
            }
        }

        let currentProcesses = Set(CoreAudioProcessInspector.allAudioProcessObjectIDs())
        var inputAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        for (procID, block) in processInputListeners where !currentProcesses.contains(procID) {
            _ = AudioObjectRemovePropertyListenerBlock(procID, &inputAddr, halQueue, block)
            processInputListeners.removeValue(forKey: procID)
        }

        for procID in currentProcesses where processInputListeners[procID] == nil {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.recomputeAudioStateOnHALQueue()
            }
            if AudioObjectAddPropertyListenerBlock(procID, &inputAddr, halQueue, block) == noErr {
                processInputListeners[procID] = block
            }
        }
    }

    private func removeProcessListenersOnHALQueue() {
        guard #available(macOS 14.2, *) else { return }
        var inputAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        for (procID, block) in processInputListeners {
            _ = AudioObjectRemovePropertyListenerBlock(procID, &inputAddr, halQueue, block)
        }
        processInputListeners.removeAll()

        if let block = processListListenerBlock {
            var listAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &listAddr,
                halQueue,
                block
            )
            processListListenerBlock = nil
        }
    }

    private func removeAllAudioListenersOnHALQueue() {
        removeAudioRunningListenersOnHALQueue()
        removeProcessListenersOnHALQueue()
        removeDevicesListenerOnHALQueue()
    }

    private func recomputeAudioStateOnHALQueue() {
        guard isAudioMonitoringEnabled else {
            stateController.updateAudioState(
                activeMicUIDs: [],
                activeMicProcessBundleIDs: [],
                hasUnattributedMicProcess: false
            )
            return
        }
        let audioState = queryActiveInputState()
        stateController.updateAudioState(
            activeMicUIDs: audioState.activeMicUIDs,
            activeMicProcessBundleIDs: audioState.activeMicProcessBundleIDs,
            hasUnattributedMicProcess: audioState.hasUnattributedMicProcess
        )
    }

    // MARK: - CoreMediaIO Listener Management (halQueue only)

    private func ensureCMIODevicesListenerOnHALQueue() {
        guard cmioDevicesListenerBlock == nil else { return }
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.isCameraMonitoringEnabled else { return }
            self.refreshCameraListenersOnHALQueue()
            self.recomputeCameraStateOnHALQueue()
        }
        if CMIOObjectAddPropertyListenerBlock(
            CMIOObjectID(kCMIOObjectSystemObject),
            &address,
            halQueue,
            block
        ) == noErr {
            cmioDevicesListenerBlock = block
        }
    }

    private func refreshCameraListenersOnHALQueue() {
        let currentCameras = Set(allCameraDeviceIDs())
        var runningAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )

        for (deviceID, block) in cmioDeviceRunningListeners where !currentCameras.contains(deviceID) {
            _ = CMIOObjectRemovePropertyListenerBlock(deviceID, &runningAddr, halQueue, block)
            cmioDeviceRunningListeners.removeValue(forKey: deviceID)
        }

        for deviceID in currentCameras where cmioDeviceRunningListeners[deviceID] == nil {
            let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.recomputeCameraStateOnHALQueue()
            }
            if CMIOObjectAddPropertyListenerBlock(deviceID, &runningAddr, halQueue, block) == noErr {
                cmioDeviceRunningListeners[deviceID] = block
            }
        }
    }

    private func removeAllCameraListenersOnHALQueue() {
        var runningAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        for (deviceID, block) in cmioDeviceRunningListeners {
            _ = CMIOObjectRemovePropertyListenerBlock(deviceID, &runningAddr, halQueue, block)
        }
        cmioDeviceRunningListeners.removeAll()

        if let block = cmioDevicesListenerBlock {
            var listAddr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            _ = CMIOObjectRemovePropertyListenerBlock(
                CMIOObjectID(kCMIOObjectSystemObject),
                &listAddr,
                halQueue,
                block
            )
            cmioDevicesListenerBlock = nil
        }
    }

    private func recomputeCameraStateOnHALQueue() {
        guard isCameraMonitoringEnabled else {
            stateController.updateCameraState(isCameraActive: false)
            return
        }
        let running = isAnyCameraRunning()
        stateController.updateCameraState(isCameraActive: running)
    }

    // MARK: - CoreAudio / CoreMediaIO Property Queries

    private func publishInputDevices(_ devices: [AudioInputDeviceInfo]) {
        if deviceCacheController.updateDevices(devices) {
            DispatchQueue.main.async { [weak self] in
                self?.audioDevicesSubject.send(devices)
            }
        }
    }

    private func queryAudioInputDevicesOnCurrentThread() -> [AudioInputDeviceInfo] {
        var result: [AudioInputDeviceInfo] = []
        for deviceID in allAudioDeviceIDs() where deviceHasInputStreams(deviceID) {
            guard let uid = stringProperty(for: deviceID, selector: kAudioDevicePropertyDeviceUID) else { continue }
            let name = stringProperty(for: deviceID, selector: kAudioObjectPropertyName) ?? uid
            result.append(AudioInputDeviceInfo(uid: uid, name: name))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private struct ActiveMicInputState {
        let activeMicUIDs: [String]
        let activeMicProcessBundleIDs: Set<String>
        let hasUnattributedMicProcess: Bool
    }

    private func queryActiveInputState() -> ActiveMicInputState {
        let inputDeviceIDs = allAudioDeviceIDs().filter { deviceHasInputStreams($0) }

        if #available(macOS 14.2, *) {
            // Verify at least one process is actually capturing microphone input so duplex headsets
            // playing output-only audio (music/system sound) never trigger meeting detection,
            // and attribute active input processes to their parent bundle IDs.
            let workspace = WorkspaceAppCache.threadSafeSnapshot
            let micProcesses = CoreAudioProcessInspector.queryRunningProcesses(
                direction: .input,
                pidToBundleID: workspace.pidToBundleID,
                runningBundleIDs: workspace.runningBundleIDs,
                resolver: processResolver
            )
            guard micProcesses.hasAnyRunningProcess else {
                return ActiveMicInputState(activeMicUIDs: [], activeMicProcessBundleIDs: [], hasUnattributedMicProcess: false)
            }
            var activeInputScoped: [String] = []
            var activeGlobalFallback: [String] = []
            for deviceID in inputDeviceIDs {
                guard let uid = stringProperty(for: deviceID, selector: kAudioDevicePropertyDeviceUID) else { continue }
                if isAudioDeviceRunning(deviceID, scope: kAudioObjectPropertyScopeInput) {
                    activeInputScoped.append(uid)
                } else if isAudioDeviceRunning(deviceID, scope: kAudioObjectPropertyScopeGlobal) {
                    activeGlobalFallback.append(uid)
                }
            }
            let activeUIDs = !activeInputScoped.isEmpty ? activeInputScoped : activeGlobalFallback
            return ActiveMicInputState(
                activeMicUIDs: activeUIDs,
                activeMicProcessBundleIDs: micProcesses.bundleIDs,
                hasUnattributedMicProcess: micProcesses.hasUnattributed
            )
        } else {
            var active: [String] = []
            for deviceID in inputDeviceIDs where isAudioDeviceRunning(deviceID, scope: kAudioObjectPropertyScopeInput) {
                if let uid = stringProperty(for: deviceID, selector: kAudioDevicePropertyDeviceUID) {
                    active.append(uid)
                }
            }
            return ActiveMicInputState(activeMicUIDs: active, activeMicProcessBundleIDs: [], hasUnattributedMicProcess: false)
        }
    }

    private func allAudioDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr,
            dataSize > 0
        else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &ids) == noErr else {
            return []
        }
        return ids
    }

    private func deviceHasInputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr,
            dataSize > 0
        else {
            return false
        }
        let rawBuffer = UnsafeMutableRawPointer.allocate(byteCount: Int(dataSize), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawBuffer.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, rawBuffer) == noErr else {
            return false
        }
        let listPtr = rawBuffer.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(listPtr)
        return buffers.contains { $0.mNumberChannels > 0 }
    }

    private func isAudioDeviceRunning(_ deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else {
            return false
        }
        var isRunning: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &isRunning) == noErr else {
            return false
        }
        return isRunning != 0
    }

    private func stringProperty(for deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanaged: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &unmanaged)
        guard status == noErr, let cfString = unmanaged?.takeRetainedValue() else {
            return nil
        }
        return cfString as String
    }

    private func allCameraDeviceIDs() -> [CMIOObjectID] {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        var dataUsed: UInt32 = 0
        let sysObj = CMIOObjectID(kCMIOObjectSystemObject)
        guard CMIOObjectGetPropertyDataSize(sysObj, &address, 0, nil, &dataSize) == noErr,
            dataSize > 0
        else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<CMIOObjectID>.size
        var devices = [CMIOObjectID](repeating: 0, count: count)
        guard CMIOObjectGetPropertyData(sysObj, &address, 0, nil, dataSize, &dataUsed, &devices) == noErr else {
            return []
        }
        return devices
    }

    private func isAnyCameraRunning() -> Bool {
        for device in allCameraDeviceIDs() {
            var runningAddress = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            var isRunning: UInt32 = 0
            let runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningUsed: UInt32 = 0
            let status = CMIOObjectGetPropertyData(device, &runningAddress, 0, nil, runningSize, &runningUsed, &isRunning)
            if status == noErr && isRunning != 0 {
                return true
            }
        }
        return false
    }
}
