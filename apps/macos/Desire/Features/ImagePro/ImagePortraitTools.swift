import CoreGraphics
import CoreImage
import Foundation
import Vision

/// 人像工具几何（v0.8.86 批 1 件 2）：Vision 关键点 → 三张自动蒙版。
/// Vision 侧只负责给归一化多边形（`ImageAICore.faceGeometries`），本文件负责
/// 栅格化（纯 CG）与蒙版羽化——坐标约定：输入点已换算为**图像像素、左上原点
/// y 向下**，绘制进灰度上下文时统一 `h - y` 翻转（与 `polygonMask` 同惯例）。
nonisolated enum ImagePortraitTools {

    /// 一张脸的关键点（归一化坐标；`box` 为图像坐标左下原点）。
    struct FaceGeometry: Sendable {
        var box: CGRect
        var contour: [CGPoint]
        var leftEye: [CGPoint]
        var rightEye: [CGPoint]
        var outerLips: [CGPoint]
        var innerLips: [CGPoint]
    }

    struct Masks {
        /// 皮肤区 = 脸轮廓 − 眼 − 外唇（去黄/磨皮用）。
        var skin: CGImage
        /// 双眼区域（红眼）。
        var eyes: CGImage
        /// 内唇区域（亮白牙齿）。
        var mouth: CGImage
        var faceCount: Int
    }

    /// 人脸关键点（Vision）：归一化；交给 `masks` 栅格化。没有脸时返回空数组
    /// （调用方给明确错误，不静默改图）。放在本文件而非 ImageAICore——后者进
    /// harness，不应被 Vision 依赖拖累（v0.8.86 发版闸门当场逮到 harness 编不过）。
    static func faceGeometries(_ image: CGImage) async -> [FaceGeometry] {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        guard let observations = request.results else { return [] }
        return observations.compactMap { face in
            guard let landmarks = face.landmarks else { return nil }
            func points(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
                (region?.normalizedPoints ?? []).map { CGPoint(x: $0.x, y: $0.y) }
            }
            return FaceGeometry(
                box: face.boundingBox,
                contour: points(landmarks.faceContour),
                leftEye: points(landmarks.leftEye),
                rightEye: points(landmarks.rightEye),
                outerLips: points(landmarks.outerLips),
                innerLips: points(landmarks.innerLips))
        }
    }

    static func masks(geometries: [FaceGeometry], canvas: CGSize) -> Masks? {
        let w = max(1, Int(canvas.width.rounded()))
        let h = max(1, Int(canvas.height.rounded()))
        guard geometries.isEmpty == false else { return nil }
        func makeContext() -> CGContext? {
            CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)
        }

        func imagePoints(_ points: [CGPoint], box: CGRect) -> [CGPoint] {
            points.map { point in
                let nx = box.minX + point.x * box.width
                let ny = box.minY + point.y * box.height
                return CGPoint(x: nx * canvas.width,
                               y: (1 - ny) * canvas.height)   // Vision 左下 → 图像 y-down
            }
        }

        func fillPolygons(_ ctx: CGContext, _ polygons: [[CGPoint]], gray: CGFloat) {
            ctx.setFillColor(gray: gray, alpha: 1)
            for polygon in polygons where polygon.count >= 3 {
                ctx.beginPath()
                let flipped = polygon.map { CGPoint(x: $0.x, y: CGFloat(h) - $0.y) }
                ctx.move(to: flipped[0])
                for point in flipped.dropFirst() { ctx.addLine(to: point) }
                ctx.closePath()
                ctx.fillPath()
            }
        }

        guard let skinCtx = makeContext(), let eyeCtx = makeContext(),
              let mouthCtx = makeContext() else { return nil }
        for ctx in [skinCtx, eyeCtx, mouthCtx] {
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        for face in geometries {
            let leftEye = imagePoints(face.leftEye, box: face.box)
            let rightEye = imagePoints(face.rightEye, box: face.box)
            let outerLips = imagePoints(face.outerLips, box: face.box)
            let innerLips = imagePoints(face.innerLips, box: face.box)
            // 皮肤区：脸框内切椭圆（faceContour 只是下颌线，闭合多边形不可靠）；
            // Vision box 已是左下原点，与灰度上下文同向，直接填。
            skinCtx.setFillColor(gray: 1, alpha: 1)
            let box = face.box.insetBy(dx: face.box.width * 0.06,
                                       dy: face.box.height * 0.06)
            skinCtx.fillEllipse(in: CGRect(x: box.minX * canvas.width,
                                           y: box.minY * canvas.height,
                                           width: box.width * canvas.width,
                                           height: box.height * canvas.height))
            fillPolygons(skinCtx, [leftEye, rightEye, outerLips], gray: 0)
            fillPolygons(eyeCtx, [leftEye, rightEye], gray: 1)
            fillPolygons(mouthCtx, [innerLips], gray: 1)
        }

        func feathered(_ ctx: CGContext) -> CGImage? {
            guard let sharp = ctx.makeImage() else { return nil }
            guard let blur = CIFilter(name: "CIGaussianBlur") else { return sharp }
            let radius = max(1.5, Double(min(w, h)) * 0.004)
            blur.setValue(CIImage(cgImage: sharp), forKey: kCIInputImageKey)
            blur.setValue(radius, forKey: kCIInputRadiusKey)
            guard let out = blur.outputImage else { return sharp }
            return ImagePipelineRenderer.context.createCGImage(
                out, from: CGRect(x: 0, y: 0, width: w, height: h)) ?? sharp
        }
        guard let skin = feathered(skinCtx), let eyes = feathered(eyeCtx),
              let mouth = feathered(mouthCtx) else { return nil }
        return Masks(skin: skin, eyes: eyes, mouth: mouth,
                     faceCount: geometries.count)
    }

    /// 人像效果（作用在整幅合成图上，调用方再用蒙版裁出只保留效果层）。
    /// - ops: redeye / smooth / teeth / facebalance（肤色均衡：按脸内平均色求增益）
    static func effect(_ op: String, composite: CGImage, masks: Masks,
                       geometries: [FaceGeometry]) -> CGImage? {
        let ci = CIImage(cgImage: composite)
        let format = ImagePixelFormat.of(composite)
        let context = CIContext(options: format.ciContextOptions)
        func render(_ image: CIImage?) -> CGImage? {
            guard let image else { return nil }
            return format.render(image, from: image.extent, using: context)
        }
        switch op {
        case "redeye":
            guard let filter = CIFilter(name: "CIColorControls") else { return nil }
            filter.setValue(ci, forKey: kCIInputImageKey)
            filter.setValue(0.0, forKey: kCIInputSaturationKey)
            filter.setValue(-0.08, forKey: kCIInputBrightnessKey)
            return render(filter.outputImage)
        case "smooth":
            // 半径随脸大小（画布像素）缩放；保边靠蒙版（只磨皮肤区）。
            let faceSide = geometries.map { $0.box.width * CGFloat(composite.width) }.max() ?? 100
            let radius = max(2, min(18, faceSide * 0.012))
            guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
            filter.setValue(ci.clampedToExtent(), forKey: kCIInputImageKey)
            filter.setValue(radius, forKey: kCIInputRadiusKey)
            guard let out = filter.outputImage?.cropped(to: ci.extent) else { return nil }
            return render(out)
        case "teeth":
            guard let filter = CIFilter(name: "CIColorControls") else { return nil }
            filter.setValue(ci, forKey: kCIInputImageKey)
            filter.setValue(0.45, forKey: kCIInputSaturationKey)
            filter.setValue(0.07, forKey: kCIInputBrightnessKey)
            return render(filter.outputImage)
        case "facebalance":
            // 肤色均衡：脸内平均色 → 每通道增益趋灰（限幅防过激）。
            guard let average = averageColor(composite, mask: masks.skin),
                  average.r > 0.01, average.g > 0.01, average.b > 0.01 else {
                return render(ci)
            }
            let gray = (average.r + average.g + average.b) / 3
            let gainR = min(1.25, max(0.8, gray / average.r))
            let gainG = min(1.25, max(0.8, gray / average.g))
            let gainB = min(1.25, max(0.8, gray / average.b))
            guard let filter = CIFilter(name: "CIColorMatrix") else { return nil }
            filter.setValue(ci, forKey: kCIInputImageKey)
            filter.setValue(CIVector(x: gainR, y: 0, z: 0, w: 0), forKey: "inputRVector")
            filter.setValue(CIVector(x: 0, y: gainG, z: 0, w: 0), forKey: "inputGVector")
            filter.setValue(CIVector(x: 0, y: 0, z: gainB, w: 0), forKey: "inputBVector")
            return render(filter.outputImage)
        default:
            return nil
        }
    }

    /// 蒙版内平均色（0…1）。降采样到 ≤256 边长后统计，避免大图逐像素。
    static func averageColor(_ image: CGImage,
                             mask: CGImage) -> (r: Double, g: Double, b: Double)? {
        let side = 256
        let scale = min(1, Double(side) / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        guard let rgbaCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4,
                                      space: ImagePixelFormat.default.cgColorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let maskCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        rgbaCtx.interpolationQuality = .medium
        rgbaCtx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        maskCtx.interpolationQuality = .medium
        maskCtx.draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let pixels = rgbaCtx.data?.assumingMemoryBound(to: UInt8.self),
              let maskBytes = maskCtx.data?.assumingMemoryBound(to: UInt8.self) else {
            return nil
        }
        var count = 0
        var sumR = 0.0, sumG = 0.0, sumB = 0.0
        for index in 0..<(w * h) where maskBytes[index] > 128 {
            let offset = index * 4
            sumR += Double(pixels[offset]) / 255
            sumG += Double(pixels[offset + 1]) / 255
            sumB += Double(pixels[offset + 2]) / 255
            count += 1
        }
        guard count > 0 else { return nil }
        return (sumR / Double(count), sumG / Double(count), sumB / Double(count))
    }
}
