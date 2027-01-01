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
