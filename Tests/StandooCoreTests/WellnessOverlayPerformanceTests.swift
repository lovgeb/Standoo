import XCTest

@testable import StandooCore

final class WellnessOverlayPerformanceTests: XCTestCase {

    // MARK: - MomentBackdropMaskKey Tests

    func testMaskKeyIsStableForUnchangedGeometryAndSubQuantizationJitter() {
        let lightA = QuantizedMomentLight(x: 0.5001, y: 0.2502, radius: 0.4201, weight: 1.0)
        let lightB = QuantizedMomentLight(x: 0.5003, y: 0.2499, radius: 0.4198, weight: 0.9997)

        let keyA = MomentBackdropMaskKey(width: 2560, height: 1440, maxOpacity: 0.42, lights: [lightA])
        let keyB = MomentBackdropMaskKey(width: 2560, height: 1440, maxOpacity: 0.42, lights: [lightB])

        XCTAssertNotNil(keyA)
        XCTAssertEqual(keyA, keyB)
        XCTAssertEqual(keyA?.gridWidth, 213)
        XCTAssertEqual(keyA?.gridHeight, 120)
    }

    func testMaskKeyChangesWhenGeometryOpacityOrLightsChange() {
        let baseLight = QuantizedMomentLight(x: 0.5, y: 0.25, radius: 0.42, weight: 1.0)
        let movedLight = QuantizedMomentLight(x: 0.52, y: 0.25, radius: 0.42, weight: 1.0)
        let resizedLight = QuantizedMomentLight(x: 0.5, y: 0.25, radius: 0.50, weight: 1.0)
        let reweightedLight = QuantizedMomentLight(x: 0.5, y: 0.25, radius: 0.42, weight: 0.7)

        let base = MomentBackdropMaskKey(width: 1920, height: 1080, maxOpacity: 0.42, lights: [baseLight])
        let differentSize = MomentBackdropMaskKey(width: 2560, height: 1440, maxOpacity: 0.42, lights: [baseLight])
        let differentOpacity = MomentBackdropMaskKey(width: 1920, height: 1080, maxOpacity: 0.75, lights: [baseLight])
        let differentPos = MomentBackdropMaskKey(width: 1920, height: 1080, maxOpacity: 0.42, lights: [movedLight])
        let differentRadius = MomentBackdropMaskKey(width: 1920, height: 1080, maxOpacity: 0.42, lights: [resizedLight])
        let differentWeight = MomentBackdropMaskKey(width: 1920, height: 1080, maxOpacity: 0.42, lights: [reweightedLight])

        XCTAssertNotEqual(base, differentSize)
        XCTAssertNotEqual(base, differentOpacity)
        XCTAssertNotEqual(base, differentPos)
        XCTAssertNotEqual(base, differentRadius)
        XCTAssertNotEqual(base, differentWeight)
    }

    func testMaskKeyRejectsInvalidSizesAndEmptyLights() {
        let light = QuantizedMomentLight(x: 0.5, y: 0.5, radius: 0.4, weight: 1.0)

        XCTAssertNil(MomentBackdropMaskKey(width: 0, height: 900, maxOpacity: 0.42, lights: [light]))
        XCTAssertNil(MomentBackdropMaskKey(width: 1, height: 900, maxOpacity: 0.42, lights: [light]))
        XCTAssertNil(MomentBackdropMaskKey(width: 1440, height: 1, maxOpacity: 0.42, lights: [light]))
        XCTAssertNil(MomentBackdropMaskKey(width: .nan, height: 900, maxOpacity: 0.42, lights: [light]))
        XCTAssertNil(MomentBackdropMaskKey(width: 1440, height: .infinity, maxOpacity: 0.42, lights: [light]))
        XCTAssertNil(MomentBackdropMaskKey(width: 1440, height: 900, maxOpacity: .nan, lights: [light]))
        XCTAssertNil(MomentBackdropMaskKey(width: 1440, height: 900, maxOpacity: 0.42, lights: []))
    }

    // MARK: - MomentBackdropMaskCache Tests

    func testMaskCacheAvoidsRebuildsAcrossRepeatedHoverEquivalentEvaluations() throws {
        let cache = MomentBackdropMaskCache<String>(capacity: 16)
        let light = QuantizedMomentLight(x: 0.5, y: 0.2, radius: 0.35, weight: 1.0)
        let key = try XCTUnwrap(
            MomentBackdropMaskKey(width: 2560, height: 1440, maxOpacity: 0.42, lights: [light])
        )

        var rebuildCount = 0
        for _ in 0..<50 {
            if cache.value(forKey: key) == nil {
                rebuildCount += 1
                cache.insert("mask-\(rebuildCount)", forKey: key)
            }
        }

        XCTAssertEqual(rebuildCount, 1)
        XCTAssertEqual(cache.missCount, 1)
        XCTAssertEqual(cache.hitCount, 49)
        XCTAssertEqual(cache.count, 1)
    }

    func testMaskCacheEvictsLeastRecentlyUsedEntriesAtCapacity() throws {
        let cache = MomentBackdropMaskCache<Int>(capacity: 3)
        let keys: [MomentBackdropMaskKey] = try (0..<4).map { idx in
            let light = QuantizedMomentLight(x: 0.1 + Double(idx) * 0.2, y: 0.5, radius: 0.3, weight: 1.0)
            return try XCTUnwrap(
                MomentBackdropMaskKey(width: 1440, height: 900, maxOpacity: 0.42, lights: [light])
            )
        }

        cache.insert(0, forKey: keys[0])
        cache.insert(1, forKey: keys[1])
        cache.insert(2, forKey: keys[2])
        XCTAssertEqual(cache.count, 3)

        // Touch key 0 so key 1 becomes the least recently used entry.
        XCTAssertEqual(cache.value(forKey: keys[0]), 0)

        // Inserting key 3 must evict key 1 while preserving keys 0, 2, and 3.
        cache.insert(3, forKey: keys[3])
        XCTAssertEqual(cache.count, 3)
        XCTAssertNil(cache.value(forKey: keys[1]))
        XCTAssertEqual(cache.value(forKey: keys[0]), 0)
        XCTAssertEqual(cache.value(forKey: keys[2]), 2)
        XCTAssertEqual(cache.value(forKey: keys[3]), 3)

        cache.removeAll()
        XCTAssertEqual(cache.count, 0)
        XCTAssertEqual(cache.hitCount, 0)
        XCTAssertEqual(cache.missCount, 0)
    }

    // MARK: - PointerStationaryFilter Tests

    func testPointerStationaryFilterShortCircuitsStationaryPointerAndDeduplicatesOrigins() {
        var filter = PointerStationaryFilter()

        // Initial pointer sample is processed.
        XCTAssertTrue(filter.shouldProcessPointerMove(x: 400, y: 300))
        // Repeated stationary coordinates short-circuit.
        XCTAssertFalse(filter.shouldProcessPointerMove(x: 400, y: 300))
        XCTAssertFalse(filter.shouldProcessPointerMove(x: 400, y: 300))
        // Forced evaluation bypasses stationary guard (e.g. region updates or presentation).
        XCTAssertTrue(filter.shouldProcessPointerMove(x: 400, y: 300, force: true))
        // Pointer movement is processed.
        XCTAssertTrue(filter.shouldProcessPointerMove(x: 401, y: 300))
        XCTAssertFalse(filter.shouldProcessPointerMove(x: 401, y: 300))
        XCTAssertTrue(filter.shouldProcessPointerMove(x: 401, y: 302))

        // Panel origin deduplication skips unchanged frames.
        XCTAssertTrue(filter.shouldUpdateOrigin(x: 415, y: 252))
        XCTAssertFalse(filter.shouldUpdateOrigin(x: 415, y: 252))
        XCTAssertTrue(filter.shouldUpdateOrigin(x: 415, y: 252, force: true))
        XCTAssertTrue(filter.shouldUpdateOrigin(x: 420, y: 252))

        // Non-finite coordinates are safely rejected.
        XCTAssertFalse(filter.shouldProcessPointerMove(x: .nan, y: 100))
        XCTAssertFalse(filter.shouldUpdateOrigin(x: 100, y: .infinity))

        // Reset allows the previous coordinates to be processed again on next show.
        filter.reset()
        XCTAssertTrue(filter.shouldProcessPointerMove(x: 401, y: 302))
        XCTAssertTrue(filter.shouldUpdateOrigin(x: 420, y: 252))
    }

    // MARK: - WellnessOrbWobblePolicy Tests

    func testCustomDockedOrbWobblesOnlyWhenHoveredAndPlaying() {
        // Docked idle reminder must NOT wobble when unhovered.
        XCTAssertFalse(
            WellnessOrbWobblePolicy.shouldWobbleCustomDockedOrb(
                reduceMotion: false,
                isMinimized: true,
                isTicked: false,
                isHovered: false,
                isPlaying: true
            )
        )

        // Docked reminder wobbles when hovered and playing without Reduce Motion.
        XCTAssertTrue(
            WellnessOrbWobblePolicy.shouldWobbleCustomDockedOrb(
                reduceMotion: false,
                isMinimized: true,
                isTicked: false,
                isHovered: true,
                isPlaying: true
            )
        )

        // Paused preview, Reduce Motion, ticked state, or expanded banner must NOT wobble.
        XCTAssertFalse(
            WellnessOrbWobblePolicy.shouldWobbleCustomDockedOrb(
                reduceMotion: false,
                isMinimized: true,
                isTicked: false,
                isHovered: true,
                isPlaying: false
            )
        )
        XCTAssertFalse(
            WellnessOrbWobblePolicy.shouldWobbleCustomDockedOrb(
                reduceMotion: true,
                isMinimized: true,
                isTicked: false,
                isHovered: true,
                isPlaying: true
            )
        )
        XCTAssertFalse(
            WellnessOrbWobblePolicy.shouldWobbleCustomDockedOrb(
                reduceMotion: false,
                isMinimized: true,
                isTicked: true,
                isHovered: true,
                isPlaying: true
            )
        )
        XCTAssertFalse(
            WellnessOrbWobblePolicy.shouldWobbleCustomDockedOrb(
                reduceMotion: false,
                isMinimized: false,
                isTicked: false,
                isHovered: true,
                isPlaying: true
            )
        )
    }

    func testChoreographyOrbWobblesOnlyWhenVisiblePlayingAndNotReducedMotion() {
        XCTAssertTrue(
            WellnessOrbWobblePolicy.shouldWobbleChoreographyOrb(
                reduceMotion: false,
                isVisible: true,
                isPlaying: true
            )
        )
        // Paused preview in Settings must NOT wobble.
        XCTAssertFalse(
            WellnessOrbWobblePolicy.shouldWobbleChoreographyOrb(
                reduceMotion: false,
                isVisible: true,
                isPlaying: false
            )
        )
        XCTAssertFalse(
            WellnessOrbWobblePolicy.shouldWobbleChoreographyOrb(
                reduceMotion: true,
                isVisible: true,
                isPlaying: true
            )
        )
        XCTAssertFalse(
            WellnessOrbWobblePolicy.shouldWobbleChoreographyOrb(
                reduceMotion: false,
                isVisible: false,
                isPlaying: true
            )
        )
    }
}
