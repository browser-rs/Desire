import CoreGraphics
import Foundation

/// 自动重构（v0.9.3 件 5-2）：把一串"主体框采样"变成片段关键帧（positionX/Y + scale）。
///
/// 纯逻辑（Foundation-only 进 harness）：帧框 → 目标画布居中 → 平滑（滑动窗口）→
/// 最小位移阈值 / 速度限制 → 关键帧序列。采样（AVAssetImageGenerator）与 Vision
/// 在命令层；这里只做数学，便于单测。
nonisolated enum AutoReframeCore {
    /// 一次采样：`time` = 片段内偏移（秒），`box` = 主体框（归一化 0…1，**左上原点**；
    /// nil = 该帧没检出主体）。
    struct Sample: Equatable {
        var time: Double
        var box: CGRect?
    }

    struct Options: Equatable {
        /// 平滑窗口（帧数，内部取奇数）；0/1 = 不平滑。
        var smoothing: Int = 8
        /// 归一化最小位移：小于它视为静止，不写新关键帧。
        var minDelta: Double = 0.015
        /// 速度上限（归一化单位/秒），抑制主体跳变。
        var maxSpeed: Double = 0.5
        /// 构图强度 0…1：1 = 完全铺满目标画布（cover），0 = 不缩放。
        var strength: Double = 1
    }

    struct PlannedFrame: Equatable {
        var time: Double
        var positionX: Double
        var positionY: Double
        var scale: Double
    }

    struct Result: Equatable {
        var frames: [PlannedFrame]
        var hasSubject: Bool
        var lostFrames: Int
        var sampledFrames: Int
    }

    /// 采样 → 关键帧。位置单位 = 目标画布像素（CG y 向上）；`box` 的 y 以顶部为 0。
    static func plan(samples: [Sample], duration: Double,
                     sourceSize: CGSize, canvasSize: CGSize,
                     options: Options = Options()) -> Result {
        guard sourceSize.width > 0, sourceSize.height > 0,
              canvasSize.width > 0, canvasSize.height > 0 else {
            return Result(frames: [], hasSubject: false, lostFrames: 0,
                          sampledFrames: samples.count)
        }
        // 丢帧沿用上一帧主体中心（Vision 偶发漏检），并记 lost 数。
        var filled: [(time: Double, center: CGPoint)] = []
        var lastCenter: CGPoint?
        var lost = 0
        for sample in samples {
            if let box = sample.box, box.width > 0, box.height > 0 {
                lastCenter = CGPoint(x: box.midX, y: box.midY)
            } else {
                lost += 1
            }
            if let center = lastCenter {
                filled.append((sample.time, center))
            }
        }
        guard !filled.isEmpty else {
            return Result(frames: [], hasSubject: false, lostFrames: lost,
                          sampledFrames: samples.count)
        }

        // 滑动窗口平均（两端按可用样本数平均）。
        let window = max(1, options.smoothing)
        let radius = window / 2
        var smoothed: [CGPoint] = []
        smoothed.reserveCapacity(filled.count)
        for index in filled.indices {
            let lower = max(0, index - radius)
            let upper = min(filled.count - 1, index + radius)
            var sumX = 0.0
            var sumY = 0.0
            for other in lower...upper {
                sumX += filled[other].center.x
                sumY += filled[other].center.y
            }
            let count = Double(upper - lower + 1)
            smoothed.append(CGPoint(x: sumX / count, y: sumY / count))
        }

        // 构图比例：先把源 fit 进目标画布，再按 cover 需要的倍数放大（strength 混合）。
        let fit = min(canvasSize.width / sourceSize.width,
                      canvasSize.height / sourceSize.height)
        let displayedWidth = sourceSize.width * fit
        let displayedHeight = sourceSize.height * fit
        let cover = max(canvasSize.width / displayedWidth,
                        canvasSize.height / displayedHeight)
        let strength = min(1, max(0, options.strength))
        let scale = 1 + (cover - 1) * strength

        var frames: [PlannedFrame] = []
        var previous: (time: Double, center: CGPoint)?
        for index in smoothed.indices {
            var center = smoothed[index]
            let time = min(duration, max(0, filled[index].time))
            if let prev = previous {
                // 速度限制：单步位移不超过 maxSpeed × Δt。
                let dt = max(1e-6, time - prev.time)
                let limit = max(0, options.maxSpeed) * dt
                let dx = center.x - prev.center.x
                let dy = center.y - prev.center.y
                let distance = sqrt(dx * dx + dy * dy)
                if distance > limit, distance > 1e-9 {
                    let ratio = limit / distance
                    center.x = prev.center.x + dx * ratio
                    center.y = prev.center.y + dy * ratio
                }
            }
            let isEndpoint = index == 0 || index == smoothed.count - 1
            if let prev = previous, !isEndpoint {
                let dx = center.x - prev.center.x
                let dy = center.y - prev.center.y
                if sqrt(dx * dx + dy * dy) < max(0, options.minDelta) {
                    continue
                }
            }
            let positionX = -scale * (center.x - 0.5) * displayedWidth
            // 归一化 y 顶部为 0；CG 平移 y 向上，所以顶部主体得到负值（把画面往下移）。
            let positionY = scale * (center.y - 0.5) * displayedHeight
            frames.append(PlannedFrame(time: time, positionX: positionX,
                                       positionY: positionY, scale: scale))
            previous = (time, center)
        }
        return Result(frames: frames, hasSubject: true, lostFrames: lost,
                      sampledFrames: samples.count)
    }
}
