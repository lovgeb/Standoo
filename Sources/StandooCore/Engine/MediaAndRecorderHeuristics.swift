import Foundation

/// Pure-Foundation helper for resolving child/helper process IDs back to running parent app bundle IDs,
/// with caching and dead-PID eviction.
public final class ProcessBundleResolver: @unchecked Sendable {
    private let lock = NSLock()
    private var cachedHelperPIDToBundleID: [Int32: String] = [:]
    private let maxCacheEntries: Int

    public init(maxCacheEntries: Int = 256) {
        self.maxCacheEntries = max(16, maxCacheEntries)
    }

    public func evictDeadPIDs(isAlive: (Int32) -> Bool, runningBundleIDs: Set<String>) {
        lock.lock()
        defer { lock.unlock() }
        cachedHelperPIDToBundleID = cachedHelperPIDToBundleID.filter { pid, bundleID in
            runningBundleIDs.contains(bundleID) && isAlive(pid)
        }
    }

    public func clearCache() {
        lock.lock()
        cachedHelperPIDToBundleID.removeAll()
        lock.unlock()
    }

    public var cachedEntryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return cachedHelperPIDToBundleID.count
    }

    public func resolveBundleID(
        for pid: Int32,
        processBundleID: String?,
        pidToBundleID: [Int32: String],
        runningBundleIDs: Set<String>,
        parentPIDProvider: ((Int32) -> Int32?)? = nil,
        processPathProvider: ((Int32) -> String?)? = nil
    ) -> String? {
        if let direct = pidToBundleID[pid] {
            return direct
        }

        if pid > 0 {
            lock.lock()
            let cached = cachedHelperPIDToBundleID[pid]
            lock.unlock()
            if let cached, runningBundleIDs.contains(cached) {
                return cached
            }
        }

        if let matchedByString = Self.matchProcessBundleID(processBundleID, runningBundleIDs: runningBundleIDs) {
            cache(pid: pid, bundleID: matchedByString)
            return matchedByString
        }

        if pid > 0, let parentPIDProvider {
            var currentPID = pid
            var visited: Set<Int32> = [pid]
            for _ in 0..<6 {
                guard let parentPID = parentPIDProvider(currentPID),
                    parentPID > 1,
                    !visited.contains(parentPID)
                else {
                    break
                }
                visited.insert(parentPID)
                if let parentBundle = pidToBundleID[parentPID] {
                    cache(pid: pid, bundleID: parentBundle)
                    return parentBundle
                }
                currentPID = parentPID
            }
        }

        if pid > 0, let path = processPathProvider?(pid), !path.isEmpty {
            if let matchedByPath = Self.matchProcessPath(path, runningBundleIDs: runningBundleIDs) {
                cache(pid: pid, bundleID: matchedByPath)
                return matchedByPath
            }
        }

        return nil
    }

    public static func matchProcessBundleID(_ processBundleID: String?, runningBundleIDs: Set<String>) -> String? {
        guard let pBid = processBundleID, !pBid.isEmpty else { return nil }
        if runningBundleIDs.contains(pBid) {
            return pBid
        }
        if pBid.hasPrefix("com.apple.WebKit") {
            return preferredRunningWebKitBrowser(from: runningBundleIDs)
        }
        // Prefer the longest matching running bundle ID prefix so nested helpers resolve deterministically.
        return
            runningBundleIDs
            .filter { pBid.hasPrefix($0 + ".") }
            .max(by: { $0.count < $1.count })
    }

    public static func matchProcessPath(_ path: String, runningBundleIDs: Set<String>) -> String? {
        if path.contains("WebKit.framework") || path.contains("com.apple.WebKit") {
            return preferredRunningWebKitBrowser(from: runningBundleIDs)
        }
        if path.contains("Firefox.app"), runningBundleIDs.contains("org.mozilla.firefox") {
            return "org.mozilla.firefox"
        }
        if path.contains("Google Chrome.app"), runningBundleIDs.contains("com.google.Chrome") {
            return "com.google.Chrome"
        }
        if path.contains("Arc.app"), runningBundleIDs.contains("company.thebrowser.Browser") {
            return "company.thebrowser.Browser"
        }
        if path.contains("Brave Browser.app"), runningBundleIDs.contains("com.brave.Browser") {
            return "com.brave.Browser"
        }
        if path.contains("Microsoft Edge.app"), runningBundleIDs.contains("com.microsoft.edgemac") {
            return "com.microsoft.edgemac"
        }
        if path.contains("Vivaldi.app"), runningBundleIDs.contains("com.vivaldi.Vivaldi") {
            return "com.vivaldi.Vivaldi"
        }
        if path.contains("Opera.app"), runningBundleIDs.contains("com.operasoftware.Opera") {
            return "com.operasoftware.Opera"
        }
        if path.contains("Discord"), runningBundleIDs.contains("com.hnc.Discord") {
            return "com.hnc.Discord"
        }
        if path.contains("Slack"), runningBundleIDs.contains("com.tinyspeck.slackmacgap") {
            return "com.tinyspeck.slackmacgap"
        }
        if path.contains("zoom.us"), runningBundleIDs.contains("us.zoom.xos") {
            return "us.zoom.xos"
        }
        return nil
    }

    private static func preferredRunningWebKitBrowser(from runningBundleIDs: Set<String>) -> String? {
        if runningBundleIDs.contains("com.apple.Safari") {
            return "com.apple.Safari"
        }
        if runningBundleIDs.contains("com.apple.SafariTechnologyPreview") {
            return "com.apple.SafariTechnologyPreview"
        }
        if runningBundleIDs.contains("com.kagi.kagimacOS") {
            return "com.kagi.kagimacOS"
        }
        return nil
    }

    private func cache(pid: Int32, bundleID: String) {
        guard pid > 0 else { return }
        lock.lock()
        if cachedHelperPIDToBundleID.count >= maxCacheEntries {
            cachedHelperPIDToBundleID.removeAll(keepingCapacity: true)
        }
        cachedHelperPIDToBundleID[pid] = bundleID
        lock.unlock()
    }
}

/// Applies a short continuous dwell threshold to screen-capture detections so transient
/// screenshot/thumbnail overlays do not trigger Smart Pause or mute wellness chimes.
public struct ScreenCaptureDwellTracker: Equatable {
    public let dwellSeconds: TimeInterval
    private var firstSeenAtByBundleID: [String: Date] = [:]

    public init(dwellSeconds: TimeInterval = 1.5) {
        self.dwellSeconds = max(0, dwellSeconds)
    }

    public mutating func reset() {
        firstSeenAtByBundleID.removeAll()
    }

    public mutating func update(detectedBundleIDs: Set<String>, now: Date) -> Set<String> {
        firstSeenAtByBundleID = firstSeenAtByBundleID.filter { detectedBundleIDs.contains($0.key) }
        var confirmed: Set<String> = []
        for bid in detectedBundleIDs {
            if let firstSeen = firstSeenAtByBundleID[bid] {
                if now.timeIntervalSince(firstSeen) >= dwellSeconds {
                    confirmed.insert(bid)
                }
            } else {
                firstSeenAtByBundleID[bid] = now
                if dwellSeconds <= 0 {
                    confirmed.insert(bid)
                }
            }
        }
        return confirmed
    }
}

/// Pure-Foundation window-layer/bounds heuristics for screen-recording and screen-sharing overlays.
public enum RecorderOverlayClassifier {
    public enum Category: Equatable {
        case dedicatedResidentRecorder
        case quickTimePlayer
        case conferencingApp
    }

    public struct ScreenSize: Equatable {
        public let width: Double
        public let height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    /// Returns true if a window with the given layer and dimensions represents an active capture/sharing overlay.
    public static func isActiveCaptureOverlay(
        category: Category,
        layer: Int,
        width: Double,
        height: Double,
        screenSizes: [ScreenSize]
    ) -> Bool {
        // Never treat normal layer-0 windows (chat, idle video playback) as capture overlays.
        guard layer > 0 else { return false }
        // Exclude compact menu-bar status item windows (layer 25, height <= 36).
        let isMenuBarStatusItem = (layer == 25 && height <= 36)
        guard !isMenuBarStatusItem else { return false }

        switch category {
        case .dedicatedResidentRecorder:
            return width >= 40 && height >= 40
        case .quickTimePlayer:
            // QuickTime screen recording renders floating/status recording controls (layer >= 3)
            // or a selection overlay, whereas local video playback uses layer 0.
            return layer >= 3 && width >= 120 && height >= 30
        case .conferencingApp:
            // Screen sharing renders either a near-fullscreen elevated border overlay
            // or an elevated floating share-control toolbar/pill (layer >= 3).
            let coversDisplay = screenSizes.contains { screen in
                screen.width > 0 && screen.height > 0 && width >= screen.width * 0.6 && height >= screen.height * 0.6
            }
            if coversDisplay {
                return true
            }
            let isFloatingShareBar = layer >= 3 && width >= 120 && height >= 24 && height <= 120
            return isFloatingShareBar
        }
    }

    /// Filters active recorder bundle IDs against user exclusions and returns the primary active recorder if any.
    public static func primaryActiveRecorder(
        activeBundleIDs: Set<String>,
        excludedBundleIDs: Set<String>
    ) -> String? {
        activeBundleIDs.sorted().first { !excludedBundleIDs.contains($0) }
    }
}
