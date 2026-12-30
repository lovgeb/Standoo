import AppKit
import CoreGraphics
import Foundation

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
}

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

    private static let recorderBundleIDs: [String: String] = [
        "com.obsproject.obs-studio": "OBS Studio",
        "com.telestream.screenflow10": "ScreenFlow",
        "com.loom.desktop": "Loom",
        "pl.maketheweb.cleanshotx": "CleanShot X",
        "com.wulkano.kap": "Kap",
        "com.apple.screencaptureui": "macOS Screenshot",
        "com.apple.ScreenSharingAgent": "Screen Sharing"
    ]

    private static let gameBundlePrefixes: [String] = [
        "com.valvesoftware.steam",
        "com.epicgames.",
        "com.blizzard.",
        "com.riotgames.",
        "com.unity3d.",
        "com.feralinteractive."
    ]

    private static let browserBundleIDs: Set<String> = [
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
        "com.kagi.kagimacOS",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "org.mozilla.firefox"
    ]

    private init() {}

    public func detectStatus() -> WindowMediaStatus {
        let front = NSWorkspace.shared.frontmostApplication
        let frontBid = front?.bundleIdentifier
        let frontName = front?.localizedName
        let frontPID = front?.processIdentifier

        let runningApps = NSWorkspace.shared.runningApplications
        let runningIDs = Set(runningApps.compactMap { $0.bundleIdentifier })

        let isFullscreen = frontPID.map { isProcessFullscreen(pid: $0) } ?? false

        // Screen recording / sharing detection by known recorder apps or active screen share overlay windows.
        var recorderName: String?
        var recorderBid: String?
        for app in runningApps {
            if let bid = app.bundleIdentifier, let name = Self.recorderBundleIDs[bid] {
                recorderName = name
                recorderBid = bid
                break
            }
        }

        // Video detection: dedicated video players + fullscreen browsers.
        let frontIsVideoPlayer = frontBid.map { Self.videoBundleIDs.contains($0) } ?? false
        let frontIsFullscreenBrowser = isFullscreen && (frontBid.map { Self.browserBundleIDs.contains($0) } ?? false)
        let bgVideoRunning = !runningIDs.isDisjoint(with: Self.videoBundleIDs)

        // Fullscreen game detection: known game bundle prefixes in fullscreen.
        let isGame = isFullscreen && (frontBid.map { bid in
            Self.gameBundlePrefixes.contains { bid.hasPrefix($0) }
        } ?? false)

        return WindowMediaStatus(
            frontmostBundleID: frontBid,
            frontmostAppName: frontName,
            isFrontmostFullscreen: isFullscreen,
            runningBundleIDs: runningIDs,
            isVideoPlayingForeground: frontIsVideoPlayer || frontIsFullscreenBrowser,
            isVideoPlayingBackground: bgVideoRunning,
            isFullscreenGame: isGame,
            screenRecordingAppName: recorderName,
            screenRecordingBundleID: recorderBid
        )
    }

    private func isProcessFullscreen(pid: pid_t) -> Bool {
        guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return false }

        for info in windowList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }
            for screen in screens {
                let sf = screen.frame
                if abs(bounds.width - sf.width) <= 4 && abs(bounds.height - sf.height) <= 4 {
                    return true
                }
            }
        }
        return false
    }
}
