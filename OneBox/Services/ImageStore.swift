import AppKit
import Foundation
import ImageIO

final class ImageStore {
    private let fileManager = FileManager.default
    private let thumbnailCache = NSCache<NSString, NSImage>()
    private let decodeQueue = DispatchQueue(
        label: "com.liu.onebox.thumbnail-decode",
        qos: .userInitiated,
        attributes: .concurrent
    )

    init() {
        thumbnailCache.countLimit = 48
        thumbnailCache.totalCostLimit = 24 * 1024 * 1024
    }

    func saveImage(data: Data, hash: String) -> String? {
        guard let normalized = normalizedPNGData(from: data) else { return nil }
        let url = AppPaths.imagesDirectory.appendingPathComponent("\(hash)-\(UUID().uuidString).png")
        do {
            try normalized.write(to: url, options: .atomic)
            return url.path
        } catch {
            return nil
        }
    }

    func saveRTF(data: Data, hash: String) -> String? {
        let url = AppPaths.richTextDirectory.appendingPathComponent("\(hash)-\(UUID().uuidString).rtf")
        do {
            try data.write(to: url, options: .atomic)
            return url.path
        } catch {
            return nil
        }
    }

    func savePlainText(_ text: String, hash: String) -> String? {
        let url = AppPaths.richTextDirectory.appendingPathComponent("\(hash)-\(UUID().uuidString).txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url.path
        } catch {
            return nil
        }
    }

    func loadImage(path: String?) -> NSImage? {
        guard let path else { return nil }
        return NSImage(contentsOfFile: path)
    }

    func loadThumbnail(path: String?, maxPixelSize: Int = 360) -> NSImage? {
        guard let path else { return nil }
        let key = "\(path)|\(maxPixelSize)" as NSString
        if let cached = thumbnailCache.object(forKey: key) {
            return cached
        }
        guard let (thumbnail, cost) = decodeThumbnail(path: path, maxPixelSize: maxPixelSize) else {
            return nil
        }
        thumbnailCache.setObject(thumbnail, forKey: key, cost: cost)
        return thumbnail
    }

    /// 异步版本：把读盘与降采样放到后台队列，主线程只拿结果，滚动时不会卡。
    /// 做法沿用 SwiftUI 常见的 `.task(id:)` + 后台解码 + NSCache 回填，不新造轮子。
    func loadThumbnailAsync(path: String?, maxPixelSize: Int = 360) async -> NSImage? {
        guard let path else { return nil }
        let key = "\(path)|\(maxPixelSize)" as NSString
        if let cached = thumbnailCache.object(forKey: key) {
            return cached
        }
        let keyString = key as String
        return await withCheckedContinuation { continuation in
            decodeQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                let cacheKey = keyString as NSString
                if let cached = self.thumbnailCache.object(forKey: cacheKey) {
                    continuation.resume(returning: cached)
                    return
                }
                guard let (thumbnail, pixelCost) = self.decodeThumbnail(path: path, maxPixelSize: maxPixelSize) else {
                    continuation.resume(returning: nil)
                    return
                }
                self.thumbnailCache.setObject(thumbnail, forKey: cacheKey, cost: pixelCost)
                continuation.resume(returning: thumbnail)
            }
        }
    }

    /// 清空内存中的缩略图缓存，磁盘上的原图与 rtf 文件不受影响。
    func clearThumbnailCache() {
        thumbnailCache.removeAllObjects()
    }

    private func decodeThumbnail(path: String, maxPixelSize: Int) -> (NSImage, Int)? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let thumbnail = NSImage(
            cgImage: image,
            size: NSSize(width: image.width, height: image.height)
        )
        return (thumbnail, image.width * image.height * 4)
    }

    func data(path: String?) -> Data? {
        guard let path else { return nil }
        return try? Data(contentsOf: URL(fileURLWithPath: path))
    }

    func removeAssets(for items: [ClipItem]) {
        for item in items {
            if let path = item.imagePath { try? fileManager.removeItem(atPath: path) }
            if let path = item.rtfPath { try? fileManager.removeItem(atPath: path) }
            if let path = item.textPath { try? fileManager.removeItem(atPath: path) }
        }
    }

    func cleanupOrphans(referencedPaths: Set<String>) {
        let manager = FileManager.default
        for directory in [AppPaths.imagesDirectory, AppPaths.richTextDirectory] {
            guard let files = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
                continue
            }
            for file in files where !referencedPaths.contains(file.path) {
                try? manager.removeItem(at: file)
            }
        }
    }

    private func normalizedPNGData(from data: Data) -> Data? {
        guard let image = NSImage(data: data),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
