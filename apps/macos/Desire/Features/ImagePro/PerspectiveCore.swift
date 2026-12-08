import CoreGraphics
import Foundation

/// 四角透视校正的纯逻辑（v0.9.5 件 6-1）：把任意顺序的四个角点归一化为
/// 既有 `perspective` 命令要求的 **TL / TR / BL / BR**（base 像素、左上原点），
/// 并拒绝凹四边形、共线、退化与越界。Vision 检测结果也走这里归一化。
nonisolated enum PerspectiveCore {
    enum Issue: String, Equatable {
        case count
        case outOfBounds
        case degenerate
        case concave
    }

    /// 按 y 分上下两组、组内按 x 排序 → TL/TR/BL/BR；输入可为任意顺序。
    static func order(_ points: [CGPoint]) -> [CGPoint]? {
        guard points.count == 4 else { return nil }
        let sorted = points.sorted {
            if abs($0.y - $1.y) > 0.5 { return $0.y < $1.y }
            return $0.x < $1.x
        }
        let top = sorted.prefix(2).sorted { $0.x < $1.x }
        let bottom = sorted.suffix(2).sorted { $0.x < $1.x }
        return [top[0], top[1], bottom[0], bottom[1]]
    }

    /// 顺序必须是 order(...) 的结果；返回 nil = 可应用。
    static func issue(corners: [CGPoint], size: CGSize) -> Issue? {
        guard corners.count == 4, size.width > 0, size.height > 0 else { return .count }
        for point in corners {
            guard point.x >= -0.5, point.y >= -0.5,
                  point.x <= size.width + 0.5, point.y <= size.height + 0.5 else {
                return .outOfBounds
            }
        }
        // 任两角重合 / 边过短 = 退化。
        for i in 0..<4 {
            for j in (i + 1)..<4 {
                if hypot(corners[i].x - corners[j].x, corners[i].y - corners[j].y) < 2 {
                    return .degenerate
                }
            }
        }
        // 以绘制顺序 TL→TR→BR→BL 判凸：所有叉积同号（面积本身也不能太小）。
        let ring = [corners[0], corners[1], corners[3], corners[2]]
        var sign: CGFloat = 0
        for i in 0..<4 {
            let a = ring[i]
            let b = ring[(i + 1) % 4]
            let c = ring[(i + 2) % 4]
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            if abs(cross) < 0.01 { return .degenerate }
            if sign == 0 { sign = cross < 0 ? -1 : 1 }
            if (cross < 0 ? -1 : 1) != sign { return .concave }
        }
        let area = abs(polygonArea(ring))
        return area < 16 ? .degenerate : nil
    }

    /// Vision 归一化坐标（原点左下）→ base 像素（左上原点）。
    static func fromVision(normalized points: [CGPoint], size: CGSize) -> [CGPoint]? {
        guard points.count == 4 else { return nil }
        let pixel = points.map {
            CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height)
        }
        return order(pixel)
    }

    private static func polygonArea(_ ring: [CGPoint]) -> CGFloat {
        var sum: CGFloat = 0
        for i in 0..<ring.count {
            let a = ring[i]
            let b = ring[(i + 1) % ring.count]
            sum += a.x * b.y - b.x * a.y
        }
        return sum / 2
    }
}
