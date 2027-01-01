import Foundation

/// Quantized representation of a `MomentBackdropView` radial light source for stable L6 mask caching.
public struct QuantizedMomentLight: Hashable, Sendable {
    public let xMilli: Int
    public let yMilli: Int
    public let radiusMilli: Int
    public let weightMilli: Int

    public init(x: Double, y: Double, radius: Double, weight: Double) {
        self.xMilli = Self.quantize(x)
        self.yMilli = Self.quantize(y)
        self.radiusMilli = Self.quantize(max(0.01, radius))
        self.weightMilli = Self.quantize(max(0.0, min(1.0, weight)))
    }

    private static func quantize(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int((value * 1000.0).rounded())
    }
}

/// Pure-Foundation quantized cache key for `MomentBackdropView`'s downsampled L6 CPU mask.
public struct MomentBackdropMaskKey: Hashable, Sendable {
    public let gridWidth: Int
    public let gridHeight: Int
    public let aspectMilli: Int
    public let maxOpacityMilli: Int
    public let lights: [QuantizedMomentLight]

    public init?(
        width: Double,
        height: Double,
        maxOpacity: Double,
        lights: [QuantizedMomentLight]
    ) {
        guard width.isFinite, height.isFinite, maxOpacity.isFinite,
            width > 1.0, height > 1.0, !lights.isEmpty
        else {
            return nil
        }
        self.gridWidth = max(2, Int(floor(width / 12.0)))
        self.gridHeight = max(2, Int(floor(height / 12.0)))
        let aspect = max(0.01, width / max(1.0, height))
        self.aspectMilli = Int((aspect * 1000.0).rounded())
        let clampedOpacity = max(0.0, min(1.0, maxOpacity))
        self.maxOpacityMilli = Int((clampedOpacity * 1000.0).rounded())
        self.lights = lights
    }
}

/// Thread-safe bounded LRU cache for rendered L6 backdrop masks.
public final class MomentBackdropMaskCache<Value: Sendable>: @unchecked Sendable {
    public let capacity: Int

    private let lock = NSLock()
    private var storage: [MomentBackdropMaskKey: Value] = [:]
    private var usageOrder: [MomentBackdropMaskKey] = []
    private var _hitCount: Int = 0
    private var _missCount: Int = 0

    public init(capacity: Int = 16) {
        self.capacity = max(1, capacity)
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.count
    }

    public var hitCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _hitCount
    }

    public var missCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _missCount
    }

    public func value(forKey key: MomentBackdropMaskKey) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        guard let value = storage[key] else {
            _missCount += 1
            return nil
        }
        _hitCount += 1
        promoteKeyLocked(key)
        return value
    }

    public func insert(_ value: Value, forKey key: MomentBackdropMaskKey) {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = value
        promoteKeyLocked(key)
        while usageOrder.count > capacity {
            let evicted = usageOrder.removeFirst()
            storage.removeValue(forKey: evicted)
        }
    }

    public func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
        usageOrder.removeAll()
        _hitCount = 0
        _missCount = 0
    }

    private func promoteKeyLocked(_ key: MomentBackdropMaskKey) {
        if let existingIndex = usageOrder.firstIndex(of: key) {
            usageOrder.remove(at: existingIndex)
        }
        usageOrder.append(key)
    }
}

/// Pure-Foundation stationary pointer and origin deduplication tracker used by
/// `PointerHitTestCoordinator` and `PreBreakHUDController` to skip redundant work when idle.
public struct PointerStationaryFilter: Equatable, Sendable {
    private var lastPointerX: Double?
    private var lastPointerY: Double?
    private var lastOriginX: Double?
    private var lastOriginY: Double?

    public init() {}

    /// Returns `true` when pointer coordinates changed (or `force` is `true`) and updates the cached coordinates.
    public mutating func shouldProcessPointerMove(x: Double, y: Double, force: Bool = false) -> Bool {
        guard x.isFinite, y.isFinite else { return false }
        if !force, lastPointerX == x, lastPointerY == y {
            return false
        }
        lastPointerX = x
        lastPointerY = y
        return true
    }

    /// Returns `true` when the computed window origin changed (or `force` is `true`) and updates the cached origin.
    public mutating func shouldUpdateOrigin(x: Double, y: Double, force: Bool = false) -> Bool {
        guard x.isFinite, y.isFinite else { return false }
        if !force, lastOriginX == x, lastOriginY == y {
            return false
        }
        lastOriginX = x
        lastOriginY = y
        return true
    }

    /// Clears cached pointer and origin coordinates so the next evaluation runs unconditionally.
    public mutating func reset() {
        lastPointerX = nil
        lastPointerY = nil
        lastOriginX = nil
        lastOriginY = nil
    }
}

/// Pure-Foundation idle wobble gating rules for `GlassOrbView` across wellness overlays and previews.
public enum WellnessOrbWobblePolicy {
    /// Docked custom reminders remain static at rest and only wobble when hovered and actively playing.
    public static func shouldWobbleCustomDockedOrb(
        reduceMotion: Bool,
        isMinimized: Bool,
        isTicked: Bool,
        isHovered: Bool,
        isPlaying: Bool
    ) -> Bool {
        !reduceMotion && isMinimized && !isTicked && isHovered && isPlaying
    }

    /// Built-in wellness choreography orbs only wobble when visible, playing, and not in Reduce Motion.
    public static func shouldWobbleChoreographyOrb(
        reduceMotion: Bool,
        isVisible: Bool,
        isPlaying: Bool
    ) -> Bool {
        !reduceMotion && isVisible && isPlaying
    }
}
