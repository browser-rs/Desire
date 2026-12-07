import AppKit
import CryptoKit
import os

/// 消息附件缩略图缓存（v0.9.1 件 3）。
///
/// 用户消息里的图片以 data URI 落盘/传递，气泡此前**每次 body 求值都
/// base64 解码 + NSImage(data:)** 一次；流式回复每 80ms 刷新消息数组时，
/// 贴过图的会话会反复重解码。这里按 URI 的 SHA-256 缓存解码结果，
/// NSCache 自动驱逐（成本上限约 64MB / 100 张）。
@MainActor
enum ThumbnailCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 100
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    static func image(for dataURI: String) -> NSImage? {
        let key = cacheKey(dataURI)
        if let cached = cache.object(forKey: key) {
            Log.ui.debug("thumbnail hit")
            return cached
        }
        guard let comma = dataURI.firstIndex(of: ","),
              let data = Data(base64Encoded: String(dataURI[dataURI.index(after: comma)...])),
              let image = NSImage(data: data) else {
            return nil
        }
        cache.setObject(image, forKey: key, cost: data.count)
        Log.ui.debug("thumbnail decode \(data.count, privacy: .public) bytes")
        return image
    }

    static func cacheKey(_ dataURI: String) -> NSString {
        let digest = SHA256.hash(data: Data(dataURI.utf8))
        return digest.map { String(format: "%02x", $0) }.joined() as NSString
    }
}
