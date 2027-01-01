import Foundation
import ImageIO
import SwiftUI
import UIKit

/// Hardware-downsampled, memory-bounded image cache with disk backing and in-flight request deduplication.
/// Prevents watchOS Jetsam crashes from decoding multi-megapixel images and eliminates flicker across views.
final class WatchImageCache: @unchecked Sendable {
    static let shared = WatchImageCache()

    private let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 48
        cache.totalCostLimit = 20 * 1024 * 1024 // 20 MB ceiling for watchOS RAM safety
        return cache
    }()

    private let urlCache: URLCache
    private let session: URLSession
    private let coordinator = InFlightImageCoordinator()

    private init() {
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("wrist_media_cache_v2", isDirectory: true)
        let cache = URLCache(
            memoryCapacity: 6 * 1024 * 1024,
            diskCapacity: 32 * 1024 * 1024,
            directory: cacheDir
        )
        self.urlCache = cache

        let config = URLSessionConfiguration.default
        config.urlCache = cache
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 15
        config.httpMaximumConnectionsPerHost = 4
        self.session = URLSession(configuration: config)
    }

    private func cacheKey(for url: URL, maxPixelSize: CGFloat) -> NSString {
        "\(url.absoluteString)#\(Int(maxPixelSize))" as NSString
    }

    func cachedImage(for url: URL, maxPixelSize: CGFloat) -> UIImage? {
        memoryCache.object(forKey: cacheKey(for: url, maxPixelSize: maxPixelSize))
    }

    func loadImage(from url: URL, maxPixelSize: CGFloat) async -> UIImage? {
        let key = cacheKey(for: url, maxPixelSize: maxPixelSize)
        if let hit = memoryCache.object(forKey: key) {
            return hit
        }

        let keyStr = key as String
        return await coordinator.load(key: keyStr) { [session, memoryCache] in
            var req = URLRequest(url: url)
            req.cachePolicy = .returnCacheDataElseLoad
            req.timeoutInterval = 15
            do {
                let (data, response) = try await session.data(for: req)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    return nil
                }
                guard let image = Self.downsample(data: data, maxPixelSize: maxPixelSize) else {
                    return nil
                }
                let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
                memoryCache.setObject(image, forKey: key, cost: max(1, cost))
                return image
            } catch {
                return nil
            }
        }
    }

    func prefetch(urls: [URL], maxPixelSize: CGFloat) {
        for url in urls {
            if cachedImage(for: url, maxPixelSize: maxPixelSize) != nil { continue }
            Task.detached(priority: .utility) { [weak self] in
                _ = await self?.loadImage(from: url, maxPixelSize: maxPixelSize)
            }
        }
    }

    func clearAll() {
        memoryCache.removeAllObjects()
        urlCache.removeAllCachedResponses()
    }

    func formattedDiskUsage() -> String {
        let bytes = urlCache.currentDiskUsage
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024.0
        if kb < 1024 { return String(format: "%.0f KB", kb) }
        return String(format: "%.1f MB", kb / 1024.0)
    }

    private static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return UIImage(data: data)
        }
        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, Int(maxPixelSize))
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }
}

private actor InFlightImageCoordinator {
    private var tasks: [String: Task<UIImage?, Never>] = [:]

    func load(key: String, operation: @escaping () async -> UIImage?) async -> UIImage? {
        if let existing = tasks[key] {
            return await existing.value
        }
        let task = Task.detached(priority: .userInitiated) {
            await operation()
        }
        tasks[key] = task
        let result = await task.value
        tasks[key] = nil
        return result
    }
}

struct CachedAsyncImage: View {
    let url: URL
    let maxPixelSize: CGFloat
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var failed = false
    @State private var reloadToken = 0
    @State private var shimmerPhase = false

    init(url: URL, maxPixelSize: CGFloat = 480, contentMode: ContentMode = .fill) {
        self.url = url
        self.maxPixelSize = maxPixelSize
        self.contentMode = contentMode
        // Instant synchronous memory hit avoids any spinner flash when swiping back or opening Zoom!
        _image = State(initialValue: WatchImageCache.shared.cachedImage(for: url, maxPixelSize: maxPixelSize))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity.animation(.easeOut(duration: 0.16)))
            } else if failed {
                ZStack {
                    Color(white: 0.11)
                    VStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("Tap to retry")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    failed = false
                    reloadToken += 1
                }
            } else {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(white: shimmerPhase ? 0.14 : 0.09),
                                Color(white: shimmerPhase ? 0.19 : 0.13),
                                Color(white: shimmerPhase ? 0.14 : 0.09)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .onAppear {
                        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                            shimmerPhase = true
                        }
                    }
            }
        }
        .task(id: "\(url.absoluteString)#\(Int(maxPixelSize))#\(reloadToken)") {
            if let hit = WatchImageCache.shared.cachedImage(for: url, maxPixelSize: maxPixelSize) {
                image = hit
                failed = false
                return
            }
            let loaded = await WatchImageCache.shared.loadImage(from: url, maxPixelSize: maxPixelSize)
            if !Task.isCancelled {
                if let loaded {
                    withAnimation(.easeOut(duration: 0.16)) {
                        image = loaded
                    }
                    failed = false
                } else {
                    failed = true
                }
            }
        }
    }
}
