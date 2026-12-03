//
//  GIFPolicy.swift
//  Desire
//
//  GIF 录制的档位与折算（v0.8.91 件 4）：帧率档、时长上限、输出尺寸封顶、
//  帧延时分配。纯函数，进 tests/run.sh。
//

import CoreGraphics
import Foundation

nonisolated enum GIFPolicy {

    /// 帧率档（菜单用）。
    static let frameRates = [10, 15, 20]
    static let defaultFrameRate = 10
    /// 时长上限（秒）——到点自动收尾，不让 GIF 无限长下去。
    static let maxDuration: TimeInterval = 30
    /// 输出长边封顶（像素）——GIF 每帧都是整幅调色板图，再大体积就失控了。
    static let maxLongSide: CGFloat = 1280
    /// 小于这个边长的拖框不算有效选区（按点击处理）。
    static let minRegionSide: CGFloat = 40

    /// 非法的帧率回默认档。
    static func normalizedFrameRate(_ fps: Int) -> Int {
        guard frameRates.contains(fps) else { return defaultFrameRate }
        return fps
    }

    /// 输出尺寸：长边不超过 `longSide`、等比缩放，宽高向下取偶数（编码器友好）。
    /// 任何一边不小于 2；非法输入回 2×2。
    static func outputSize(source: CGSize, longSide: CGFloat = maxLongSide) -> CGSize {
        let width = max(1, source.width.isFinite ? source.width : 1)
        let height = max(1, source.height.isFinite ? source.height : 1)
        let longest = max(width, height)
        let ratio: CGFloat = longest > longSide ? longSide / longest : 1
        func even(_ value: CGFloat) -> CGFloat { max(1, (value * ratio).rounded() / 2).rounded(.down) * 2 }
        return CGSize(width: even(width), height: even(height))
    }

    /// 帧间隔的下限/上限（厘秒）。ScreenCaptureKit 只在画面变化时出帧——停住不动
    /// 的画面不会来新帧，上限保证 GIF 不至于在一帧上卡住一整秒以上。
    static let minFrameDelay = 2
    static let maxFrameDelay = 100

    /// 名义帧间隔（厘秒）：round(100 / fps)。
    static func nominalDelay(fps: Int) -> Int {
        Int((100.0 / Double(normalizedFrameRate(fps))).rounded())
    }

    /// 均匀时间戳的逐帧延时——`frameDelays(timestamps:firstDelay:)` 的特例。
    static func frameDelays(fps: Int, count: Int) -> [Int] {
        let fps = normalizedFrameRate(fps)
        return frameDelays(timestamps: (0..<max(0, count)).map { Double($0) / Double(fps) },
                           firstDelay: nominalDelay(fps: fps))
    }

    /// 逐帧延时（厘秒）。GIF 只能以 1/100 秒为单位，所以按时间戳的**累计位置**取整
    /// 再作差：均匀的 15 fps 得到 7/6/7…（逐帧各自四舍五入会全是 7，越放越快）。
    /// 首帧没有前一帧，用 `firstDelay`；时间戳按首帧归零；非法时间戳按上一帧处理。
    static func frameDelays(timestamps: [TimeInterval], firstDelay: Int) -> [Int] {
        guard let origin = timestamps.first else { return [] }
        func clamp(_ value: Int) -> Int { min(max(value, minFrameDelay), maxFrameDelay) }
        guard origin.isFinite else { return timestamps.map { _ in clamp(firstDelay) } }
        var result = [clamp(firstDelay)]
        var previousTicks = 0
        for timestamp in timestamps.dropFirst() {
            if timestamp.isFinite {
                let ticks = Int((max(0, timestamp - origin) * 100).rounded())
                result.append(clamp(ticks - previousTicks))
                previousTicks = ticks
            } else {
                result.append(result.last ?? clamp(firstDelay))
            }
        }
        return result
    }

    /// 帧数上限 = fps × 时长上限（录制线程的硬闸）。
    static func maxFrames(fps: Int) -> Int {
        normalizedFrameRate(fps) * Int(maxDuration)
    }

    static func filename(stamp: String) -> String {
        "Desire_GIF_\(stamp).gif"
    }
}
