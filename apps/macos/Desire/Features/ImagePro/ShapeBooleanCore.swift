import CoreGraphics
import Foundation

/// 矢量形状布尔（v0.9.23 ⑥-1）：形状规格 → CGPath → union / subtract / intersect /
/// exclude → 烘焙成新的 `path` 形状（多条闭合折线，even-odd 填充）。
///
/// CoreGraphics 的路径布尔（macOS 13+）负责几何；这里放可单测的纯计算：
/// 路径构建、展平折线、包围盒 / 面积、归一化落盘。结果不可再拆回（文档写明）。
nonisolated enum ShapeBooleanCore {
    enum Operation: String, CaseIterable, Codable, Sendable {
        case union, subtract, intersect, exclude

        var localizedTitle: String {
            switch self {
            case .union: return String(localized: "Union")
            case .subtract: return String(localized: "Subtract")
            case .intersect: return String(localized: "Intersect")
            case .exclude: return String(localized: "Exclude")
            }
        }
    }

    struct Point: Codable, Equatable, Sendable {
        var x: Double
        var y: Double
    }

    struct Box: Equatable, Sendable {
        let minX: Double
        let minY: Double
        let maxX: Double
        let maxY: Double

        var width: Double { maxX - minX }
        var height: Double { maxY - minY }
    }

    static func rect(of spec: ImageShapeSpec) -> CGRect {
        CGRect(x: min(spec.fromX, spec.toX), y: min(spec.fromY, spec.toY),
               width: abs(spec.toX - spec.fromX), height: abs(spec.toY - spec.fromY))
    }

    /// 是否可参与布尔：矩形（含圆角）/ 椭圆 / path，且有面积。
    static func isBooleanCandidate(_ spec: ImageShapeSpec) -> Bool {
        switch spec.kind {
        case "path":
            return (spec.pathContours ?? []).contains { $0.count >= 3 }
        case "ellipse":
            let r = rect(of: spec)
            return r.width > 0.5 && r.height > 0.5
        case "rectangle":
            let r = rect(of: spec)
            return r.width > 0.5 && r.height > 0.5
        default:
            return false
        }
    }

    /// 形状规格 → CGPath（矩形/椭圆用画布像素坐标；path 的归一化折线乘画布尺寸）。
    static func path(for spec: ImageShapeSpec, canvasSize: CGSize) -> CGPath {
        switch spec.kind {
        case "path":
            let path = CGMutablePath()
            let width = Double(canvasSize.width)
            let height = Double(canvasSize.height)
            for contour in spec.pathContours ?? [] where contour.count >= 3 {
                let first = CGPoint(x: contour[0].x * width, y: contour[0].y * height)
                path.move(to: first)
                for point in contour.dropFirst() {
                    path.addLine(to: CGPoint(x: point.x * width, y: point.y * height))
                }
                path.closeSubpath()
            }
            return path
        case "ellipse":
            return CGPath(ellipseIn: rect(of: spec), transform: nil)
        default:
            let r = rect(of: spec)
            if spec.cornerRadius > 0 {
                return CGPath(roundedRect: r,
                              cornerWidth: min(spec.cornerRadius, r.width / 2),
                              cornerHeight: min(spec.cornerRadius, r.height / 2),
                              transform: nil)
            }
            return CGPath(rect: r, transform: nil)
        }
    }

    /// 布尔运算（a 在下、b 在上；subtract = a − b）。空结果 / 非候选 → nil。
    static func combine(_ a: ImageShapeSpec, _ b: ImageShapeSpec,
                        operation: Operation, canvasSize: CGSize) -> CGPath? {
        guard isBooleanCandidate(a), isBooleanCandidate(b) else { return nil }
        let pa = path(for: a, canvasSize: canvasSize)
        let pb = path(for: b, canvasSize: canvasSize)
        let result: CGPath
        switch operation {
        case .union: result = pa.union(pb)
        case .subtract: result = pa.subtracting(pb)
        case .intersect: result = pa.intersection(pb)
        case .exclude: result = pa.symmetricDifference(pb)
        }
        return result.isEmpty ? nil : result
    }

    /// 路径展平为闭合折线（曲线按 `curveSteps` 段采样；每个子路径一条）。
    static func polylines(of path: CGPath, curveSteps: Int = 12) -> [[Point]] {
        var contours: [[Point]] = []
        var current: [Point] = []
        var last = CGPoint.zero
        var start = CGPoint.zero
        let steps = max(2, curveSteps)
        path.applyWithBlock { elementPointer in
            let element = elementPointer.pointee
            switch element.type {
            case .moveToPoint:
                if current.count >= 3 { contours.append(current) }
                current = []
                last = element.points[0]
                start = last
                current.append(Point(x: Double(last.x), y: Double(last.y)))
            case .addLineToPoint:
                last = element.points[0]
                current.append(Point(x: Double(last.x), y: Double(last.y)))
            case .addQuadCurveToPoint:
                let control = element.points[0]
                let to = element.points[1]
                let from = last
                for step in 1...steps {
                    let t = Double(step) / Double(steps)
                    let mt = 1 - t
                    current.append(Point(
                        x: mt * mt * Double(from.x) + 2 * mt * t * Double(control.x)
                            + t * t * Double(to.x),
                        y: mt * mt * Double(from.y) + 2 * mt * t * Double(control.y)
                            + t * t * Double(to.y)))
                }
                last = to
            case .addCurveToPoint:
                let c1 = element.points[0]
                let c2 = element.points[1]
                let to = element.points[2]
                let from = last
                for step in 1...steps {
                    let t = Double(step) / Double(steps)
                    let mt = 1 - t
                    current.append(Point(
                        x: mt * mt * mt * Double(from.x) + 3 * mt * mt * t * Double(c1.x)
                            + 3 * mt * t * t * Double(c2.x) + t * t * t * Double(to.x),
                        y: mt * mt * mt * Double(from.y) + 3 * mt * mt * t * Double(c1.y)
                            + 3 * mt * t * t * Double(c2.y) + t * t * t * Double(to.y)))
                }
                last = to
            case .closeSubpath:
                if current.count >= 3 { contours.append(current) }
                current = []
                last = start
            @unknown default:
                break
            }
        }
        if current.count >= 3 { contours.append(current) }
        return contours
    }

    static func boundingBox(of points: [Point]) -> Box? {
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        return Box(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
    }

    /// 折线面积（鞋带公式绝对值；不处理自交/多轮廓奇偶）。
    static func area(of contour: [Point]) -> Double {
        guard contour.count >= 3 else { return 0 }
        var sum = 0.0
        for index in contour.indices {
            let a = contour[index]
            let b = contour[(index + 1) % contour.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }

    /// 布尔结果烘焙成可落盘的 `path` 形状规格（归一化折线 + 包围盒 + 样式继承 a）。
    static func bakedSpec(_ a: ImageShapeSpec, _ b: ImageShapeSpec,
                          operation: Operation, canvasSize: CGSize) -> ImageShapeSpec? {
        guard let combined = combine(a, b, operation: operation, canvasSize: canvasSize) else {
            return nil
        }
        let contours = polylines(of: combined).filter { $0.count >= 3 }
        let points = contours.flatMap { $0 }
        guard !contours.isEmpty, let box = boundingBox(of: points),
              box.width > 0.5, box.height > 0.5 else { return nil }
        let width = max(1, Double(canvasSize.width))
        let height = max(1, Double(canvasSize.height))
        let normalized = contours.map { contour in
            contour.map { point in
                Point(x: min(1, max(0, point.x / width)),
                      y: min(1, max(0, point.y / height)))
            }
        }
        var spec = a
        spec.kind = "path"
        spec.pathContours = normalized
        spec.fromX = box.minX
        spec.fromY = box.minY
        spec.toX = box.maxX
        spec.toY = box.maxY
        spec.cornerRadius = 0
        spec.dashed = false
        if spec.fillHex == nil { spec.fillHex = a.strokeHex }
        return spec
    }
}
