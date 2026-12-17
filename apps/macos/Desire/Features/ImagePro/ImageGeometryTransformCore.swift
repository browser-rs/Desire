import CoreGraphics
import Foundation

/// 图像几何变换/对象保持纯逻辑（v0.9.34 I-03，Foundation-only 进 harness）。
/// 只处理画布坐标平移与归一化点重映射，不触碰 CGImage 像素。
nonisolated enum ImageGeometryTransformCore {
    enum PreservationOutcome: String, Codable, CaseIterable, Equatable, Sendable {
        case preserved
        case remapped
        case declaredBaked = "declared-baked"
        case unsupported
    }

    /// 非破坏 setCrop / 工程保存重开 / 纯平移对象裁切 / 旋转缩放烘焙的声明矩阵。
    static func outcome(operation: String, object: String) -> PreservationOutcome {
        switch (operation, object) {
        case ("setCrop", _), ("projectSaveReload", _), ("exportCrop", _):
            return .preserved
        case ("flattenCrop", "text"), ("flattenCrop", "shape"),
             ("flattenCrop", "vectorMask"), ("flattenCrop", "rasterMask"),
             ("crop", "text"), ("crop", "shape"), ("crop", "vectorMask"),
             ("crop", "rasterMask"):
            return .remapped
        case ("bakeRotatedOrScaled", "text"), ("bakeRotatedOrScaled", "shape"):
            return .declaredBaked
        case ("bakeRotatedOrScaled", "vectorMask"), ("bakeRotatedOrScaled", "rasterMask"):
            return .preserved
        default:
            return .unsupported
        }
    }

    /// 全量保持矩阵（供桥 `state.preservationMatrix` 与 harness 真值表共享）。
    /// 返回 operation → object → outcome；未声明组合为 `unsupported`。
    static let matrixOperations = ["setCrop", "flattenCrop", "bakeRotatedOrScaled",
                                   "projectSaveReload", "exportCrop"]
    static let matrixObjects = ["text", "shape", "vectorMask", "rasterMask", "psdAdjustment"]

    static func matrix() -> [String: [String: String]] {
        var out: [String: [String: String]] = [:]
        for op in matrixOperations {
            var row: [String: String] = [:]
            for obj in matrixObjects {
                row[obj] = outcome(operation: op, object: obj).rawValue
            }
            out[op] = row
        }
        return out
    }

    static func isValidCrop(_ rect: CGRect, canvas: CGSize) -> Bool {
        guard canvas.width >= 1, canvas.height >= 1,
              rect.width >= 1, rect.height >= 1,
              rect.origin.x >= 0, rect.origin.y >= 0,
              rect.maxX <= canvas.width + 0.001, rect.maxY <= canvas.height + 0.001 else {
            return false
        }
        return true
    }

    static func clampedCrop(_ rect: CGRect, canvas: CGSize) -> CGRect? {
        let clamped = rect.intersection(CGRect(origin: .zero, size: canvas)).integral
        guard clamped.width >= 1, clamped.height >= 1,
              clamped.size != canvas else { return nil }
        return clamped
    }

    /// 绝对画布坐标（左上原点）→ 裁切后的坐标。
    static func translate(_ value: Double, by origin: Double) -> Double {
        value - origin
    }

    static func translateRect(_ rect: CGRect, crop: CGRect) -> CGRect {
        CGRect(x: rect.origin.x - crop.origin.x, y: rect.origin.y - crop.origin.y,
               width: rect.width, height: rect.height)
    }

    /// 归一化点（相对旧位图，左上原点）→ 裁切后位图中的归一化点。
    /// 公式：((u * oldW) - cropX) / newW；不 clamp（裁切外的部分由画布边界裁掉，
    /// 保留未出界区域的形状）。
    static func remapNormalized(_ points: [CGPoint], oldSize: CGSize,
                                crop: CGRect, newSize: CGSize) -> [CGPoint] {
        guard oldSize.width > 0, oldSize.height > 0,
              newSize.width > 0, newSize.height > 0 else { return points }
        return points.map { point in
            let absX = point.x * oldSize.width
            let absY = point.y * oldSize.height
            return CGPoint(x: (absX - crop.origin.x) / newSize.width,
                           y: (absY - crop.origin.y) / newSize.height)
        }
    }

    static func remapTextSpec(_ spec: inout ImageTextSpec, crop: CGRect,
                              oldCanvas: CGSize, newSize: CGSize,
                              oldBitmap: CGSize) {
        spec.anchorX = translate(spec.anchorX, by: crop.origin.x)
        spec.anchorY = translate(spec.anchorY, by: crop.origin.y)
        spec.inkBoxX = translate(spec.inkBoxX, by: crop.origin.x)
        spec.inkBoxY = translate(spec.inkBoxY, by: crop.origin.y)
        if var geometry = spec.pathGeometry {
            geometry.x = translate(geometry.x, by: crop.origin.x)
            geometry.y = translate(geometry.y, by: crop.origin.y)
            spec.pathGeometry = geometry
        }
    }

    static func remapShapeSpec(_ spec: inout ImageShapeSpec, crop: CGRect,
                               oldCanvas: CGSize, newSize: CGSize) {
        spec.fromX = translate(spec.fromX, by: crop.origin.x)
        spec.fromY = translate(spec.fromY, by: crop.origin.y)
        spec.toX = translate(spec.toX, by: crop.origin.x)
        spec.toY = translate(spec.toY, by: crop.origin.y)
        if let contours = spec.pathContours {
            spec.pathContours = contours.map { contour in
                let points = contour.map { CGPoint(x: $0.x, y: $0.y) }
                let remapped = remapNormalized(points, oldSize: oldCanvas, crop: crop,
                                               newSize: newSize)
                return remapped.map { ShapeBooleanCore.Point(x: $0.x, y: $0.y) }
            }
        }
    }

    static func remapVectorMask(_ mask: inout VectorMaskCore.Mask, crop: CGRect,
                                oldBitmap: CGSize, newBitmap: CGSize) {
        mask.points = remapNormalized(mask.points, oldSize: oldBitmap,
                                      crop: crop, newSize: newBitmap)
    }

    /// 裁切后蒙版/位图的新尺寸（全画布位图裁成 crop 尺寸）。
    static func croppedSize(_ old: CGSize, crop: CGRect) -> CGSize {
        crop.size
    }

    /// 导出尺寸：先按 crop 后的 source 尺寸，再按 scale 缩放（不接受未裁切 composite）。
    static func scaledExportDimensions(sourceWidth: Int, sourceHeight: Int,
                                       cropWidth: Int, cropHeight: Int,
                                       scale: Double) -> (width: Int, height: Int) {
        let baseW = cropWidth > 0 ? cropWidth : sourceWidth
        let baseH = cropHeight > 0 ? cropHeight : sourceHeight
        guard scale > 0, scale != 1 else { return (max(1, baseW), max(1, baseH)) }
        return (max(1, Int((Double(baseW) * scale).rounded())),
                max(1, Int((Double(baseH) * scale).rounded())))
    }
}
