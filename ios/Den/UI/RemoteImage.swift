import ImageIO
import SwiftUI
import Perception
import UIKit

/// Posters and backdrops: fetched once, decoded off the main thread at the size
/// they are drawn, and kept in memory and on disk. A row of posters scrolls
/// without decoding full-size JPEGs on the main thread.
actor ImagePipeline {
    static let shared = ImagePipeline()

    nonisolated(unsafe) private let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 160 * 1024 * 1024
        return cache
    }()
    private var running: [String: Task<UIImage?, Never>] = [:]
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 512 * 1024 * 1024)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: config)
    }()

    nonisolated func cached(_ url: URL, pixels: CGFloat) -> UIImage? {
        memory.object(forKey: Self.key(url, pixels))
    }

    func image(_ url: URL, pixels: CGFloat) async -> UIImage? {
        let key = Self.key(url, pixels)
        if let hit = memory.object(forKey: key) { return hit }
        if let task = running[key as String] { return await task.value }
        let session = self.session
        let task = Task<UIImage?, Never>.detached(priority: .userInitiated) {
            guard let (data, _) = try? await session.data(from: url) else { return nil }
            return Self.decode(data, maxPixels: pixels)
        }
        running[key as String] = task
        let image = await task.value
        running[key as String] = nil
        if let image {
            memory.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4))
        }
        return image
    }

    private nonisolated static func key(_ url: URL, _ pixels: CGFloat) -> NSString {
        "\(url.absoluteString)#\(Int(pixels))" as NSString
    }

    /// A thumbnail no longer than `maxPixels` on its long side, already decoded.
    private nonisolated static func decode(_ data: Data, maxPixels: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixels),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// An image from the network, filling its frame. Shows `placeholder` until it arrives.
struct RemoteImage: View {
    let url: URL?
    /// The longest side it is drawn at, in points.
    var points: CGFloat = 300
    var contentMode: ContentMode = .fill
    /// Shown when the first picture can't be had.
    var fallback: URL? = nil

    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    var body: some View {
        WithPerceptionTracking {
            ZStack {
                Palette.surface
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: url) {
                guard let url else { image = nil; return }
                let pixels = points * scale
                if let hit = ImagePipeline.shared.cached(url, pixels: pixels) {
                    image = hit
                    return
                }
                var loaded = await ImagePipeline.shared.image(url, pixels: pixels)
                if loaded == nil, let fallback, !Task.isCancelled { loaded = await ImagePipeline.shared.image(fallback, pixels: pixels) }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.15)) { image = loaded }
            }
        }
    }
}
