import CoreGraphics
import Foundation
import Vision

/// 文档/白板/屏幕的四角自动检测（v0.9.5 件 6-1）：只在用户点「自动检测」时跑，
/// 取置信度 × 面积最大的矩形，归一化为 TL/TR/BL/BR（base 像素）。
nonisolated enum PerspectiveDetector {
    static func detect(in image: CGImage) -> [CGPoint]? {
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 8
        request.minimumConfidence = 0.4
        request.minimumSize = 0.15
        request.minimumAspectRatio = 0.1
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        let observations = (request.results ?? []).sorted { lhs, rhs in
            area(lhs) * CGFloat(lhs.confidence) > area(rhs) * CGFloat(rhs.confidence)
        }
        guard let best = observations.first else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        return PerspectiveCore.fromVision(
            normalized: [best.topLeft, best.topRight, best.bottomLeft, best.bottomRight],
            size: size)
    }

    private static func area(_ observation: VNRectangleObservation) -> CGFloat {
        let points = [observation.topLeft, observation.topRight,
                      observation.bottomLeft, observation.bottomRight]
        var sum: CGFloat = 0
        for i in 0..<points.count {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum / 2)
    }
}
