import Foundation

/// 调色数学（v0.8.85 批 1 件 2）：HSL 分色、色阶映射、分离色调掩码——
/// Foundation-only，纯函数进 harness（Pipeline 只负责把它们变成 CI 滤镜）。
nonisolated enum ImageColorGrading {

    // MARK: - HSL 分色

    /// 八个色域（中心色相：红 0°、橙 30°、黄 60°、绿 120°、青 180°、
    /// 蓝 240°、紫 270°、洋红 300°），影响半径 ±30°并带余弦柔边。
    enum BandRange: String, CaseIterable, Codable, Sendable {
        case red, orange, yellow, green, aqua, blue, purple, magenta

        var centerHue: Double {
            switch self {
            case .red: return 0
            case .orange: return 30
            case .yellow: return 60
            case .green: return 120
            case .aqua: return 180
            case .blue: return 240
            case .purple: return 270
            case .magenta: return 300
            }
        }

        var displayName: String {
            switch self {
            case .red: return String(localized: "Red")
            case .orange: return String(localized: "Orange")
            case .yellow: return String(localized: "Yellow")
            case .green: return String(localized: "Green")
            case .aqua: return String(localized: "Aqua")
            case .blue: return String(localized: "Blue")
            case .purple: return String(localized: "Purple")
            case .magenta: return String(localized: "Magenta")
            }
        }
    }

    struct HSLBand: Codable, Hashable, Sendable {
        var range: BandRange = .red
        /// -180…180（度）。
        var hue: Double = 0
        /// -100…100（-100 = 完全去饱和）。
        var saturation: Double = 0
        /// -100…100。
        var luminance: Double = 0

        var isNeutral: Bool { hue == 0 && saturation == 0 && luminance == 0 }
    }

    /// 色相对带中心的加权影响（0…1）：中心 1，±30° 处 0（余弦柔边）。
    static func bandWeight(hue: Double, center: Double) -> Double {
        var delta = abs(hue - center)
        if delta > 180 { delta = 360 - delta }
        guard delta < 30 else { return 0 }
        return 0.5 * (1 + cos(delta / 30 * .pi))
    }

    /// 单像素 HSL 调整（bands 依次累加；权重按各自带中心）。
    static func adjustedRGB(_ rgb: (Double, Double, Double),
                            bands: [HSLBand]) -> (Double, Double, Double) {
        guard bands.contains(where: { !$0.isNeutral }) else { return rgb }
        var (h, s, l) = rgbToHSL(rgb.0, rgb.1, rgb.2)
        var dh = 0.0, ds = 0.0, dl = 0.0
        for band in bands where !band.isNeutral {
            let weight = bandWeight(hue: h, center: band.range.centerHue)
            guard weight > 0 else { continue }
            dh += band.hue * weight
            ds += band.saturation / 100 * weight
            dl += band.luminance / 100 * weight
        }
        h = (h + dh).truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        s = min(1, max(0, s * (1 + ds)))
        l = min(1, max(0, l + dl * (1 - abs(l - 0.5) * 1.2)))
        return hslToRGB(h, s, l)
    }

    static func rgbToHSL(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, l: Double) {
        let maxV = max(r, g, b), minV = min(r, g, b)
        let l = (maxV + minV) / 2
        guard maxV != minV else { return (0, 0, l) }
        let d = maxV - minV
        let s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        var h: Double
        switch maxV {
        case r: h = (g - b) / d + (g < b ? 6 : 0)
        case g: h = (b - r) / d + 2
        default: h = (r - g) / d + 4
        }
        h *= 60
        return (h, s, l)
    }

    static func hslToRGB(_ h: Double, _ s: Double, _ l: Double) -> (Double, Double, Double) {
        guard s > 0 else { return (l, l, l) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func channel(_ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 1.0 / 2 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }
        let hh = h / 360
        return (channel(hh + 1.0 / 3), channel(hh), channel(hh - 1.0 / 3))
    }

    /// 色相/饱和度 → RGB（分离色调的着色色）。
    static func tintColor(hue: Double, saturation: Double) -> (Double, Double, Double) {
        hslToRGB(hue, min(1, max(0, saturation / 100)), 0.5)
    }

    // MARK: - 色阶

    /// 输入黑/白点 + gamma + 输出黑/白（每通道同一映射；分通道差异交给曲线）。
    static func levelsMap(_ x: Double, black: Double, white: Double,
                          gamma: Double, outBlack: Double, outWhite: Double) -> Double {
        let span = max(0.000_001, white - black)
        var v = (x - black) / span
        v = min(1, max(0, v))
        if gamma != 1, gamma > 0 {
            v = pow(v, 1.0 / gamma)
        }
        return outBlack + v * (outWhite - outBlack)
    }

    // MARK: - 分离色调

    /// 阴影/高光掩码的 gamma：balance > 0 让高光掩码更宽（阴影更窄）。
    static func splitToneMaskGammas(balance: Double) -> (shadow: Double, highlight: Double) {
        let t = min(1, max(-1, balance / 100))
        return (shadow: 1 + t * 0.8, highlight: 1 - t * 0.6)
    }
}
