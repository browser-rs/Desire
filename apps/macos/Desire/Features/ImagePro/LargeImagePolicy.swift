//
//  LargeImagePolicy.swift
//  Desire
//
//  ImagePro 大图护栏的判定（v0.8.91 件 14）：像素数 → 普通 / 确认 / 拒绝，预计常驻
//  内存，降采样目标。只有数据与算术——读文件头、弹窗、降采样解码在 LargeImageGuard。
//  纯 Foundation、进 tests/run.sh。
//

import Foundation

nonisolated enum LargeImagePolicy {
    /// 超过这条线先确认（100MP）。
    static let confirmPixels = 100_000_000
    /// 超过这条线不给原尺寸打开（250MP）：200MP 实测能开，但 RSS 峰值 8.7GB。
    static let rejectPixels = 250_000_000
    static let bytesPerPixel = 4
    /// 编辑器里同一张图的常驻份数：图层位图、显示合成、撤销快照、导出缓冲……
    /// v0.8.88 的 200MP 实测 RSS 峰值 8.7GB ≈ 单份 800MB × 11——只按"图层位图"估会
    /// 低一个数量级，确认框里的数字就没人信了。
    static let residentCopies = 11

    /// 这一单的规模：像素数、图层数、预计常驻内存。
    struct Estimate: Equatable {
        var pixels: Int
        var layers: Int
        /// 预计常驻内存（字节）= 像素 × 4B × 图层数 × 常驻份数。
        var residentBytes: Int

        /// 百万像素（一位小数），只给确认框用。
        var megapixelsText: String {
            String(format: "%.1f", Double(pixels) / 1_000_000)
        }

        /// 常驻内存（GB，一位小数）；不到 0.1GB 写 "< 0.1"。
        var residentGigabytesText: String {
            let gigabytes = Double(residentBytes) / 1_000_000_000
            return gigabytes < 0.1 ? "< 0.1" : String(format: "%.1f", gigabytes)
        }
    }

    enum Decision: Equatable {
        /// 普通尺寸：直接开。
        case normal
        /// 大图：可以开，先确认——并给"降采样打开"的选项。
        case confirm(Estimate)
        /// 超大图：不给原尺寸打开，只给降采样。
        case reject(Estimate)
    }

    /// v0.9.35 I-04：带位深/蒙版/选区/撤销假设的内存区间；阈值仍由 decide 决定。
    static func budget(width: Int, height: Int, layers: Int = 1,
                       bitsPerComponent: Int? = 8, masks: Int = 0,
                       hasSelection: Bool = false, historySteps: Int? = nil,
                       exportBuffer: Bool = true)
        -> Result<ImageMemoryBudgetCore.Budget, ImageMemoryBudgetCore.BudgetError> {
        ImageMemoryBudgetCore.budget(ImageMemoryBudgetCore.Input(
            width: width, height: height, layers: layers,
            bitsPerComponent: bitsPerComponent, masks: masks,
            hasSelection: hasSelection, historySteps: historySteps,
            exportBuffer: exportBuffer))
    }

    static func estimate(pixels: Int, layers: Int) -> Estimate {
        let copies = max(1, layers)
        return Estimate(pixels: max(0, pixels), layers: copies,
                        residentBytes: max(0, pixels) * bytesPerPixel * copies * residentCopies)
    }

    /// 阈值按"超过"算：正好 100MP 是普通，正好 250MP 只确认。
    static func decide(pixels: Int, layers: Int = 1) -> Decision {
        let estimate = estimate(pixels: pixels, layers: layers)
        if pixels > rejectPixels { return .reject(estimate) }
        if pixels > confirmPixels { return .confirm(estimate) }
        return .normal
    }

    /// 降采样后的长边上限：保持宽高比，降到不超过确认线。
    static func downsampledMaxSide(width: Int, height: Int) -> Int {
        let pixels = max(0, width) * max(0, height)
        let longSide = max(width, height)
        guard pixels > confirmPixels, longSide > 0 else { return longSide }
        return max(1, Int(Double(longSide) * (Double(confirmPixels) / Double(pixels)).squareRoot()))
    }

    /// 降采样后的像素尺寸（长边取 `downsampledMaxSide`，短边四舍五入）。
    /// 极端长条（短边不足 1px）保底 1px——这时像素数会略超确认线。
    static func downsampledSize(width: Int, height: Int) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (0, 0) }
        let scale = Double(downsampledMaxSide(width: width, height: height)) / Double(max(width, height))
        return (max(1, Int((Double(width) * scale).rounded())),
                max(1, Int((Double(height) * scale).rounded())))
    }
}
