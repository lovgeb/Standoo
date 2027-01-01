import AppKit
import CoreAudio
import CoreGraphics
import Foundation
import IOKit.pwr_mgt
import StandooCore

public struct WindowMediaStatus {
    public let frontmostBundleID: String?
    public let frontmostAppName: String?
    public let isFrontmostFullscreen: Bool
    public let runningBundleIDs: Set<String>
    public let isVideoPlayingForeground: Bool
    public let isVideoPlayingBackground: Bool
    public let isFullscreenGame: Bool
    public let screenRecordingAppName: String?
    public let screenRecordingBundleID: String?
    public let activeScreenRecorderBundleIDs: Set<String>
}

@MainActor
public final class WindowAndMediaMonitor {
    public static let shared = WindowAndMediaMonitor()

    private static let videoBundleIDs: Set<String> = [
        "org.videolan.vlc",
        "com.colliderli.iina",
        "com.apple.QuickTimePlayerX",
        "com.apple.TV",
        "com.firecore.infuse",
        "com.movist.MovistPro",
        "io.mpv",
        "com.netflix.desktop"
    ]

    nonisolated private static let ephemeralRecorderBundleIDs: [String: String] = [
        "com.apple.screencaptureui": "macOS Screenshot",
        "com.apple.ScreenSharingAgent": "Screen Sharing"
    ]

    nonisolated private static let residentRecorderBundleIDs: [String: String] = [
        "com.obsproject.obs-studio": "OBS Studio",
        "com.telestream.screenflow10": "ScreenFlow",
        "com.loom.desktop": "Loom",
        "pl.maketheweb.cleanshotx": "CleanShot X",
        "com.wulkano.kap": "Kap"
    ]

    nonisolated public static let recorderBundleIDs: [String: String] = ephemeralRecorderBundleIDs.merging(residentRecorderBundleIDs) { current, _ in current }

    nonisolated public static let knownRecorderApps: [(bundleID: String, name: String)] =
        recorderBundleIDs
        .map { (bundleID: $0.key, name: $0.value) }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    private static let browserBundleIDs: Set<String> = SmartPauseEvaluator.defaultBrowserBundleIDs
    private static let gameBundlePrefixes: [String] = SmartPauseEvaluator.defaultGameBundlePrefixes

    private let probeQueue = DispatchQueue(label: "com.lovgeb.Standoo.windowMediaMonitor", qos: .utility)

    private var cachedScreenFrames: [CGRect] = []
    private var cachedFullscreenPID: pid_t?
    private var cachedIsFullscreen: Bool = false
    private var cachedActiveResidentRecorders: Set<String> = []
    private var cachedAudioOutputBundleIDs: Set<String> = []
    private var cachedDisplaySleepBundleIDs: Set<String> = []

    private var lastWindowProbeDate: Date = .distantPast
    private var lastMediaProbeDate: Date = .distantPast
    private var isWindowProbeInFlight: Bool = false
    private var isMediaProbeInFlight: Bool = false

    private nonisolated(unsafe) var notificationObservers: [NSObjectProtocol] = []
    private nonisolated(unsafe) var workspaceObservers: [NSObjectProtocol] = []

    private init() {
        refreshScreenFrames()
        registerObservers()
    }

    deinit {
        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
    }

    public func detectStatus(
        settings: AppSettings = .default,
        isMonitoringActive: Bool = true,
        now: Date = Date()
    ) -> WindowMediaStatus {
        let workspace = WorkspaceAppCache.shared.snapshot
        let frontBid = workspace.frontmostBundleID
        let frontName = workspace.frontmostAppName
        let frontPID = workspace.frontmostPID
        let runningIDs = workspace.runningBundleIDs

        if frontPID != cachedFullscreenPID {
            cachedFullscreenPID = frontPID
            cachedIsFullscreen = false
            lastWindowProbeDate = .distantPast
        }

        let needsFullscreenProbe =
            isMonitoringActive
            && SmartPauseEvaluator.shouldProbeFullscreen(
                frontmostBundleID: frontBid,
                settings: settings,
                browserBundleIDs: Self.browserBundleIDs,
                gameBundlePrefixes: Self.gameBundlePrefixes
            )

        let runningResidentRecorders = Set(Self.residentRecorderBundleIDs.keys).intersection(runningIDs)
        let needsRecorderWindowProbe = isMonitoringActive && settings.pauseDuringScreenRecording && !runningResidentRecorders.isEmpty

        if !needsFullscreenProbe {
            cachedIsFullscreen = false
        }
        if !needsRecorderWindowProbe {
            cachedActiveResidentRecorders = []
        }

        if (needsFullscreenProbe || needsRecorderWindowProbe) && !isWindowProbeInFlight && now.timeIntervalSince(lastWindowProbeDate) >= 2.0 {
            scheduleWindowProbe(
                frontPID: frontPID,
                needsFullscreenProbe: needsFullscreenProbe,
                runningResidentRecorders: runningResidentRecorders,
                pidToBundleID: workspace.pidToBundleID,
                now: now
            )
        }

        let hasPotentialMediaApp = !runningIDs.isDisjoint(with: Self.videoBundleIDs) || !runningIDs.isDisjoint(with: Self.browserBundleIDs)
        let needsMediaProbe = isMonitoringActive && settings.pauseDuringVideo && hasPotentialMediaApp

        if !needsMediaProbe {
            cachedAudioOutputBundleIDs = []
            cachedDisplaySleepBundleIDs = []
        } else if !isMediaProbeInFlight && now.timeIntervalSince(lastMediaProbeDate) >= 2.0 {
            scheduleMediaProbe(
                runningBundleIDs: runningIDs,
                pidToBundleID: workspace.pidToBundleID,
                now: now
            )
        }

        let isFullscreen = needsFullscreenProbe ? cachedIsFullscreen : false

        // Screen recording: ephemeral capture processes + resident recorders with active overlay/HUD windows.
        var activeRecorders: Set<String> = []
        for bid in Self.ephemeralRecorderBundleIDs.keys where runningIDs.contains(bid) {
            activeRecorders.insert(bid)
        }
        activeRecorders.formUnion(cachedActiveResidentRecorders.intersection(runningIDs))

        let excludedRecorders = Set(settings.excludedRecordingBundleIDs)
        let primaryRecorderBid = activeRecorders.first(where: { !excludedRecorders.contains($0) }) ?? activeRecorders.first
        let primaryRecorderName = primaryRecorderBid.flatMap { Self.recorderBundleIDs[$0] }

        // Video playback detection: verify actual playback signals (audio output + display-sleep assertion).
        let activeVideoBundles = computeActiveVideoBundleIDs(
            frontmostBundleID: frontBid,
            isFrontmostFullscreen: isFullscreen,
            runningBundleIDs: runningIDs
        )
        let isVideoPlayingForeground = frontBid.map { activeVideoBundles.contains($0) } ?? false
        let isVideoPlayingBackground = activeVideoBundles.contains { $0 != frontBid }

        // Fullscreen game detection: known game bundle prefixes in fullscreen.
        let isGame =
            isFullscreen
            && (frontBid.map { bid in
                Self.gameBundlePrefixes.contains { bid.hasPrefix($0) }
            } ?? false)

        return WindowMediaStatus(
            frontmostBundleID: frontBid,
            frontmostAppName: frontName,
            isFrontmostFullscreen: isFullscreen,
            runningBundleIDs: runningIDs,
            isVideoPlayingForeground: isVideoPlayingForeground,
            isVideoPlayingBackground: isVideoPlayingBackground,
            isFullscreenGame: isGame,
            screenRecordingAppName: primaryRecorderName,
            screenRecordingBundleID: primaryRecorderBid,
            activeScreenRecorderBundleIDs: activeRecorders
        )
    }

    // MARK: - Signal Evaluation

    private func computeActiveVideoBundleIDs(
        frontmostBundleID: String?,
        isFrontmostFullscreen: Bool,
        runningBundleIDs: Set<String>
    ) -> Set<String> {
        var active: Set<String> = []

        if #available(macOS 14.2, *) {
            // Dedicated video players: active audio output or display-sleep assertion.
            for bid in Self.videoBundleIDs where runningBundleIDs.contains(bid) {
                if cachedAudioOutputBundleIDs.contains(bid) || cachedDisplaySleepBundleIDs.contains(bid) {
                    active.insert(bid)
                }
            }
            // Browsers: require active audio output plus either display-sleep assertion or fullscreen.
            // Silent fullscreen browsers and audio-only music apps never match.
            for bid in Self.browserBundleIDs where runningBundleIDs.contains(bid) {
                guard cachedAudioOutputBundleIDs.contains(bid) else { continue }
                let isFrontFullscreen = (bid == frontmostBundleID && isFrontmostFullscreen)
                if cachedDisplaySleepBundleIDs.contains(bid) || isFrontFullscreen {
                    active.insert(bid)
                }
            }
        } else {
            // macOS 14.0-14.1 fallback: rely on display-sleep assertions for video players and browsers.
            let candidates = Self.videoBundleIDs.union(Self.browserBundleIDs)
            for bid in candidates where runningBundleIDs.contains(bid) && cachedDisplaySleepBundleIDs.contains(bid) {
                active.insert(bid)
            }
        }

        return active
    }

    // MARK: - Observers

    private func registerObservers() {
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshScreenFrames()
                    self?.lastWindowProbeDate = .distantPast
                }
            }
        )

        workspaceObservers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.lastWindowProbeDate = .distantPast
                }
            }
        )

        WorkspaceAppCache.shared.addFrontmostChangeObserver { [weak self] snapshot in
            guard let self else { return }
            self.cachedFullscreenPID = snapshot.frontmostPID
            self.cachedIsFullscreen = false
            self.lastWindowProbeDate = .distantPast
        }
    }

    private func refreshScreenFrames() {
        cachedScreenFrames = NSScreen.screens.map(\.frame)
    }

    // MARK: - Offloaded WindowServer Probe

    private func scheduleWindowProbe(
        frontPID: pid_t?,
        needsFullscreenProbe: Bool,
        runningResidentRecorders: Set<String>,
        pidToBundleID: [pid_t: String],
        now: Date
    ) {
        isWindowProbeInFlight = true
        lastWindowProbeDate = now
        let screenFrames = cachedScreenFrames

        var residentPIDToBundle: [pid_t: String] = [:]
        for (pid, bid) in pidToBundleID where runningResidentRecorders.contains(bid) {
            residentPIDToBundle[pid] = bid
        }

        probeQueue.async { [weak self] in
            let result = Self.runWindowProbeOffMain(
                frontPID: frontPID,
                checkFullscreen: needsFullscreenProbe,
                screenFrames: screenFrames,
                residentRecorderPIDToBundle: residentPIDToBundle
            )
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isWindowProbeInFlight = false
                if let targetPID = frontPID, targetPID == self.cachedFullscreenPID {
                    self.cachedIsFullscreen = result.isFrontmostFullscreen
                }
                self.cachedActiveResidentRecorders = result.activeResidentRecorderBundleIDs
            }
        }
    }

    private nonisolated static func runWindowProbeOffMain(
        frontPID: pid_t?,
        checkFullscreen: Bool,
        screenFrames: [CGRect],
        residentRecorderPIDToBundle: [pid_t: String]
    ) -> (isFrontmostFullscreen: Bool, activeResidentRecorderBundleIDs: Set<String>) {
        guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return (false, [])
        }

        var isFullscreen = false
        var activeRecorders: Set<String> = []

        for info in windowList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                let layer = info[kCGWindowLayer as String] as? Int,
                let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else {
                continue
            }

            if checkFullscreen, !isFullscreen, let frontPID, ownerPID == frontPID, layer == 0 {
                for sf in screenFrames {
                    if abs(bounds.width - sf.width) <= 4 && abs(bounds.height - sf.height) <= 4 {
                        isFullscreen = true
                        break
                    }
                }
            }

            if let recorderBid = residentRecorderPIDToBundle[ownerPID], !activeRecorders.contains(recorderBid) {
                // Exclude status-bar icon windows (layer 25, compact height at top of screen).
                let isMenuBarStatusItem = (layer == 25 && bounds.height <= 36)
                let isActiveCaptureOverlay = layer > 0 && !isMenuBarStatusItem && bounds.width >= 40 && bounds.height >= 40
                if isActiveCaptureOverlay {
                    activeRecorders.insert(recorderBid)
                }
            }
        }

        return (isFullscreen, activeRecorders)
    }

    // MARK: - Offloaded Media Signal Probe (CoreAudio Output + IOKit Display-Sleep Assertions)

    private func scheduleMediaProbe(
        runningBundleIDs: Set<String>,
        pidToBundleID: [pid_t: String],
        now: Date
    ) {
        isMediaProbeInFlight = true
        lastMediaProbeDate = now

        probeQueue.async { [weak self] in
            let audioBundles = Self.queryActiveAudioOutputBundleIDs(
                pidToBundleID: pidToBundleID,
                runningBundleIDs: runningBundleIDs
            )
            let displaySleepBundles = Self.queryDisplaySleepAssertionBundleIDs(
                pidToBundleID: pidToBundleID,
                runningBundleIDs: runningBundleIDs
            )
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isMediaProbeInFlight = false
                self.cachedAudioOutputBundleIDs = audioBundles
                self.cachedDisplaySleepBundleIDs = displaySleepBundles
            }
        }
    }

    private nonisolated static func resolveBundleID(
        for pid: pid_t,
        processBundleID: String?,
        pidToBundleID: [pid_t: String],
        runningBundleIDs: Set<String>
    ) -> String? {
        if let direct = pidToBundleID[pid] {
            return direct
        }
        if let pBid = processBundleID, !pBid.isEmpty {
            if runningBundleIDs.contains(pBid) {
                return pBid
            }
            // Map browser helper processes (e.g. com.google.Chrome.helper, com.apple.WebKit.GPU)
            // back to their parent running browser bundle identifier.
            if pBid.hasPrefix("com.apple.WebKit") {
                if runningBundleIDs.contains("com.apple.Safari") {
                    return "com.apple.Safari"
                }
                if runningBundleIDs.contains("com.apple.SafariTechnologyPreview") {
                    return "com.apple.SafariTechnologyPreview"
                }
                if runningBundleIDs.contains("com.kagi.kagimacOS") {
                    return "com.kagi.kagimacOS"
                }
            }
            for running in runningBundleIDs where pBid.hasPrefix(running + ".") {
                return running
            }
        }
        return nil
    }

    private nonisolated static func queryActiveAudioOutputBundleIDs(
        pidToBundleID: [pid_t: String],
        runningBundleIDs: Set<String>
    ) -> Set<String> {
        guard #available(macOS 14.2, *) else {
            return []
        }

        var listAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &listAddress, 0, nil, &dataSize) == noErr,
            dataSize > 0
        else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var processIDs = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &listAddress, 0, nil, &dataSize, &processIDs) == noErr else {
            return []
        }

        var outputAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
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

        var activeBundles: Set<String> = []
        for procObj in processIDs {
            var isRunningOutput: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(procObj, &outputAddr, 0, nil, &runSize, &isRunningOutput) == noErr,
                isRunningOutput != 0
            else {
                continue
            }

            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            let hasPID = AudioObjectGetPropertyData(procObj, &pidAddr, 0, nil, &pidSize, &pid) == noErr

            var unmanagedBundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let processBundleID: String?
            let hasBundle = AudioObjectGetPropertyData(procObj, &bundleAddr, 0, nil, &bundleSize, &unmanagedBundle) == noErr
            if hasBundle, let cfStr = unmanagedBundle?.takeRetainedValue() {
                processBundleID = cfStr as String
            } else {
                processBundleID = nil
            }

            if let resolved = resolveBundleID(
                for: hasPID ? pid : -1,
                processBundleID: processBundleID,
                pidToBundleID: pidToBundleID,
                runningBundleIDs: runningBundleIDs
            ) {
                activeBundles.insert(resolved)
            }
        }
        return activeBundles
    }

    private nonisolated static func queryDisplaySleepAssertionBundleIDs(
        pidToBundleID: [pid_t: String],
        runningBundleIDs: Set<String>
    ) -> Set<String> {
        var unmanagedAssertions: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanagedAssertions) == kIOReturnSuccess,
            let dict = unmanagedAssertions?.takeRetainedValue() as NSDictionary?
        else {
            return []
        }

        var activeBundles: Set<String> = []
        for (key, value) in dict {
            guard let pidNum = key as? NSNumber,
                let assertions = value as? [[String: Any]]
            else {
                continue
            }
            let holdsDisplaySleep = assertions.contains { entry in
                guard let type = entry["AssertionType"] as? String else { return false }
                return type == "PreventUserIdleDisplaySleep" || type == "NoDisplaySleepAssertion"
            }
            guard holdsDisplaySleep else { continue }

            let pid = pid_t(pidNum.int32Value)
            if let resolved = resolveBundleID(
                for: pid,
                processBundleID: nil,
                pidToBundleID: pidToBundleID,
                runningBundleIDs: runningBundleIDs
            ) {
                activeBundles.insert(resolved)
            }
        }
        return activeBundles
    }
}
