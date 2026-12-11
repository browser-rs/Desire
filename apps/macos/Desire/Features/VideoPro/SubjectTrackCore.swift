import CoreGraphics
import Foundation

/// 主体跟踪关键帧的纯逻辑（v0.9.17 ⑤-1，Foundation-only）。
///
/// 输入 Vision 采样框（归一化、左下原点、置信度），输出平滑后的
/// `ClipMaskCore.Keyframe`：低置信丢弃、EMA 平滑、按时间排序、上限 240 帧。
nonisolated enum SubjectTrackCore {
    struct Observation: Equatable, Sendable {
        var time: Double
        var rect: CGRect
        var confidence: Double
    }

    struct Config: Equatable, Sendable {
        var minConfidence: Double = 0.3
        var smoothing: Double = 0.35
        var maxKeyframes = 240
        var minInterval: Double = 0.05

        static let `default` = Config()
    }

    static func clampRect(_ rect: CGRect) -> CGRect {
        var x = min(max(0, rect.minX), 1)
        var y = min(max(0, rect.minY), 1)
        var w = min(max(0.001, rect.width), 1 - x)
        var h = min(max(0.001, rect.height), 1 - y)
        if w < 0.001 { x = max(0, 1 - 0.001); w = 0.001 }
        if h < 0.001 { y = max(0, 1 - 0.001); h = 0.001 }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    static func keyframes(from observations: [Observation],
                          config: Config = .default) -> [ClipMaskCore.Keyframe] {
        let sorted = observations
            .filter { $0.confidence >= config.minConfidence }
            .filter { $0.time.isFinite && $0.time >= 0 }
            .sorted { $0.time < $1.time }
        guard !sorted.isEmpty else { return [] }

        var frames: [ClipMaskCore.Keyframe] = []
        var smoothed: CGRect?
        var lastTime = -Double.infinity
        for observation in sorted {
            let rect = clampRect(observation.rect)
            let value: CGRect
            if let previous = smoothed {
                let alpha = min(max(0, config.smoothing), 1)
                value = CGRect(
                    x: previous.minX + (rect.minX - previous.minX) * alpha,
                    y: previous.minY + (rect.minY - previous.minY) * alpha,
                    width: previous.width + (rect.width - previous.width) * alpha,
                    height: previous.height + (rect.height - previous.height) * alpha)
            } else {
                value = rect
            }
            smoothed = value
            guard observation.time - lastTime >= config.minInterval else { continue }
            lastTime = observation.time
            frames.append(ClipMaskCore.Keyframe(time: observation.time,
                                                rect: clampRect(value)))
            if frames.count >= config.maxKeyframes { break }
        }
        return frames
    }
}
