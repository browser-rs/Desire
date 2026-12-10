import CoreGraphics
import Foundation

/// ImagePro 的 PSD 导出 IO（v0.9.11 ⑥-1）：把文档图层渲染成 8-bit 直通
/// RGBA，交给 `PSDWriterCore`；覆盖前留 `.psd.bak`。调整层跳过并计入警告。
@MainActor
enum PSDWriter {
    struct Result {
        var layers: Int
        var skipped: Int
        var downgradedTo8Bit: Bool
    }

    enum ExportError: LocalizedError {
        case noImage
        case tooLarge
        case writeFailed

        var errorDescription: String? {
            switch self {
            case .noImage: return String(localized: "Could not render the document for PSD export.")
            case .tooLarge: return String(localized: "This document is too large for PSD export (limit 30,000 px per side / 100 MP).")
            case .writeFailed: return String(localized: "Could not write the PSD file.")
            }
        }
    }

    static func export(document: ImageEditorDocument, to url: URL) throws -> Result {
        guard document.canvasSize.width <= CGFloat(PSDWriterCore.maxSide),
              document.canvasSize.height <= CGFloat(PSDWriterCore.maxSide),
              Int(document.canvasSize.width) * Int(document.canvasSize.height) <= PSDWriterCore.maxPixels
        else { throw ExportError.tooLarge }
        guard let composite = document.flattened(over: nil),
              let compositeBytes = rgbaBytes(from: composite) else {
            throw ExportError.noImage
        }
        var layers: [PSDWriterCore.Layer] = []
        var skipped = 0
        for layer in document.layers {
            if layer.isAdjustment {
                skipped += 1
                continue
            }
            guard let image = document.renderedLayerForPSD(layer),
                  let bytes = rgbaBytes(from: image) else {
                skipped += 1
                continue
            }
            let groupPrefix = layer.groupID.flatMap { document.groups[$0]?.name }
            let groupVisible = layer.groupID.flatMap { document.groups[$0]?.isVisible } ?? true
            layers.append(PSDWriterCore.Layer(
                name: prefixed(groupPrefix, layer.name),
                width: image.width,
                height: image.height,
                rgba: bytes,
                opacity: UInt8((max(0, min(1, layer.opacity)) * 255).rounded()),
                visible: layer.isVisible && groupVisible,
                blendKey: layer.blend.rawValue))
        }
        let doc = PSDWriterCore.Document(
            width: composite.width, height: composite.height,
            compositeRGBA: compositeBytes, layers: layers)
        let backup = url.deletingPathExtension().appendingPathExtension("psd.bak")
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            try? fm.removeItem(at: backup)
            try? fm.copyItem(at: url, to: backup)
        }
        do {
            try PSDWriterCore.write(doc, to: url)
        } catch PSDWriterCore.WriteError.tooLarge {
            throw ExportError.tooLarge
        } catch {
            throw ExportError.writeFailed
        }
        return Result(layers: layers.count, skipped: skipped,
                      downgradedTo8Bit: document.pixelFormat.bitDepth > 8)
    }

    private static func prefixed(_ group: String?, _ name: String) -> String {
        guard let group, !group.isEmpty else { return name }
        return "\(group)/\(name)"
    }

    /// CGImage → 直通 alpha 的 RGBA。CGContext 输出预乘 alpha；这里反乘，
    /// 让 PSD 图层保持 Photoshop 的 straight alpha。
    static func rgbaBytes(from image: CGImage) -> [UInt8]? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(
            data: &pixels, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Int(pixels[index + 3])
            guard alpha > 0, alpha < 255 else { continue }
            for channel in 0..<3 {
                pixels[index + channel] = UInt8(min(255, Int(pixels[index + channel]) * 255 / alpha))
            }
        }
        return pixels
    }
}
