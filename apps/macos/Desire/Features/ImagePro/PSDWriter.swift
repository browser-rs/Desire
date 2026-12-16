import CoreGraphics
import Foundation

/// ImagePro 的 PSD 导出 IO（v0.9.11 ⑥-1；v0.9.27 ⑥-1 支持 16 位）：把文档
/// 合成与图层渲染成直通 RGBA（8-bit 或 16-bit 大端），交给 `PSDWriterCore`；
/// 覆盖前留 `.psd.bak`。调整层跳过并计入警告。
@MainActor
enum PSDWriter {
    struct Result {
        var layers: Int
        var skipped: Int
        var downgradedTo8Bit: Bool
        var groups: Int = 0
        var flattenedGroups: Int = 0
        /// 矢量蒙版被拍平成栅格蒙版的数量（PSD 不写 vmsk）。
        var flattenedVectorMasks: Int = 0
        /// 结构化降级摘要（v0.9.32 I-02；由既有计数归一，不含图层名）。
        var notices: [ImageExportIntegrityCore.Notice] = []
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
              let croppedComposite = document.croppedForExport(composite) as CGImage? else {
            throw ExportError.noImage
        }
        var depth = document.pixelFormat.clampedBitDepth >= 16 ? 16 : 8
        var downgraded = false
        var compositeBytes: [UInt8]?
        if depth == 16 {
            if let bytes16 = rgba16Bytes(from: croppedComposite) {
                compositeBytes = bytes16
            } else {
                depth = 8
                downgraded = true
            }
        }
        if compositeBytes == nil {
            guard let bytes8 = rgbaBytes(from: croppedComposite) else {
                throw ExportError.noImage
            }
            compositeBytes = bytes8
        }
        guard let compositeBytes else { throw ExportError.noImage }
        var entries: [PSDWriterCore.Entry] = []
        var skipped = 0
        var groups = 0
        var flattenedGroups = 0
        var flattenedVectorMasks = 0
        var processedGroups = Set<UUID>()
        var flattenedGroupIDs = Set<UUID>()
        let all = document.layers
        var index = 0
        while index < all.count {
            let layer = all[index]
            if let groupID = layer.groupID, let group = document.groups[groupID],
               !processedGroups.contains(groupID), !flattenedGroupIDs.contains(groupID) {
                let memberIndices = all.indices.filter { all[$0].groupID == groupID }
                let contiguous = !memberIndices.isEmpty
                    && memberIndices == Array(memberIndices.first!...memberIndices.last!)
                if contiguous, memberIndices.first == index {
                    entries.append(.groupStart(PSDWriterCore.Group(
                        name: group.name, visible: group.isVisible)))
                    groups += 1
                    for memberIndex in memberIndices {
                        appendEntry(for: all[memberIndex], document: document,
                                    namePrefix: nil, depth: depth,
                                    entries: &entries, skipped: &skipped,
                                    flattenedVectorMasks: &flattenedVectorMasks)
                    }
                    entries.append(.groupEnd)
                    processedGroups.insert(groupID)
                    index = memberIndices.last! + 1
                    continue
                }
                flattenedGroupIDs.insert(groupID)
                flattenedGroups += 1
            }
            let prefix = layer.groupID.flatMap { id in
                flattenedGroupIDs.contains(id) ? document.groups[id]?.name : nil
            }
            appendEntry(for: layer, document: document, namePrefix: prefix,
                        depth: depth, entries: &entries, skipped: &skipped,
                        flattenedVectorMasks: &flattenedVectorMasks)
            index += 1
        }
        let doc = PSDWriterCore.Document(
            width: croppedComposite.width, height: croppedComposite.height,
            compositeRGBA: compositeBytes, entries: entries, depth: depth)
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
        let layerCount = entries.reduce(0) { count, entry in
            if case .layer = entry { return count + 1 }
            return count
        }
        return Result(layers: layerCount,
                      skipped: skipped,
                      downgradedTo8Bit: downgraded,
                      groups: groups, flattenedGroups: flattenedGroups,
                      flattenedVectorMasks: flattenedVectorMasks,
                      notices: ImageExportIntegrityCore.psdNotices(
                        skipped: skipped, downgradedTo8Bit: downgraded,
                        flattenedGroups: flattenedGroups,
                        flattenedVectorMasks: flattenedVectorMasks))
    }

    private static func appendEntry(for layer: ImageEditorLayer,
                                    document: ImageEditorDocument,
                                    namePrefix: String?,
                                    depth: Int,
                                    entries: inout [PSDWriterCore.Entry],
                                    skipped: inout Int,
                                    flattenedVectorMasks: inout Int) {
        if layer.isAdjustment, layer.psdAdjustment == nil {
            skipped += 1
            return
        }
        if let adjustment = layer.psdAdjustment {
            let width = max(1, Int(document.displaySize.width))
            let height = max(1, Int(document.displaySize.height))
            entries.append(.layer(PSDWriterCore.Layer(
                name: prefixed(namePrefix, layer.name),
                width: width, height: height, rgba: [],
                opacity: UInt8((max(0, min(1, layer.opacity)) * 255).rounded()),
                visible: layer.isVisible,
                blendKey: layer.blend.rawValue,
                clipping: layer.isClipped ? 1 : 0,
                mask: nil,
                adjustment: adjustment,
                linkedPath: linkedPath(for: layer))))
            return
        }
        guard let rawImage = document.renderedLayerForPSD(layer),
              let image = document.croppedForExport(rawImage) as CGImage?,
              let bytes = (depth == 16 ? rgba16Bytes(from: image) : rgbaBytes(from: image)) else {
            skipped += 1
            return
        }
        // 非破坏裁剪（v0.9.23 ⑧-2）：图层位图、栅格蒙版、矢量蒙版与调整层
        // 页面尺寸全部按文档 cropRect 裁，PSD 页尺寸 = displaySize。
        var maskBytes: [UInt8]?
        if layer.hasMask, let rawMask = document.psdMask(for: layer),
           let mask = document.croppedForExport(rawMask) as CGImage?,
           let gray = grayBytes(from: mask, width: image.width, height: image.height) {
            maskBytes = layer.maskInverted ? gray.map { 255 - $0 } : gray
        }
        // 矢量蒙版（v0.9.18 ⑥-1）：PSD 不写 vmsk——拍平成灰度蒙版并与既有
        // 栅格蒙版相乘；计数进导出提示，避免"看起来导出成功但边缘不同"。
        // 先按完整画布栅格化再按 cropRect 裁（直接按裁剪尺寸栅格化会压扁几何）。
        if let vector = layer.vectorMask,
           let rawRaster = VectorMaskCore.rasterize(
               vector, width: max(1, Int(document.canvasSize.width)),
               height: max(1, Int(document.canvasSize.height))),
           let raster = document.croppedForExport(rawRaster) as CGImage?,
           let vectorGray = grayBytes(from: raster,
                                      width: image.width, height: image.height) {
            flattenedVectorMasks += 1
            if let existing = maskBytes {
                maskBytes = zip(existing, vectorGray).map {
                    UInt8(Int($0) * Int($1) / 255)
                }
            } else {
                maskBytes = vectorGray
            }
        }
        entries.append(.layer(PSDWriterCore.Layer(
            name: prefixed(namePrefix, layer.name),
            width: image.width,
            height: image.height,
            rgba: bytes,
            opacity: UInt8((max(0, min(1, layer.opacity)) * 255).rounded()),
            visible: layer.isVisible,
            blendKey: layer.blend.rawValue,
            clipping: layer.isClipped ? 1 : 0,
            mask: maskBytes,
            linkedPath: linkedPath(for: layer))))
    }

    /// SoLd 写回默认关（实验；Photoshop 兼容未验）。
    private static func linkedPath(for layer: ImageEditorLayer) -> String? {
        guard AppPrefs.defaults.object(forKey: "imagepro.psdLinkedMetadata") as? Bool == true
        else { return nil }
        return layer.source?.linkedPath
    }

    private static func prefixed(_ group: String?, _ name: String) -> String {
        guard let group, !group.isEmpty else { return name }
        return "\(group)/\(name)"
    }

    /// CGImage → 8-bit 灰度（PSD 蒙版 channel -2）。
    static func grayBytes(from image: CGImage, width: Int, height: Int) -> [UInt8]? {
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let ctx = CGContext(
            data: &pixels, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixels
    }

    /// CGImage → 直通 alpha 的 RGBA。CGContext 输出预乘 alpha；这里反乘，
    /// 让 PSD 图层保持 Photoshop 的 straight alpha。
    /// CGImage → 直通 alpha 的大端 16-bit RGBA（每像素 8 字节）。输入按
    /// premultipliedLast 渲染进 16-bit sRGB 上下文，再按 65535 反预乘。
    static func rgba16Bytes(from image: CGImage) -> [UInt8]? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 8)
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
            | CGBitmapInfo.byteOrder16Big.rawValue)
        guard let ctx = CGContext(
            data: &pixels, width: width, height: height,
            bitsPerComponent: 16, bytesPerRow: width * 8,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: bitmapInfo.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func sample(_ index: Int) -> Int {
            Int(pixels[index]) << 8 | Int(pixels[index + 1])
        }
        func write(_ index: Int, _ value: Int) {
            let clamped = UInt16(min(65535, max(0, value)))
            pixels[index] = UInt8(clamped >> 8)
            pixels[index + 1] = UInt8(clamped & 0xFF)
        }
        for pixel in 0..<(width * height) {
            let base = pixel * 8
            let alpha = sample(base + 6)
            guard alpha > 0, alpha < 65535 else { continue }
            for channel in 0..<3 {
                let offset = base + channel * 2
                write(offset, sample(offset) * 65535 / alpha)
            }
        }
        return pixels
    }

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
