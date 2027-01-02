import Foundation
import Observation
import XCTest

@testable import StandooCore

final class BreakOverlayPerformanceTests: XCTestCase {

    // MARK: - Split BreakOverlay Observation & Guarded Sync Tests

    final class MockBackdropToken {}

    @Observable
    final class MockSplitBreakOverlayModel {
        var sessionID: UUID
        var kind: BreakKind
        var title: String
        var subtitle: String
        var totalDuration: Int
        var isCustom: Bool
        var isPreview: Bool
        var isTriggeredByURL: Bool

        var remainingSeconds: Int
        var progress: Double
        var canSkip: Bool
        var skipUnlockRemaining: Int
        var canEndEarly: Bool

        var settings: AppSettings
        var canPostpone: Bool
        var isPrimaryScreen: Bool
        var isSplitOpen: Bool
        var isRevealed: Bool
        var wallpaperBackdrop: MockBackdropToken?

        init(session: ActiveBreakSession, settings: AppSettings) {
            self.sessionID = session.id
            self.kind = session.kind
            self.title = session.title
            self.subtitle = session.subtitle
            self.totalDuration = session.totalDuration
            self.isCustom = session.isCustom
            self.isPreview = session.isPreview
            self.isTriggeredByURL = session.isTriggeredByURL

            self.remainingSeconds = session.remainingSeconds
            self.progress = session.progress
            self.canSkip = session.canSkip
            self.skipUnlockRemaining = session.skipUnlockRemaining
            self.canEndEarly = session.canEndEarly

            self.settings = settings
            self.canPostpone = session.canPostpone
            self.isPrimaryScreen = true
            self.isSplitOpen = false
            self.isRevealed = true
        }

        func sync(
            session: ActiveBreakSession,
            settings: AppSettings,
            canPostpone: Bool,
            wallpaperBackdrop: MockBackdropToken?
        ) {
            if self.sessionID != session.id { self.sessionID = session.id }
            if self.kind != session.kind { self.kind = session.kind }
            if self.title != session.title { self.title = session.title }
            if self.subtitle != session.subtitle { self.subtitle = session.subtitle }
            if self.totalDuration != session.totalDuration { self.totalDuration = session.totalDuration }
            if self.isCustom != session.isCustom { self.isCustom = session.isCustom }
            if self.isPreview != session.isPreview { self.isPreview = session.isPreview }
            if self.isTriggeredByURL != session.isTriggeredByURL { self.isTriggeredByURL = session.isTriggeredByURL }

            if self.remainingSeconds != session.remainingSeconds { self.remainingSeconds = session.remainingSeconds }
            let nextProgress = session.progress
            if self.progress != nextProgress { self.progress = nextProgress }
            if self.canSkip != session.canSkip { self.canSkip = session.canSkip }
            if self.skipUnlockRemaining != session.skipUnlockRemaining { self.skipUnlockRemaining = session.skipUnlockRemaining }
            if self.canEndEarly != session.canEndEarly { self.canEndEarly = session.canEndEarly }

            if self.settings != settings { self.settings = settings }
            if self.canPostpone != canPostpone { self.canPostpone = canPostpone }
            if let wallpaperBackdrop, self.wallpaperBackdrop !== wallpaperBackdrop {
                self.wallpaperBackdrop = wallpaperBackdrop
            }
        }
    }

    private final class ChangeCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var _count = 0

        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return _count
        }

        func increment() {
            lock.lock()
            _count += 1
            lock.unlock()
        }
    }

    func testCountdownTickDoesNotNotifyStaticMetadataSettingsOrBackdropObservers() {
        let sessionID = UUID()
        let startedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let initialSession = ActiveBreakSession(
            id: sessionID,
            kind: .short,
            title: "Eye Break",
            subtitle: "Look 20 feet away",
            startedAt: startedAt,
            totalDuration: 20,
            remainingSeconds: 20,
            canSkip: false,
            skipUnlockRemaining: 5,
            canPostpone: true
        )
        let initialBackdrop = MockBackdropToken()
        let model = MockSplitBreakOverlayModel(session: initialSession, settings: .default)
        model.wallpaperBackdrop = initialBackdrop

        let staticChanges = ChangeCounter()
        let countdownChanges = ChangeCounter()

        withObservationTracking {
            _ = model.sessionID
            _ = model.kind
            _ = model.title
            _ = model.subtitle
            _ = model.settings
            _ = model.wallpaperBackdrop
        } onChange: {
            staticChanges.increment()
        }

        withObservationTracking {
            _ = model.remainingSeconds
            _ = model.progress
        } onChange: {
            countdownChanges.increment()
        }

        var nextTick = initialSession
        nextTick.remainingSeconds = 19
        nextTick.skipUnlockRemaining = 4

        model.sync(
            session: nextTick,
            settings: .default,
            canPostpone: true,
            wallpaperBackdrop: initialBackdrop
        )

        XCTAssertEqual(staticChanges.count, 0)
        XCTAssertEqual(countdownChanges.count, 1)

        // Updating to a newly loaded backdrop instance publishes via !== check.
        let reloadedBackdrop = MockBackdropToken()
        model.sync(
            session: nextTick,
            settings: .default,
            canPostpone: true,
            wallpaperBackdrop: reloadedBackdrop
        )
        XCTAssertEqual(staticChanges.count, 1)
    }

    // MARK: - Hover Hide Deadline Coalescer Tests

    func testHoverHideDeadlineCoalescerExtendsDeadlineWithoutSpawningExtraTasks() {
        var coalescer = HoverHideDeadlineCoalescer()

        // First hover event spawns the single hide task.
        XCTAssertTrue(coalescer.recordActivity(now: 10.0, delay: 3.0))
        XCTAssertTrue(coalescer.isTaskActive)
        XCTAssertEqual(coalescer.deadline, 13.0)

        // High-frequency pointer moves extend deadline in place without spawning new tasks.
        for step in 1...120 {
            let timestamp = 10.0 + Double(step) * (1.0 / 60.0)
            XCTAssertFalse(coalescer.recordActivity(now: timestamp, delay: 3.0))
        }
        XCTAssertTrue(coalescer.isTaskActive)
        XCTAssertEqual(coalescer.deadline ?? 0, 15.0, accuracy: 0.0001)

        // Waking at the original deadline sees remaining time and keeps sleeping.
        let remainingAtOriginalWake = coalescer.nextSleepInterval(now: 13.0)
        XCTAssertNotNil(remainingAtOriginalWake)
        XCTAssertEqual(remainingAtOriginalWake ?? 0, 2.0, accuracy: 0.0001)
        XCTAssertTrue(coalescer.isTaskActive)

        // Waking at the final deadline clears state so caller dims controls.
        XCTAssertNil(coalescer.nextSleepInterval(now: 15.0))
        XCTAssertFalse(coalescer.isTaskActive)
        XCTAssertNil(coalescer.deadline)

        // Subsequent hover event spawns a fresh hide task.
        XCTAssertTrue(coalescer.recordActivity(now: 20.0, delay: 3.0))
        XCTAssertEqual(coalescer.deadline, 23.0)
    }

    func testHoverHideDeadlineCoalescerCancelClearsState() {
        var coalescer = HoverHideDeadlineCoalescer()
        XCTAssertTrue(coalescer.recordActivity(now: 5.0, delay: 3.4))
        coalescer.cancel()

        XCTAssertFalse(coalescer.isTaskActive)
        XCTAssertNil(coalescer.deadline)
        XCTAssertNil(coalescer.nextSleepInterval(now: 5.5))
        XCTAssertTrue(coalescer.recordActivity(now: 6.0, delay: 2.5))
    }

    // MARK: - Preview Animation Gate Policy Tests

    func testPreviewAnimationGatePolicyRespectsSelectionHoverPauseAndReduceMotion() {
        // Cover mode card respects pauseAnimations and reduceMotion.
        XCTAssertTrue(
            PreviewAnimationGatePolicy.shouldAnimateCoverMode(
                isSelected: true,
                pauseAnimations: false,
                reduceMotion: false
            )
        )
        XCTAssertFalse(
            PreviewAnimationGatePolicy.shouldAnimateCoverMode(
                isSelected: true,
                pauseAnimations: true,
                reduceMotion: false
            )
        )
        XCTAssertFalse(
            PreviewAnimationGatePolicy.shouldAnimateCoverMode(
                isSelected: false,
                pauseAnimations: false,
                reduceMotion: false
            )
        )
        XCTAssertFalse(
            PreviewAnimationGatePolicy.shouldAnimateCoverMode(
                isSelected: true,
                pauseAnimations: false,
                reduceMotion: true
            )
        )

        // Unselected, unhovered thumbnail card stays frozen.
        XCTAssertFalse(
            PreviewAnimationGatePolicy.shouldAnimateThumbnail(
                isSelected: false,
                previewActive: false,
                pauseAnimations: false,
                reduceMotion: false
            )
        )
        // Hovering an unselected thumbnail card activates preview animation.
        XCTAssertTrue(
            PreviewAnimationGatePolicy.shouldAnimateThumbnail(
                isSelected: false,
                previewActive: true,
                pauseAnimations: false,
                reduceMotion: false
            )
        )
        // Selected thumbnail card animates unless paused or Reduce Motion is enabled.
        XCTAssertTrue(
            PreviewAnimationGatePolicy.shouldAnimateThumbnail(
                isSelected: true,
                previewActive: false,
                pauseAnimations: false,
                reduceMotion: false
            )
        )
        XCTAssertFalse(
            PreviewAnimationGatePolicy.shouldAnimateThumbnail(
                isSelected: true,
                previewActive: true,
                pauseAnimations: true,
                reduceMotion: false
            )
        )
        XCTAssertFalse(
            PreviewAnimationGatePolicy.shouldAnimateThumbnail(
                isSelected: true,
                previewActive: true,
                pauseAnimations: false,
                reduceMotion: true
            )
        )
    }

    // MARK: - Metal View Occlusion & Miniaturization Pause Policy Tests

    func testMetalViewPausePolicyPausesWhenOccludedOrMiniaturizedAndResumesWhenVisible() {
        let visible = MetalViewPausePolicy.isViewVisible(
            hasWindow: true,
            windowIsVisible: true,
            windowIsOccluded: false,
            windowIsMiniaturized: false,
            isHiddenOrHasHiddenAncestor: false
        )
        XCTAssertTrue(visible)
        XCTAssertTrue(MetalViewPausePolicy.shouldRenderActiveFrames(isVisible: visible, shouldAnimate: true))
        XCTAssertFalse(MetalViewPausePolicy.shouldRenderActiveFrames(isVisible: visible, shouldAnimate: false))

        let occluded = MetalViewPausePolicy.isViewVisible(
            hasWindow: true,
            windowIsVisible: true,
            windowIsOccluded: true,
            windowIsMiniaturized: false,
            isHiddenOrHasHiddenAncestor: false
        )
        XCTAssertFalse(occluded)
        XCTAssertFalse(MetalViewPausePolicy.shouldRenderActiveFrames(isVisible: occluded, shouldAnimate: true))

        let miniaturized = MetalViewPausePolicy.isViewVisible(
            hasWindow: true,
            windowIsVisible: true,
            windowIsOccluded: false,
            windowIsMiniaturized: true,
            isHiddenOrHasHiddenAncestor: false
        )
        XCTAssertFalse(miniaturized)
        XCTAssertFalse(MetalViewPausePolicy.shouldRenderActiveFrames(isVisible: miniaturized, shouldAnimate: true))

        let detached = MetalViewPausePolicy.isViewVisible(
            hasWindow: false,
            windowIsVisible: true,
            windowIsOccluded: false,
            windowIsMiniaturized: false,
            isHiddenOrHasHiddenAncestor: false
        )
        XCTAssertFalse(detached)

        let hiddenAncestor = MetalViewPausePolicy.isViewVisible(
            hasWindow: true,
            windowIsVisible: true,
            windowIsOccluded: false,
            windowIsMiniaturized: false,
            isHiddenOrHasHiddenAncestor: true
        )
        XCTAssertFalse(hiddenAncestor)
    }

    // MARK: - Backdrop Preload Policy Tests

    func testBackdropPreloadPolicyCoversAllScreenStylesAndBackgroundTypes() {
        var settings = AppSettings.default

        // Default: .cover + .animated(.aurora) -> no preloads.
        let defaultReqs = BackdropPreloadPolicy.requirements(for: settings, screenCaptureAvailable: true)
        XCTAssertFalse(defaultReqs.shouldPreloadWallpapers)
        XCTAssertFalse(defaultReqs.shouldPreloadCustomImage)
        XCTAssertFalse(defaultReqs.requiresAnyPreload)

        // .cover + .desktopBlur -> no preloads.
        settings.coverBackground = .desktopBlur
        let blurReqs = BackdropPreloadPolicy.requirements(for: settings, screenCaptureAvailable: false)
        XCTAssertFalse(blurReqs.requiresAnyPreload)

        // .cover + .wallpaper -> wallpapers only.
        settings.coverBackground = .wallpaper
        let wallpaperReqs = BackdropPreloadPolicy.requirements(for: settings, screenCaptureAvailable: true)
        XCTAssertTrue(wallpaperReqs.shouldPreloadWallpapers)
        XCTAssertFalse(wallpaperReqs.shouldPreloadCustomImage)
        XCTAssertTrue(wallpaperReqs.requiresAnyPreload)

        // .cover + .customImage(path: "") -> empty path requires no preload.
        settings.coverBackground = .customImage(path: "")
        let emptyCustomReqs = BackdropPreloadPolicy.requirements(for: settings, screenCaptureAvailable: true)
        XCTAssertFalse(emptyCustomReqs.shouldPreloadWallpapers)
        XCTAssertFalse(emptyCustomReqs.shouldPreloadCustomImage)
        XCTAssertFalse(emptyCustomReqs.requiresAnyPreload)

        // .cover + .customImage(path: "/tmp/bg.png") -> custom image only.
        settings.coverBackground = .customImage(path: "/tmp/bg.png")
        let customReqs = BackdropPreloadPolicy.requirements(for: settings, screenCaptureAvailable: true)
        XCTAssertFalse(customReqs.shouldPreloadWallpapers)
        XCTAssertTrue(customReqs.shouldPreloadCustomImage)
        XCTAssertTrue(customReqs.requiresAnyPreload)

        // .splitScreen with capture available and succeeded -> no preloads (even if coverBackground is .customImage).
        settings.breakScreenStyle = .splitScreen
        let splitCapturedReqs = BackdropPreloadPolicy.requirements(
            for: settings,
            screenCaptureAvailable: true,
            splitScreenCaptureFailed: false
        )
        XCTAssertFalse(splitCapturedReqs.shouldPreloadWallpapers)
        XCTAssertFalse(splitCapturedReqs.shouldPreloadCustomImage)
        XCTAssertFalse(splitCapturedReqs.requiresAnyPreload)

        // .splitScreen without capture permission -> fallback wallpaper preload only.
        let splitNoPermissionReqs = BackdropPreloadPolicy.requirements(
            for: settings,
            screenCaptureAvailable: false,
            splitScreenCaptureFailed: false
        )
        XCTAssertTrue(splitNoPermissionReqs.shouldPreloadWallpapers)
        XCTAssertFalse(splitNoPermissionReqs.shouldPreloadCustomImage)
        XCTAssertTrue(splitNoPermissionReqs.requiresAnyPreload)

        // .splitScreen with capture permission but capture failed -> fallback wallpaper preload only.
        let splitFailedReqs = BackdropPreloadPolicy.requirements(
            for: settings,
            screenCaptureAvailable: true,
            splitScreenCaptureFailed: true
        )
        XCTAssertTrue(splitFailedReqs.shouldPreloadWallpapers)
        XCTAssertFalse(splitFailedReqs.shouldPreloadCustomImage)
        XCTAssertTrue(splitFailedReqs.requiresAnyPreload)
    }

    // MARK: - SplitTextureAsyncCache Tests

    func testSplitTextureAsyncCacheLookupIsNonRenderingAndDeduplicatesConcurrentRenders() async throws {
        let cache = SplitTextureAsyncCache<String>(countLimit: 4, totalCostLimit: 64 * 1024 * 1024)
        let key = try XCTUnwrap(
            SplitTextureCacheKey(preset: .leatherDark, logicalWidth: 1440, logicalHeight: 450, displayScale: 2.0)
        )

        // Synchronous lookup on a cold cache returns nil and launches zero renders.
        XCTAssertNil(cache.cachedValue(for: key))
        XCTAssertEqual(cache.renderLaunchCount, 0)
        XCTAssertEqual(cache.missCount, 1)

        // Concurrent loads for the same key execute the render closure only once.
        let renderInvocations = ChangeCounter()
        async let first = cache.loadValue(for: key) { cacheKey in
            renderInvocations.increment()
            try? await Task.sleep(nanoseconds: 25_000_000)
            return "rendered-\(cacheKey.cacheIdentifier)"
        }
        async let second = cache.loadValue(for: key) { cacheKey in
            renderInvocations.increment()
            try? await Task.sleep(nanoseconds: 25_000_000)
            return "rendered-\(cacheKey.cacheIdentifier)"
        }
        let (r1, r2) = await (first, second)
        XCTAssertEqual(r1, "rendered-\(key.cacheIdentifier)")
        XCTAssertEqual(r2, "rendered-\(key.cacheIdentifier)")
        XCTAssertEqual(renderInvocations.count, 1)
        XCTAssertEqual(cache.renderLaunchCount, 1)

        // Subsequent synchronous lookup hits without rendering.
        XCTAssertEqual(cache.cachedValue(for: key), "rendered-\(key.cacheIdentifier)")
        XCTAssertEqual(renderInvocations.count, 1)
    }

    func testSplitTextureAsyncCacheEvictsByCountAndTotalCost() throws {
        let keyA = try XCTUnwrap(
            SplitTextureCacheKey(preset: .linen, logicalWidth: 100, logicalHeight: 100, displayScale: 1.0)
        )
        let keyB = try XCTUnwrap(
            SplitTextureCacheKey(preset: .brushedMetal, logicalWidth: 100, logicalHeight: 100, displayScale: 1.0)
        )
        let keyC = try XCTUnwrap(
            SplitTextureCacheKey(preset: .cuttingMatGreen, logicalWidth: 100, logicalHeight: 100, displayScale: 1.0)
        )

        // Each 100x100@1x entry costs 40,000 bytes; limit to 2 entries / 80,000 bytes.
        let cache = SplitTextureAsyncCache<String>(countLimit: 2, totalCostLimit: keyA.estimatedByteCost * 2)
        cache.insert("A", for: keyA)
        cache.insert("B", for: keyB)
        XCTAssertEqual(cache.count, 2)
        XCTAssertEqual(cache.totalCost, keyA.estimatedByteCost * 2)

        // Touch keyA so keyB becomes least-recently used, then insert keyC.
        XCTAssertEqual(cache.cachedValue(for: keyA), "A")
        cache.insert("C", for: keyC)

        XCTAssertEqual(cache.count, 2)
        XCTAssertEqual(cache.cachedValue(for: keyA), "A")
        XCTAssertNil(cache.cachedValue(for: keyB))
        XCTAssertEqual(cache.cachedValue(for: keyC), "C")
    }

    // MARK: - HUD Pulse Animation Policy & Isolation Tests

    @Observable
    final class MockPreBreakBannerModel {
        var nextKind: BreakKind = .short
        var secondsRemaining: Int = 60
        var allowAdvanceSkip: Bool = false
        var capabilities = PreBreakCapabilities(
            canPostponeToday: true,
            postponesRemainingToday: 2,
            canAdvanceSkipToday: true,
            advanceSkipsRemainingToday: 1
        )
        var pauseAnimations: Bool = false
        var isVisible: Bool = true

        func updateCountdown(nextKind: BreakKind, secondsRemaining: Int) {
            if self.nextKind != nextKind { self.nextKind = nextKind }
            if self.secondsRemaining != secondsRemaining { self.secondsRemaining = secondsRemaining }
        }
    }

    func testHUDPulseAnimationPolicyRequiresVisibilityAndActiveMotion() {
        XCTAssertTrue(
            HUDPulseAnimationPolicy.shouldAnimatePulse(
                isVisible: true,
                reduceMotion: false,
                pauseAnimations: false
            )
        )
        XCTAssertFalse(
            HUDPulseAnimationPolicy.shouldAnimatePulse(
                isVisible: false,
                reduceMotion: false,
                pauseAnimations: false
            )
        )
        XCTAssertFalse(
            HUDPulseAnimationPolicy.shouldAnimatePulse(
                isVisible: true,
                reduceMotion: true,
                pauseAnimations: false
            )
        )
        XCTAssertFalse(
            HUDPulseAnimationPolicy.shouldAnimatePulse(
                isVisible: true,
                reduceMotion: false,
                pauseAnimations: true
            )
        )
    }

    func testPreBreakBannerCountdownTickIsolatesOuterObserversAndGuardsEqualWrites() {
        let model = MockPreBreakBannerModel()
        let outerChanges = ChangeCounter()
        let countdownChanges = ChangeCounter()

        withObservationTracking {
            _ = model.nextKind
            _ = model.capabilities
            _ = model.allowAdvanceSkip
            _ = model.pauseAnimations
            _ = model.isVisible
        } onChange: {
            outerChanges.increment()
        }

        withObservationTracking {
            _ = model.secondsRemaining
        } onChange: {
            countdownChanges.increment()
        }

        // Identical values trigger zero observation notifications.
        model.updateCountdown(nextKind: .short, secondsRemaining: 60)
        XCTAssertEqual(outerChanges.count, 0)
        XCTAssertEqual(countdownChanges.count, 0)

        // Mutating secondsRemaining notifies only the countdown leaf observer.
        model.updateCountdown(nextKind: .short, secondsRemaining: 59)
        XCTAssertEqual(outerChanges.count, 0)
        XCTAssertEqual(countdownChanges.count, 1)
    }

    // MARK: - Overlay Focus Handoff Tracker Tests

    func testOverlayFocusHandoffTrackerPreservesPreviousAppAcrossHotPlugAndTransientEmptyScreens() {
        var tracker = OverlayFocusHandoffTracker<String, String>()

        // Initial break presentation focuses primary panel on display 1 and records prior app.
        tracker.focus(panelID: "panel-1", frontmostApp: "com.apple.Safari", isOwnApp: false)
        XCTAssertEqual(tracker.previousFrontmostApp, "com.apple.Safari")
        XCTAssertEqual(tracker.activeFocusedPanelIDs, ["panel-1"])

        // Primary display disconnects: promote fallback panel-2 BEFORE releasing panel-1.
        tracker.focus(panelID: "panel-2", frontmostApp: "com.lovgeb.Standoo", isOwnApp: true)
        let restoredOnDisconnect = tracker.release(panelID: "panel-1")
        XCTAssertNil(restoredOnDisconnect)
        XCTAssertEqual(tracker.previousFrontmostApp, "com.apple.Safari")
        XCTAssertEqual(tracker.activeFocusedPanelIDs, ["panel-2"])

        // Transient empty screen list (lid close): release panel-2 without restoring prior app yet.
        let restoredOnTransientEmpty = tracker.release(panelID: "panel-2", restorePreviousApp: false)
        XCTAssertNil(restoredOnTransientEmpty)
        XCTAssertEqual(tracker.previousFrontmostApp, "com.apple.Safari")
        XCTAssertTrue(tracker.activeFocusedPanelIDs.isEmpty)

        // Break ends while screens are still empty -> restorePreviousAppIfIdle returns Safari once.
        XCTAssertEqual(tracker.restorePreviousAppIfIdle(), "com.apple.Safari")
        XCTAssertNil(tracker.previousFrontmostApp)
        XCTAssertNil(tracker.restorePreviousAppIfIdle())

        // Normal close: releasing the last focused panel restores previousFrontmostApp.
        tracker.focus(panelID: "panel-3", frontmostApp: "com.apple.dt.Xcode", isOwnApp: false)
        tracker.transferFocus(from: "panel-3", to: "panel-4", frontmostApp: "com.lovgeb.Standoo", isOwnApp: true)
        XCTAssertEqual(tracker.previousFrontmostApp, "com.apple.dt.Xcode")
        XCTAssertEqual(tracker.activeFocusedPanelIDs, ["panel-4"])
        XCTAssertEqual(tracker.release(panelID: "panel-4"), "com.apple.dt.Xcode")
        XCTAssertNil(tracker.previousFrontmostApp)
    }
}
