import Foundation

/// 水印核心（v0.8.42 批 2）：文字/图片水印的位置/缩放/透明度/平铺参数。
/// 纯数据 + 校验；渲染在 `ImageWatermarkRenderer`（CoreGraphics）。
nonisolated struct ImageWatermarkParams: Codable, Equatable {
    enum Kind: String, Codable { case text, image }

    var kind: Kind
    var text: String = ""
    /// 图片水印的路径（workspace 或用户目录）
    var imagePath: String = ""
    /// 九宫格位置：0 = 左上，1 = 上中，2 = 右上，3 = 左中，4 = 居中，5 = 右中，6 = 左下，7 = 下中，8 = 右下
    var position: Int = 8
    /// 0…1
    var opacity: Double = 0.6
    /// 文字字号缩放（相对图片短边比例 0.02…0.15）
    var scale: Double = 0.04
    /// 旋转角度（-180…180）
    var rotation: Double = 0
    /// 平铺
    var tile: Bool = false
    /// 平铺间距比例 0.1…0.5
    var tileSpacing: Double = 0.25
    /// 文字颜色（hex RGB）
    var colorHex: String = "#FFFFFF"

    var isNeutral: Bool {
        (kind == .text && text.isEmpty) || (kind == .image && imagePath.isEmpty)
    }

    static func clamped(_ params: ImageWatermarkParams) -> ImageWatermarkParams {
        var p = params
        p.opacity = p.opacity.clamped(0.05, 1)
        p.scale = p.scale.clamped(0.02, 0.15)
        p.rotation = p.rotation.clamped(-180, 180)
        p.tileSpacing = p.tileSpacing.clamped(0.1, 0.5)
        p.position = max(0, min(8, p.position))
        return p
    }
}

nonisolated enum ImageWatermarkValidation {
    static let emptyTextCode = "watermark-empty-text"
    static let missingImageCode = "watermark-image-missing"
    static let unsupportedFormatCode = "watermark-unsupported-format"
    static let invalidParamsCode = "watermark-invalid-params"
    static let renderFailedCode = "watermark-render-failed"

    static func supportsWatermark(format: String) -> Bool {
        let lower = format.lowercased()
        return lower != "psd" && lower != "ora"
    }

    static func code(_ params: ImageWatermarkParams) -> String? {
        guard params.opacity.isFinite, params.scale.isFinite,
              params.rotation.isFinite, params.tileSpacing.isFinite else {
            return invalidParamsCode
        }
        let p = ImageWatermarkParams.clamped(params)
        if p.kind == .text && p.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return emptyTextCode
        }
        if p.kind == .image {
            guard !p.imagePath.isEmpty,
                  FileManager.default.fileExists(atPath: p.imagePath) else {
                return missingImageCode
            }
        }
        return nil
    }

    static func message(for code: String) -> String {
        switch code {
        case emptyTextCode: return String(localized: "Enter the watermark text.")
        case missingImageCode: return String(localized: "Watermark image not found.")
        case unsupportedFormatCode:
            return String(localized: "Watermark is not available for PSD/OpenRaster exports.")
        case invalidParamsCode: return String(localized: "Watermark parameters are invalid.")
        case renderFailedCode: return String(localized: "Could not render the watermark.")
        default: return code
        }
    }

    static func error(_ params: ImageWatermarkParams) -> String? {
        code(params).map { message(for: $0) }
    }
}

