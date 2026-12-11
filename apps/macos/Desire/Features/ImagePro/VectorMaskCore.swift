import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// ImagePro 矢量路径蒙版（v0.9.18 ⑥-1）。
///
/// 坐标为图层位图的归一化坐标（0–1，**左上原点**，与形状层/画布一致），闭合、
/// 非零填充。渲染时先栅格成灰度蒙版（白=显示），再走既有 `maskApplied`
/// （羽化后置、可反转）。路径最多 64 点；非法/零面积/共线路径拒绝。
nonisolated enum VectorMaskCore {
    static let maxPoints = 64
    static let minPoints = 3

    struct Mask: Codable, Equatable, Sendable {
        var points: [CGPoint]
        /// 羽化半径（像素）。
        var feather: Double = 0
        /// 反转（路径外显示）。
        var inverted: Bool = false
    }

    static func sanitized(_ mask: Mask) -> Mask? {
        guard mask.points.count >= minPoints, mask.points.count <= maxPoints else {
            return nil
        }
        var points: [CGPoint] = []
        for point in mask.points {
            guard point.x.isFinite, point.y.isFinite else { return nil }
            let clamped = CGPoint(x: min(1, max(0, point.x)),
                                  y: min(1, max(0, point.y)))
            if let last = points.last,
               abs(last.x - clamped.x) < 0.0001, abs(last.y - clamped.y) < 0.0001 {
                continue
            }
            points.append(clamped)
        }
        if points.count > minPoints, let first = points.first, let last = points.last,
           abs(first.x - last.x) < 0.0001, abs(first.y - last.y) < 0.0001 {
            points.removeLast()
        }
        guard points.count >= minPoints, polygonArea(points) > 1e-6 else { return nil }
        return Mask(points: points,
                    feather: min(200, max(0, mask.feather.isFinite ? mask.feather : 0)),
                    inverted: mask.inverted)
    }

    /// 归一化（左上原点）→ CGPath（目标位图像素，CG 原点在左下，内部翻转 y）。
    static func cgPath(points: [CGPoint], in size: CGSize) -> CGPath {
        let path = CGMutablePath()
        guard points.count >= minPoints, size.width > 0, size.height > 0 else {
            return path
        }
        func pixel(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * size.width, y: (1 - point.y) * size.height)
        }
        path.move(to: pixel(points[0]))
        for point in points.dropFirst() { path.addLine(to: pixel(point)) }
        path.closeSubpath()
        return path
    }

    /// 路径栅格成灰度蒙版（白 = 显示）。feather/inverted 在此生效。
    static func rasterize(_ mask: Mask, width: Int, height: Int) -> CGImage? {
        guard let clean = sanitized(mask), width > 0, height > 0 else { return nil }
        guard let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(bounds)
        context.addPath(cgPath(points: clean.points, in: bounds.size))
        context.setFillColor(gray: 1, alpha: 1)
        context.fillPath()
        guard var image = context.makeImage() else { return nil }
        if clean.feather > 0.1 || clean.inverted {
            var ci = CIImage(cgImage: image)
            if clean.feather > 0.1 {
                let blur = CIFilter.gaussianBlur()
                blur.inputImage = ci.clampedToExtent()
                blur.radius = Float(clean.feather)
                if let output = blur.outputImage {
                    ci = output.cropped(to: CGRect(x: 0, y: 0,
                                                   width: width, height: height))
                }
            }
            if clean.inverted {
                let invert = CIFilter.colorInvert()
                invert.inputImage = ci
                ci = invert.outputImage ?? ci
            }
            let rect = CGRect(x: 0, y: 0, width: width, height: height)
            if let rendered = sharedContext.createCGImage(
                ci, from: rect, format: .L8,
                colorSpace: CGColorSpaceCreateDeviceGray()) {
                image = rendered
            }
        }
        return image
    }

    /// 归一化坐标下的多边形面积（鞋带公式）。
    static func polygonArea(_ points: [CGPoint]) -> CGFloat {
        guard points.count >= 3 else { return 0 }
        var sum: CGFloat = 0
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            sum += points[index].x * next.y - next.x * points[index].y
        }
        return abs(sum) / 2
    }

    private static let sharedContext = CIContext(options: [
        .workingColorSpace: NSNull(),
        .outputColorSpace: NSNull(),
    ])
}
