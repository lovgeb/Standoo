import CoreAudio
import Darwin
import Foundation
import StandooCore

enum AudioProcessDirection {
    case input
    case output

    @available(macOS 14.2, *)
    var selector: AudioObjectPropertySelector {
        switch self {
        case .input:
            return kAudioProcessPropertyIsRunningInput
        case .output:
            return kAudioProcessPropertyIsRunningOutput
        }
    }
}

struct AudioProcessAttribution: Equatable, Sendable {
    let hasAnyRunningProcess: Bool
    let bundleIDs: Set<String>
    let hasUnattributed: Bool
}

enum CoreAudioProcessInspector {
    @available(macOS 14.2, *)
    static func allAudioProcessObjectIDs() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr,
            dataSize > 0
        else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &ids) == noErr else {
            return []
        }
        return ids
    }

    @available(macOS 14.2, *)
    static func queryRunningProcesses(
        direction: AudioProcessDirection,
        pidToBundleID: [pid_t: String],
        runningBundleIDs: Set<String>,
        resolver: ProcessBundleResolver
    ) -> AudioProcessAttribution {
        var runningAddr = AudioObjectPropertyAddress(
            mSelector: direction.selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var runningProcessIDs: [AudioObjectID] = []
        for procID in allAudioProcessObjectIDs() {
            var isRunning: UInt32 = 0
            var dataSize = UInt32(MemoryLayout<UInt32>.size)
            let status = AudioObjectGetPropertyData(procID, &runningAddr, 0, nil, &dataSize, &isRunning)
            if status == noErr && isRunning != 0 {
                runningProcessIDs.append(procID)
            }
        }
        guard !runningProcessIDs.isEmpty else {
            return AudioProcessAttribution(hasAnyRunningProcess: false, bundleIDs: [], hasUnattributed: false)
        }

        resolver.evictDeadPIDs(
            isAlive: { pid in Darwin.kill(pid, 0) == 0 || errno != ESRCH },
            runningBundleIDs: runningBundleIDs
        )

        var pidAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var bundleAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var resolvedBundles: Set<String> = []
        var hasUnattributed = false

        for procID in runningProcessIDs {
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            let hasPID = AudioObjectGetPropertyData(procID, &pidAddr, 0, nil, &pidSize, &pid) == noErr

            var unmanagedBundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let processBundleID: String?
            let status = AudioObjectGetPropertyData(procID, &bundleAddr, 0, nil, &bundleSize, &unmanagedBundle)
            if status == noErr, let cfStr = unmanagedBundle?.takeRetainedValue() {
                processBundleID = cfStr as String
            } else {
                processBundleID = nil
            }

            if let resolved = resolver.resolveBundleID(
                for: hasPID ? pid : -1,
                processBundleID: processBundleID,
                pidToBundleID: pidToBundleID,
                runningBundleIDs: runningBundleIDs,
                parentPIDProvider: Self.parentPID(for:),
                processPathProvider: Self.processPath(for:)
            ) {
                resolvedBundles.insert(resolved)
            } else {
                hasUnattributed = true
            }
        }

        return AudioProcessAttribution(
            hasAnyRunningProcess: true,
            bundleIDs: resolvedBundles,
            hasUnattributed: hasUnattributed
        )
    }

    static func parentPID(for pid: pid_t) -> pid_t? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard result == size else { return nil }
        let ppid = pid_t(info.pbi_ppid)
        return ppid > 1 ? ppid : nil
    }

    static func processPath(for pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let len = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return nil }
        return String(cString: buffer)
    }
}
