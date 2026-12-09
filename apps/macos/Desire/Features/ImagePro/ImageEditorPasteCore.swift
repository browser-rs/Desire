import Foundation

/// 剪贴板图片粘贴的纯逻辑（v0.9.7 件 ⑥-1，Foundation-only）。
///
/// 规则与文件置入一致：**不放大**（由 `ImageEditorDocument.placeImage` 按画布
/// fit 并居中）；超过 `LargeImagePolicy.confirmPixels`（100MP）的剪贴板位图
/// **自动降采样**到确认线以内——剪贴板没有文件路径可回退，无人值守/桥调用也
/// 不该弹模态框；降采样发生在内存里，只留一份缩小后的位图。
nonisolated enum ImageEditorPasteCore {
    struct Placement: Equatable, Sendable {
        var width: Int
        var height: Int
        var originalWidth: Int
        var originalHeight: Int
        var downsampled: Bool

        var pixels: Int { max(0, width) * max(0, height) }
    }

    static func placement(width: Int, height: Int) -> Placement {
        guard width > 0, height > 0 else {
            return Placement(width: 0, height: 0, originalWidth: max(0, width),
                             originalHeight: max(0, height), downsampled: false)
        }
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        if overflow || pixels > LargeImagePolicy.confirmPixels {
            let target = LargeImagePolicy.downsampledSize(width: width, height: height)
            return Placement(width: max(1, target.width), height: max(1, target.height),
                             originalWidth: width, originalHeight: height, downsampled: true)
        }
        return Placement(width: width, height: height,
                         originalWidth: width, originalHeight: height, downsampled: false)
    }

    static func canPaste(width: Int, height: Int) -> Bool { width > 0 && height > 0 }
}
