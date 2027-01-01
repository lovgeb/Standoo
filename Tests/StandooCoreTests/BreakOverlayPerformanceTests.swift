import Foundation
import Observation
import XCTest

@testable import StandooCore

final class BreakOverlayPerformanceTests: XCTestCase {

    // MARK: - Split BreakOverlay Observation & Guarded Sync Tests

    private final class MockBackdropToken {}

    @Observable
    private final class MockSplitBreakOverlayModel {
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
}
