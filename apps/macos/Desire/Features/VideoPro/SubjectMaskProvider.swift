import CoreGraphics
import CoreImage
import Foundation
import Vision

/// 合成器用的主体分割蒙版（v0.9.17 ⑤-1）。
///
/// `ClipMaskCore.Mask.subject` 此前只存不渲染；这里按（轨道/时间桶）同步生成
/// `VNGenerateForegroundInstanceMaskRequest` 的前景蒙版并缓存，合成器在
/// `mask.subject` 时优先使用它。无主体/失败 → nil（回退矩形蒙版，不伪造）。
/// 每 0.5s 一个桶、输入缩到长边 480，缓存最多 120 项。
nonisolated enum SubjectMaskProvider {
    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var images: [String: CGImage] = [:]
        var missing: Set<String> = []
        var order: [String] = []
    }

    private static let cache = Cache()
    static let maxEntries = 120
    static let maxDimension: CGFloat = 480
    static let bucketSeconds = 0.5

    static func mask(for image: CIImage, key: String, time: Double) -> CIImage? {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        let bucket = Int((time / bucketSeconds).rounded(.down))
        let cacheKey = "\(key)#\(bucket)"

        cache.lock.lock()
        if let cached = cache.images[cacheKey] {
            cache.lock.unlock()
            return scaled(cached, to: extent)
        }
        if cache.missing.contains(cacheKey) {
            cache.lock.unlock()
            return nil
        }
        cache.lock.unlock()

        guard let mask = makeMask(image) else {
            cache.lock.lock()
            cache.missing.insert(cacheKey)
            cache.order.append(cacheKey)
            trimLocked()
            cache.lock.unlock()
            return nil
        }
        cache.lock.lock()
        cache.images[cacheKey] = mask
        cache.order.append(cacheKey)
        trimLocked()
        cache.lock.unlock()
        return scaled(mask, to: extent)
    }

    static func clearCache() {
        cache.lock.lock()
        cache.images.removeAll()
        cache.missing.removeAll()
        cache.order.removeAll()
        cache.lock.unlock()
    }

    private static func trimLocked() {
        while cache.order.count > maxEntries {
            let key = cache.order.removeFirst()
            cache.images.removeValue(forKey: key)
            cache.missing.remove(key)
        }
    }

    private static func makeMask(_ image: CIImage) -> CGImage? {
        let extent = image.extent
        let scale = min(1, maxDimension / max(extent.width, extent.height))
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: [.cacheIntermediates: false])
        guard let cg = context.createCGImage(small, from: small.extent) else {
            return nil
        }
        return foregroundMask(cg)
    }

    /// 灰度 CGImage（白 = 前景）；与 `ImageAICore.subjectMask` 同一套 Vision 请求。
    private static func foregroundMask(_ image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let first = request.results?.first else { return nil }
        let buffer: CVPixelBuffer
        do {
            buffer = try first.generateScaledMaskForImage(
                forInstances: first.allInstances, from: handler)
        } catch {
            return nil
        }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let rowStride = CVPixelBufferGetBytesPerRow(buffer) / MemoryLayout<Float32>.size
        let floats = base.assumingMemoryBound(to: Float32.self)
        var gray = Data(count: width * height)
        gray.withUnsafeMutableBytes { raw in
            guard let dst = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for y in 0..<height {
                let src = floats + y * rowStride
                let row = dst + y * width
                for x in 0..<width {
                    let v = max(0, min(1, src[x]))
                    row[x] = UInt8((v * 255).rounded())
                }
            }
        }
        return gray.withUnsafeBytes { raw in
            CGContext(data: UnsafeMutableRawPointer(mutating: raw.baseAddress),
                      width: width, height: height,
                      bitsPerComponent: 8, bytesPerRow: width,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)?
                .makeImage()
        }
    }

    private static func scaled(_ mask: CGImage, to extent: CGRect) -> CIImage {
        let ci = CIImage(cgImage: mask)
        guard ci.extent.width > 0, ci.extent.height > 0 else { return ci }
        let sx = extent.width / ci.extent.width
        let sy = extent.height / ci.extent.height
        return ci
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: extent)
    }
}
