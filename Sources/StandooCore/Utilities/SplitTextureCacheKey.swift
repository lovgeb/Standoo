import Foundation

/// Pure-Foundation cache key and sizing helpers for pre-rendered Split-the-Screen textures.
public struct SplitTextureCacheKey: Hashable, Sendable {
    public let preset: SplitTexturePreset
    public let logicalWidth: Int
    public let logicalHeight: Int
    public let scalePercent: Int

    public init?(
        preset: SplitTexturePreset,
        logicalWidth: Double,
        logicalHeight: Double,
        displayScale: Double
    ) {
        guard logicalWidth.isFinite, logicalHeight.isFinite, displayScale.isFinite,
            logicalWidth > 0, logicalHeight > 0, displayScale > 0
        else {
            return nil
        }
        self.preset = preset
        self.logicalWidth = max(1, Int(logicalWidth.rounded()))
        self.logicalHeight = max(1, Int(logicalHeight.rounded()))
        self.scalePercent = max(50, Int((displayScale * 100.0).rounded()))
    }

    public var displayScale: Double {
        Double(scalePercent) / 100.0
    }

    public var pixelWidth: Int {
        max(1, Int((Double(logicalWidth) * displayScale).rounded()))
    }

    public var pixelHeight: Int {
        max(1, Int((Double(logicalHeight) * displayScale).rounded()))
    }

    /// Estimated RGBA8 memory cost in bytes for NSCache budgeting.
    public var estimatedByteCost: Int {
        pixelWidth * pixelHeight * 4
    }

    public var cacheIdentifier: String {
        "\(preset.rawValue)_\(logicalWidth)x\(logicalHeight)@\(scalePercent)"
    }
}

public enum SplitTextureSizing {
    /// Computes the visible Split-the-Screen center band height clamped to 380pt...500pt.
    public static func bandHeight(for containerHeight: Double) -> Double {
        guard containerHeight.isFinite, containerHeight > 0 else { return 380.0 }
        return min(max(containerHeight * 0.50, 380.0), 500.0)
    }
}

/// Thread-safe bounded LRU cache and in-flight task deduplicator for off-main-thread
/// Split-the-Screen procedural textures.
public final class SplitTextureAsyncCache<Value: Sendable>: @unchecked Sendable {
    public let countLimit: Int
    public let totalCostLimit: Int

    private struct Entry {
        let value: Value
        let cost: Int
    }

    private struct InFlightEntry {
        let id: UUID
        let task: Task<Value?, Never>
    }

    private let lock = NSLock()
    private var storage: [SplitTextureCacheKey: Entry] = [:]
    private var usageOrder: [SplitTextureCacheKey] = []
    private var inFlight: [SplitTextureCacheKey: InFlightEntry] = [:]
    private var _totalCost: Int = 0
    private var _hitCount: Int = 0
    private var _missCount: Int = 0
    private var _renderLaunchCount: Int = 0

    public init(countLimit: Int = 24, totalCostLimit: Int = 64 * 1024 * 1024) {
        self.countLimit = max(1, countLimit)
        self.totalCostLimit = max(1, totalCostLimit)
    }

    public var count: Int {
        withLock { storage.count }
    }

    public var totalCost: Int {
        withLock { _totalCost }
    }

    public var hitCount: Int {
        withLock { _hitCount }
    }

    public var missCount: Int {
        withLock { _missCount }
    }

    public var renderLaunchCount: Int {
        withLock { _renderLaunchCount }
    }

    /// Non-rendering synchronous cache lookup safe for SwiftUI `body` evaluation.
    public func cachedValue(for key: SplitTextureCacheKey) -> Value? {
        withLock {
            guard let entry = storage[key] else {
                _missCount += 1
                return nil
            }
            _hitCount += 1
            promoteKeyLocked(key)
            return entry.value
        }
    }

    /// Returns a cached value or deduplicates concurrent renders for `key`.
    public func loadValue(
        for key: SplitTextureCacheKey,
        render: @escaping @Sendable (SplitTextureCacheKey) async -> Value?
    ) async -> Value? {
        let lookup: (cached: Value?, entry: InFlightEntry?) = withLock {
            if let entry = storage[key] {
                _hitCount += 1
                promoteKeyLocked(key)
                return (entry.value, nil)
            }
            if let existingEntry = inFlight[key] {
                return (nil, existingEntry)
            }
            _missCount += 1
            _renderLaunchCount += 1
            let task = Task<Value?, Never> {
                await render(key)
            }
            let entry = InFlightEntry(id: UUID(), task: task)
            inFlight[key] = entry
            return (nil, entry)
        }

        if let cached = lookup.cached {
            return cached
        }
        guard let entry = lookup.entry else {
            return nil
        }

        let rendered = await entry.task.value
        withLock {
            if inFlight[key]?.id == entry.id {
                inFlight.removeValue(forKey: key)
                if let rendered {
                    insertLocked(rendered, for: key)
                }
            }
        }
        return rendered
    }

    public func insert(_ value: Value, for key: SplitTextureCacheKey) {
        withLock {
            insertLocked(value, for: key)
        }
    }

    public func removeAll() {
        withLock {
            storage.removeAll()
            usageOrder.removeAll()
            inFlight.removeAll()
            _totalCost = 0
            _hitCount = 0
            _missCount = 0
            _renderLaunchCount = 0
        }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private func insertLocked(_ value: Value, for key: SplitTextureCacheKey) {
        let cost = max(1, key.estimatedByteCost)
        if let existing = storage[key] {
            _totalCost -= existing.cost
        }
        storage[key] = Entry(value: value, cost: cost)
        _totalCost += cost
        promoteKeyLocked(key)
        evictIfNeededLocked()
    }

    private func promoteKeyLocked(_ key: SplitTextureCacheKey) {
        if let existingIndex = usageOrder.firstIndex(of: key) {
            usageOrder.remove(at: existingIndex)
        }
        usageOrder.append(key)
    }

    private func evictIfNeededLocked() {
        while usageOrder.count > countLimit || (_totalCost > totalCostLimit && usageOrder.count > 1) {
            let evictedKey = usageOrder.removeFirst()
            if let evicted = storage.removeValue(forKey: evictedKey) {
                _totalCost = max(0, _totalCost - evicted.cost)
            }
        }
    }
}
