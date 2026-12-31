import CoreGraphics
import Foundation
import ImageIO

/// Off-MainActor ImageIO backdrop cache that downscales desktop wallpapers and custom images
/// to fit each display's pixel dimensions, keyed by display ID, file path, and modification date.
actor BackdropImageCache {
    static let shared = BackdropImageCache()

    private struct CacheKey: Hashable {
        let displayID: CGDirectDisplayID
        let path: String
        let modificationTime: TimeInterval
        let maxPixelSize: Int
    }

    private var cache: [CacheKey: CGImage] = [:]
    private let maxEntries = 16

    func loadDownscaledImage(
        for url: URL,
        displayID: CGDirectDisplayID,
        maxPixelSize: Int
    ) -> CGImage? {
        let clampedMax = max(256, maxPixelSize)
        let modTime = modificationTimestamp(for: url)
        let key = CacheKey(
            displayID: displayID,
            path: url.path,
            modificationTime: modTime,
            maxPixelSize: clampedMax
        )
        if let cached = cache[key] {
            return cached
        }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: clampedMax,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = cgImage
        return cgImage
    }

    func clear() {
        cache.removeAll()
    }

    private func modificationTimestamp(for url: URL) -> TimeInterval {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return values?.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0
    }
}
