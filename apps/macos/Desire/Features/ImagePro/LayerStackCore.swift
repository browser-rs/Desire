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

    /// 相似变换校正量（v0.9.25 ⑥-1）：把图层画布按
    /// `center + (dx,dy) + scale * R(rotationDegrees) * (p - center)` 变换后与基准对齐
    /// （坐标 y 向下，正角度 = 顺时针；dx/dy 是旋转缩放后的平移量）。
    struct Transform: Equatable, Sendable {
        var dx: Double
        var dy: Double
        var rotationDegrees: Double
        var scale: Double
        var confidence: Double

        static let identity = Transform(dx: 0, dy: 0, rotationDegrees: 0, scale: 1,
                                        confidence: 1)

        var isNearIdentity: Bool {
            abs(dx) < 0.05 && abs(dy) < 0.05
                && abs(rotationDegrees) < 0.05 && abs(scale - 1) < 0.002
        }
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

    static let maxAngleDefault = 10.0
    static let maxScaleDefault = 0.10
    static let sampleCap = 4_096
    static let evaluationCap = 256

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

    // MARK: - 相似变换（旋转 + 缩放 + 平移，v0.9.25 ⑥-1）

    /// 每轴采样步长：把评估点数封顶在 `sampleCap`（512² → 步长 8）。
    static func sampleStride(width: Int, height: Int) -> Int {
        let pixels = max(1, width * height)
        guard pixels > sampleCap else { return 1 }
        return max(1, Int((Double(pixels) / Double(sampleCap)).squareRoot().rounded()))
    }

    /// 双线性采样（越界返回 0，与文档层透明底一致）。
    private static func bilinear(_ gray: Gray, x: Double, y: Double) -> Double {
        guard x >= 0, y >= 0, x <= Double(gray.width - 1), y <= Double(gray.height - 1) else {
            return 0
        }
        let x0 = Int(x.rounded(.down)), y0 = Int(y.rounded(.down))
        let x1 = min(gray.width - 1, x0 + 1), y1 = min(gray.height - 1, y0 + 1)
        let fx = x - Double(x0), fy = y - Double(y0)
        let top = gray[x0, y0] * (1 - fx) + gray[x1, y0] * fx
        let bottom = gray[x0, y1] * (1 - fx) + gray[x1, y1] * fx
        return top * (1 - fy) + bottom * fy
    }

    /// 纯 Swift 相似变换重采样（与文档层 CGContext 绘制同语义）：
    /// output(q) = input(T⁻¹(q))，T(p) = center + (dx,dy) + scale·R(θ)·(p-center)。
    static func transformed(_ gray: Gray, rotationDegrees: Double,
                            scale: Double, dx: Double = 0, dy: Double = 0) -> Gray {
        let w = gray.width, h = gray.height
        let radians = rotationDegrees * .pi / 180
        let c = Foundation.cos(radians), s = Foundation.sin(radians)
        let safeScale = max(0.05, scale)
        let cx = Double(max(0, w - 1)) / 2, cy = Double(max(0, h - 1)) / 2
        var out = [Double](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let qx = Double(x) - cx - dx
                let qy = Double(y) - cy - dy
                let rx = (c * qx + s * qy) / safeScale
                let ry = (-s * qx + c * qy) / safeScale
                out[y * w + x] = bilinear(gray, x: cx + rx, y: cy + ry)
            }
        }
        return Gray(width: w, height: h, pixels: out)
    }

    private static func similarityCost(base: Gray, layer: Gray, stride step: Int,
                                       rotationDegrees: Double, scale: Double,
                                       dx: Double = 0, dy: Double = 0,
                                       margin: Int = 0) -> Double {
        let w = base.width, h = base.height
        let radians = rotationDegrees * .pi / 180
        let c = Foundation.cos(radians), s = Foundation.sin(radians)
        let safeScale = max(0.05, scale)
        let cx = Double(max(0, w - 1)) / 2, cy = Double(max(0, h - 1)) / 2
        let m = min(margin, max(0, min(w, h) / 2 - 1))
        var total = 0.0
        var count = 0.0
        for y in Swift.stride(from: m, to: h - m, by: step) {
            for x in Swift.stride(from: m, to: w - m, by: step) {
                let qx = Double(x) - cx - dx
                let qy = Double(y) - cy - dy
                let rx = (c * qx + s * qy) / safeScale
                let ry = (-s * qx + c * qy) / safeScale
                let sx = cx + rx, sy = cy + ry
                // 只统计源坐标仍在图层内的样本：旋转/平移后越界区域是空白，
                // 不应把边界黑角算成差异（否则会偏好错误缩放把内容缩进框内）。
                guard sx >= 0, sx <= Double(w - 1), sy >= 0, sy <= Double(h - 1) else { continue }
                total += abs(base[x, y] - bilinear(layer, x: sx, y: sy))
                count += 1
            }
        }
        return count > 0 ? total / count : .infinity
    }

    /// 平移扫描（相似对齐内部用）：不做「相对零位移必须显著改善」的拒绝——
    /// 已经旋转/缩放对齐的候选即使位移为 0 也允许；返回最佳整数位移与最小 SAD。
    private static func translationSearch(base: Gray, layer: Gray,
                                          search: Int, step: Int, margin: Int = 0,
                                          centerX: Int = 0, centerY: Int = 0)
        -> (dx: Int, dy: Int, score: Double, zero: Double) {
        let m = min(margin, max(0, min(base.width, base.height) / 2 - 1))
        func sad(_ dx: Int, _ dy: Int) -> Double {
            var total = 0.0
            var count = 0.0
            let x0 = max(m, m - dx), x1 = min(base.width - m, base.width - m - dx)
            let y0 = max(m, m - dy), y1 = min(base.height - m, base.height - m - dy)
            guard x1 > x0, y1 > y0 else { return .infinity }
            for y in Swift.stride(from: y0, to: y1, by: max(1, step)) {
                for x in Swift.stride(from: x0, to: x1, by: max(1, step)) {
                    total += abs(base[x, y] - layer[x + dx, y + dy])
                    count += 1
                }
            }
            return total / max(1, count)
        }
        let zero = sad(0, 0)
        var best = (dx: centerX, dy: centerY, score: sad(centerX, centerY))
        if zero < best.score { best = (dx: 0, dy: 0, score: zero) }
        for dy in (centerY - search)...(centerY + search) {
            for dx in (centerX - search)...(centerX + search) {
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
        return (refined.dx, refined.dy, refined.score, zero)
    }

    /// 盒式降采样（相似对齐粗搜用）：最大边钳到 maxSide，同时返回倍率。
    static func downsampled(_ gray: Gray, maxSide: Int = 32) -> (gray: Gray, factor: Int) {
        let factor = max(1, Int((Double(max(gray.width, gray.height)) / Double(max(1, maxSide))).rounded(.up)))
        guard factor > 1 else { return (gray, 1) }
        let dw = max(1, (gray.width + factor - 1) / factor)
        let dh = max(1, (gray.height + factor - 1) / factor)
        var out = [Double](repeating: 0, count: dw * dh)
        for dy in 0..<dh {
            for dx in 0..<dw {
                var sum = 0.0
                var count = 0
                let y1 = min(gray.height, (dy + 1) * factor)
                let x1 = min(gray.width, (dx + 1) * factor)
                for y in (dy * factor)..<y1 {
                    for x in (dx * factor)..<x1 {
                        sum += gray[x, y]
                        count += 1
                    }
                }
                out[dy * dw + dx] = sum / Double(max(1, count))
            }
        }
        return (Gray(width: dw, height: dh, pixels: out), factor)
    }

    /// 旋转 + 缩放 + 平移自动对齐：先试纯平移（够好就直接返回），否则在降采样
    /// 灰度（≤48 边）上粗扫角度（2°）+ 缩放（0.02）联合平移对齐，再精修
    /// （0.5° / 0.01），最后在整幅图做平移对齐并复核残差。失败（低纹理/残差过大）
    /// 由调用方回退旧平移对齐。
    static func alignSimilarity(base: Gray, layer: Gray,
                                search: Int = 24,
                                maxAngle: Double = maxAngleDefault,
                                maxScale: Double = maxScaleDefault)
        -> Result<Transform, AlignError> {
        guard base.width == layer.width, base.height == layer.height,
              base.width >= 4, base.height >= 4 else {
            return .failure(.lowConfidence)
        }
        let meanBase = base.pixels.reduce(0, +) / Double(max(1, base.pixels.count))
        let variance = base.pixels.reduce(0) { $0 + ($1 - meanBase) * ($1 - meanBase) }
            / Double(max(1, base.pixels.count))
        guard variance > 0.002 else { return .failure(.lowConfidence) }
        let angleLimit = min(45, max(0, maxAngle))
        let scaleLimit = min(0.5, max(0, maxScale))
        let stride = sampleStride(width: base.width, height: base.height)
        let margin = max(2, min(base.width, base.height) / 10)
        let zeroFull = similarityCost(base: base, layer: layer, stride: stride,
                                      rotationDegrees: 0, scale: 1, margin: margin)
        // 纯平移先走平移扫描：残差足够小就不再花时间搜角度/缩放。
        let fullTranslation = translationSearch(base: base, layer: layer,
                                                search: search, step: stride, margin: margin)
        if fullTranslation.score <= 0.2 * max(0.05, fullTranslation.zero) {
            let dx = -Double(fullTranslation.dx), dy = -Double(fullTranslation.dy)
            let cost = similarityCost(base: base, layer: layer, stride: stride,
                                      rotationDegrees: 0, scale: 1, dx: dx, dy: dy,
                                      margin: margin)
            let confidence = max(0, min(1, 1 - cost / max(0.05, zeroFull)))
            return .success(Transform(dx: dx, dy: dy, rotationDegrees: 0,
                                      scale: 1, confidence: confidence))
        }
        let (downBase, factor) = downsampled(base, maxSide: 32)
        let (downLayer, _) = downsampled(layer, maxSide: 32)
        let downSearch = max(1, Int((Double(search) / Double(factor)).rounded(.up)))
        let downStride = sampleStride(width: downBase.width, height: downBase.height)
        let downMargin = max(2, min(downBase.width, downBase.height) / 10)
        var evaluations = 0
        var bestAngle = 0.0
        var bestScale = 1.0
        var bestCost = Double.infinity
        func evaluate(_ angle: Double, _ scale: Double) {
            guard evaluations < evaluationCap else { return }
            evaluations += 1
            let moved = transformed(downLayer, rotationDegrees: angle, scale: scale)
            let found = translationSearch(base: downBase, layer: moved,
                                          search: downSearch, step: 1, margin: downMargin)
            guard found.score.isFinite else { return }
            let cost = similarityCost(base: downBase, layer: downLayer, stride: downStride,
                                      rotationDegrees: angle, scale: scale,
                                      dx: -Double(found.dx), dy: -Double(found.dy),
                                      margin: downMargin)
            if cost < bestCost {
                bestCost = cost
                bestAngle = angle
                bestScale = scale
            }
        }
        let angleSteps = max(1, Int((angleLimit / 2.0).rounded()))
        let scaleSteps = max(1, Int((scaleLimit / 0.02).rounded()))
        if angleLimit > 0 {
            for ai in -angleSteps...angleSteps {
                let angle = Double(ai) * angleLimit / Double(angleSteps)
                for si in -scaleSteps...scaleSteps {
                    evaluate(angle, 1 + Double(si) * scaleLimit / Double(scaleSteps))
                }
            }
        } else {
            evaluate(0, 1)
        }
        guard bestCost.isFinite else { return .failure(.lowConfidence) }
        // 精修：角度 ±1.5° 步长 0.5°；缩放 ±0.02 步长 0.01。
        let coarseAngle = bestAngle
        let coarseScale = bestScale
        for ai in -3...3 {
            let angle = min(max(-angleLimit, coarseAngle + Double(ai) * 0.5), angleLimit)
            for si in -2...2 {
                let scale = max(1 - scaleLimit,
                                min(1 + scaleLimit, coarseScale + Double(si) * 0.01))
                evaluate(angle, scale)
            }
        }
        guard bestCost.isFinite else { return .failure(.lowConfidence) }
        let moved = transformed(layer, rotationDegrees: bestAngle, scale: bestScale)
        let aligned = translationSearch(base: base, layer: moved,
                                        search: search, step: stride, margin: margin)
        guard aligned.score.isFinite else { return .failure(.lowConfidence) }
        // 整幅图局部精修（降采样粗搜的角度/缩放再在原始分辨率细化，平移绕
        // 粗对齐位置 ±3px 搜索，成本很低；避免缩放 0.02 步长的网格误差）。
        var finalAngle = bestAngle
        var finalScale = bestScale
        var finalShift = (dx: aligned.dx, dy: aligned.dy)
        var finalCost = similarityCost(base: base, layer: layer, stride: stride,
                                       rotationDegrees: bestAngle, scale: bestScale,
                                       dx: -Double(aligned.dx), dy: -Double(aligned.dy),
                                       margin: margin)
        for ai in -2...2 {
            let angle = min(max(-angleLimit, bestAngle + Double(ai) * 0.5), angleLimit)
            for si in -4...4 {
                let scale = max(1 - scaleLimit,
                                min(1 + scaleLimit, bestScale + Double(si) * 0.005))
                if angle == bestAngle && abs(scale - bestScale) < 1e-9 { continue }
                let candidate = transformed(layer, rotationDegrees: angle, scale: scale)
                let found = translationSearch(base: base, layer: candidate,
                                              search: 3, step: stride, margin: margin,
                                              centerX: aligned.dx, centerY: aligned.dy)
                guard found.score.isFinite else { continue }
                let cost = similarityCost(base: base, layer: layer, stride: stride,
                                          rotationDegrees: angle, scale: scale,
                                          dx: -Double(found.dx), dy: -Double(found.dy),
                                          margin: margin)
                if cost < finalCost {
                    finalCost = cost
                    finalAngle = angle
                    finalScale = scale
                    finalShift = (found.dx, found.dy)
                }
            }
        }
        let corrDx = -Double(finalShift.dx)
        let corrDy = -Double(finalShift.dy)
        let residual = similarityCost(base: base, layer: layer, stride: stride,
                                      rotationDegrees: finalAngle, scale: finalScale,
                                      dx: corrDx, dy: corrDy, margin: margin)
        guard residual <= 0.75 * max(0.05, zeroFull) else { return .failure(.lowConfidence) }
        let confidence = max(0, min(1, 1 - residual / max(0.05, zeroFull)))
        return .success(Transform(dx: corrDx, dy: corrDy,
                                  rotationDegrees: finalAngle, scale: finalScale,
                                  confidence: confidence))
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
