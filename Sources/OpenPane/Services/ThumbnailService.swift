import Foundation
import AppKit
import QuickLookThumbnailing

/// Asynchronous QuickLook thumbnail generator with size-bucketed in-memory caching.
/// Provides real image, PDF, video, and document thumbnails for Grid View while keeping scrolling smooth.
@MainActor
final class ThumbnailService {
    static let shared = ThumbnailService()

    private let cache = NSCache<NSString, NSImage>()
    private var inFlightRequests: [NSString: [((NSImage?) -> Void)]] = [:]

    private init() {
        cache.countLimit = 600
    }

    /// Bucket icon size so slider dragging reuses cached thumbnails without regenerating per pixel.
    private func bucketSize(for pointSize: CGFloat) -> Int {
        if pointSize <= 64 { return 64 }
        if pointSize <= 112 { return 128 }
        return 256
    }

    private func cacheKey(for item: FileItem, bucket: Int) -> NSString {
        let modStamp = Int(item.modificationDate?.timeIntervalSince1970 ?? 0)
        return "\(item.url.path)#\(modStamp)#\(bucket)" as NSString
    }

    func cachedThumbnail(for item: FileItem, size: CGFloat) -> NSImage? {
        guard !item.isNavigableFolder else { return nil }
        let bucket = bucketSize(for: size)
        return cache.object(forKey: cacheKey(for: item, bucket: bucket))
    }

    func loadThumbnail(
        for item: FileItem,
        size: CGFloat,
        completion: @escaping @MainActor (NSImage?) -> Void
    ) {
        guard !item.isNavigableFolder else {
            completion(nil)
            return
        }

        let bucket = bucketSize(for: size)
        let keyString = "\(item.url.path)#\(Int(item.modificationDate?.timeIntervalSince1970 ?? 0))#\(bucket)"
        let key = keyString as NSString
        if let existing = cache.object(forKey: key) {
            completion(existing)
            return
        }

        if inFlightRequests[key] != nil {
            inFlightRequests[key]?.append(completion)
            return
        }
        inFlightRequests[key] = [completion]

        let url = item.url
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: bucket, height: bucket),
            scale: scale,
            representationTypes: .thumbnail
        )

        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            let image = rep?.nsImage
            Task { @MainActor [weak self] in
                guard let self else { return }
                let nsKey = keyString as NSString
                if let image {
                    self.cache.setObject(image, forKey: nsKey)
                }
                let callbacks = self.inFlightRequests.removeValue(forKey: nsKey) ?? []
                for cb in callbacks {
                    cb(image)
                }
            }
        }
    }

    func clearCache() {
        cache.removeAllObjects()
    }
}
