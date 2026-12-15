import AVFoundation
import CoreImage
import CoreVideo
import Foundation

/// 调色合成器（v0.8.89）：工程里**有片段带调色**时才启用（否则走 AVF 内置合成器，
/// 零回归）。每条指令携带本时间段各图层的采样（transform/opacity，与内置路径
/// 同一份 `layerSamples`）和调色参数；合成器逐层"取源帧 → 调色 → 变换/透明 →
/// 叠加"，预览（AVPlayer）与导出（AVAssetExportSession）共用。
///
/// 坐标系：AVF 合成原点在**左上**（y 向下），CI 在左下（y 向上）；每层先翻进
/// AVF 空间套变换、再翻回 CI 空间（`flip` 是对合）。**矩阵语义**（数值实证）：
/// `a.concatenating(b)` 先 a 后 b；`t.translatedBy` 先平移后 t。
/// 最小宿主验证过：导出与 AVPlayer 都能渲染，自定义指令原样到达（spike 2026-11-30）。

/// 图层裁切矩形（源像素、AVF 坐标：左上原点）。
struct GradedCropRect: Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

/// 画布底色（v0.8.90；自定义合成器不读 `AVVideoComposition.backgroundColor`，
/// 留边区域由这里铺）。nil = 黑。
nonisolated struct GradedBackground: Sendable {
    let red: Double
    let green: Double
    let blue: Double
    /// 底色不透明度（v0.9.27 ⑤-1：透明画布 = 0；默认 1 保持旧行为）。
    let alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

/// 一个图层在一段时间内的采样（600/s 刻度）。
struct GradedLayerSample: Sendable {
    let tick: Int
    let transform: CGAffineTransform
    let opacity: Float
    /// 擦除转场的可见区（有效源坐标；nil = 全露）。与静态裁切矩形叠加（先裁后擦）。
    var wipe: GradedCropRect? = nil
}

/// 自定义指令：协议要求之外，带着本段全部图层数据。
final class GradedCompositionInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    struct Layer: Sendable {
        let trackID: CMPersistentTrackID
        let samples: [GradedLayerSample]
        let grade: TimelineCore.ColorGrade?
        let lut: TimelineCore.ColorLUT?
        /// 裁切（nil = 不裁）；采样按裁切后的有效尺寸计算。
        var cropRect: GradedCropRect? = nil
        /// 绿幕抠像立方体（32³ premultiplied RGBA；nil = 不抠）。
        var chromaCube: Data? = nil
        /// 混合模式（normal = source-over）。
        var blend: TimelineCore.BlendMode = .normal
        /// 形状/主体蒙版（v0.9.16 ⑤-1）；nil = 无蒙版。
        var mask: ClipMaskCore.Mask? = nil
        /// 去闪烁（v0.9.24 ⑤-1）：增益序列 + 采样/片段位置参数；nil = 无。
        var deflickerGains: [Double]? = nil
        var deflickerInterval: Double = 0.25
        var deflickerSourceStart: Double = 0
        var deflickerTimelineStart: Double = 0
        var deflickerTimelineDuration: Double = 0
        var deflickerSpeed: Double = 1
        var deflickerFadeIn: Double = 0
        var deflickerFadeOut: Double = 0
    }

    let timeRange: CMTimeRange
    let enablePostProcessing = true
    let containsTweening: Bool
    nonisolated(unsafe) let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    /// 索引 0 在最上层（与 AVF layerInstructions 一致）。
    let layers: [Layer]
    /// 画布底色（nil = 黑）。
    let background: GradedBackground?

    init(timeRange: CMTimeRange, layers: [Layer], background: GradedBackground? = nil) {
        self.timeRange = timeRange
        self.layers = layers
        self.background = background
        self.containsTweening = layers.contains { $0.samples.count > 1 }
        self.requiredSourceTrackIDs = nil
    }

    /// 在 time 处插值出某层的 transform/opacity/擦除区（采样外钳到首尾）。
    static func interpolate(_ samples: [GradedLayerSample], tick: Int)
        -> (transform: CGAffineTransform, opacity: Float, wipe: GradedCropRect?) {
        guard let first = samples.first, let last = samples.last else {
            return (.identity, 1, nil)
        }
        if tick <= first.tick { return (first.transform, first.opacity, first.wipe) }
        if tick >= last.tick { return (last.transform, last.opacity, last.wipe) }
        func lerpRect(_ a: GradedCropRect?, _ b: GradedCropRect?, _ f: Double) -> GradedCropRect? {
            switch (a, b) {
            case let (x?, y?):
                return GradedCropRect(x: x.x + (y.x - x.x) * f, y: x.y + (y.y - x.y) * f,
                                      width: x.width + (y.width - x.width) * f,
                                      height: x.height + (y.height - x.height) * f)
            case (nil, let b?): return f < 0.5 ? nil : b
            case (let a?, nil): return f < 0.5 ? a : nil
            default: return nil
            }
        }
        for index in 1..<samples.count {
            let a = samples[index - 1], b = samples[index]
            if tick >= a.tick, tick <= b.tick {
                let span = max(1, b.tick - a.tick)
                let f = CGFloat(tick - a.tick) / CGFloat(span)
                return (
                    CGAffineTransform(
                        a: a.transform.a + (b.transform.a - a.transform.a) * f,
                        b: a.transform.b + (b.transform.b - a.transform.b) * f,
                        c: a.transform.c + (b.transform.c - a.transform.c) * f,
                        d: a.transform.d + (b.transform.d - a.transform.d) * f,
                        tx: a.transform.tx + (b.transform.tx - a.transform.tx) * f,
                        ty: a.transform.ty + (b.transform.ty - a.transform.ty) * f),
                    a.opacity + (b.opacity - a.opacity) * Float(f),
                    lerpRect(a.wipe, b.wipe, Double(f))
                )
            }
        }
        return (last.transform, last.opacity, last.wipe)
    }
}

final class GradedVideoCompositor: NSObject, AVVideoCompositing {
    /// CIContext 线程安全，全局一个复用（Metal 后端）。
    private static let context = CIContext()

    // 像素格式用 Swift 值（UInt32/数组）而不是 NSNumber：后者的 Sendable 一致性
    // 不可用（Swift 6 里是错误），过桥到 NSDictionary 时自动装箱。
    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA]]
    }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        autoreleasepool {
            guard let instruction = request.videoCompositionInstruction as? GradedCompositionInstruction else {
                request.finish(with: NSError(domain: "me.siwi.Desire.videopro", code: 1,
                                             userInfo: [NSLocalizedDescriptionKey: "Unsupported composition instruction"]))
                return
            }
            let renderSize = request.renderContext.size
            guard renderSize.width > 0, renderSize.height > 0 else {
                request.finish(with: NSError(domain: "me.siwi.Desire.videopro", code: 2,
                                             userInfo: [NSLocalizedDescriptionKey: "Empty render size"]))
                return
            }
            let tick = Int((request.compositionTime.seconds * 600).rounded())
            let fromAVF = CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -renderSize.height)
            let base = instruction.background
            var composed: CIImage? = CIImage(color: CIColor(red: base?.red ?? 0,
                                                            green: base?.green ?? 0,
                                                            blue: base?.blue ?? 0,
                                                            alpha: base?.alpha ?? 1))
                .cropped(to: CGRect(origin: .zero, size: renderSize))
            for layer in instruction.layers.reversed() {
                guard let buffer = request.sourceFrame(byTrackID: layer.trackID) else { continue }
                var image = CIImage(cvPixelBuffer: buffer)
                // 裁切（v0.8.90）：CI 的 y 轴向上，AVF 矩形（左上原点）要翻到 CI 空间；
                // 裁完把原点归零，后面的翻转/变换按"有效尺寸"的独立画面处理。
                if let crop = layer.cropRect, image.extent.width > 0, image.extent.height > 0 {
                    let ciRect = CGRect(x: crop.x,
                                        y: image.extent.height - crop.y - crop.height,
                                        width: crop.width, height: crop.height)
                    image = image.cropped(to: ciRect)
                        .transformed(by: CGAffineTransform(translationX: -ciRect.minX, y: -ciRect.minY))
                }
                if let mask = layer.mask, mask.isActive {
                    image = Self.masked(image, mask: mask,
                                        time: request.compositionTime.seconds,
                                        cacheKey: "track-\(layer.trackID)")
                }
                if let cube = layer.chromaCube {
                    // 色键在调色之前（按原始像素判定），裁切之后（坐标已归零）。
                    let key = CIFilter.colorCube()
                    key.inputImage = image
                    key.cubeDimension = Float(VideoChromaCore.dimension)
                    key.cubeData = cube
                    image = key.outputImage ?? image
                }
                if let grade = layer.grade {
                    image = ColorGrading.apply(grade, lut: layer.lut, to: image)
                }
                // 去闪烁（v0.9.24 ⑤-1）：按片段内时间插值增益，淡入/淡出区间跳过；
                // RGB 同乘保色相/饱和。
                if let gains = layer.deflickerGains, !gains.isEmpty {
                    let now = request.compositionTime.seconds
                    let local = now - layer.deflickerTimelineStart
                    let inFadeIn = layer.deflickerFadeIn > 0 && local < layer.deflickerFadeIn
                    let inFadeOut = layer.deflickerFadeOut > 0
                        && local > layer.deflickerTimelineDuration - layer.deflickerFadeOut
                    if !inFadeIn, !inFadeOut {
                        let sourceTime = layer.deflickerSourceStart + local * layer.deflickerSpeed
                        let gain = DeflickerCore.gain(at: gains,
                                                      sampleInterval: layer.deflickerInterval,
                                                      sourceTime: sourceTime)
                        if abs(gain - 1) > 0.0001 {
                            let matrix = CIFilter.colorMatrix()
                            matrix.inputImage = image
                            matrix.rVector = CIVector(x: gain, y: 0, z: 0, w: 0)
                            matrix.gVector = CIVector(x: 0, y: gain, z: 0, w: 0)
                            matrix.bVector = CIVector(x: 0, y: 0, z: gain, w: 0)
                            matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
                            image = matrix.outputImage ?? image
                        }
                    }
                }
                let state = GradedCompositionInstruction.interpolate(layer.samples, tick: tick)
                if state.opacity <= 0 { continue }
                // 擦除转场（v0.8.90）：只裁不移（遮罩语义，坐标保持在有效画面里）。
                if let wipe = state.wipe, image.extent.width > 0, image.extent.height > 0 {
                    let h = image.extent.height
                    image = image.cropped(to: CGRect(x: wipe.x, y: h - wipe.y - wipe.height,
                                                     width: wipe.width, height: wipe.height))
                }
                let height = image.extent.height
                let toAVF = CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -height)
                image = image.transformed(by: toAVF)
                    .transformed(by: state.transform)
                    .transformed(by: fromAVF)
                if state.opacity < 1 {
                    let matrix = CIFilter.colorMatrix()
                    matrix.inputImage = image
                    matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(state.opacity))
                    image = matrix.outputImage ?? image
                }
                composed = Self.blend(image: image, over: composed!, mode: layer.blend)
            }
            guard let composed, let output = request.renderContext.newPixelBuffer() else {
                request.finish(with: NSError(domain: "me.siwi.Desire.videopro", code: 3,
                                             userInfo: [NSLocalizedDescriptionKey: "No output pixel buffer"]))
                return
            }
            Self.context.render(composed, to: output,
                                bounds: CGRect(origin: .zero, size: renderSize),
                                colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
            request.finish(withComposedVideoFrame: output)
        }
    }

    /// 形状蒙版：白=保留、黑=透明；feather 用高斯模糊，invert 取反。
    nonisolated private static func masked(_ image: CIImage,
                                           mask: ClipMaskCore.Mask,
                                           time: Double,
                                           cacheKey: String) -> CIImage {
        let state = ClipMaskCore.at(mask, time: time)
        guard state.isActive, image.extent.width > 0, image.extent.height > 0 else {
            return image
        }
        let extent = image.extent
        var maskImage: CIImage
        if let points = state.pathKeyframes?.first?.points,
           points.count >= RotoMaskCore.minPoints,
           let roto = rasterizedRotoMask(points: points, smooth: state.smoothPath,
                                         extent: extent) {
            // 手绘路径（v0.9.18 ⑤-1）：白 = 保留；feather/invert 仍在其后生效。
            maskImage = roto
        } else if state.subject,
           let subject = SubjectMaskProvider.mask(for: image, key: cacheKey, time: time) {
            // 主体分割（v0.9.17 ⑤-1）：白 = 前景；feather/invert 仍在其后生效。
            maskImage = subject
        } else {
            let rect = CGRect(
                x: extent.minX + state.rect.minX * extent.width,
                y: extent.minY + state.rect.minY * extent.height,
                width: state.rect.width * extent.width,
                height: state.rect.height * extent.height)
            maskImage = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1))
                .cropped(to: extent)
            let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1))
                .cropped(to: rect)
            maskImage = white.composited(over: maskImage)
        }
        if state.feather > 0.1 {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = maskImage
            blur.radius = Float(state.feather)
            maskImage = blur.outputImage?.cropped(to: extent) ?? maskImage
        }
        if state.invert {
            let invert = CIFilter.colorInvert()
            invert.inputImage = maskImage
            maskImage = invert.outputImage?.cropped(to: extent) ?? maskImage
        }
        let blend = CIFilter.blendWithMask()
        blend.inputImage = image
        blend.backgroundImage = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0))
            .cropped(to: extent)
        blend.maskImage = maskImage
        return blend.outputImage?.cropped(to: extent) ?? image
    }

    /// 手绘路径 → 灰度位图（白=保留）：CGPath 栅格化，交给 CI 做 feather/invert。
    nonisolated private static func rasterizedRotoMask(points: [CGPoint],
                                                       smooth: Bool,
                                                       extent: CGRect) -> CIImage? {
        let width = Int(extent.width.rounded())
        let height = Int(extent.height.rounded())
        guard width > 0, height > 0, width <= 8_192, height <= 8_192 else { return nil }
        guard let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(bounds)
        context.addPath(RotoMaskCore.cgPath(points: points, smooth: smooth, in: bounds))
        context.setFillColor(gray: 1, alpha: 1)
        context.fillPath()
        guard let cgImage = context.makeImage() else { return nil }
        var mask = CIImage(cgImage: cgImage)
        if extent.origin != .zero {
            mask = mask.transformed(by: CGAffineTransform(
                translationX: extent.origin.x, y: extent.origin.y))
        }
        return mask.cropped(to: extent)
    }

    /// 把 `image`（上层）按 `mode` 混到 `background`（已合成内容）上。
    nonisolated private static func blend(image: CIImage, over background: CIImage,
                                          mode: TimelineCore.BlendMode) -> CIImage {
        // 两个输入的滤镜：inputImage = 上层，backgroundImage = 下层。
        // 基类 CIFilter 没有类型化的 inputImage/backgroundImage（只在各具体滤镜协议上），
        // 走 KVC 键（所有混合滤镜都认这两个键；背景键没有公开常量，字面是
        // "inputBackgroundImage"）。
        func twoInput(_ filter: CIFilter) -> CIImage {
            filter.setValue(image, forKey: kCIInputImageKey)
            filter.setValue(background, forKey: "inputBackgroundImage")
            return filter.outputImage ?? image
        }
        switch mode {
        case .normal:
            let over = CIFilter.sourceOverCompositing()
            over.inputImage = image
            over.backgroundImage = background
            return over.outputImage ?? image
        case .multiply: return twoInput(CIFilter.multiplyBlendMode())
        case .screen: return twoInput(CIFilter.screenBlendMode())
        case .overlay: return twoInput(CIFilter.overlayBlendMode())
        case .darken: return twoInput(CIFilter.darkenBlendMode())
        case .lighten: return twoInput(CIFilter.lightenBlendMode())
        case .add:
            let add = CIFilter.additionCompositing()
            add.inputImage = image
            add.backgroundImage = background
            return add.outputImage ?? image
        case .softLight: return twoInput(CIFilter.softLightBlendMode())
        case .hardLight: return twoInput(CIFilter.hardLightBlendMode())
        }
    }
}
