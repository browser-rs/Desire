import CoreGraphics
import Foundation

/// 图层自动对齐（平移相位对齐）与堆栈合成（v0.9.20 ⑥-1，纯逻辑进 harness）。
/// 输入为各层的**全画布位图**（已含偏移），对齐以第一层（基准）为参照，
/// 结果是每层的整数平移量（dx, dy），像素操作（堆栈/应用平移）由文档层执行。
nonisolated enum LayerStackCore {
    enum Mode: String, CaseIterable {
        case mean, median, max, min, sharpest
    }

    struct Alignment: Equatable, Sendable {
        let dx: Int
        let dy: Int
        let confidence: Double
    }

    enum AlignError: Error, Equatable {
        case noLayers
        case lowConfidence
    }

    struct Gray {
        let width: Int
        let height: Int
        let pixels: [Double]   // 0…1
        subscript(x: Int, y: Int) -> Double {
            pixels[y * width + x]
        }
    }

    /// CGImage → 降采样灰度（最长边 ≤ edge），供 SAD 对齐。
    /// 8-bit 灰度缓冲先落 UInt8，再转 Double（CGContext 不接受 Double 缓冲）。
    static func grayscale(_ image: CGImage, edge: Int = 512) -> Gray {
        let w = image.width, h = image.height
        let scale = min(1, Double(edge) / Double(max(w, h)))
        let dw = max(1, Int(Double(w) * scale))
        let dh = max(1, Int(Double(h) * scale))
        var bytes = [UInt8](repeating: 0, count: dw * dh)
        let ctx = CGContext(data: &bytes, width: dw, height: dh,
                            bitsPerComponent: 8, bytesPerRow: dw,
                            space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)
        ctx?.interpolationQuality = .low
        ctx?.draw(image, in: CGRect(x: 0, y: 0, width: dw, height: dh))
        let pixels = bytes.map { Double($0) / 255 }
        return Gray(width: dw, height: dh, pixels: pixels)
    }

    /// 平移对齐：在 ±search 像素窗内做穷举 SAD（采样步长 4 控制成本），
    /// 随后在 ±2 内精扫。confidence = 1 - 残差相对零位移的改善度。
    static func align(base: Gray, layer: Gray, search: Int = 24)
        -> Result<Alignment, AlignError> {
        guard base.width == layer.width, base.height == layer.height else {
            return .failure(.lowConfidence)
        }
        let meanBase = base.pixels.reduce(0, +) / Double(max(1, base.pixels.count))
        let variance = base.pixels.reduce(0) { $0 + ($1 - meanBase) * ($1 - meanBase) }
            / Double(max(1, base.pixels.count))
        guard variance > 0.002 else { return .failure(.lowConfidence) }
        func sad(_ dx: Int, _ dy: Int) -> Double {
            var total = 0.0
            var count = 0.0
            let x0 = max(0, -dx), x1 = min(base.width, layer.width - dx)
            let y0 = max(0, -dy), y1 = min(base.height, layer.height - dy)
            guard x1 > x0, y1 > y0 else { return .infinity }
            for y in stride(from: y0, to: y1, by: 4) {
                for x in stride(from: x0, to: x1, by: 4) {
                    total += abs(base[x, y] - layer[x + dx, y + dy])
                    count += 1
                }
            }
            return total / max(1, count)
        }
        let zero = sad(0, 0)
        var best = (dx: 0, dy: 0, score: zero)
        for dy in -search...search {
            for dx in -search...search {
                let score = sad(dx, dy)
                if score < best.score { best = (dx, dy, score) }
            }
        }
        var refined = best
        for dy in (best.dy - 2)...(best.dy + 2) {
            for dx in (best.dx - 2)...(best.dx + 2) {
                let score = sad(dx, dy)
                if score < refined.score { refined = (dx, dy, score) }
            }
        }
        // 残差没有比零位移显著改善 → 拒绝（低置信度）。
        if refined.score > 0.7 * max(0.05, zero) {
            return .failure(.lowConfidence)
        }
        let confidence = max(0, min(1, 1 - refined.score / max(0.05, zero)))
        return .success(Alignment(dx: refined.dx, dy: refined.dy, confidence: confidence))
    }

    /// 堆栈合成：逐像素按模式选择（输入为对齐后的全画布 CGImage 像素由
    /// 文档层采样传入，这里只做模式定义与自检）。
    static func stackPixel(_ values: [Double], mode: Mode) -> Double {
        guard !values.isEmpty else { return 0 }
        switch mode {
        case .mean: return values.reduce(0, +) / Double(values.count)
        case .max: return values.max() ?? 0
        case .min: return values.min() ?? 0
        case .median:
            let sorted = values.sorted()
            let middle = sorted.count / 2
            return sorted.count % 2 == 1 ? sorted[middle]
                : (sorted[middle - 1] + sorted[middle]) / 2
        case .sharpest:
            // 单像素无梯度信息：取中位（与 median 一致，梯度选择由文档层做）
            let sorted = values.sorted()
            let middle = sorted.count / 2
            return sorted.count % 2 == 1 ? sorted[middle]
                : (sorted[middle - 1] + sorted[middle]) / 2
        }
    }
}
