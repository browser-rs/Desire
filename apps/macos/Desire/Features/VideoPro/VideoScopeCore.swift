import Foundation

/// 调色示波器的纯逻辑（v0.9.4 件 5-1）：RGBA 缩略 → luma/RGB 直方图、
/// vectorscope 密度与 clipping 计数。采样与 UI 在命令/视图层。
nonisolated enum VideoScopeCore {
    struct Result: Equatable {
        var samples: Int
        var luma: [Int]          // 256
        var red: [Int]           // 256
        var green: [Int]         // 256
        var blue: [Int]          // 256
        /// 64×64，行优先：U 横向、V 纵向。
        var vectorscope: [Int]
        var clippedLuma: Int     // luma == 0 或 255
        var clippedChannels: Int // R/G/B 任一 == 0 或 255
    }

    static func analyze(rgba: [UInt8], width: Int, height: Int) -> Result {
        var luma = [Int](repeating: 0, count: 256)
        var red = [Int](repeating: 0, count: 256)
        var green = [Int](repeating: 0, count: 256)
        var blue = [Int](repeating: 0, count: 256)
        var scope = [Int](repeating: 0, count: 64 * 64)
        var clippedLuma = 0
        var clippedChannels = 0
        let count = max(0, min(width * height, rgba.count / 4))
        guard count > 0 else {
            return Result(samples: 0, luma: luma, red: red, green: green,
                          blue: blue, vectorscope: scope,
                          clippedLuma: 0, clippedChannels: 0)
        }
        for index in 0..<count {
            let r = Int(rgba[index * 4])
            let g = Int(rgba[index * 4 + 1])
            let b = Int(rgba[index * 4 + 2])
            red[r] += 1
            green[g] += 1
            blue[b] += 1
            let l = max(0, min(255, Int((0.2126 * Double(r)
                + 0.7152 * Double(g) + 0.0722 * Double(b)).rounded())))
            luma[l] += 1
            if l == 0 || l == 255 { clippedLuma += 1 }
            if r == 0 || r == 255 || g == 0 || g == 255 || b == 0 || b == 255 {
                clippedChannels += 1
            }
            // BT.601 U/V（与多数 NLE 矢量示波器口径一致）；8 位映射到 0…63。
            let u = -0.168736 * Double(r) - 0.331264 * Double(g) + 0.5 * Double(b) + 128
            let v = 0.5 * Double(r) - 0.418688 * Double(g) - 0.081312 * Double(b) + 128
            let ux = max(0, min(63, Int(u / 4)))
            let vy = max(0, min(63, Int((255 - v) / 4)))
            scope[vy * 64 + ux] += 1
        }
        return Result(samples: count, luma: luma, red: red, green: green,
                      blue: blue, vectorscope: scope,
                      clippedLuma: clippedLuma, clippedChannels: clippedChannels)
    }
}
