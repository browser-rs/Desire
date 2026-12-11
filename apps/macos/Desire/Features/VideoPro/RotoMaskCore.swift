import CoreGraphics
import Foundation

/// 手绘贝塞尔 rotoscoping 路径的纯逻辑（v0.9.18 ⑤-1，Foundation-only）。
///
/// 坐标归一化到 clip 画面（0–1，左下原点，与 `ClipMaskCore` 一致）。路径闭合、
/// 最多 32 点；关键帧按时间排序、同点数量线性插值，点数不同按周长重采样后插值。
/// 渲染在 `GradedVideoCompositor`（CGPath 栅格化成灰度蒙版）。
nonisolated enum RotoMaskCore {
    static let maxPoints = 32
    static let minPoints = 3
    static let maxKeyframes = 240

    /// 归一化并钳制一个闭合路径；点太少/非有限/面积为零返回 nil。
    static func sanitizedPath(_ points: [CGPoint]) -> [CGPoint]? {
        guard points.count >= minPoints, points.count <= maxPoints else { return nil }
        var cleaned: [CGPoint] = []
        for point in points {
            guard point.x.isFinite, point.y.isFinite else { return nil }
            let clamped = CGPoint(x: min(1, max(0, point.x)),
                                  y: min(1, max(0, point.y)))
            if let last = cleaned.last,
               abs(last.x - clamped.x) < 0.0001, abs(last.y - clamped.y) < 0.0001 {
                continue
            }
            cleaned.append(clamped)
        }
        if cleaned.count > minPoints, let first = cleaned.first, let last = cleaned.last,
           abs(first.x - last.x) < 0.0001, abs(first.y - last.y) < 0.0001 {
            cleaned.removeLast()
        }
        guard cleaned.count >= minPoints, polygonArea(cleaned) > 0.000001 else {
            return nil
        }
        return cleaned
    }

    /// 关键帧清洗：逐帧校验路径、按时间排序、同一时间保留最后一个、上限 240。
    static func sanitizedKeyframes(_ frames: [ClipMaskCore.PathKeyframe])
        -> [ClipMaskCore.PathKeyframe] {
        var cleaned: [ClipMaskCore.PathKeyframe] = []
        for frame in frames.sorted(by: { $0.time < $1.time }) {
            guard frame.time.isFinite, frame.time >= 0,
                  let points = sanitizedPath(frame.points) else { continue }
            let value = ClipMaskCore.PathKeyframe(time: frame.time, points: points)
            if let last = cleaned.last, abs(last.time - value.time) < 0.0001 {
                cleaned[cleaned.count - 1] = value
            } else {
                cleaned.append(value)
            }
        }
        if cleaned.count > maxKeyframes {
            cleaned = Array(cleaned.suffix(maxKeyframes))
        }
        return cleaned
    }

    /// 某时刻的路径：前后夹取、同点数线性插值、不同点数先按周长重采样。
    static func at(_ frames: [ClipMaskCore.PathKeyframe], time: Double) -> [CGPoint]? {
        let frames = sanitizedKeyframes(frames)
        guard let first = frames.first, let last = frames.last else { return nil }
        if time <= first.time { return first.points }
        if time >= last.time { return last.points }
        for index in 0..<(frames.count - 1) {
            let left = frames[index]
            let right = frames[index + 1]
            guard time >= left.time, time <= right.time else { continue }
            let span = max(1e-6, right.time - left.time)
            let t = min(1, max(0, (time - left.time) / span))
            if left.points.count == right.points.count {
                return zip(left.points, right.points).map { a, b in
                    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                }
            }
            let count = max(left.points.count, right.points.count)
            let a = resample(left.points, count: count)
            let b = resample(right.points, count: count)
            return zip(a, b).map { p, q in
                CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t)
            }
        }
        return last.points
    }

    /// 闭合多边形按周长等距重采样（首点对齐原首点）。
    static func resample(_ points: [CGPoint], count: Int) -> [CGPoint] {
        guard points.count >= 2, count >= 2 else { return points }
        var lengths: [CGFloat] = []
        var total: CGFloat = 0
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            let length = hypot(next.x - points[index].x, next.y - points[index].y)
            lengths.append(length)
            total += length
        }
        guard total > 1e-9 else { return points }
        var out: [CGPoint] = []
        out.reserveCapacity(count)
        for step in 0..<count {
            let target = total * CGFloat(step) / CGFloat(count)
            var walked: CGFloat = 0
            var segment = 0
            while segment < lengths.count - 1, walked + lengths[segment] < target {
                walked += lengths[segment]
                segment += 1
            }
            let segmentLength = max(1e-9, lengths[segment])
            let t = min(1, max(0, (target - walked) / segmentLength))
            let a = points[segment]
            let b = points[(segment + 1) % points.count]
            out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return out
    }

    /// 归一化路径 → 画布坐标 CGPath（闭合）。`smooth` 用二次贝塞尔：
    /// 原顶点作控制点、相邻边中点作端点（首尾也取自闭合环）。
    static func cgPath(points: [CGPoint], smooth: Bool, in rect: CGRect) -> CGPath {
        func pixel(_ point: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + point.x * rect.width,
                    y: rect.minY + point.y * rect.height)
        }
        let path = CGMutablePath()
        guard points.count >= minPoints else { return path }
        let pixels = points.map(pixel)
        if smooth {
            let mid = { (a: CGPoint, b: CGPoint) in
                CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            }
            let start = mid(pixels[pixels.count - 1], pixels[0])
            path.move(to: start)
            for index in pixels.indices {
                let control = pixels[index]
                let end = mid(control, pixels[(index + 1) % pixels.count])
                path.addQuadCurve(to: end, control: control)
            }
            path.closeSubpath()
        } else {
            path.move(to: pixels[0])
            for point in pixels.dropFirst() { path.addLine(to: point) }
            path.closeSubpath()
        }
        return path
    }

    /// 归一化坐标下的多边形面积（鞋带公式，绝对值）。
    static func polygonArea(_ points: [CGPoint]) -> CGFloat {
        guard points.count >= 3 else { return 0 }
        var sum: CGFloat = 0
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            sum += points[index].x * next.y - next.x * points[index].y
        }
        return abs(sum) / 2
    }
}
