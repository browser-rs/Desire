import Foundation

/// ImagePro 透明边自动裁切纯逻辑（v0.9.30 ⑥-1，Foundation-only，进 harness）：
/// 参数校验、RGBA8/16 源精度 alpha 包围盒判定、padding 夹取、状态判定与像素
/// rect（左上原点、半开区间）。实际 tile 合成/后台扫描在 ImageAlphaTrimStore。
nonisolated enum ImageAlphaBoundsCore {
    static let maxThreshold = 254
    static let maxPadding = 1024
    static let maxCanvasPixels = 100_000_000

    struct PixelRect: Codable, Equatable, Sendable {
        var x: Int
        var y: Int
        var width: Int
        var height: Int

        var minX: Int { x }
        var minY: Int { y }
        var maxX: Int { x + width }
        var maxY: Int { y + height }
    }

    /// 半开区间内容边界（canvas 绝对像素坐标）。
    struct ContentBounds: Equatable, Sendable {
        var minX: Int
        var minY: Int
        var maxX: Int
        var maxY: Int

        var width: Int { maxX - minX }
        var height: Int { maxY - minY }
        var isEmpty: Bool { maxX <= minX || maxY <= minY }

        var pixelRect: PixelRect {
            PixelRect(x: minX, y: minY, width: max(0, maxX - minX),
                      height: max(0, maxY - minY))
        }
    }

    enum Status: String, Equatable, Sendable {
        case changed
        case unchanged
        case noContent = "no-content"
    }

    struct Result: Equatable, Sendable {
        let status: Status
        let canvasWidth: Int
        let canvasHeight: Int
        let scanRect: PixelRect
        let contentRect: PixelRect?
        /// nil = 全画布（不设 crop / 清 crop）。
        let suggestedCrop: PixelRect?
        let currentCrop: PixelRect?
        let outputWidth: Int
        let outputHeight: Int
        let threshold: Int
        let padding: Int
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidThreshold
        case invalidPadding
        case unsupportedAnimation
        case tooLarge
        case imageUnavailable
        case cancelled
        case stale
        case noPreview

        var code: String {
            switch self {
            case .invalidThreshold: return "invalid-threshold"
            case .invalidPadding: return "invalid-padding"
            case .unsupportedAnimation: return "unsupported-animation"
            case .tooLarge: return "too-large"
            case .imageUnavailable: return "image-unavailable"
            case .cancelled: return "cancelled"
            case .stale: return "stale"
            case .noPreview: return "no-preview"
            }
        }

        var message: String {
            switch self {
            case .invalidThreshold: return "threshold must be an integer between 0 and 254"
            case .invalidPadding: return "padding must be an integer between 0 and 1024"
            case .unsupportedAnimation:
                return "animated documents are not supported by transparent-edge trimming (only the current frame would be scanned)"
            case .tooLarge: return "canvas exceeds the 100 megapixel trim limit"
            case .imageUnavailable: return "could not render the document composite for trimming"
            case .cancelled: return "trim preview was cancelled"
            case .stale: return "the document changed after this preview — run preview again"
            case .noPreview: return "run a trim preview first"
            }
        }
    }

    static func validate(threshold: Int, padding: Int) -> Failure? {
        guard (0...maxThreshold).contains(threshold) else { return .invalidThreshold }
        guard (0...maxPadding).contains(padding) else { return .invalidPadding }
        return nil
    }

    /// alpha > threshold/255（严格大于）；整数交叉相乘避免 16bit 降精度。
    static func isContent(alpha: UInt32, maxAlpha: UInt32, threshold: Int) -> Bool {
        UInt64(alpha) * 255 > UInt64(max(0, min(maxThreshold, threshold))) * UInt64(maxAlpha)
    }

    /// 扫描一块 RGBA（4 分量，alpha 最后）像素：bytesPerComponent 1 或 2。
    /// 16bit 上下文内存为大端分量；按源精度比较 alpha，返回块内半开边界。
    static func scanTile(bytes: UnsafeRawPointer, width: Int, height: Int,
                         rowBytes: Int, bytesPerComponent: Int, threshold: Int)
        -> ContentBounds? {
        guard width > 0, height > 0, bytesPerComponent == 1 || bytesPerComponent == 2,
              rowBytes >= width * 4 * bytesPerComponent else { return nil }
        let maxAlpha: UInt32 = bytesPerComponent == 2 ? 65_535 : 255
        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1
        for y in 0..<height {
            let row = bytes.advanced(by: y * rowBytes)
            for x in 0..<width {
                let alpha: UInt32
                if bytesPerComponent == 1 {
                    alpha = UInt32(row.loadUnaligned(fromByteOffset: x * 4 + 3,
                                                     as: UInt8.self))
                } else {
                    let raw = row.loadUnaligned(fromByteOffset: x * 8 + 6,
                                                as: UInt16.self)
                    alpha = UInt32(UInt16(bigEndian: raw))
                }
                guard isContent(alpha: alpha, maxAlpha: maxAlpha, threshold: threshold)
                else { continue }
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return ContentBounds(minX: minX, minY: minY,
                             maxX: maxX + 1, maxY: maxY + 1)
    }

    /// 便捷测试入口：紧密排列 RGBA8 字节。
    static func scanRGBA8(_ bytes: [UInt8], width: Int, height: Int,
                          threshold: Int) -> ContentBounds? {
        bytes.withUnsafeBytes { raw in
            scanTile(bytes: raw.baseAddress ?? raw.baseAddress!, width: width,
                     height: height, rowBytes: width * 4, bytesPerComponent: 1,
                     threshold: threshold)
        }
    }

    /// 便捷测试入口：RGBA16 大端字节（每分量 2 字节）。
    static func scanRGBA16BE(_ bytes: [UInt8], width: Int, height: Int,
                             threshold: Int) -> ContentBounds? {
        bytes.withUnsafeBytes { raw in
            scanTile(bytes: raw.baseAddress ?? raw.baseAddress!, width: width,
                     height: height, rowBytes: width * 8, bytesPerComponent: 2,
                     threshold: threshold)
        }
    }

    static func merge(_ lhs: ContentBounds?, _ rhs: ContentBounds?) -> ContentBounds? {
        guard let lhs else { return rhs }
        guard let rhs else { return lhs }
        guard !lhs.isEmpty else { return rhs }
        guard !rhs.isEmpty else { return lhs }
        return ContentBounds(minX: min(lhs.minX, rhs.minX),
                             minY: min(lhs.minY, rhs.minY),
                             maxX: max(lhs.maxX, rhs.maxX),
                             maxY: max(lhs.maxY, rhs.maxY))
    }

    static func fullCanvas(_ width: Int, _ height: Int) -> PixelRect {
        PixelRect(x: 0, y: 0, width: max(0, width), height: max(0, height))
    }

    static func clampedRect(_ rect: PixelRect, width: Int, height: Int) -> PixelRect {
        let minX = max(0, min(width, rect.minX))
        let minY = max(0, min(height, rect.minY))
        let maxX = max(minX, min(width, rect.maxX))
        let maxY = max(minY, min(height, rect.maxY))
        return PixelRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// 默认扫描当前 cropRect（没有则全画布）；显式全画布重算可替换旧 crop。
    static func scanRect(canvasWidth: Int, canvasHeight: Int,
                         currentCrop: PixelRect?, scanFullCanvas: Bool) -> PixelRect {
        let full = fullCanvas(canvasWidth, canvasHeight)
        guard !scanFullCanvas, let currentCrop else { return full }
        let clamped = clampedRect(currentCrop, width: canvasWidth, height: canvasHeight)
        return clamped.width >= 1 && clamped.height >= 1 ? clamped : full
    }

    /// 根据扫描到的绝对内容边界 + padding 求最终裁切矩形并判定状态。
    static func evaluate(canvasWidth: Int, canvasHeight: Int,
                         currentCrop: PixelRect?, scanFullCanvas: Bool,
                         threshold: Int, padding: Int,
                         contentBounds: ContentBounds?) -> Result {
        let full = fullCanvas(canvasWidth, canvasHeight)
        let normalizedCurrent: PixelRect? = currentCrop.flatMap { crop in
            let clamped = clampedRect(crop, width: canvasWidth, height: canvasHeight)
            return clamped == full || clamped.width < 1 || clamped.height < 1 ? nil : clamped
        }
        let scan = scanRect(canvasWidth: canvasWidth, canvasHeight: canvasHeight,
                            currentCrop: normalizedCurrent, scanFullCanvas: scanFullCanvas)
        func result(status: Status, content: PixelRect?, suggested: PixelRect?) -> Result {
            let outputW = suggested?.width ?? canvasWidth
            let outputH = suggested?.height ?? canvasHeight
            return Result(status: status, canvasWidth: canvasWidth, canvasHeight: canvasHeight,
                          scanRect: scan, contentRect: content,
                          suggestedCrop: suggested, currentCrop: normalizedCurrent,
                          outputWidth: outputW, outputHeight: outputH,
                          threshold: threshold, padding: padding)
        }
        guard let raw = contentBounds, !raw.isEmpty else {
            return result(status: .noContent, content: nil, suggested: normalizedCurrent)
        }
        let clipped = ContentBounds(
            minX: max(scan.minX, raw.minX), minY: max(scan.minY, raw.minY),
            maxX: min(scan.maxX, raw.maxX), maxY: min(scan.maxY, raw.maxY))
        guard !clipped.isEmpty else {
            return result(status: .noContent, content: nil, suggested: normalizedCurrent)
        }
        let minX = max(scan.minX, clipped.minX - padding)
        let minY = max(scan.minY, clipped.minY - padding)
        let maxX = min(scan.maxX, clipped.maxX + padding)
        let maxY = min(scan.maxY, clipped.maxY + padding)
        guard maxX > minX, maxY > minY else {
            return result(status: .noContent, content: clipped.pixelRect,
                          suggested: normalizedCurrent)
        }
        let expanded = PixelRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        let suggested: PixelRect? = expanded == full ? nil : expanded
        let status: Status = suggested == normalizedCurrent ? .unchanged : .changed
        return result(status: status, content: clipped.pixelRect, suggested: suggested)
    }
}
