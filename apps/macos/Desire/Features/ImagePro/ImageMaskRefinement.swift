import CoreGraphics
import Foundation

/// **选区/蒙版精修核**（v0.8.88 批 1 件 1）：半径（导向滤波，边缘感知）、
/// 平滑、羽化、对比度、移动边缘 → 输出精修后的蒙版与"边缘权重"（净化颜色用）。
///
/// 纯 Foundation + CoreGraphics（进 tests/run.sh）：像素核用 Float 数组，
/// CG 只负责缩放/读写。计算在**预览尺度**（≤ previewMaxSide）做，输出按
/// 目标尺寸放大——全分辨率逐像素精修在 96MP 上代价不可接受，PS 的
/// Select and Mask 同样是预览尺度交互。
nonisolated enum ImageMaskRefinement {

    struct Parameters: Equatable, Sendable {
        /// 导向滤波半径（预览像素，0…40）。
        var radius: Double = 0
        /// 平滑（盒式模糊半径，预览像素，0…10）。
        var smooth: Double = 0
        /// 羽化（盒式模糊半径 ×3 次，预览像素，0…20）。
        var feather: Double = 0
        /// 对比度（-1…1，围绕 0.5 收紧/放松）。
        var contrast: Double = 0
        /// 移动边缘（-1…1，正值扩张）。
        var shift: Double = 0
        /// 净化颜色强度（0…1；只影响输出 weight，不改蒙版）。
        var decontaminate: Double = 0

        var isActive: Bool {
            radius > 0 || smooth > 0 || feather > 0
                || contrast != 0 || shift != 0 || decontaminate > 0
        }
    }

    struct Result {
        /// 精修后蒙版（目标尺寸；白 = 选中）。
        var mask: CGImage?
        /// 边缘权重（目标尺寸；白 = 强净化）。
        var weight: CGImage?
    }

    // MARK: - 入口

    static func refine(mask: CGImage, guide: CGImage?,
                       parameters: Parameters,
                       previewMaxSide: Int = 1536,
                       outputSize: CGSize? = nil) -> Result {
        let sourceW = mask.width, sourceH = mask.height
        guard sourceW > 0, sourceH > 0 else { return Result(mask: nil, weight: nil) }
        let scale = min(1, Double(previewMaxSide) / Double(max(sourceW, sourceH)))
        let pw = max(1, Int((Double(sourceW) * scale).rounded()))
        let ph = max(1, Int((Double(sourceH) * scale).rounded()))

        var values = grayValues(mask, width: pw, height: ph)
        let guideValues = guide.map { luminanceValues($0, width: pw, height: ph) }

        if parameters.radius > 0, let guideValues {
            values = guidedFilter(values, guide: guideValues, width: pw, height: ph,
                                  radius: max(1, Int(parameters.radius.rounded())),
                                  epsilon: 0.01)
        }
        if parameters.smooth > 0 {
            values = boxMean(values, width: pw, height: ph,
                             radius: max(1, Int(parameters.smooth.rounded())))
        }
        if parameters.feather > 0 {
            let radius = max(1, Int(parameters.feather.rounded()))
            for _ in 0..<3 {
                values = boxMean(values, width: pw, height: ph, radius: radius)
            }
        }
        // 移动边缘：硬边界蒙版没有灰阶过渡，单靠 levels 位移不动边界——
        // 先做形态学膨胀/腐蚀（半径随 |shift|），再用 levels 做微调。
        if parameters.shift != 0 {
            let radius = max(1, Int((abs(parameters.shift) * 8).rounded()))
            values = morphology(values, width: pw, height: ph,
                                radius: radius, dilate: parameters.shift > 0)
        }
        if parameters.contrast != 0 || parameters.shift != 0 {
            applyLevels(&values, contrast: parameters.contrast,
                        shift: parameters.shift * 0.1)
        }
        let weights = edgeWeights(values).map { Float(parameters.decontaminate) * $0 }

        let targetW = outputSize.map { Int($0.width) } ?? sourceW
        let targetH = outputSize.map { Int($0.height) } ?? sourceH
        return Result(mask: upscaleGray(values, width: pw, height: ph,
                                        targetWidth: targetW, targetHeight: targetH),
                      weight: upscaleGray(weights, width: pw, height: ph,
                                          targetWidth: targetW, targetHeight: targetH))
    }

    enum Background: String, CaseIterable, Sendable {
        case overlay, black, white, checkerboard, original
    }

    /// 预览合成：黑/白/棋盘背景下只显示蒙版内内容；overlay/original 返回 nil
    /// （画布用红色蒙版叠加 / 原图）。
    static func previewComposite(image: CGImage, mask: CGImage,
                                 background: Background) -> CGImage? {
        switch background {
        case .overlay, .original:
            return nil
        case .black, .white, .checkerboard:
            break
        }
        let w = mask.width, h = mask.height
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        if background == .checkerboard {
            let cell = max(8, min(w, h) / 24)
            var y = 0
            var row = 0
            while y < h {
                var x = 0
                var col = 0
                while x < w {
                    let gray: CGFloat = (row + col) % 2 == 0 ? 0.82 : 0.62
                    ctx.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
                    ctx.fill(CGRect(x: x, y: y, width: cell, height: cell))
                    x += cell
                    col += 1
                }
                y += cell
                row += 1
            }
        } else {
            let gray: CGFloat = background == .black ? 0 : 1
            ctx.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h), mask: mask)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// 灰度图放大到目标尺寸（高插值）；精修结果从预览尺度回到文档尺寸。
    static func upscaled(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    /// 净化颜色：边缘像素向"内部色场"靠拢——内部色场 = 以内部平均色打底、
    /// 只在蒙版内部采样后重度模糊（低分辨率重建），避免把背景色带进来。
    static func decontaminated(image: CGImage, mask: CGImage,
                               weight: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        let sample = 64
        // 1) 内部平均色
        guard let imageCtx = CGContext(data: nil, width: sample, height: sample,
                                       bitsPerComponent: 8, bytesPerRow: sample * 4,
                                       space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let maskCtx = CGContext(data: nil, width: sample, height: sample,
                                      bitsPerComponent: 8, bytesPerRow: sample,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return nil
        }
        imageCtx.interpolationQuality = .high
        imageCtx.draw(image, in: CGRect(x: 0, y: 0, width: sample, height: sample))
        maskCtx.interpolationQuality = .high
        maskCtx.draw(mask, in: CGRect(x: 0, y: 0, width: sample, height: sample))
        guard let imageData = imageCtx.data, let maskData = maskCtx.data else { return nil }
        let ip = imageData.assumingMemoryBound(to: UInt8.self)
        let mp = maskData.assumingMemoryBound(to: UInt8.self)
        var sumR = 0.0, sumG = 0.0, sumB = 0.0, count = 0.0
        for index in 0..<(sample * sample) where mp[index] > 200 {
            let offset = index * 4
            sumR += Double(ip[offset])
            sumG += Double(ip[offset + 1])
            sumB += Double(ip[offset + 2])
            count += 1
        }
        guard count > 0 else { return image }
        let average = (sumR / count / 255, sumG / count / 255, sumB / count / 255)
        // 2) 低分辨率色场：平均色打底 + 内部采样
        guard let tinyCtx = CGContext(data: nil, width: sample, height: sample,
                                      bitsPerComponent: 8, bytesPerRow: sample * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        tinyCtx.setFillColor(red: average.0, green: average.1, blue: average.2, alpha: 1)
        tinyCtx.fill(CGRect(x: 0, y: 0, width: sample, height: sample))
        guard let tinyMask = maskCtx.makeImage() else { return nil }
        tinyCtx.saveGState()
        tinyCtx.clip(to: CGRect(x: 0, y: 0, width: sample, height: sample),
                     mask: tinyMask)
        tinyCtx.interpolationQuality = .high
        tinyCtx.draw(image, in: CGRect(x: 0, y: 0, width: sample, height: sample))
        tinyCtx.restoreGState()
        guard let tiny = tinyCtx.makeImage() else { return nil }
        // 3) 放大色场
        guard let correctionCtx = CGContext(data: nil, width: w, height: h,
                                            bitsPerComponent: 8, bytesPerRow: w * 4,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        correctionCtx.interpolationQuality = .high
        correctionCtx.draw(tiny, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let correction = correctionCtx.makeImage() else { return nil }
        // 4) 原图 + 按权重混入色场（clip(to:mask:) 以灰度权重作 alpha）
        guard let outCtx = CGContext(data: nil, width: w, height: h,
                                     bitsPerComponent: 8, bytesPerRow: w * 4,
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        outCtx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        outCtx.saveGState()
        outCtx.clip(to: CGRect(x: 0, y: 0, width: w, height: h), mask: weight)
        outCtx.draw(correction, in: CGRect(x: 0, y: 0, width: w, height: h))
        outCtx.restoreGState()
        return outCtx.makeImage()
    }

    // MARK: - 纯数学核（harness 覆盖）

    /// 盒式均值（积分图，O(n)）；radius = 0 原样返回。
    static func boxMean(_ src: [Float], width: Int, height: Int,
                        radius: Int) -> [Float] {
        guard radius > 0, width > 0, height > 0, src.count == width * height else {
            return src
        }
        let stride = width + 1
        var integral = [Double](repeating: 0, count: stride * (height + 1))
        for y in 0..<height {
            var rowSum = 0.0
            for x in 0..<width {
                rowSum += Double(src[y * width + x])
                integral[(y + 1) * stride + (x + 1)] =
                    integral[y * stride + (x + 1)] + rowSum
            }
        }
        var out = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let y0 = max(0, y - radius)
            let y1 = min(height - 1, y + radius)
            for x in 0..<width {
                let x0 = max(0, x - radius)
                let x1 = min(width - 1, x + radius)
                let count = Double((y1 - y0 + 1) * (x1 - x0 + 1))
                let sum = integral[(y1 + 1) * stride + (x1 + 1)]
                    - integral[y0 * stride + (x1 + 1)]
                    - integral[(y1 + 1) * stride + x0]
                    + integral[y0 * stride + x0]
                out[y * width + x] = Float(sum / count)
            }
        }
        return out
    }

    /// 导向滤波（He et al.）：guide 的边缘约束 src 的平滑——半径越大越贴合
    /// 图像边缘，同时不把边缘抹掉。
    static func guidedFilter(_ src: [Float], guide: [Float], width: Int, height: Int,
                             radius: Int, epsilon: Float) -> [Float] {
        guard width > 0, height > 0, radius > 0,
              src.count == width * height, guide.count == width * height else {
            return src
        }
        let meanI = boxMean(guide, width: width, height: height, radius: radius)
        let meanP = boxMean(src, width: width, height: height, radius: radius)
        var corrIp = [Float](repeating: 0, count: src.count)
        var corrII = [Float](repeating: 0, count: src.count)
        for index in 0..<src.count {
            corrIp[index] = guide[index] * src[index]
            corrII[index] = guide[index] * guide[index]
        }
        let meanIp = boxMean(corrIp, width: width, height: height, radius: radius)
        let meanII = boxMean(corrII, width: width, height: height, radius: radius)
        var a = [Float](repeating: 0, count: src.count)
        var b = [Float](repeating: 0, count: src.count)
        for index in 0..<src.count {
            let variance = max(0, meanII[index] - meanI[index] * meanI[index])
            let covariance = meanIp[index] - meanI[index] * meanP[index]
            a[index] = covariance / (variance + epsilon)
            b[index] = meanP[index] - a[index] * meanI[index]
        }
        let meanA = boxMean(a, width: width, height: height, radius: radius)
        let meanB = boxMean(b, width: width, height: height, radius: radius)
        var out = [Float](repeating: 0, count: src.count)
        for index in 0..<src.count {
            out[index] = meanA[index] * guide[index] + meanB[index]
        }
        return out
    }

    /// 对比度围绕 0.5 收紧，移动边缘整体偏移（正 = 扩张）。
    static func applyLevels(_ values: inout [Float], contrast: Double, shift: Double) {
        let gain = 1 + max(-0.9, min(1, contrast)) * 2
        let offset = max(-1, min(1, shift)) * 0.5
        for index in values.indices {
            let value = (Float(values[index]) - 0.5) * Float(gain) + 0.5 + Float(offset)
            values[index] = max(0, min(1, value))
        }
    }

    /// 形态学膨胀/腐蚀（最大/最小值滤波，可分离两趟）。
    static func morphology(_ src: [Float], width: Int, height: Int,
                           radius: Int, dilate: Bool) -> [Float] {
        guard radius > 0, width > 0, height > 0,
              src.count == width * height else { return src }
        var temp = [Float](repeating: 0, count: src.count)
        var out = [Float](repeating: 0, count: src.count)
        let pick: (Float, Float) -> Float = dilate ? { max($0, $1) } : { min($0, $1) }
        // 横向
        for y in 0..<height {
            for x in 0..<width {
                var value = src[y * width + x]
                let lo = max(0, x - radius), hi = min(width - 1, x + radius)
                for xx in lo...hi { value = pick(value, src[y * width + xx]) }
                temp[y * width + x] = value
            }
        }
        // 纵向
        for y in 0..<height {
            let lo = max(0, y - radius), hi = min(height - 1, y + radius)
            for x in 0..<width {
                var value = temp[y * width + x]
                for yy in lo...hi { value = pick(value, temp[yy * width + x]) }
                out[y * width + x] = value
            }
        }
        return out
    }

    /// 边缘权重：实心（0/1）为 0，半透明边缘趋近 1。
    static func edgeWeights(_ mask: [Float]) -> [Float] {
        mask.map { max(0, 1 - abs(2 * $0 - 1)) }
    }

    // MARK: - 像素读写（CoreGraphics）

    private static func grayValues(_ image: CGImage, width: Int, height: Int) -> [Float] {
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return [Float](repeating: 0, count: width * height)
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = ctx.data else { return [Float](repeating: 0, count: width * height) }
        let pointer = data.assumingMemoryBound(to: UInt8.self)
        return (0..<(width * height)).map { Float(pointer[$0]) / 255 }
    }

    private static func luminanceValues(_ image: CGImage, width: Int,
                                        height: Int) -> [Float] {
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return [Float](repeating: 0.5, count: width * height)
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = ctx.data else { return [Float](repeating: 0.5, count: width * height) }
        let pointer = data.assumingMemoryBound(to: UInt8.self)
        var out = [Float](repeating: 0, count: width * height)
        for index in 0..<(width * height) {
            let offset = index * 4
            let r = Float(pointer[offset]) / 255
            let g = Float(pointer[offset + 1]) / 255
            let b = Float(pointer[offset + 2]) / 255
            out[index] = 0.299 * r + 0.587 * g + 0.114 * b
        }
        return out
    }

    private static func upscaleGray(_ values: [Float], width: Int, height: Int,
                                    targetWidth: Int, targetHeight: Int) -> CGImage? {
        guard width > 0, height > 0, targetWidth > 0, targetHeight > 0,
              values.count == width * height,
              let previewCtx = CGContext(data: nil, width: width, height: height,
                                         bitsPerComponent: 8, bytesPerRow: width,
                                         space: CGColorSpaceCreateDeviceGray(),
                                         bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let outCtx = CGContext(data: nil, width: targetWidth, height: targetHeight,
                                     bitsPerComponent: 8, bytesPerRow: targetWidth,
                                     space: CGColorSpaceCreateDeviceGray(),
                                     bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return nil
        }
        let previewData = previewCtx.data!.assumingMemoryBound(to: UInt8.self)
        for index in values.indices {
            previewData[index] = UInt8(max(0, min(255, values[index] * 255)))
        }
        guard let preview = previewCtx.makeImage() else { return nil }
        outCtx.interpolationQuality = .high
        outCtx.draw(preview, in: CGRect(x: 0, y: 0,
                                        width: targetWidth, height: targetHeight))
        return outCtx.makeImage()
    }
}
