import CoreGraphics
import Foundation

/// VideoPro clip 蒙版的纯逻辑（v0.9.16 ⑤-1，Foundation-only）。
///
/// 矩形/椭圆蒙版 + Vision 主体采样；关键帧只存蒙版几何，渲染在
/// GradedVideoCompositor。坐标归一化到 clip 画面（0–1，左下原点）。
nonisolated enum ClipMaskCore {
    enum Shape: String, Codable, Sendable {
        case rectangle
        case ellipse
    }

    struct Keyframe: Codable, Equatable, Sendable {
        var time: Double
        var rect: CGRect
        var feather: Double?

        init(time: Double, rect: CGRect, feather: Double? = nil) {
            self.time = time
            self.rect = rect
            self.feather = feather
        }
    }

    struct Mask: Codable, Equatable, Sendable {
        var shape: Shape = .rectangle
        var rect: CGRect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        var feather: Double = 0
        var invert: Bool = false
        var opacity: Double = 1
        /// Vision 主体分割；渲染时优先于手绘形状。
        var subject: Bool = false
        var keyframes: [Keyframe] = []

        var isActive: Bool {
            opacity > 0.001 && rect.width > 0.001 && rect.height > 0.001
        }
    }

    static let maxFeather = 200.0

    /// 钳制并排序；返回 nil = 无效（面积 0）。
    static func sanitized(_ mask: Mask) -> Mask? {
        var copy = mask
        copy.rect = clamp(copy.rect)
        copy.feather = min(maxFeather, max(0, copy.feather))
        copy.opacity = min(1, max(0, copy.opacity))
        copy.keyframes = mask.keyframes
            .map { Keyframe(time: max(0, $0.time), rect: clamp($0.rect),
                            feather: $0.feather.map { min(maxFeather, max(0, $0)) }) }
            .sorted { $0.time < $1.time }
        guard copy.rect.width > 0.001, copy.rect.height > 0.001 else {
            return nil
        }
        return copy
    }

    /// 某时刻的蒙版几何：关键帧之间线性插值；无关键帧用基础 rect。
    static func at(_ mask: Mask, time: Double) -> Mask {
        guard var copy = sanitized(mask), !copy.keyframes.isEmpty else {
            return mask
        }
        let frames = copy.keyframes
        if time <= frames[0].time {
            copy.rect = frames[0].rect
            if let feather = frames[0].feather { copy.feather = feather }
            return copy
        }
        if time >= frames[frames.count - 1].time {
            copy.rect = frames[frames.count - 1].rect
            if let feather = frames[frames.count - 1].feather {
                copy.feather = feather
            }
            return copy
        }
        for index in 0..<(frames.count - 1) {
            let left = frames[index]
            let right = frames[index + 1]
            guard time >= left.time, time <= right.time else { continue }
            let span = max(1e-6, right.time - left.time)
            let t = min(1, max(0, (time - left.time) / span))
            copy.rect = interpolate(left.rect, right.rect, t: t)
            let leftFeather = left.feather ?? copy.feather
            let rightFeather = right.feather ?? leftFeather
            copy.feather = leftFeather + (rightFeather - leftFeather) * t
            return copy
        }
        return copy
    }

    static func interpolate(_ a: CGRect, _ b: CGRect, t: Double) -> CGRect {
        let f = CGFloat(min(1, max(0, t)))
        return CGRect(
            x: a.minX + (b.minX - a.minX) * f,
            y: a.minY + (b.minY - a.minY) * f,
            width: a.width + (b.width - a.width) * f,
            height: a.height + (b.height - a.height) * f)
    }

    static func clamp(_ rect: CGRect) -> CGRect {
        let x = min(1, max(0, rect.minX))
        let y = min(1, max(0, rect.minY))
        let maxW = max(0, 1 - x)
        let maxH = max(0, 1 - y)
        return CGRect(x: x, y: y,
                      width: min(maxW, max(0, rect.width)),
                      height: min(maxH, max(0, rect.height)))
    }
}
