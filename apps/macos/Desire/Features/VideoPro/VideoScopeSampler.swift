import AppKit
import Foundation

/// PNG 帧 → RGBA 缩略 → VideoScopeCore（v0.9.4 件 5-1）。缩到长边 ≤480，
/// 单帧分析 <50ms；只在用户打开示波器/桥调用时跑。
@MainActor
enum VideoScopeSampler {
    static func analyze(png: Data, maxSide: Int = 480) -> VideoScopeCore.Result? {
        guard let image = NSImage(data: png),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let scale = min(1, Double(maxSide) / Double(max(cg.width, cg.height)))
        let width = max(1, Int((Double(cg.width) * scale).rounded()))
        let height = max(1, Int((Double(cg.height) * scale).rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = ctx.data else { return nil }
        let bytes = Array(UnsafeBufferPointer(
            start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
        return VideoScopeCore.analyze(rgba: bytes, width: width, height: height)
    }
}
