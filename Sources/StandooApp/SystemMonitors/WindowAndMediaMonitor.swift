import AppKit
import CoreGraphics
import Darwin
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
    public let activeVideoAppName: String?
    public let isFullscreenGame: Bool
    public let isPresentationActive: Bool
    public let activeKeepAwakeIdentifiers: Set<String>
    public let activeKeepAwakeNames: [String: String]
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

    nonisolated private static let dedicatedResidentRecorderBundleIDs: [String: String] = [
        "com.obsproject.obs-studio": "OBS Studio",
        "com.telestream.screenflow10": "ScreenFlow",
        "com.loom.desktop": "Loom",
        "pl.maketheweb.cleanshotx": "CleanShot X",
        "com.wulkano.kap": "Kap"
    ]

    nonisolated private static let quickTimeRecorderBundleIDs: [String: String] = [
        "com.apple.QuickTimePlayerX": "QuickTime Player"
    ]

    nonisolated private static let conferencingRecorderBundleIDs: [String: String] = [
        "us.zoom.xos": "Zoom",
        "com.hnc.Discord": "Discord",
        "com.microsoft.teams": "Microsoft Teams",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.tinyspeck.slackmacgap": "Slack",
        "com.cisco.webexmeetingsapp": "Webex",
        "com.apple.FaceTime": "FaceTime"
    ]

    nonisolated private static let residentRecorderBundleIDs: [String: String] =
        dedicatedResidentRecorderBundleIDs
        .merging(quickTimeRecorderBundleIDs) { current, _ in current }
        .merging(conferencingRecorderBundleIDs) { current, _ in current }

    nonisolated public static let recorderBundleIDs: [String: String] =
        ephemeralRecorderBundleIDs
        .merging(residentRecorderBundleIDs) { current, _ in current }

    nonisolated public static let knownRecorderApps: [(bundleID: String, name: String)] =
        recorderBundleIDs
        .map { (bundleID: $0.key, name: $0.value) }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    nonisolated private static let knownCLIKeepAwakeTools: [String: String] = [
        "caffeinate": "caffeinate"
    ]

    nonisolated private static let knownKeepAwakeAppNames: [String: String] = [
        "com.if.Amphetamine": "Amphetamine",
        "com.lightheadsw.caffeine": "Caffeine",
        "com.intelliscapesolutions.caffeine": "Caffeine",
        "com.newmarcel.KeepingYouAwake": "KeepingYouAwake",
        "info.marcel-dierkes.KeepingYouAwake": "KeepingYouAwake",
        "com.sindresorhus.Lungo": "Lungo"
    ]

    nonisolated private static let processResolver = ProcessBundleResolver()

    private static let browserBundleIDs: Set<String> = SmartPauseEvaluator.defaultBrowserBundleIDs
    private static let gameBundlePrefixes: [String] = SmartPauseEvaluator.defaultGameBundlePrefixes
    private static let presentationBundleIDs: Set<String> = SmartPauseEvaluator.defaultPresentationBundleIDs

    private let probeQueue = DispatchQueue(label: "com.lovgeb.Standoo.windowMediaMonitor", qos: .utility)

    private var cachedScreenFrames: [CGRect] = []
    private var cachedFullscreenPID: pid_t?
    private var cachedIsFullscreen: Bool = false
    private var cachedActiveResidentRecorders: Set<String> = []
    private var screenCaptureDwellTracker = ScreenCaptureDwellTracker(dwellSeconds: 1.5)
    private var cachedAudioOutputBundleIDs: Set<String> = []
    private var cachedDisplaySleepBundleIDs: Set<String> = []
    private var cachedKeepAwakeHolders: [String: String] = [:]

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

        let shouldMonitorScreenCapture = settings.pauseDuringScreenRecording || settings.wellness.muteDuringScreenRecording
        let runningResidentRecorders = Set(Self.residentRecorderBundleIDs.keys).intersection(runningIDs)
        let needsRecorderWindowProbe = isMonitoringActive && shouldMonitorScreenCapture && !runningResidentRecorders.isEmpty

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
        let needsAudioOutputProbe = isMonitoringActive && settings.pauseDuringVideo && hasPotentialMediaApp
        let needsDisplaySleepProbe =
            isMonitoringActive && (settings.pauseDuringKeepAwake || (settings.pauseDuringVideo && hasPotentialMediaApp))

        if !needsAudioOutputProbe {
            cachedAudioOutputBundleIDs = []
        }
        if !needsDisplaySleepProbe {
            cachedDisplaySleepBundleIDs = []
            cachedKeepAwakeHolders = [:]
        }
        if (needsAudioOutputProbe || needsDisplaySleepProbe)
            && !isMediaProbeInFlight
            && now.timeIntervalSince(lastMediaProbeDate) >= 2.0
        {
            scheduleMediaProbe(
                needsAudioOutput: needsAudioOutputProbe,
                needsDisplaySleep: needsDisplaySleepProbe,
                runningBundleIDs: runningIDs,
                pidToBundleID: workspace.pidToBundleID,
                bundleIDToAppName: workspace.bundleIDToAppName,
                now: now
            )
        }

        let isFullscreen = needsFullscreenProbe ? cachedIsFullscreen : false

        // Screen recording: ephemeral capture processes + resident/conferencing recorders with active overlays,
        // gated by a short continuous dwell threshold to suppress transient screenshot flashes.
        let activeRecorders: Set<String>
        let primaryRecorderBid: String?
        let primaryRecorderName: String?
        if isMonitoringActive && shouldMonitorScreenCapture {
            var rawRecorders: Set<String> = []
            for bid in Self.ephemeralRecorderBundleIDs.keys where runningIDs.contains(bid) {
                rawRecorders.insert(bid)
            }
            rawRecorders.formUnion(cachedActiveResidentRecorders.intersection(runningIDs))
            activeRecorders = screenCaptureDwellTracker.update(detectedBundleIDs: rawRecorders, now: now)

            let excludedRecorders = Set(settings.excludedRecordingBundleIDs)
            primaryRecorderBid = RecorderOverlayClassifier.primaryActiveRecorder(
                activeBundleIDs: activeRecorders,
                excludedBundleIDs: excludedRecorders
            )
            primaryRecorderName = primaryRecorderBid.flatMap { Self.recorderBundleIDs[$0] }
        } else {
            screenCaptureDwellTracker.reset()
            activeRecorders = []
            primaryRecorderBid = nil
            primaryRecorderName = nil
        }

        // Video playback detection: verify actual playback signals (audio output + display-sleep assertion).
        let activeVideoBundles = computeActiveVideoBundleIDs(
            frontmostBundleID: frontBid,
            isFrontmostFullscreen: isFullscreen,
            runningBundleIDs: runningIDs
        )
        let isVideoPlayingForeground = frontBid.map { activeVideoBundles.contains($0) } ?? false
        let isVideoPlayingBackground = activeVideoBundles.contains { $0 != frontBid }
        let activeVideoAppName: String?
        if isVideoPlayingForeground {
            activeVideoAppName = frontName ?? frontBid.flatMap { workspace.bundleIDToAppName[$0] ?? $0 }
        } else if let backgroundBid = activeVideoBundles.sorted().first {
            activeVideoAppName = workspace.bundleIDToAppName[backgroundBid] ?? backgroundBid
        } else {
            activeVideoAppName = nil
        }

        // Fullscreen game detection: known game bundle prefixes in fullscreen.
        let isGame =
            isFullscreen
            && (frontBid.map { bid in
                Self.gameBundlePrefixes.contains { bid.hasPrefix($0) }
            } ?? false)

        // Presentation detection: known presentation apps in fullscreen.
        let isPresentationActive =
            isFullscreen
            && (frontBid.map { Self.presentationBundleIDs.contains($0) } ?? false)

        let keepAwakeHolders = settings.pauseDuringKeepAwake && isMonitoringActive ? cachedKeepAwakeHolders : [:]

        return WindowMediaStatus(
            frontmostBundleID: frontBid,
            frontmostAppName: frontName,
            isFrontmostFullscreen: isFullscreen,
            runningBundleIDs: runningIDs,
            isVideoPlayingForeground: isVideoPlayingForeground,
            isVideoPlayingBackground: isVideoPlayingBackground,
            activeVideoAppName: activeVideoAppName,
            isFullscreenGame: isGame,
            isPresentationActive: isPresentationActive,
            activeKeepAwakeIdentifiers: Set(keepAwakeHolders.keys),
            activeKeepAwakeNames: keepAwakeHolders,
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

        let screenSizes = screenFrames.map {
            RecorderOverlayClassifier.ScreenSize(width: Double($0.width), height: Double($0.height))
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
                let category = Self.recorderCategory(for: recorderBid)
                let isActiveCaptureOverlay = RecorderOverlayClassifier.isActiveCaptureOverlay(
                    category: category,
                    layer: layer,
                    width: Double(bounds.width),
                    height: Double(bounds.height),
                    screenSizes: screenSizes
                )
                if isActiveCaptureOverlay {
                    activeRecorders.insert(recorderBid)
                }
            }
        }

        return (isFullscreen, activeRecorders)
    }

    private nonisolated static func recorderCategory(for bundleID: String) -> RecorderOverlayClassifier.Category {
        if quickTimeRecorderBundleIDs[bundleID] != nil {
            return .quickTimePlayer
        }
        if conferencingRecorderBundleIDs[bundleID] != nil {
            return .conferencingApp
        }
        return .dedicatedResidentRecorder
    }

    // MARK: - Offloaded Media Signal Probe (CoreAudio Output + IOKit Display-Sleep Assertions)

    private func scheduleMediaProbe(
        needsAudioOutput: Bool,
        needsDisplaySleep: Bool,
        runningBundleIDs: Set<String>,
        pidToBundleID: [pid_t: String],
        bundleIDToAppName: [String: String],
        now: Date
    ) {
        isMediaProbeInFlight = true
        lastMediaProbeDate = now

        probeQueue.async { [weak self] in
            let audioBundles: Set<String>
            if needsAudioOutput {
                audioBundles = Self.queryActiveAudioOutputBundleIDs(
                    pidToBundleID: pidToBundleID,
                    runningBundleIDs: runningBundleIDs
                )
            } else {
                audioBundles = []
            }

            let displaySleepResult: (bundleIDs: Set<String>, keepAwakeHolders: [String: String])
            if needsDisplaySleep {
                if !needsAudioOutput {
                    Self.processResolver.evictDeadPIDs(
                        isAlive: { pid in Darwin.kill(pid, 0) == 0 || errno != ESRCH },
                        runningBundleIDs: runningBundleIDs
                    )
                }
                displaySleepResult = Self.queryDisplaySleepAssertions(
                    pidToBundleID: pidToBundleID,
                    runningBundleIDs: runningBundleIDs,
                    bundleIDToAppName: bundleIDToAppName
                )
            } else {
                displaySleepResult = ([], [:])
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isMediaProbeInFlight = false
                if needsAudioOutput {
                    self.cachedAudioOutputBundleIDs = audioBundles
                }
                if needsDisplaySleep {
                    self.cachedDisplaySleepBundleIDs = displaySleepResult.bundleIDs
                    self.cachedKeepAwakeHolders = displaySleepResult.keepAwakeHolders
                }
            }
        }
    }

    private nonisolated static func resolveBundleID(
        for pid: pid_t,
        processBundleID: String?,
        pidToBundleID: [pid_t: String],
        runningBundleIDs: Set<String>
    ) -> String? {
        processResolver.resolveBundleID(
            for: pid,
            processBundleID: processBundleID,
            pidToBundleID: pidToBundleID,
            runningBundleIDs: runningBundleIDs,
            parentPIDProvider: CoreAudioProcessInspector.parentPID(for:),
            processPathProvider: CoreAudioProcessInspector.processPath(for:)
        )
    }

    private nonisolated static func queryActiveAudioOutputBundleIDs(
        pidToBundleID: [pid_t: String],
        runningBundleIDs: Set<String>
    ) -> Set<String> {
        guard #available(macOS 14.2, *) else {
            return []
        }
        return CoreAudioProcessInspector.queryRunningProcesses(
            direction: .output,
            pidToBundleID: pidToBundleID,
            runningBundleIDs: runningBundleIDs,
            resolver: processResolver
        ).bundleIDs
    }

    private nonisolated static func queryDisplaySleepAssertions(
        pidToBundleID: [pid_t: String],
        runningBundleIDs: Set<String>,
        bundleIDToAppName: [String: String]
    ) -> (bundleIDs: Set<String>, keepAwakeHolders: [String: String]) {
        var unmanagedAssertions: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanagedAssertions) == kIOReturnSuccess,
            let dict = unmanagedAssertions?.takeRetainedValue() as NSDictionary?
        else {
            return ([], [:])
        }

        let ownBundleID = Bundle.main.bundleIdentifier
        var activeBundles: Set<String> = []
        var keepAwakeHolders: [String: String] = [:]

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
                let isExcludedFromKeepAwake =
                    resolved == ownBundleID
                    || !runningBundleIDs.contains(resolved)
                    || Self.videoBundleIDs.contains(resolved)
                    || Self.browserBundleIDs.contains(resolved)
                    || SmartPauseEvaluator.defaultPresentationBundleIDs.contains(resolved)
                    || Self.recorderBundleIDs[resolved] != nil
                if !isExcludedFromKeepAwake {
                    let displayName = bundleIDToAppName[resolved] ?? Self.knownKeepAwakeAppNames[resolved] ?? resolved
                    keepAwakeHolders[resolved] = displayName
                }
            } else if let path = CoreAudioProcessInspector.processPath(for: pid) {
                let executableName = (path as NSString).lastPathComponent
                if let displayName = Self.knownCLIKeepAwakeTools[executableName] {
                    keepAwakeHolders["cli:\(executableName)"] = displayName
                }
            }
        }
        return (activeBundles, keepAwakeHolders)
    }
}
