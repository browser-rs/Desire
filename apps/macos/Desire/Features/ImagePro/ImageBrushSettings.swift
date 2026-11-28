import CoreGraphics
import Foundation

/// 画笔引擎设置（v0.8.85 批 3 件 6）：预设、平滑、压感——纯数据与数学，
/// Foundation-only 进 harness。渲染在 `ImageEditorRaster.stroke`。
nonisolated struct ImageBrushSettings: Codable, Equatable, Sendable {
    var size: Double = 30
    var opacity: Double = 1
    var hardness: Double = 0.8
    /// 落章间距（× 笔刷直径）：0.05…2。1 = 每直径一枚（相切连续），
    /// 2 = 隔一直径一枚（明显点状）。
    var spacing: Double = 0.25
    /// 每枚落章的流量（颜色/alpha 强度）：0.05…1。
    var flow: Double = 1
    /// 圆度（1 = 圆，0.2…1 = 椭圆短轴比例）。
    var roundness: Double = 1
    /// 笔尖角度（度，仅圆度 <1 时有视觉意义）。
    var angle: Double = 0
    /// 平滑强度 0…100（指数滑动平均；0 = 原样）。
    var smoothing: Double = 0
    /// 压感控制大小 / 流量（鼠标无压感时按 1 处理）。
    var pressureSize: Bool = true
    var pressureFlow: Bool = false

    static let `default` = ImageBrushSettings()

    static let sizeRange: ClosedRange<Double> = 1...300
    static let spacingRange: ClosedRange<Double> = 0.05...2
    static let flowRange: ClosedRange<Double> = 0.05...1
    static let roundnessRange: ClosedRange<Double> = 0.2...1
    static let smoothingRange: ClosedRange<Double> = 0...100

    var clamped: ImageBrushSettings {
        var s = self
        s.size = s.size.clamped(Self.sizeRange.lowerBound, Self.sizeRange.upperBound)
        s.opacity = s.opacity.clamped(0, 1)
        s.hardness = s.hardness.clamped(0, 1)
        s.spacing = s.spacing.clamped(Self.spacingRange.lowerBound,
                                      Self.spacingRange.upperBound)
        s.flow = s.flow.clamped(Self.flowRange.lowerBound, Self.flowRange.upperBound)
        s.roundness = s.roundness.clamped(Self.roundnessRange.lowerBound,
                                          Self.roundnessRange.upperBound)
        s.angle = s.angle.truncatingRemainder(dividingBy: 360)
        s.smoothing = s.smoothing.clamped(0, 100)
        return s
    }

    /// 桥/state 用的字典（键与 /image/state.brush 一致）。
    var dictionary: [String: Any] {
        ["size": size, "opacity": opacity, "hardness": hardness,
         "spacing": spacing, "flow": flow, "roundness": roundness,
         "angle": angle, "smoothing": smoothing,
         "pressureSize": pressureSize, "pressureFlow": pressureFlow]
    }

    // MARK: - 预设

    nonisolated struct Preset: Identifiable, Equatable, Sendable {
        var id: String
        var name: String
        var settings: ImageBrushSettings

        var localizedName: String {
            switch id {
            case "hardRound": return String(localized: "Hard Round")
            case "softRound": return String(localized: "Soft Round")
            case "airbrush": return String(localized: "Airbrush")
            case "pencil": return String(localized: "Pencil")
            case "marker": return String(localized: "Marker")
            case "calligraphy": return String(localized: "Calligraphy")
            case "chalk": return String(localized: "Chalk")
            case "eraserSoft": return String(localized: "Soft Eraser")
            default: return name
            }
        }
    }

    static let presets: [Preset] = [
        Preset(id: "hardRound", name: "Hard Round",
               settings: ImageBrushSettings(hardness: 1, spacing: 0.15, flow: 1)),
        Preset(id: "softRound", name: "Soft Round",
               settings: ImageBrushSettings(hardness: 0.5, spacing: 0.2, flow: 1)),
        Preset(id: "airbrush", name: "Airbrush",
               settings: ImageBrushSettings(hardness: 0.05, spacing: 0.1,
                                            flow: 0.25, pressureFlow: true)),
        Preset(id: "pencil", name: "Pencil",
               settings: ImageBrushSettings(hardness: 0.95, spacing: 0.08,
                                            flow: 0.8, roundness: 0.7,
                                            angle: 35)),
        Preset(id: "marker", name: "Marker",
               settings: ImageBrushSettings(hardness: 0.9, spacing: 0.3,
                                            flow: 0.75, roundness: 0.55,
                                            angle: 20)),
        Preset(id: "calligraphy", name: "Calligraphy",
               settings: ImageBrushSettings(hardness: 1, spacing: 0.12,
                                            roundness: 0.35, angle: 45,
                                            pressureSize: false)),
        Preset(id: "chalk", name: "Chalk",
               settings: ImageBrushSettings(hardness: 0.35, spacing: 0.45,
                                            flow: 0.55, roundness: 0.85,
                                            angle: -25)),
        Preset(id: "eraserSoft", name: "Soft Eraser",
               settings: ImageBrushSettings(hardness: 0.3, spacing: 0.12,
                                            flow: 1)),
    ]

    static func preset(id: String) -> Preset? {
        presets.first { $0.id == id }
    }
}

/// 笔画平滑（压感/抖动稳定器）：指数滑动平均，纯函数。
nonisolated enum BrushSmoothing {

    /// strength 0…100；0 = 不处理。返回点数不变（端点保留原位置——
    /// 平滑只改中间点，笔画的起止仍精确落在用户位置）。
    static func apply(_ points: [CGPoint], strength: Double) -> [CGPoint] {
        guard points.count > 2, strength > 0 else { return points }
        let t = min(1, max(0, strength / 100)) * 0.9
        var out: [CGPoint] = [points[0]]
        out.reserveCapacity(points.count)
        for index in 1..<points.count {
            let previous = out[index - 1]
            let target = points[index]
            let smoothed = CGPoint(x: previous.x + (target.x - previous.x) * (1 - t),
                                  y: previous.y + (target.y - previous.y) * (1 - t))
            out.append(smoothed)
        }
        // 末点还原：起止点必须是精确落笔位置。
        if let last = points.last { out[out.count - 1] = last }
        return out
    }

    /// 抖动度量（harness 断言平滑有效）：相邻点方向变化的平均绝对值。
    static func jitter(_ points: [CGPoint]) -> Double {
        guard points.count >= 3 else { return 0 }
        var total: Double = 0
        var count = 0
        for index in 1..<(points.count - 1) {
            let ax = points[index].x - points[index - 1].x
            let ay = points[index].y - points[index - 1].y
            let bx = points[index + 1].x - points[index].x
            let by = points[index + 1].y - points[index].y
            let angleA = atan2(ay, ax)
            let angleB = atan2(by, bx)
            var delta = abs(angleB - angleA)
            if delta > .pi { delta = 2 * .pi - delta }
            total += delta
            count += 1
        }
        return count > 0 ? total / Double(count) : 0
    }
}
