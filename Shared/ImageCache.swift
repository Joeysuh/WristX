import Foundation
import ImageIO
import SwiftUI
import UIKit

/// Hardware-downsampled, memory-bounded image cache with disk backing and in-flight deduplication.
/// Prevents watchOS Jetsam crashes from decoding multi-megapixel images.
final class WatchImageCache: @unchecked Sendable {
    static let shared = WatchImageCache()

    private let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 48
        cache.totalCostLimit = 20 * 1024 * 1024
        return cache
    }()

    private let urlCache: URLCache
    private let session: URLSession
    private let coordinator = InFlightImageCoordinator()

    private init() {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("wrist_media_cache_v2", isDirectory: true)
        let cache = URLCache(memoryCapacity: 6 * 1024 * 1024, diskCapacity: 32 * 1024 * 1024, directory: dir)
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
        if let hit = memoryCache.object(forKey: key) { return hit }

        return await coordinator.load(key: key as String) { [session, memoryCache] in
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse).map({ (200...299).contains($0.statusCode) }) ?? true,
                  let image = Self.downsample(data: data, maxPixelSize: maxPixelSize) else {
                return nil
            }
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            memoryCache.setObject(image, forKey: key, cost: max(1, cost))
            return image
        }
    }

    func prefetch(urls: [URL], maxPixelSize: CGFloat) {
        for url in urls where cachedImage(for: url, maxPixelSize: maxPixelSize) == nil {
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
        ByteCountFormatter.string(fromByteCount: Int64(urlCache.currentDiskUsage), countStyle: .file)
    }

    private static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(64, Int(maxPixelSize))
              ] as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cg)
    }
}

private actor InFlightImageCoordinator {
    private var tasks: [String: Task<UIImage?, Never>] = [:]

    func load(key: String, operation: @escaping () async -> UIImage?) async -> UIImage? {
        if let existing = tasks[key] { return await existing.value }
        let task = Task.detached(priority: .userInitiated) { await operation() }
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
        // Sync memory hit prevents spinner flash when swiping back or zooming.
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
                VStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Tap to retry")
                        .font(.system(size: 9, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(white: 0.11))
                .contentShape(Rectangle())
                .onTapGesture {
                    failed = false
                    reloadToken += 1
                }
            } else {
                LinearGradient(
                    colors: [
                        Color(white: shimmerPhase ? 0.14 : 0.09),
                        Color(white: shimmerPhase ? 0.19 : 0.13),
                        Color(white: shimmerPhase ? 0.14 : 0.09)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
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
            image = nil
            failed = false
            let loaded = await WatchImageCache.shared.loadImage(from: url, maxPixelSize: maxPixelSize)
            guard !Task.isCancelled else { return }
            if let loaded {
                withAnimation(.easeOut(duration: 0.16)) { image = loaded }
            } else {
                failed = true
            }
        }
    }
}
