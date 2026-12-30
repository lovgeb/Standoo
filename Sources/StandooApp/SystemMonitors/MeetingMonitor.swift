import AppKit
import CoreAudio
import CoreMediaIO
import Foundation

public struct AudioInputDeviceInfo: Identifiable, Equatable {
    public let uid: String
    public let name: String

    public var id: String { uid }
}

public struct MeetingDetectionStatus {
    public let isMicActive: Bool
    public let activeMicUIDs: [String]
    public let isCameraActive: Bool
    public let activeMeetingAppName: String?
    public let activeMeetingBundleID: String?
}

public final class MeetingMonitor {
    public static let shared = MeetingMonitor()

    private static let knownMeetingBundleIDs: [String: String] = [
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

    private init() {}

    public func detectStatus() -> MeetingDetectionStatus {
        let activeMics = activeInputDeviceUIDs()
        let camActive = isAnyCameraRunning()
        let running = NSWorkspace.shared.runningApplications
        var matchedAppName: String?
        var matchedBundleID: String?

        if let front = NSWorkspace.shared.frontmostApplication,
           let bid = front.bundleIdentifier,
           let name = Self.knownMeetingBundleIDs[bid] {
            matchedAppName = name
            matchedBundleID = bid
        } else {
            for app in running {
                if let bid = app.bundleIdentifier, let name = Self.knownMeetingBundleIDs[bid] {
                    matchedAppName = name
                    matchedBundleID = bid
                    break
                }
            }
        }

        return MeetingDetectionStatus(
            isMicActive: !activeMics.isEmpty,
            activeMicUIDs: activeMics,
            isCameraActive: camActive,
            activeMeetingAppName: matchedAppName,
            activeMeetingBundleID: matchedBundleID
        )
    }

    public func listAudioInputDevices() -> [AudioInputDeviceInfo] {
        var result: [AudioInputDeviceInfo] = []
        for deviceID in allAudioDeviceIDs() where deviceHasInputStreams(deviceID) {
            guard let uid = stringProperty(for: deviceID, selector: kAudioDevicePropertyDeviceUID) else { continue }
            let name = stringProperty(for: deviceID, selector: kAudioObjectPropertyName) ?? uid
            result.append(AudioInputDeviceInfo(uid: uid, name: name))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func activeInputDeviceUIDs() -> [String] {
        var active: [String] = []
        for deviceID in allAudioDeviceIDs() where deviceHasInputStreams(deviceID) {
            if isAudioDeviceRunning(deviceID),
               let uid = stringProperty(for: deviceID, selector: kAudioDevicePropertyDeviceUID) {
                active.append(uid)
            }
        }
        return active
    }

    private func allAudioDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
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
              dataSize > 0 else {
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

    private func isAudioDeviceRunning(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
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

    private func isAnyCameraRunning() -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        var dataUsed: UInt32 = 0
        let sysObj = CMIOObjectID(kCMIOObjectSystemObject)
        guard CMIOObjectGetPropertyDataSize(sysObj, &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return false
        }
        let count = Int(dataSize) / MemoryLayout<CMIOObjectID>.size
        var devices = [CMIOObjectID](repeating: 0, count: count)
        guard CMIOObjectGetPropertyData(sysObj, &address, 0, nil, dataSize, &dataUsed, &devices) == noErr else {
            return false
        }

        for device in devices {
            var runningAddress = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            var isRunning: UInt32 = 0
            let runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningUsed: UInt32 = 0
            if CMIOObjectGetPropertyData(device, &runningAddress, 0, nil, runningSize, &runningUsed, &isRunning) == noErr,
               isRunning != 0 {
                return true
            }
        }
        return false
    }
}
