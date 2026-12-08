import Foundation

/// 绿幕抠像纯逻辑（v0.9.5 件 5-1）：由 key 颜色 / 相似度 / 柔边 / 溢色抑制生成
/// 32³ RGBA 颜色立方体（CIColorCube 的 premultiplied float 数据），并给出可断言的
/// alpha/溢色统计。色键判定用 **通道占比（亮度无关的色度坐标）**——同一绿幕在
/// 阴影/高光里占比不变，暗绿/亮绿都能扣掉；不做色域转换——按工作色彩空间取色。
nonisolated enum VideoChromaCore {
    static let dimension = 32

    struct Key: Equatable {
        var red: Double
        var green: Double
        var blue: Double

        init?(hex: String) {
            var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.hasPrefix("#") { raw.removeFirst() }
            guard raw.count == 6, let value = UInt32(raw, radix: 16) else { return nil }
            red = Double((value >> 16) & 0xff) / 255
            green = Double((value >> 8) & 0xff) / 255
            blue = Double(value & 0xff) / 255
        }
    }

    struct Settings: Equatable {
        var key: Key
        /// 0…1：色度距离 ≤ similarity×0.5 完全透明。
        var similarity: Double
        /// 0…1：透明到不透明的过渡宽度 = smoothness×0.5。
        var smoothness: Double
        /// 0…1：主色通道向其余通道最大值收敛的强度。
        var spill: Double

        init(key: Key, similarity: Double = 0.4, smoothness: Double = 0.1,
             spill: Double = 0.5) {
            self.key = key
            self.similarity = min(max(0, similarity), 1)
            self.smoothness = min(max(0, smoothness), 1)
            self.spill = min(max(0, spill), 1)
        }

        init?(hex: String, similarity: Double = 0.4, smoothness: Double = 0.1,
              spill: Double = 0.5) {
            guard let key = Key(hex: hex) else { return nil }
            self.init(key: key, similarity: similarity, smoothness: smoothness, spill: spill)
        }
    }

    struct Cube {
        /// CIColorCube：dimension³ × RGBA float32（premultiplied）。
        var data: Data
        var opaque: Int
        var transparent: Int
        var edges: Int
        var spillCorrected: Int

        var total: Int { dimension * dimension * dimension }
    }

    static func cube(_ settings: Settings) -> Cube {
        let key = chroma(settings.key)
        // 色度距离上限约 0.66（单通道纯色到中性的距离）；相似度 0.4 ≈ 0.24。
        let inner = settings.similarity * 0.6
        let outer = inner + settings.smoothness * 0.6
        let dominant = dominantChannel(settings.key)
        var values = [Float](repeating: 0, count: dimension * dimension * dimension * 4)
        var opaque = 0, transparent = 0, edges = 0, spillCorrected = 0
        var index = 0
        for blue in 0..<dimension {
            for green in 0..<dimension {
                for red in 0..<dimension {
                    var r = Double(red) / Double(dimension - 1)
                    var g = Double(green) / Double(dimension - 1)
                    var b = Double(blue) / Double(dimension - 1)
                    let point = chroma(r, g, b)
                    let distance = hypot(point.cb - key.cb, point.cr - key.cr)
                    let alpha = smoothstep(inner, outer, distance)
                    if alpha <= 0.01 { transparent += 1 }
                    else if alpha >= 0.99 { opaque += 1 }
                    else { edges += 1 }
                    if settings.spill > 0, alpha < 0.999 {
                        let corrected = suppressSpill(r: r, g: g, blue: b,
                                                     dominant: dominant,
                                                     strength: settings.spill)
                        if corrected.r != r || corrected.g != g || corrected.b != b {
                            spillCorrected += 1
                        }
                        r = corrected.r; g = corrected.g; b = corrected.b
                    }
                    let a = Float(alpha)
                    values[index] = Float(r) * a
                    values[index + 1] = Float(g) * a
                    values[index + 2] = Float(b) * a
                    values[index + 3] = a
                    index += 4
                }
            }
        }
        let data = values.withUnsafeBufferPointer { buffer in
            Data(buffer: buffer)
        }
        return Cube(data: data, opaque: opaque, transparent: transparent,
                    edges: edges, spillCorrected: spillCorrected)
    }

    /// 单点 alpha（0…1），与立方体使用同一判据（harness 边界断言用）。
    static func alpha(settings: Settings, red: Double, green: Double, blue: Double) -> Double {
        let key = chroma(settings.key)
        let point = chroma(red, green, blue)
        let inner = settings.similarity * 0.6
        let outer = inner + settings.smoothness * 0.6
        return smoothstep(inner, outer, hypot(point.cb - key.cb, point.cr - key.cr))
    }

    /// 读回立方体某个格点的 alpha（premultiplied 数据的第 4 分量）。
    static func latticeAlpha(_ cube: Cube, red: Int, green: Int, blue: Int) -> Float {
        let clamped = (max(0, min(dimension - 1, red)),
                       max(0, min(dimension - 1, green)),
                       max(0, min(dimension - 1, blue)))
        let index = ((clamped.2 * dimension + clamped.1) * dimension + clamped.0) * 4 + 3
        return cube.data.withUnsafeBytes {
            $0.loadUnaligned(fromByteOffset: index * MemoryLayout<Float>.size, as: Float.self)
        }
    }

    /// 溢色抑制：把主色通道压向其余两通道的最大值。
    static func suppressSpill(r: Double, g: Double, blue: Double,
                              dominant: Int, strength: Double) -> (r: Double, g: Double, b: Double) {
        let limit = max(0, min(1, strength))
        switch dominant {
        case 1: // green
            let target = max(r, blue)
            return (r, g - max(0, g - target) * limit, blue)
        case 2: // blue
            let target = max(r, g)
            return (r, g, blue - max(0, blue - target) * limit)
        default: // red
            let target = max(g, blue)
            return (r - max(0, r - target) * limit, g, blue)
        }
    }

    // MARK: - 内部

    private struct Chroma {
        var cb: Double
        var cr: Double
    }

    private static func chroma(_ key: Key) -> Chroma {
        chroma(key.red, key.green, key.blue)
    }

    /// 色度坐标：通道占比（r,g,b 各减去 1/3）。**与亮度无关**——同一绿幕在
    /// 阴影/高光里占比不变，暗绿/亮绿都能扣掉；这是相对绝对 YCbCr 的首要改进。
    private static func chroma(_ r: Double, _ g: Double, _ b: Double) -> Chroma {
        let sum = max(0.0001, r + g + b)
        return Chroma(cb: b / sum - 1.0 / 3.0, cr: r / sum - 1.0 / 3.0)
    }

    private static func dominantChannel(_ key: Key) -> Int {
        if key.green >= key.red && key.green >= key.blue { return 1 }
        if key.blue >= key.red && key.blue >= key.green { return 2 }
        return 0
    }

    private static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 > edge0 else { return x >= edge0 ? 1 : 0 }
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
