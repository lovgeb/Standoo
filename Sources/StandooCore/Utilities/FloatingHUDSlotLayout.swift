import Foundation

/// Pure-Foundation layout math for stacking concurrent top-right floating HUD cards
/// without overlap on macOS displays.
public enum FloatingHUDSlotLayout {
    public struct TopRightSlotItem: Equatable, Sendable {
        public let contentHeight: Double
        public let shadowPadding: Double

        public init(contentHeight: Double, shadowPadding: Double) {
            self.contentHeight = max(0, contentHeight)
            self.shadowPadding = max(0, shadowPadding)
        }
    }

    /// Computes bottom-left panel `origin.y` values (in AppKit bottom-up screen coordinates)
    /// for ordered top-right cards stacked downward from `visibleMaxY` with `topInset` and `gap`.
    public static func topRightOriginY(
        visibleMaxY: Double,
        items: [TopRightSlotItem],
        topInset: Double = 16.0,
        gap: Double = 10.0
    ) -> [Double] {
        var origins: [Double] = []
        origins.reserveCapacity(items.count)
        var cursorTop = visibleMaxY - topInset
        for item in items {
            let originY = cursorTop - item.contentHeight - item.shadowPadding
            origins.append(originY)
            cursorTop -= (item.contentHeight + gap)
        }
        return origins
    }
}
