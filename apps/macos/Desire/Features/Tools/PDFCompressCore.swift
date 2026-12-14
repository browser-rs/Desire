import Foundation

/// PDF 压缩的档位与报告（v0.9.23 ⑦-2）：纯参数/算术，进 tests/run.sh。
///
/// 两档诚实口径：
/// - **栅格档**（150 / 96 dpi）：每页渲染成位图 → JPEG → 新 PDF；图像/扫描件显著变小，
///   **文字变图、不可搜索**。
/// - **结构档**（keepText）：逐页复制进新的 PDF（文字/矢量保留、可选中），体积收益有限
///   （源 PDF 已压缩时可能几乎不变甚至略增）。
nonisolated enum PDFCompressCore {
    enum Mode: String, CaseIterable, Sendable {
        case raster
        case structure
    }

    struct Preset: Equatable, Sendable {
        let id: String
        let mode: Mode
        /// 栅格档的渲染 DPI（结构档忽略）。
        let rasterDPI: Double
        /// 栅格档的 JPEG 质量（0…1；结构档忽略）。
        let jpegQuality: Double
        let title: String

        var keepsSearchableText: Bool { mode == .structure }
    }

    static let maxPixelDimension = 8_000

    static var presets: [Preset] {
        [
            Preset(id: "raster150", mode: .raster, rasterDPI: 150, jpegQuality: 0.7,
                   title: String(localized: "Smaller (150 dpi, text becomes image)")),
            Preset(id: "raster96", mode: .raster, rasterDPI: 96, jpegQuality: 0.5,
                   title: String(localized: "Smallest (96 dpi, text becomes image)")),
            Preset(id: "structure", mode: .structure, rasterDPI: 0, jpegQuality: 1,
                   title: String(localized: "Keep text (structure only, limited savings)")),
        ]
    }

    /// 档位别名归一（大小写不敏感；未知 → nil）。
    static func preset(id raw: String?) -> Preset? {
        let key = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key.isEmpty { return presets.first }
        switch key {
        case "raster150", "small", "high", "150", "150dpi":
            return presets.first { $0.id == "raster150" }
        case "raster96", "smallest", "low", "96", "96dpi":
            return presets.first { $0.id == "raster96" }
        case "structure", "keeptext", "keep-text", "text":
            return presets.first { $0.id == "structure" }
        default:
            return presets.first { $0.id == key }
        }
    }

    /// 页面点尺寸 × DPI → 像素尺寸（向上取整，限制最大边避免超大页面炸内存）。
    static func pixelSize(pageWidth: Double, pageHeight: Double, dpi: Double) -> (width: Int, height: Int) {
        let dpi = min(600, max(36, dpi))
        let scale = dpi / 72.0
        var width = max(1, Int((max(0, pageWidth) * scale).rounded(.up)))
        var height = max(1, Int((max(0, pageHeight) * scale).rounded(.up)))
        let largest = max(width, height)
        if largest > maxPixelDimension {
            let factor = Double(maxPixelDimension) / Double(largest)
            width = max(1, Int(Double(width) * factor))
            height = max(1, Int(Double(height) * factor))
        }
        return (width, height)
    }

    struct Report: Equatable, Sendable {
        let presetID: String
        let mode: Mode
        let pages: Int
        let inputBytes: Int
        let outputBytes: Int

        var savedBytes: Int { inputBytes - outputBytes }
        var savedPercent: Double {
            inputBytes > 0 ? Double(savedBytes) / Double(inputBytes) * 100 : 0
        }
        var searchableText: Bool { mode == .structure }

        var dictionary: [String: Any] {
            [
                "preset": presetID,
                "mode": mode.rawValue,
                "pages": pages,
                "inputBytes": inputBytes,
                "outputBytes": outputBytes,
                "savedBytes": savedBytes,
                "savedPercent": (savedPercent * 10).rounded() / 10,
                "searchableText": searchableText,
            ]
        }
    }

    static func report(preset: Preset, pages: Int, inputBytes: Int,
                       outputBytes: Int) -> Report {
        Report(presetID: preset.id, mode: preset.mode, pages: pages,
               inputBytes: inputBytes, outputBytes: outputBytes)
    }
}
