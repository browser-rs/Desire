import CoreGraphics
import Foundation

/// 选区范围核（v0.8.86 批 1）：色彩范围 / 亮度范围 / 主体蒙版后处理——
/// 纯像素计算，Foundation+CoreGraphics，进 harness。
nonisolated enum ImageSelectionRange {

    /// 亮度（Rec.601，与历史实现一致）。
    static func luma(r: Double, g: Double, b: Double) -> Double {
        0.299 * r + 0.587 * g + 0.114 * b
    }

    /// 亮度带 → 归一化上下界。
    static func luminanceBounds(band: String) -> (low: Double, high: Double)? {
        switch band.lowercased() {
        case "shadows", "shadow": return (0.0, 0.33)
        case "midtones", "mid": return (0.33, 0.66)
        case "highlights", "highlight": return (0.66, 1.0)
        default: return nil
        }
    }

    /// 像素读取：统一转 8 位 sRGB RGBA（裸 buffer 核的口径）。
    private static func rgba(_ image: CGImage) -> (data: [UInt8], w: Int, h: Int)? {
        let w = image.width, h = image.height
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: ImagePixelFormat.default.cgColorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let base = ctx.data else { return nil }
        return (Array(UnsafeBufferPointer(start: base.assumingMemoryBound(to: UInt8.self),
                                          count: w * h * 4)), w, h)
    }

    private static func grayImage(payload: UnsafeMutablePointer<UInt8>,
                                  w: Int, h: Int) -> CGImage? {
        let provider = CGDataProvider(dataInfo: nil, data: payload, size: w * h,
                                      releaseData: { _, pointer, _ in
                                          pointer.deallocate()
                                      })
        guard let provider else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)
    }

    /// 色彩范围：与目标色 RGB 距离（归一化 0…1 的最大通道差）≤ tolerance 的像素。
    /// tolerance 0…1（0.15 ≈ 容差 38/255）。
    static func colorRangeMask(image: CGImage, target: (r: Double, g: Double, b: Double),
                               tolerance: Double) -> CGImage? {
        guard let (bytes, w, h) = rgba(image) else { return nil }
        let tol = max(0.0, min(1.0, tolerance))
        let payload = UnsafeMutablePointer<UInt8>.allocate(capacity: w * h)
        for index in 0..<(w * h) {
            let offset = index * 4
            let dr = abs(Double(bytes[offset]) / 255 - target.r)
            let dg = abs(Double(bytes[offset + 1]) / 255 - target.g)
            let db = abs(Double(bytes[offset + 2]) / 255 - target.b)
            payload[index] = max(dr, max(dg, db)) <= tol ? 255 : 0
        }
        return grayImage(payload: payload, w: w, h: h)
    }

    /// 亮度范围：luma ∈ [low, high] 的像素（带上下界羽化由调用方的 feather 处理）。
    static func luminanceMask(image: CGImage, low: Double, high: Double) -> CGImage? {
        guard let (bytes, w, h) = rgba(image) else { return nil }
        let lo = max(0, min(1, low)), hi = max(lo, min(1, high))
        let payload = UnsafeMutablePointer<UInt8>.allocate(capacity: w * h)
        for index in 0..<(w * h) {
            let offset = index * 4
            let value = luma(r: Double(bytes[offset]) / 255,
                             g: Double(bytes[offset + 1]) / 255,
                             b: Double(bytes[offset + 2]) / 255)
            payload[index] = (value >= lo && value <= hi) ? 255 : 0
        }
        return grayImage(payload: payload, w: w, h: h)
    }
}
