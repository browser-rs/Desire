import CoreGraphics
import Foundation

/// 路径文字（v0.9.4 件 6-2）：把单行文字附着到已有椭圆/圆角矩形形状上。
/// 纯计算（Foundation-only，进 harness）：几何采样、弧长换算、逐字位置/角度。
/// 字体测量与绘制在 ImageEditorRaster（这里只收每字宽度）。
nonisolated struct ImagePathGeometry: Codable, Equatable, Sendable {
    /// ellipse = 椭圆/圆；rectangle = 矩形（cornerRadius > 0 即圆角矩形）。
    var kind: String = "ellipse"
    var x: Double = 0
    var y: Double = 0
    var width: Double = 0
    var height: Double = 0
    var cornerRadius: Double = 0

    var rect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    /// 只接受能作为文字路径的形状；线/箭头返回 nil（调用方回退锚点文字）。
    init?(shape: ImageShapeSpec) {
        let minX = min(shape.fromX, shape.toX)
        let minY = min(shape.fromY, shape.toY)
        let width = abs(shape.toX - shape.fromX)
        let height = abs(shape.toY - shape.fromY)
        guard width >= 8, height >= 8 else { return nil }
        switch shape.kind {
        case "ellipse", "circle":
            kind = "ellipse"
        case "rectangle":
            kind = "rectangle"
        default:
            return nil
        }
        x = minX
        y = minY
        self.width = width
        self.height = height
        cornerRadius = max(0, min(shape.cornerRadius, min(width, height) / 2))
    }

    init(kind: String, x: Double, y: Double, width: Double, height: Double,
         cornerRadius: Double = 0) {
        self.kind = kind
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    var center: CGPoint { CGPoint(x: x + width / 2, y: y + height / 2) }
}

nonisolated struct ImagePathCharacterPlacement: Equatable {
    var character: String
    var x: Double
    var y: Double
    /// 字形基线方向（弧度；0 = 向右，正 = 顺时针，屏幕 y-down 坐标）。
    var angle: Double
}

nonisolated enum ImagePathTextCore {
    struct Sample: Equatable {
        var x: Double
        var y: Double
        var distance: Double
        var angle: Double
    }

    static func samples(for geometry: ImagePathGeometry) -> [Sample] {
        if geometry.kind == "ellipse" {
            return ellipseSamples(geometry)
        }
        return roundedRectSamples(geometry)
    }

    static func perimeter(_ geometry: ImagePathGeometry) -> Double {
        samples(for: geometry).last.map { $0.distance } ?? 0
    }

    /// 单行文字沿路径排布。返回实际放下的字形与是否因路径长度截断。
    /// `widths` 与 `characters` 等长（每个字符的排版宽度，含 tracking）。
    static func layout(characters: [String], widths: [Double],
                       geometry: ImagePathGeometry,
                       startAngleDegrees: Double, clockwise: Bool,
                       offset: Double, radiusPadding: Double)
        -> (placements: [ImagePathCharacterPlacement], truncated: Bool) {
        let samples = samples(for: geometry)
        guard samples.count > 1, characters.count == widths.count, !characters.isEmpty else {
            return ([], false)
        }
        let total = samples.last?.distance ?? 0
        guard total > 1 else { return ([], false) }
        let start = startDistance(samples: samples, angleDegrees: startAngleDegrees) + offset
        let sign = clockwise ? 1.0 : -1.0
        var placements: [ImagePathCharacterPlacement] = []
        var consumed = 0.0
        for (index, character) in characters.enumerated() {
            let width = max(0, widths[index])
            guard consumed + width <= total + 0.001 else {
                return (placements, true)
            }
            let distance = start + sign * (consumed + width / 2)
            let sample = sample(at: distance, samples: samples, total: total)
            let normal = outwardNormal(angle: sample.angle, clockwise: clockwise)
            placements.append(ImagePathCharacterPlacement(
                character: character,
                x: sample.x + normal.x * radiusPadding,
                y: sample.y + normal.y * radiusPadding,
                angle: clockwise ? sample.angle : sample.angle + .pi))
            consumed += width
        }
        return (placements, false)
    }

    // MARK: - 采样

    private static func ellipseSamples(_ geometry: ImagePathGeometry) -> [Sample] {
        let center = geometry.center
        let rx = max(1, geometry.width / 2)
        let ry = max(1, geometry.height / 2)
        let steps = 720
        var result: [Sample] = []
        result.reserveCapacity(steps)
        var distance = 0.0
        var previous = CGPoint(x: center.x + rx, y: center.y)
        for index in 0..<steps {
            let t = 2 * Double.pi * Double(index) / Double(steps)
            let point = CGPoint(x: center.x + rx * cos(t), y: center.y + ry * sin(t))
            if index > 0 {
                distance += hypot(point.x - previous.x, point.y - previous.y)
            }
            let tangent = atan2(ry * cos(t), -rx * sin(t))
            result.append(Sample(x: point.x, y: point.y, distance: distance, angle: tangent))
            previous = point
        }
        let closing = hypot(center.x + rx - previous.x, center.y - previous.y)
        result.append(Sample(x: center.x + rx, y: center.y,
                             distance: distance + closing, angle: 0))
        return result
    }

    private static func roundedRectSamples(_ geometry: ImagePathGeometry) -> [Sample] {
        let rect = geometry.rect
        let radius = max(0, min(geometry.cornerRadius, min(rect.width, rect.height) / 2))
        var points: [(CGPoint, Double)] = []
        func addLine(_ from: CGPoint, _ to: CGPoint) {
            let length = hypot(to.x - from.x, to.y - from.y)
            guard length > 0 else { return }
            let angle = atan2(to.y - from.y, to.x - from.x)
            let steps = max(2, Int(length / 3))
            for step in 0..<steps {
                let t = Double(step) / Double(steps)
                points.append((CGPoint(x: from.x + (to.x - from.x) * t,
                                       y: from.y + (to.y - from.y) * t), angle))
            }
        }
        func addArc(center: CGPoint, radius: Double, from: Double, to: Double) {
            let arcLength = abs(to - from) * radius
            let steps = max(2, Int(arcLength / 3))
            for step in 0..<steps {
                let t = from + (to - from) * Double(step) / Double(steps)
                let angle = t + .pi / 2   // 顺时针圆弧的切线
                points.append((CGPoint(x: center.x + radius * cos(t),
                                       y: center.y + radius * sin(t)), angle))
            }
        }
        let r = radius
        // 顺时针：顶边 → 右上角 → 右边 → 右下角 → 底边 → 左下角 → 左边 → 左上角。
        addLine(CGPoint(x: rect.minX + r, y: rect.minY), CGPoint(x: rect.maxX - r, y: rect.minY))
        if r > 0 {
            addArc(center: CGPoint(x: rect.maxX - r, y: rect.minY + r), radius: r,
                   from: -.pi / 2, to: 0)
        }
        addLine(CGPoint(x: rect.maxX, y: rect.minY + r), CGPoint(x: rect.maxX, y: rect.maxY - r))
        if r > 0 {
            addArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: r,
                   from: 0, to: .pi / 2)
        }
        addLine(CGPoint(x: rect.maxX - r, y: rect.maxY), CGPoint(x: rect.minX + r, y: rect.maxY))
        if r > 0 {
            addArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: r,
                   from: .pi / 2, to: .pi)
        }
        addLine(CGPoint(x: rect.minX, y: rect.maxY - r), CGPoint(x: rect.minX, y: rect.minY + r))
        if r > 0 {
            addArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: r,
                   from: .pi, to: 1.5 * .pi)
        }
        guard let first = points.first else { return [] }
        points.append((first.0, first.1))
        var result: [Sample] = []
        result.reserveCapacity(points.count)
        var distance = 0.0
        var previous = first.0
        for (point, angle) in points {
            distance += hypot(point.x - previous.x, point.y - previous.y)
            result.append(Sample(x: point.x, y: point.y, distance: distance, angle: angle))
            previous = point
        }
        return result
    }

    // MARK: - 弧长查找

    private static func startDistance(samples: [Sample], angleDegrees: Double) -> Double {
        guard let first = samples.first else { return 0 }
        let centerX = samples.reduce(0) { $0 + $1.x } / Double(samples.count)
        let centerY = samples.reduce(0) { $0 + $1.y } / Double(samples.count)
        var target = angleDegrees.truncatingRemainder(dividingBy: 360)
        if target < 0 { target += 360 }
        var best = first.distance
        var bestDelta = Double.greatestFiniteMagnitude
        for sample in samples {
            var angle = atan2(sample.y - centerY, sample.x - centerX) * 180 / .pi
            angle = angle.truncatingRemainder(dividingBy: 360)
            if angle < 0 { angle += 360 }
            var delta = abs(angle - target)
            delta = min(delta, 360 - delta)
            if delta < bestDelta {
                bestDelta = delta
                best = sample.distance
            }
        }
        return best
    }

    private static func sample(at distance: Double, samples: [Sample], total: Double) -> Sample {
        var normalized = distance.truncatingRemainder(dividingBy: total)
        if normalized < 0 { normalized += total }
        var low = 0
        var high = samples.count - 1
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].distance < normalized { low = mid + 1 } else { high = mid }
        }
        if low == 0 {
            if normalized <= 0 { return samples[0] }
            return samples[0]
        }
        let upper = samples[low]
        let lower = samples[max(0, low - 1)]
        let span = upper.distance - lower.distance
        guard span > 0 else { return lower }
        let t = (normalized - lower.distance) / span
        return Sample(x: lower.x + (upper.x - lower.x) * t,
                      y: lower.y + (upper.y - lower.y) * t,
                      distance: normalized,
                      angle: lower.angle + (upper.angle - lower.angle) * t)
    }

    /// 外法线（y-down 屏幕坐标）：顺时针行进时切线顺时针转 90°。
    private static func outwardNormal(angle: Double, clockwise: Bool) -> CGPoint {
        let dx = cos(angle)
        let dy = sin(angle)
        return clockwise ? CGPoint(x: dy, y: -dx) : CGPoint(x: -dy, y: dx)
    }
}
