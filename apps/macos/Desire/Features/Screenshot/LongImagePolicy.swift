//
//  LongImagePolicy.swift
//  Desire
//
//  整页长图的输出策略（v0.8.91 件 1）。纯函数、Foundation-only，进 tests/run.sh。
//

import Foundation

/// 长图输出策略：决定整页截图按几倍、切几段落盘。
///
/// 规则：
/// 1. 页面高 × 首选倍率 ≤ 单图像素高上限 → 一张；
/// 2. 否则页面高 × 1 ≤ 上限 → **降到 1×** 仍出一张（`downgraded`）；
/// 3. 否则按当前倍率**均分为 N 段**（每段 ≤ 上限，`split`），段号自上而下。
///
/// 另有一道像素总量闸：单段像素超过 `maxSegmentPixels` 时倍率继续减半
/// （下限 0.25），防止超宽页面把单张位图撑到 GB 级。
///
/// 探针依据（2026-12-04，最小宿主）：CoreGraphics 渲染 2560×200000（512MP）位图
/// 仍成功、0.37s——**上限是产品口径（可分享、可打开），不是渲染能力的硬限**。
nonisolated enum LongImagePolicy {

    /// 一段输出在页面坐标（pt）里的位置。
    struct Segment: Equatable, Sendable {
        /// 段序号，从 1 起。
        let index: Int
        /// 段顶边到页面顶边的距离（pt）。
        let top: Double
        let height: Double
    }

    struct Plan: Equatable, Sendable {
        /// 渲染倍率（PDF pt → 像素）。
        let scale: Double
        /// 单张输出的像素宽（各段相同）。
        let pixelWidth: Int
        /// 单张输出的像素高（各段相同）。
        let pixelHeight: Int
        let segments: [Segment]
        /// 从首选倍率降过档。
        let downgraded: Bool
        /// 切成了多段。
        let split: Bool
    }

    /// 单图像素高上限（规划稿口径：高度 >20000px 先降 1×、仍超限则分段）。
    static let defaultMaxPixelHeight: Double = 20_000
    /// 单段像素总量闸（200MP ≈ 800MB RGBA，16GB 机器的安全线）。
    static let defaultMaxSegmentPixels: Double = 200_000_000
    /// 段数硬上限（防病态页面；正常页面远达不到）。
    static let maxSegments = 200

    /// - Parameters:
    ///   - pageWidth, pageHeight: 整页 PDF 的页面尺寸（pt）。
    ///   - preferredScale: 首选倍率（Retina 为 2）。
    ///   - maxPixelHeight: 单图像素高上限。
    ///   - maxSegmentPixels: 单段像素总量闸。
    static func plan(pageWidth: Double,
                     pageHeight: Double,
                     preferredScale: Double = 2,
                     maxPixelHeight: Double = defaultMaxPixelHeight,
                     maxSegmentPixels: Double = defaultMaxSegmentPixels) -> Plan {
        let width = sanitized(pageWidth)
        let height = sanitized(pageHeight)
        let limit = max(1, sanitized(maxPixelHeight))
        let pixelCap = max(1, sanitized(maxSegmentPixels))
        var scale = max(1, sanitized(preferredScale))
        var downgraded = false
        var split = false
        var count = 1

        if height * scale > limit {
            scale = 1
            downgraded = true
            if height > limit {
                let raw = min(Double(maxSegments), (height / limit).rounded(.up))
                count = max(2, Int(raw))
                split = true
            }
        }

        let segmentHeight = height / Double(count)
        while Double(segmentHeight * scale).rounded() * Double(width * scale).rounded() > pixelCap,
              scale > 0.25 {
            scale /= 2
            downgraded = true
        }

        let segments = (0..<count).map { index in
            Segment(index: index + 1, top: segmentHeight * Double(index), height: segmentHeight)
        }
        return Plan(scale: scale,
                    pixelWidth: Int((width * scale).rounded()),
                    pixelHeight: Int((segmentHeight * scale).rounded()),
                    segments: segments,
                    downgraded: downgraded,
                    split: split)
    }

    /// 落盘文件名：单张 `<base>.png`，多段 `<base>-01.png`（序号位数随段数）。
    static func filename(base: String, index: Int, count: Int) -> String {
        guard count > 1 else { return "\(base).png" }
        let width = max(2, String(count).count)
        let digits = String(format: "%0\(width)d", index)
        return "\(base)-\(digits).png"
    }

    private static func sanitized(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return max(1, value)
    }
}
