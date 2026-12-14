import AppKit
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// ImagePro 像素引擎（v0.8.46 重写）：所有绘制/合成/选区/滤镜都在这里，
/// 输入输出一律 **base 像素坐标（左上原点、y 向下）**。纯函数，便于测试。
nonisolated enum ImageEditorRaster {
    /// 专业滤镜的共享 CI 渲染上下文（复用，避免每次滤镜调用创建新 context）。
    static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    // MARK: - 基础画布

    static func transparent(size: CGSize, format: ImagePixelFormat = .default) -> CGImage? {
        let w = max(1, Int(size.width.rounded()))
        let h = max(1, Int(size.height.rounded()))
        guard let ctx = format.makeContext(width: w, height: h)
        else { return nil }
        return ctx.makeImage()
    }

    /// 在副本上绘制（y 向下坐标系；内部自动翻转到 CGContext）。
    static func drawingContext(_ base: CGImage) -> CGContext? {
        let w = base.width, h = base.height
        // 跟随输入的色域与位深（v0.8.85 批 1）：P3/16 位源图的所有落笔
        // 工具经这里，不得降成设备色域 8 位。
        guard let ctx = ImagePixelFormat.of(base).makeContext(width: w, height: h)
        else { return nil }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        return ctx
    }

    static func color(from color: NSColor) -> CGColor {
        let rgb = color.usingColorSpace(.sRGB) ?? NSColor.red
        return CGColor(srgbRed: rgb.redComponent, green: rgb.greenComponent,
                       blue: rgb.blueComponent, alpha: rgb.alphaComponent)
    }

    static func color(from hex: String) -> CGColor? {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6 || text.count == 8,
              let value = UInt64(text, radix: 16) else { return nil }
        if text.count == 6 {
            return CGColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                           green: CGFloat((value >> 8) & 0xFF) / 255,
                           blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        }
        return CGColor(srgbRed: CGFloat((value >> 24) & 0xFF) / 255,
                       green: CGFloat((value >> 16) & 0xFF) / 255,
                       blue: CGFloat((value >> 8) & 0xFF) / 255,
                       alpha: CGFloat(value & 0xFF) / 255)
    }

    static func hexString(from cgColor: CGColor) -> String {
        let ns = NSColor(cgColor: cgColor) ?? .red
        let rgb = ns.usingColorSpace(.sRGB) ?? .red
        let r = Int((rgb.redComponent * 255).rounded())
        let g = Int((rgb.greenComponent * 255).rounded())
        let b = Int((rgb.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    // MARK: - 图层合成

    /// 显示路径的图层位图预缩缓存：key = 位图身份 + 目标边长。位图被编辑
    /// 会产生新的 CGImage（CF身份不同），缓存天然失效，无需 revision。
    /// 预缩缓存（v0.8.86 批 4）：除结果图外还持有**可复用的上下文与比例**——
    /// 笔画的脏矩形可以增量重绘进缓存，避免每笔整层 96MP→4096 重采样
    ///（实测 96MP 挂载编辑器单笔 438ms，其中 ~372ms 是这项）。
    private static var prescaleCache: [UUID: (source: CGImage, maxSide: CGFloat,
                                              image: CGImage, context: CGContext,
                                              ratio: CGFloat)] = [:]
    private static let prescaleLock = NSLock()

    /// 非破坏参数（adjust/filter）的渲染缓存：key = 图层 id + 位图身份 + 参数。
    /// 参数化位图挂在图层上合成时现算——缓存让"参数不变的连续编辑"不重跑
    /// CI 效果（96MP 上一次 applyEffect ~200ms+）。
    private static var effectCache: [UUID: (source: CGImage, adjust: ImageAdjustParams?,
                                            filter: ImageFilterPreset?, image: CGImage)] = [:]
    private static let effectLock = NSLock()
    /// 图层样式结果缓存（v0.9.13 ⑥-1）：同一位图 + 同一 style 不重复跑
    /// CoreImage 的模糊/形态学效果。
    private static var styleCache: [UUID: (source: CGImage, style: ImageLayerStyle,
                                           image: CGImage)] = [:]
    private static let styleLock = NSLock()

    /// 参数化位图（带缓存）。Document 烘焙活动层参数时复用同一份渲染。
    static func effectApplied(_ bitmap: CGImage, id: UUID,
                                      adjust: ImageAdjustParams?,
                                      filter: ImageFilterPreset?) -> CGImage {
        let neutral = (adjust == nil || adjust!.isNeutral)
            && (filter == nil || filter == ImageFilterPreset.none)
        if neutral { return bitmap }
        effectLock.lock()
        if let hit = effectCache[id], hit.source === bitmap,
           hit.adjust == adjust, hit.filter == filter {
            effectLock.unlock()
            return hit.image
        }
        effectLock.unlock()
        let rendered = applyEffect(bitmap, adjust: adjust, filter: filter, mask: nil)
            ?? bitmap
        effectLock.lock()
        effectCache[id] = (bitmap, adjust, filter, rendered)
        effectLock.unlock()
        return rendered
    }

    /// 合成。`maxRenderSide` 非空 = 显示路径：画布先缩到该边长内，各层位图
    /// 也按同一比例预缩（结果按图层 id 缓存）——超大图每笔编辑从
    /// "全分辨率合成+降采样"（6000×4000 实测 ~660ms）降到"小画布合成"
    /// （~90ms）。编辑/导出仍走全分辨率（maxRenderSide 缺省 nil）。
    static func composite(layers: [ImageEditorLayer],
                          bitmaps: [UUID: CGImage],
                          size: CGSize,
                          matching: ((ImageEditorLayer) -> Bool)? = nil,
                          maxRenderSide: CGFloat? = nil,
                          masks: [UUID: CGImage]? = nil,
                          format: ImagePixelFormat? = nil) -> CGImage? {
        // 显示比例：画布最长边钳到 maxRenderSide（仅显示路径）。
        let renderScale: CGFloat
        if let maxRenderSide {
            let side = max(size.width, size.height)
            renderScale = side > maxRenderSide ? maxRenderSide / side : 1
        } else {
            renderScale = 1
        }
        let w = max(1, Int((size.width * renderScale).rounded()))
        let h = max(1, Int((size.height * renderScale).rounded()))
        // 格式：调用方显式给（全分辨率=文档格式；显示路径=8 位同色域），
        // 缺省跟随第一张有像素的图层。
        let pixelFormat = format
            ?? ImagePixelFormat.of(layers.first.flatMap { bitmaps[$0.id] })
        guard var currentContext = pixelFormat.makeContext(width: w, height: h)
        else { return nil }
        let canvasRect = CGRect(x: 0, y: 0, width: w, height: h)
        for layer in layers where layer.isVisible && layer.opacity > 0.001
            && (matching?(layer) ?? true) {
            // 调整图层（v0.8.85 批 2）：无内容像素——参数作用于其下累积结果，
            // 蒙版限定范围，opacity 混回。
            if layer.isAdjustment {
                guard let accumulated = currentContext.makeImage() else { continue }
                var effectiveMask = layer.hasMask ? masks?[layer.id] : nil
                if layer.hasMask, layer.maskInverted, let mask = effectiveMask {
                    effectiveMask = invertedGray(mask) ?? mask
                }
                let rendered = applyEffect(accumulated, adjust: layer.adjust,
                                           filter: layer.filter, mask: nil) ?? accumulated
                let blended = effectiveMask.flatMap {
                    maskedBlend(base: accumulated, effect: rendered, mask: $0)
                } ?? rendered
                guard let next = pixelFormat.makeContext(width: w, height: h) else { continue }
                next.draw(accumulated, in: canvasRect)
                if layer.opacity < 0.999 {
                    next.setAlpha(CGFloat(layer.opacity))
                }
                next.draw(blended, in: canvasRect)
                currentContext = next
                continue
            }
            guard let rawBitmap = bitmaps[layer.id] else { continue }
            let bitmap = preparedBitmap(for: layer, raw: rawBitmap,
                                        renderScale: renderScale,
                                        maxRenderSide: maxRenderSide,
                                        masks: masks, pixelFormat: pixelFormat)
            // 剪贴蒙版（v0.9.6 件 ⑥）：基底 = 同组下一个可见像素层的 alpha。
            // 先在画布空间把两层各自渲染出来，再用 destinationIn 相乘——这样基底
            // 的位移/缩放/旋转与自身的蒙版/样式都计入剪贴形状。
            var clippedImage: CGImage?
            if let base = clippingBase(for: layer, in: layers, bitmaps: bitmaps),
               let baseRaw = bitmaps[base.id] {
                let baseBitmap = preparedBitmap(for: base, raw: baseRaw,
                                                renderScale: renderScale,
                                                maxRenderSide: maxRenderSide,
                                                masks: masks, pixelFormat: pixelFormat)
                if let baseImage = standaloneLayerImage(bitmap: baseBitmap, layer: base,
                                                        width: w, height: h,
                                                        pixelFormat: pixelFormat,
                                                        renderScale: renderScale),
                   let layerImage = standaloneLayerImage(bitmap: bitmap, layer: layer,
                                                         width: w, height: h,
                                                         pixelFormat: pixelFormat,
                                                         renderScale: renderScale),
                   let ctx = pixelFormat.makeContext(width: w, height: h) {
                    ctx.draw(layerImage, in: canvasRect)
                    ctx.setBlendMode(.destinationIn)
                    ctx.draw(baseImage, in: canvasRect)
                    clippedImage = ctx.makeImage()
                }
            }
            // CI-only 混合模式（v0.8.85 批 1 件 7）：把当前累积物化，图层
            // 单独画进临时上下文，再用 CoreImage 合成滤镜混合，最后开新
            // 上下文承接后续图层。失败回落到 CG 绘制（normal 语义）。
            if layer.blend.usesCIBlend,
               let accumulated = currentContext.makeImage(),
               let layerContext = pixelFormat.makeContext(width: w, height: h) {
                if let clippedImage {
                    layerContext.setAlpha(CGFloat(layer.opacity))
                    layerContext.draw(clippedImage, in: canvasRect)
                } else {
                    drawLayer(layerContext, bitmap: bitmap, layer: layer,
                              renderScale: renderScale, canvasHeight: CGFloat(h))
                }
                if let layerImage = layerContext.makeImage(),
                   let filterName = layer.blend.ciFilterName,
                   let filter = CIFilter(name: filterName) {
                    filter.setValue(CIImage(cgImage: layerImage), forKey: kCIInputImageKey)
                    filter.setValue(CIImage(cgImage: accumulated),
                                    forKey: kCIInputBackgroundImageKey)
                    if let output = filter.outputImage,
                       let blended = pixelFormat.render(
                           output, from: canvasRect,
                           using: blendContext(for: pixelFormat)),
                       let next = pixelFormat.makeContext(width: w, height: h) {
                        next.draw(blended, in: canvasRect)
                        currentContext = next
                        continue
                    }
                }
            }
            if let clippedImage {
                currentContext.saveGState()
                currentContext.setAlpha(CGFloat(layer.opacity))
                currentContext.setBlendMode(layer.blend.cgBlendMode)
                currentContext.draw(clippedImage, in: canvasRect)
                currentContext.restoreGState()
            } else {
                drawLayer(currentContext, bitmap: bitmap, layer: layer,
                          renderScale: renderScale, canvasHeight: CGFloat(h))
            }
        }
        return currentContext.makeImage()
    }

    /// 图层内容处理（预缩/填充透明度/调整/滤镜/样式/内置滤镜/蒙版）单点出口。
    /// `composite` 与剪贴蒙版的基底遮罩共用，保证两条路径看到同一份像素。
    private static func preparedBitmap(for layer: ImageEditorLayer, raw: CGImage,
                                       renderScale: CGFloat,
                                       maxRenderSide: CGFloat?,
                                       masks: [UUID: CGImage]?,
                                       pixelFormat: ImagePixelFormat) -> CGImage {
        var bitmap = raw
        if renderScale < 1, let maxRenderSide {
            bitmap = prescaled(bitmap, id: layer.id, maxSide: maxRenderSide)
        }
        // 填充不透明度（v0.8.85 批 2）：作用于内容 alpha、在样式之前。
        if layer.fillOpacity < 0.999,
           let scaled = scaleAlpha(bitmap, fill: layer.fillOpacity) {
            bitmap = scaled
        }
        // 非破坏参数（预缩后应用：显示路径小尺寸 CI 更便宜，视觉等价）。
        if layer.adjust != nil || layer.filter != nil {
            bitmap = effectApplied(bitmap, id: layer.id,
                                   adjust: layer.adjust, filter: layer.filter)
        }
        // 矢量路径蒙版（v0.9.18 ⑥-1）先于栅格蒙版：路径栅格成灰度后再走
        // 同一条 maskApplied（抗锯齿由 CG 绘制给出）。
        if let vector = layer.vectorMask,
           let mask = VectorMaskCore.rasterize(
               vector, width: bitmap.width, height: bitmap.height) {
            bitmap = maskApplied(bitmap, mask: mask, inverted: false) ?? bitmap
        }
        if layer.hasMask, let mask = masks?[layer.id] {
            bitmap = maskApplied(bitmap, mask: mask, inverted: layer.maskInverted) ?? bitmap
        }
        // v0.9.14 ⑥-1：外效果在扩边画布上渲染（内容位置由 drawLayer 还原），
        // 蒙版先应用，避免扩边后蒙版被拉伸。
        if layer.style?.isActive == true {
            bitmap = styled(bitmap, style: layer.style!, id: layer.id) ?? bitmap
        }
        // 专业滤镜栈（v0.9.19 ⑥-1）：数组顺序 = 应用顺序，跳过关掉的层。
        let stack = FilterStackCore.applied(layer.proFilters)
        if !stack.isEmpty {
            var ciImage = CIImage(cgImage: bitmap)
            for filter in stack {
                ciImage = ImageProFilter.apply(ciImage, filter: filter)
            }
            if let rendered = pixelFormat.render(ciImage, from: ciImage.extent,
                                                 using: sharedCIContext) {
                bitmap = rendered
            }
        }
        return bitmap
    }

    /// 剪贴基底：同组、可见、非调整层、位于其下的最近像素层；被剪贴层不能当
    /// 别人的基底（首版不做链式剪贴）。
    static func clippingBase(for layer: ImageEditorLayer,
                             in layers: [ImageEditorLayer],
                             bitmaps: [UUID: CGImage]) -> ImageEditorLayer? {
        guard layer.isClipped,
              let index = layers.firstIndex(where: { $0.id == layer.id }) else { return nil }
        var cursor = index - 1
        while cursor >= 0 {
            let candidate = layers[cursor]
            if candidate.groupID == layer.groupID,
               candidate.isVisible,
               !candidate.isAdjustment,
               !candidate.isClipped,
               bitmaps[candidate.id] != nil {
                return candidate
            }
            cursor -= 1
        }
        return nil
    }

    /// 把一层按自身几何（不透明度=1、普通混合）画进独立透明画布——剪贴蒙版的
    /// 基底/内容都走这里，再在画布空间做 `destinationIn`。
    private static func standaloneLayerImage(bitmap: CGImage,
                                             layer: ImageEditorLayer,
                                             width: Int, height: Int,
                                             pixelFormat: ImagePixelFormat,
                                             renderScale: CGFloat) -> CGImage? {
        guard let ctx = pixelFormat.makeContext(width: width, height: height) else { return nil }
        var copy = layer
        copy.opacity = 1
        copy.blend = .normal
        drawLayer(ctx, bitmap: bitmap, layer: copy,
                  renderScale: renderScale, canvasHeight: CGFloat(height))
        return ctx.makeImage()
    }

    /// 图层绘制（偏移/旋转/缩放/斜切 + 不透明度 + CG 混合）单点出口。
    private static func drawLayer(_ ctx: CGContext, bitmap: CGImage,
                                  layer: ImageEditorLayer,
                                  renderScale: CGFloat, canvasHeight: CGFloat) {
        ctx.saveGState()
        ctx.setAlpha(CGFloat(layer.opacity))
        ctx.setBlendMode(layer.blend.cgBlendMode)
        let bw = CGFloat(bitmap.width), bh = CGFloat(bitmap.height)
        // 样式扩边：图像比内容大 2×pad；用内容尺寸定位，再把整张
        // （含外效果）居中绘制，内容不会因扩边而移动。
        let stylePad = layer.style?.isActive == true
            ? LayerEffectCore.padding(layer.style!).rounded(.up) : 0
        let cw = max(1, bw - stylePad * 2), ch = max(1, bh - stylePad * 2)
        let offset = CGSize(width: (layer.offset.width * renderScale).rounded(),
                            height: (layer.offset.height * renderScale).rounded())
        let center = CGPoint(x: offset.width + cw / 2,
                             y: canvasHeight - offset.height - ch / 2)
        ctx.translateBy(x: center.x, y: center.y)
        if layer.rotation != 0 {
            // 文档顺时针 → CG 的 y-up 逆时针
            ctx.rotate(by: CGFloat(-layer.rotation * .pi / 180))
        }
        if layer.scale != 1 {
            ctx.scaleBy(x: CGFloat(layer.scale), y: CGFloat(layer.scale))
        }
        // 斜切（v0.8.54 批 2 变换增强）：X 斜切 = 水平倾斜，Y 斜切 = 垂直。
        if layer.skewX != 0 || layer.skewY != 0 {
            let skewX = CGFloat(tan(layer.skewX * .pi / 180))
            let skewY = CGFloat(tan(layer.skewY * .pi / 180))
            ctx.concatenate(CGAffineTransform(a: 1, b: skewY, c: skewX, d: 1, tx: 0, ty: 0))
        }
        ctx.draw(bitmap, in: CGRect(x: -bw / 2, y: -bh / 2, width: bw, height: bh))
        ctx.restoreGState()
    }

    /// 图层蒙版应用（v0.8.54 批 2）：把灰度蒙版乘入图层位图的 alpha 通道。
    /// 白 = 保留、黑 = 隐藏；inverted 反转（蒙版反转快捷键）。
    static func maskApplied(_ bitmap: CGImage, mask: CGImage, inverted: Bool) -> CGImage? {
        let w = bitmap.width, h = bitmap.height
        guard let ctx = ImagePixelFormat.of(bitmap).makeContext(width: w, height: h)
        else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(bitmap, in: CGRect(x: 0, y: 0, width: w, height: h))
        // 灰度蒙版必须先转成 alpha 蒙版：直接把灰度图 destinationIn 用的是
        // 源 alpha（恒 1），蒙版等于没生效（v0.8.88 精修 E2E 抓到的存量 bug）。
        let effective = inverted ? (invertedGray(mask) ?? mask) : mask
        guard let alpha = alphaMask(from: effective, preFlip: false) else {
            return ctx.makeImage()
        }
        ctx.setBlendMode(.destinationIn)
        ctx.draw(alpha, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// 内容 alpha 缩放（填充不透明度）：样式之前调用。
    static func scaleAlpha(_ image: CGImage, fill: Double) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = ImagePixelFormat.of(image).makeContext(width: w, height: h)
        else { return nil }
        ctx.setAlpha(CGFloat(min(1, max(0, fill))))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// 灰度蒙版反相（白↔黑）：白填充 + difference 混合。
    static func invertedGray(_ mask: CGImage) -> CGImage? {
        let w = mask.width, h = mask.height
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setBlendMode(.difference)
        ctx.draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// 图层位图预缩（显示路径专用）：最长边钳到 maxSide。结果按图层 id 缓存
    /// （锁保护——displayComposite 与缩放/平移事件可能在不同线程碰它）。
    private static func prescaled(_ image: CGImage, id: UUID, maxSide: CGFloat) -> CGImage {
        prescaleLock.lock()
        defer { prescaleLock.unlock() }
        if let hit = prescaleCache[id], hit.source === image, hit.maxSide == maxSide {
            return hit.image
        }
        let side = max(image.width, image.height)
        let ratio = maxSide / CGFloat(side)
        let newW = max(1, Int((CGFloat(image.width) * ratio).rounded()))
        let newH = max(1, Int((CGFloat(image.height) * ratio).rounded()))
        guard CGFloat(side) > maxSide else {
            // 未超限：不缓存上下文（增量更新自然 no-op，命中即原图）。
            prescaleCache[id] = (source: image, maxSide: maxSide, image: image,
                                 context: CGContext(data: nil, width: 1, height: 1,
                                                    bitsPerComponent: 8, bytesPerRow: 0,
                                                    space: displaySpace(image),
                                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!,
                                 ratio: 1)
            return image
        }
        // CG 高质量插值（96MP→4096 实测 ~90ms）而非 Lanczos/CI（~200ms+ 且
        // 产物是 CI 延迟渲染位图，下游 clip/draw 会触发 CI 管线）。显示预览
        // 的清晰度差异在这个比例下不可辨；导出走全分辨率不经此处。
        // 显示缓存：保色域（P3 在显示路径不能被裁）、8 位（内存/速度取舍；
        // 显示深度肉眼不可辨，编辑与导出仍走文档格式）。
        let displayFormat = ImagePixelFormat(space: ImagePixelFormat.of(image).space,
                                             bitDepth: 8)
        let sctx = displayFormat.makeContext(width: newW, height: newH)
        guard let sctx else {
            prescaleCache[id] = (source: image, maxSide: maxSide, image: image,
                                 context: CGContext(data: nil, width: 1, height: 1,
                                                    bitsPerComponent: 8, bytesPerRow: 0,
                                                    space: displaySpace(image),
                                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!,
                                 ratio: 1)
            return image
        }
        sctx.interpolationQuality = .high
        sctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(newW), height: CGFloat(newH)))
        let small = sctx.makeImage() ?? image
        prescaleCache[id] = (source: image, maxSide: maxSide, image: small,
                             context: sctx, ratio: CGFloat(newW) / CGFloat(image.width))
        return small
    }

    private static func displaySpace(_ image: CGImage) -> CGColorSpace {
        ImagePixelFormat(space: ImagePixelFormat.of(image).space, bitDepth: 8).cgColorSpace
    }

    /// 增量更新预缩缓存（v0.8.86 批 4）：只把脏矩形重绘进缓存上下文并刷新
    /// 缓存里的源引用——下一帧 `prescaled` 命中（source === 新位图），不再整层
    /// 重采样。尺寸变化或缓存不存在时不做（交给完整路径重建）。
    /// 后台预缩（v0.8.88 批 4 件 3）：大图打开后先把当前层缩到显示尺寸，
    /// 第一笔只需按脏矩形增量更新（否则首笔要整层重采样 ~273ms）。
    static func prewarmPrescale(_ image: CGImage, id: UUID, maxSide: CGFloat) {
        _ = prescaled(image, id: id, maxSide: maxSide)
    }

    static func notePrescaleDirty(id: UUID, source: CGImage, dirtyRect: CGRect) {
        prescaleLock.lock()
        defer { prescaleLock.unlock() }
        guard var hit = prescaleCache[id],
              hit.source.width == source.width,
              hit.source.height == source.height else { return }
        let w = hit.context.width, h = hit.context.height
        let scaled = CGRect(x: dirtyRect.minX * hit.ratio,
                            y: dirtyRect.minY * hit.ratio,
                            width: dirtyRect.width * hit.ratio,
                            height: dirtyRect.height * hit.ratio)
            .integral.insetBy(dx: -1, dy: -1)
        let visible = scaled.intersection(CGRect(x: 0, y: 0, width: CGFloat(w),
                                                 height: CGFloat(h)))
        guard visible.width >= 1, visible.height >= 1 else { return }
        // 源裁剪（左上原点）→ 目标矩形（CG 左下原点，按比例 + y 翻转）
        let sourceRect = CGRect(x: visible.minX / hit.ratio,
                                y: visible.minY / hit.ratio,
                                width: visible.width / hit.ratio,
                                height: visible.height / hit.ratio)
            .integral.intersection(CGRect(x: 0, y: 0, width: CGFloat(source.width),
                                          height: CGFloat(source.height)))
        guard sourceRect.width >= 1, sourceRect.height >= 1,
              let crop = source.cropping(to: sourceRect) else { return }
        let target = CGRect(x: visible.minX,
                            y: CGFloat(h) - visible.maxY,
                            width: visible.width, height: visible.height)
        hit.context.interpolationQuality = .high
        hit.context.draw(crop, in: target)
        if let small = hit.context.makeImage() {
            hit.image = small
        }
        hit.source = source
        prescaleCache[id] = hit
    }

    static func flattened(_ base: CGImage, over backdrop: CGColor?) -> CGImage? {
        let w = base.width, h = base.height
        guard let ctx = ImagePixelFormat.of(base).makeContext(width: w, height: h)
        else { return nil }
        if let backdrop {
            ctx.setFillColor(backdrop)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    // MARK: - 画笔 / 橡皮

    /// 软边圆形画笔（沿折线等距落章）。`hardness` 0…1（1 = 硬边）。
    static func stroke(_ base: CGImage,
                       points: [CGPoint],
                       size: CGFloat,
                       color: CGColor,
                       opacity: CGFloat,
                       hardness: CGFloat,
                       erase: Bool,
                       clipMask: CGImage? = nil,
                       clipRect: CGRect? = nil,
                       contentOffset: CGSize = .zero,
                       spacing: CGFloat = 0.25,
                       flow: CGFloat = 1,
                       roundness: CGFloat = 1,
                       angle: CGFloat = 0,
                       pressures: [CGFloat]? = nil) -> CGImage? {
        guard let ctx = drawingContext(base) else { return nil }
        // 图层偏移：调用方传的是文档像素，落到位图上要减去偏移。
        if contentOffset != .zero {
            ctx.translateBy(x: -contentOffset.width, y: -contentOffset.height)
        }
        let baseRadius = max(0.5, size / 2)
        // 落章：间距 × 直径（v0.8.85 批 3）；压感按点插值半径。
        let stampPoints = Self.stampsAlongPath(points, baseRadius: baseRadius,
                                               spacingFactor: spacing,
                                               pressures: pressures)
        // 矩形选区直 clip（零蒙版成本）；其它选区形状走 maskedBlend 路径。
        // 调用方约定：clipRectNonZero != nil 时 clipMask 必为 nil。
        if let clipRect = clipRect {
            ctx.clip(to: clipRect)
        }
        if erase { ctx.setBlendMode(.destinationOut) }
        let ns = NSColor(cgColor: color) ?? .black
        let rgb = ns.usingColorSpace(.sRGB) ?? .black
        let solid = CGColor(srgbRed: rgb.redComponent, green: rgb.greenComponent,
                            blue: rgb.blueComponent, alpha: 1)
        let clear = CGColor(srgbRed: rgb.redComponent, green: rgb.greenComponent,
                            blue: rgb.blueComponent, alpha: 0)
        let soft = min(1, max(0, hardness))
        let stampAlpha = opacity * max(0.02, min(1, flow))
        let elliptical = roundness < 0.999 || angle != 0
        for (p, radius) in stampPoints {
            if elliptical {
                ctx.saveGState()
                ctx.translateBy(x: p.x, y: p.y)
                ctx.rotate(by: angle * .pi / 180)
                ctx.scaleBy(x: 1, y: max(0.05, roundness))
                ctx.translateBy(x: -p.x, y: -p.y)
            }
            drawStamp(ctx, center: p, radius: radius,
                      inner: solid, outer: clear, hardness: soft,
                      alpha: stampAlpha)
            if elliptical { ctx.restoreGState() }
        }
        ctx.setBlendMode(.normal)
        guard let drawn = ctx.makeImage() else { return nil }
        // 选区约束（PS 行为）：只在选区内生效。用 CIBlendWithMask 混回，
        // 与"调节/滤镜"同一条已验证路径（CGContext.clip 的蒙版方向在
        // 翻转上下文里反复踩坑）。
        if let clipMask {
            return maskedBlend(base: base, effect: drawn, mask: clipMask) ?? drawn
        }
        return drawn
    }

    /// 用灰度蒙版把 effect 混回 base（白 = 用 effect）。
    /// 自己按像素混（空间和方向都不依赖框架约定）——CIBlendWithMask 在
    /// 灰度蒙版 + 翻转上下文这一组合上实测有位移/半区问题。
    static func maskedBlend(base: CGImage, effect: CGImage, mask: CGImage) -> CGImage? {
        let w = base.width, h = base.height
        guard w > 0, h > 0,
              effect.width == w, effect.height == h,
              mask.width == w, mask.height == h else { return nil }
        // CGContext 原生混合（旧实现：384MB×3 字节数组 + 逐像素 Double 循环，
        // Debug 构建实测 ~1.5s；现：三次 drawImage + luminance→alpha 蒙版，
        // 96MP ~120ms，且 -O0/-O 差距小）。方向核对（灰度蒙版 + 翻转上下文
        // 组合曾踩位移坑）：clip(to:mask:) 的 mask 走当前 CTM，本函数不翻转
        // CTM、base 与 mask 同为 top-down 位图 → 直接用，选区落点像素级验证过。
        guard let ctx = ImagePixelFormat.of(base).makeContext(width: w, height: h)
        else { return nil }
        // 1) 底图
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        // 2) 灰度蒙版 → alpha 蒙版（白 = 显示 effect）。CIMaskToAlpha 语义 =
        //    luminance → alpha；显式预翻转不需要（context 未翻转，与蒙版同向）。
        guard let alphaMask = alphaMask(from: mask, preFlip: false) else { return nil }
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)),
                 mask: alphaMask)
        ctx.draw(effect, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        ctx.restoreGState()
        return ctx.makeImage()
    }

    private static func rgbaBytes(_ image: CGImage) -> [UInt8]? {
        // 裸 buffer 读取核（蒙版/选择逻辑）：固定 8 位 sRGB——结果只用于
        // 几何/灰度判断，不回流成文档像素。
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: ImagePixelFormat.default.cgColorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        guard let data = ctx.data else { return nil }
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self),
                                         count: w * h * 4))
    }

    private static func grayBytes(_ image: CGImage) -> [UInt8]? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        guard let data = ctx.data else { return nil }
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self),
                                         count: w * h))
    }

    private static func stampPoints(_ points: [CGPoint], spacing: CGFloat) -> [CGPoint] {
        guard let first = points.first else { return [] }
        var out: [CGPoint] = [first]
        var last = first
        for p in points.dropFirst() {
            let dx = p.x - last.x, dy = p.y - last.y
            let dist = (dx * dx + dy * dy).squareRoot()
            guard dist > 0 else { continue }
            var t = spacing
            while t <= dist {
                out.append(CGPoint(x: last.x + dx * (t / dist),
                                   y: last.y + dy * (t / dist)))
                t += spacing
            }
            last = p
        }
        if points.count > 1, out.last != points.last { out.append(points[points.count - 1]) }
        return out
    }

    /// 沿折线按 "间距 × 直径" 落章，逐点插值半径（压感：大小随压力）。
    /// 返回值 = (中心, 半径) 序列。
    private static func stampsAlongPath(_ points: [CGPoint], baseRadius: CGFloat,
                                        spacingFactor: CGFloat,
                                        pressures: [CGFloat]?) -> [(CGPoint, CGFloat)] {
        func pressure(_ index: Int) -> CGFloat {
            guard let pressures, pressures.indices.contains(index) else { return 1 }
            return min(1, max(0.05, pressures[index]))
        }
        func radius(_ index: Int) -> CGFloat {
            max(0.5, baseRadius * pressure(index))
        }
        guard points.count > 1 else {
            return [(points.first ?? .zero, radius(0))]
        }
        let factor = max(0.02, min(2, spacingFactor))
        var stamps: [(CGPoint, CGFloat)] = []
        for index in 1..<points.count {
            let a = points[index - 1], b = points[index]
            let ra = radius(index - 1), rb = radius(index)
            let segLen = hypot(b.x - a.x, b.y - a.y)
            let step = max(0.6, ((ra + rb) / 2) * 2 * factor)
            if segLen <= 0.000_1 {
                stamps.append((a, ra))
                continue
            }
            var travelled: CGFloat = 0
            while travelled <= segLen {
                let frac = travelled / segLen
                stamps.append((CGPoint(x: a.x + (b.x - a.x) * frac,
                                       y: a.y + (b.y - a.y) * frac),
                               ra + (rb - ra) * frac))
                travelled += step
            }
        }
        if stamps.isEmpty { stamps.append((points[0], radius(0))) }
        return stamps
    }

    private static func drawStamp(_ ctx: CGContext, center: CGPoint, radius: CGFloat,
                                  inner: CGColor, outer: CGColor, hardness: CGFloat,
                                  alpha: CGFloat) {
        let space = ctx.colorSpace
        guard let gradient = CGGradient(colorsSpace: space,
                                        colors: [inner, inner, outer] as CFArray,
                                        locations: [0, hardness, 1]) else { return }
        ctx.saveGState()
        // 每章透明度通过图层 alpha 叠加；用 shadow 不行——直接乘到渐变颜色上
        ctx.setAlpha(alpha)
        ctx.drawRadialGradient(gradient,
                               startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius,
                               options: [])
        ctx.restoreGState()
    }

    /// 平移整张位图（从原图重画，不累积裁切——move 来回拖动不会丢内容）。
    static func translated(_ image: CGImage, dx: CGFloat, dy: CGFloat) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = ImagePixelFormat.of(image).makeContext(width: w, height: h)
        else { return nil }
        ctx.draw(image, in: CGRect(x: dx, y: -dy, width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage()
    }

    /// 蒙版按图层偏移平移（文档空间蒙版 → 位图空间）。
    static func shiftedMask(_ mask: CGImage, dx: CGFloat, dy: CGFloat) -> CGImage? {
        let w = mask.width, h = mask.height
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        // 蒙版是 y-up device 空间：y-down 的 dy 对应 -dy
        ctx.draw(mask, in: CGRect(x: dx, y: -dy, width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage()
    }

    /// 灰度蒙版 → alpha 蒙版（CGContext.clip(to:mask:) 需要 alpha 语义）。
    /// alpha 蒙版转换缓存：`CGContextClipToMask` 每次都要把整幅蒙版走
    /// A8→RGBA 转换（96MP ~350ms，sample 实测 maskedBlend 的大头），而一次
    /// 笔画序列里蒙版对象不变。key = 灰度蒙版 CGImage 身份 + preFlip。
    private static var alphaMaskCache: [(mask: CGImage, preFlip: Bool, alpha: CGImage)] = []
    private static let alphaMaskCacheLock = NSLock()
    /// CI 混合专用上下文（v0.8.85 批 1 件 7）：工作/输出色域 = 文档编码色域。
    /// CI 默认在线性光里做算术——subtract/linearBurn 等会得到与专业编辑器
    /// （编码值语义）不同的结果（实测 0.75−0.25 得 182 而非 128）。
    private static var blendContexts: [String: CIContext] = [:]
    private static let blendContextLock = NSLock()

    static func blendContext(for format: ImagePixelFormat) -> CIContext {
        blendContextLock.lock()
        defer { blendContextLock.unlock() }
        let key = format.space.rawValue
        if let hit = blendContexts[key] { return hit }
        let context = CIContext(options: [
            .workingColorSpace: format.cgColorSpace,
            .outputColorSpace: format.cgColorSpace,
            .cacheIntermediates: false,
        ])
        blendContexts[key] = context
        return context
    }

    /// `preFlip: false` = 供未翻转上下文的 `clip(to:mask:)` 使用（maskedBlend：
    /// 该 ctx 直接 draw top-down 位图、不翻转 CTM，蒙版必须与图像同向）；
    /// 缺省 true = 供 y 翻转的绘制上下文（历史行为）。
    static func alphaMask(from gray: CGImage, preFlip: Bool = true) -> CGImage? {
        alphaMaskCacheLock.lock()
        for hit in alphaMaskCache where hit.mask === gray && hit.preFlip == preFlip {
            alphaMaskCacheLock.unlock()
            return hit.alpha
        }
        alphaMaskCacheLock.unlock()
        let w = gray.width, h = gray.height
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(gray, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let base = ctx.makeImage() else { return nil }
        guard let filter = CIFilter(name: "CIMaskToAlpha") else { return nil }
        filter.setValue(CIImage(cgImage: base), forKey: kCIInputImageKey)
        guard let out = filter.outputImage,
              let alpha = ImagePipelineRenderer.context.createCGImage(out, from: out.extent)
        else { return nil }
        // clip(to:mask:) 会跟着当前 CTM 走：y 翻转的绘制上下文需要蒙版
        // 预翻转（否则选区镜像到另一半，实测踩过）；未翻转 ctx（maskedBlend）
        // 必须拿同向蒙版。
        let unmaterialized = preFlip ? (flippedVertically(alpha) ?? alpha) : alpha
        // 物化：alphaMask 的底层是 CIContext 的延迟渲染产物（CIImage 回写），
        // CGContextClipToMask 第一次用时才触发整条 CI 渲染管线（sample 实测
        // clip 内 192 帧在 CI::RenderToBitmap）——物化成纯位图让 clip 走
        // 普通位图 blit，且结果可被缓存复用。
        let result = materialized(unmaterialized) ?? unmaterialized
        alphaMaskCacheLock.lock()
        alphaMaskCache.append((gray, preFlip, result))
        // 蒙版是全图大小（96MP ≈ 96MB alpha）——只留 2 个（当前 + 上一选区），
        // 否则长会话内存压力把每笔拖进换页（实测 6.7GB RSS 时单笔 2s+）。
        if alphaMaskCache.count > 2 { alphaMaskCache.removeFirst(alphaMaskCache.count - 2) }
        alphaMaskCacheLock.unlock()
        return result
    }

    /// 把（可能由 CI 延迟渲染支撑的）CGImage 物化成纯 CGContext 位图。
    static func materialized(_ image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = ImagePixelFormat.of(image).makeContext(width: w, height: h)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage()
    }

    /// 垂直翻转（用于把 device 空间的蒙版对齐到翻转后的绘制上下文）。
    static func flippedVertically(_ image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = ImagePixelFormat.of(image).makeContext(width: w, height: h)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    // MARK: - 形状

    /// 任意 CGPath 绘制（v0.9.23 ⑥-1 布尔结果；even-odd 填充处理带洞轮廓）。
    static func drawPath(_ base: CGImage, path: CGPath, stroke: CGColor?, fill: CGColor?,
                         lineWidth: CGFloat, evenOdd: Bool = true,
                         contentOffset: CGSize = .zero) -> CGImage? {
        guard let ctx = drawingContext(base) else { return nil }
        if contentOffset != .zero {
            ctx.translateBy(x: -contentOffset.width, y: -contentOffset.height)
        }
        ctx.setLineWidth(max(0.5, lineWidth))
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        if let fill {
            ctx.setFillColor(fill)
            ctx.addPath(path)
            ctx.fillPath(using: evenOdd ? .evenOdd : .winding)
        }
        if let stroke {
            ctx.setStrokeColor(stroke)
            ctx.addPath(path)
            ctx.strokePath()
        }
        return ctx.makeImage()
    }

    static func drawShape(_ base: CGImage, shape: ImageEditorShape,
                          from: CGPoint, to: CGPoint,
                          stroke: CGColor?, fill: CGColor?, lineWidth: CGFloat,
                          cornerRadius: CGFloat = 0, dashed: Bool = false,
                          contentOffset: CGSize = .zero) -> CGImage? {
        guard let ctx = drawingContext(base) else { return nil }
        if contentOffset != .zero {
            ctx.translateBy(x: -contentOffset.width, y: -contentOffset.height)
        }
        let rect = CGRect(x: min(from.x, to.x), y: min(from.y, to.y),
                          width: abs(to.x - from.x), height: abs(to.y - from.y))
        ctx.setLineWidth(max(0.5, lineWidth))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if dashed {
            ctx.setLineDash(phase: 0, lengths: [max(2, lineWidth * 2.5),
                                                max(2, lineWidth * 1.8)])
        }
        switch shape {
        case .rectangle, .ellipse:
            let path = shape == .rectangle && cornerRadius > 0
                ? CGPath(roundedRect: rect, cornerWidth: min(cornerRadius, rect.width / 2),
                         cornerHeight: min(cornerRadius, rect.height / 2), transform: nil)
                : CGPath(rect: rect, transform: nil)
            if shape == .ellipse {
                if let fill {
                    ctx.setFillColor(fill)
                    ctx.fillEllipse(in: rect)
                }
                if let stroke {
                    ctx.setStrokeColor(stroke)
                    ctx.strokeEllipse(in: rect)
                }
            } else {
                if let fill {
                    ctx.setFillColor(fill)
                    ctx.addPath(path)
                    ctx.fillPath()
                }
                if let stroke {
                    ctx.setStrokeColor(stroke)
                    ctx.addPath(path)
                    ctx.strokePath()
                }
            }
        case .line:
            if let stroke {
                ctx.setStrokeColor(stroke)
                ctx.move(to: from)
                ctx.addLine(to: to)
                ctx.strokePath()
            }
        case .arrow:
            if let stroke {
                ctx.setStrokeColor(stroke)
                ctx.move(to: from)
                ctx.addLine(to: to)
                ctx.strokePath()
                let angle = atan2(to.y - from.y, to.x - from.x)
                let head = max(10, lineWidth * 4)
                for offset in [CGFloat.pi * 0.75, -CGFloat.pi * 0.75] {
                    ctx.move(to: to)
                    ctx.addLine(to: CGPoint(x: to.x + head * cos(angle + offset),
                                            y: to.y + head * sin(angle + offset)))
                    ctx.strokePath()
                }
            }
        }
        return ctx.makeImage()
    }

    // MARK: - 文字（v0.8.46 迭代 3：多行/字重/对齐/行距/描边/阴影/背景框）

    nonisolated struct TextStyle {
        var fontName: String?
        var weight: String = "semibold"   // regular/medium/semibold/bold/heavy
        var fontSize: CGFloat = 32
        var color: CGColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        var alignment: String = "left"    // left/center/right
        var lineSpacing: CGFloat = 1.2    // 行高倍数
        var strokeWidth: CGFloat = 0      // 0 = 无描边（字号的百分比换算）
        var strokeColor: CGColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        var shadow: Bool = false
        var shadowColor: CGColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.6)
        var backgroundColor: CGColor?     // 非空 = 文字底板
        var padding: CGFloat = 14
        var cornerRadius: CGFloat = 8
        var maxWidth: CGFloat = 0     // 0 = 跟随画布剩余宽度
        var tracking: CGFloat = 0     // pt
        var vertical: Bool = false

        func nsWeight() -> NSFont.Weight {
            switch weight {
            case "regular": return .regular
            case "medium": return .medium
            case "bold": return .bold
            case "heavy": return .heavy
            default: return .semibold
            }
        }
    }

    static func drawText(_ base: CGImage, text: String, at anchor: CGPoint,
                         style: TextStyle,
                         contentOffset: CGSize = .zero) -> CGImage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        guard let ctx = drawingContext(base) else { return nil }
        if contentOffset != .zero {
            ctx.translateBy(x: -contentOffset.width, y: -contentOffset.height)
        }
        let fontSize = max(4, style.fontSize)
        let font = style.fontName.flatMap { NSFont(name: $0, size: fontSize) }
            ?? NSFont.systemFont(ofSize: fontSize, weight: style.nsWeight())
        let paragraph = NSMutableParagraphStyle()
        switch style.alignment {
        case "center": paragraph.alignment = .center
        case "right": paragraph.alignment = .right
        default: paragraph.alignment = .left
        }
        paragraph.lineHeightMultiple = max(0.8, style.lineSpacing)
        paragraph.lineBreakMode = .byWordWrapping
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(cgColor: style.color) ?? .white,
            .paragraphStyle: paragraph,
        ]
        if style.tracking != 0 {
            attributes[.kern] = style.tracking
        }
        if style.strokeWidth > 0 {
            // 负值 = 填充 + 描边；单位是字号百分比
            attributes[.strokeWidth] = -(style.strokeWidth / fontSize * 100)
            attributes[.strokeColor] = NSColor(cgColor: style.strokeColor) ?? .black
        }
        if style.shadow {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(cgColor: style.shadowColor) ?? .black
            shadow.shadowBlurRadius = max(1, fontSize * 0.08)
            shadow.shadowOffset = NSSize(width: 0, height: -max(1, fontSize * 0.06))
            attributes[.shadow] = shadow
        }
        // 竖排：逐字一行（CJK 直排；拉丁先不旋转，保持可读）。
        let layoutText: String
        if style.vertical {
            layoutText = trimmed.map { String($0) }
                .joined(separator: "\n")
        } else {
            layoutText = trimmed
        }
        let attributed = NSAttributedString(string: layoutText, attributes: attributes)
        let available = max(32, CGFloat(base.width) - anchor.x - style.padding * 2)
        let maxWidth: CGFloat
        if style.vertical {
            // 竖排宽度 = 最宽字 + 字距 + 内边距；至少容纳一个字。
            let probe = "国" as NSString
            let glyphWidth = probe.size(withAttributes: [
                .font: font, .kern: style.tracking,
            ]).width
            maxWidth = max(glyphWidth + style.tracking + 4,
                           CGFloat(style.fontSize) + style.tracking + 4)
                + style.padding * 2
        } else {
            maxWidth = style.maxWidth > 0
                ? min(CGFloat(style.maxWidth), available)
                : available
        }
        let bounds = attributed.boundingRect(
            with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        // 对齐后的文字横向起点（背景框必须跟着文字，而不是跟着布局框）
        let textX: CGFloat
        switch style.alignment {
        case "center": textX = anchor.x + max(0, (maxWidth - bounds.width) / 2)
        case "right": textX = anchor.x + max(0, maxWidth - bounds.width)
        default: textX = anchor.x
        }
        if let background = style.backgroundColor {
            let rect = CGRect(x: textX - style.padding,
                              y: anchor.y - style.padding,
                              width: min(maxWidth, bounds.width) + style.padding * 2,
                              height: bounds.height + style.padding * 2)
            ctx.setFillColor(background)
            ctx.addPath(CGPath(roundedRect: rect,
                               cornerWidth: style.cornerRadius,
                               cornerHeight: style.cornerRadius,
                               transform: nil))
            ctx.fillPath()
        }
        attributed.draw(with: CGRect(x: anchor.x, y: anchor.y,
                                     width: maxWidth, height: bounds.height),
                        options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// 兼容旧签名（单行/系统字体）。
    static func drawText(_ base: CGImage, text: String, at anchor: CGPoint,
                         fontSize: CGFloat, color: CGColor,
                         fontName: String? = nil,
                         contentOffset: CGSize = .zero) -> CGImage? {
        var style = TextStyle()
        style.fontSize = fontSize
        style.color = color
        style.fontName = fontName
        return drawText(base, text: text, at: anchor, style: style,
                        contentOffset: contentOffset)
    }

    // MARK: - 马赛克

    static func mosaic(_ base: CGImage, rect: CGRect, block: CGFloat,
                       contentOffset: CGSize = .zero) -> CGImage? {
        let clamped = rect.intersection(CGRect(x: 0, y: 0,
                                               width: base.width, height: base.height)).integral
        guard clamped.width >= 2, clamped.height >= 2 else { return base }
        let sourceRect = clamped.offsetBy(dx: -contentOffset.width, dy: -contentOffset.height)
        guard let region = ImageTransforms.cropped(base, rect: sourceRect) else { return base }
        let blockPx = max(2, block)
        let tinyW = max(1, Int(clamped.width / blockPx))
        let tinyH = max(1, Int(clamped.height / blockPx))
        guard let tiny = ImageTransforms.resized(region, width: tinyW, height: tinyH),
              let pixelated = ImageTransforms.resized(tiny, width: Int(clamped.width),
                                                      height: Int(clamped.height)),
              let ctx = drawingContext(base) else { return base }
        if contentOffset != .zero {
            ctx.translateBy(x: -contentOffset.width, y: -contentOffset.height)
        }
        // 像素化内容纵向对称，翻转不可见
        ctx.draw(pixelated, in: clamped)
        return ctx.makeImage()
    }

    // MARK: - 选区蒙版

    /// 生成灰度蒙版（白 = 选中）。`mask` 非空时直接用（魔棒/套索产出）。
    static func selectionMask(_ selection: ImageEditorSelection,
                              size: CGSize) -> CGImage? {
        let w = max(1, Int(size.width.rounded()))
        let h = max(1, Int(size.height.rounded()))
        var image: CGImage?
        if let mask = selection.mask {
            image = mask
        } else if let rect = selection.rect {
            guard let ctx = CGContext(data: nil, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return nil }
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(gray: 1, alpha: 1)
            // rect 是 y-down；CGContext 左下原点
            let flipped = CGRect(x: rect.minX, y: CGFloat(h) - rect.maxY,
                                 width: rect.width, height: rect.height)
            if selection.isEllipse {
                ctx.fillEllipse(in: flipped)
            } else {
                ctx.fill(flipped)
            }
            image = ctx.makeImage()
        } else if selection.selectAll {
            guard let ctx = CGContext(data: nil, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return nil }
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            image = ctx.makeImage()
        }
        guard var result = image else { return nil }
        if selection.feather > 0 {
            let radius = selection.feather * Double(min(w, h)) * 0.5
            if radius > 0.5,
               let blur = CIFilter(name: "CIGaussianBlur") {
                blur.setValue(CIImage(cgImage: result), forKey: kCIInputImageKey)
                blur.setValue(radius, forKey: kCIInputRadiusKey)
                if let out = blur.outputImage,
                   let cropped = ImagePipelineRenderer.context.createCGImage(
                       out, from: CGRect(x: 0, y: 0, width: w, height: h)) {
                    result = cropped
                }
            }
        }
        if selection.inverted {
            if let invert = CIFilter(name: "CIColorInvert") {
                invert.setValue(CIImage(cgImage: result), forKey: kCIInputImageKey)
                if let out = invert.outputImage,
                   let mixed = ImagePipelineRenderer.context.createCGImage(out, from: out.extent) {
                    result = mixed
                }
            }
        }
        return result
    }

    /// 画布坐标（base 像素）下的套索多边形蒙版。
    static func polygonMask(points: [CGPoint], size: CGSize, feather: Double) -> CGImage? {
        let w = max(1, Int(size.width.rounded()))
        let h = max(1, Int(size.height.rounded()))
        guard points.count >= 3,
              let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.beginPath()
        let flipped = points.map { CGPoint(x: $0.x, y: CGFloat(h) - $0.y) }
        ctx.move(to: flipped[0])
        for p in flipped.dropFirst() { ctx.addLine(to: p) }
        ctx.closePath()
        ctx.fillPath()
        guard var image = ctx.makeImage() else { return nil }
        if feather > 0 {
            let radius = feather * Double(min(w, h)) * 0.5
            if radius > 0.5, let blur = CIFilter(name: "CIGaussianBlur") {
                blur.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
                blur.setValue(radius, forKey: kCIInputRadiusKey)
                if let out = blur.outputImage,
                   let cropped = ImagePipelineRenderer.context.createCGImage(
                       out, from: CGRect(x: 0, y: 0, width: w, height: h)) {
                    image = cropped
                }
            }
        }
        return image
    }

    /// 选区布尔组合（像素级，白 = 选中）。
    enum SelectionCombine: String {
        case replace, add, subtract, intersect
    }

    static func combineMasks(_ base: CGImage?, _ other: CGImage,
                             mode: SelectionCombine) -> CGImage? {
        switch mode {
        case .replace:
            return other
        case .add, .subtract, .intersect:
            guard let base else {
                if mode == .add { return other }
                // 无选区时减/交 = 空
                return nil
            }
            guard base.width == other.width, base.height == other.height,
                  let a = grayBytes(base), let b = grayBytes(other) else { return base }
            let total = base.width * base.height
            var out = [UInt8](repeating: 0, count: total)
            for i in 0..<total {
                let x = Int(a[i]), y = Int(b[i])
                switch mode {
                case .add: out[i] = UInt8(max(x, y))
                case .subtract: out[i] = UInt8(max(0, x - y))
                case .intersect: out[i] = UInt8(min(x, y))
                case .replace: out[i] = UInt8(y)
                }
            }
            guard let provider = CGDataProvider(data: Data(out) as CFData),
                  let space = CGColorSpace(name: CGColorSpace.linearGray) else { return nil }
            return CGImage(width: base.width, height: base.height,
                           bitsPerComponent: 8, bitsPerPixel: 8,
                           bytesPerRow: base.width, space: space,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: false,
                           intent: .defaultIntent)
        }
    }

    /// 蒙版包围盒（文档坐标 y-down）。用与 maskedBlend 同一份像素视图，
    /// 避免两套方向约定（旧版自己建 context 扫描，实测 bbox 只有 1/3 高）。
    // MARK: - 文字层（可再编辑）

    /// 规格 → 渲染样式（hex → CGColor）。
    static func textStyle(from spec: ImageTextSpec) -> TextStyle {
        var style = TextStyle()
        style.fontName = spec.fontName
        style.weight = spec.weight
        style.fontSize = CGFloat(spec.fontSize)
        if let c = color(from: spec.colorHex) { style.color = c }
        style.alignment = spec.alignment
        style.lineSpacing = CGFloat(spec.lineSpacing)
        style.strokeWidth = CGFloat(spec.strokeWidth)
        if let c = color(from: spec.strokeColorHex) { style.strokeColor = c }
        style.shadow = spec.shadow
        if let hex = spec.backgroundHex, let c = color(from: hex) {
            style.backgroundColor = c
        }
        style.maxWidth = CGFloat(spec.maxWidth)
        style.tracking = CGFloat(spec.tracking)
        style.vertical = spec.vertical
        return style
    }

    /// 在画布尺寸的透明位图上渲染文字（= 文字层位图）。
    /// 有路径几何且形状仍在时逐字沿弧排布；否则保持锚点文字。
    static func renderTextLayer(_ spec: ImageTextSpec, canvasSize: CGSize) -> CGImage? {
        guard let base = transparent(size: canvasSize) else { return nil }
        if let geometry = spec.pathGeometry {
            return drawPathText(base, text: spec.text, geometry: geometry,
                                style: textStyle(from: spec),
                                startAngle: spec.pathStartAngle,
                                clockwise: spec.pathClockwise,
                                offset: spec.pathOffset,
                                radiusPadding: spec.pathRadiusPadding)
        }
        return drawText(base, text: spec.text, at: spec.anchor,
                        style: textStyle(from: spec), contentOffset: .zero)
    }

    /// 路径文字：每个字符按路径切线旋转后绘制，逐字居中于弧长位置。
    /// 超长截断（不换行）；竖排与路径同时给出时以路径为准。
    static func drawPathText(_ base: CGImage, text: String,
                             geometry: ImagePathGeometry, style: TextStyle,
                             startAngle: Double, clockwise: Bool,
                             offset: Double, radiusPadding: Double) -> CGImage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let ctx = drawingContext(base) else { return base }
        let fontSize = max(4, style.fontSize)
        let font = style.fontName.flatMap { NSFont(name: $0, size: fontSize) }
            ?? NSFont.systemFont(ofSize: fontSize, weight: style.nsWeight())
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(cgColor: style.color) ?? .white,
        ]
        if style.tracking != 0 { attributes[.kern] = style.tracking }
        if style.strokeWidth > 0 {
            attributes[.strokeWidth] = -(style.strokeWidth / fontSize * 100)
            attributes[.strokeColor] = NSColor(cgColor: style.strokeColor) ?? .black
        }
        if style.shadow {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(cgColor: style.shadowColor) ?? .black
            shadow.shadowBlurRadius = max(1, fontSize * 0.08)
            shadow.shadowOffset = NSSize(width: 0, height: -max(1, fontSize * 0.06))
            attributes[.shadow] = shadow
        }
        let characters = trimmed.filter { !$0.isNewline }.map(String.init)
        let widths = characters.map { character in
            Double((character as NSString).size(withAttributes: [
                .font: font, .kern: style.tracking,
            ]).width)
        }
        let (placements, _) = ImagePathTextCore.layout(
            characters: characters, widths: widths, geometry: geometry,
            startAngleDegrees: startAngle, clockwise: clockwise,
            offset: offset, radiusPadding: radiusPadding)
        guard !placements.isEmpty else { return base }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        for placement in placements {
            let attributed = NSAttributedString(string: placement.character,
                                                attributes: attributes)
            let size = attributed.size()
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(placement.x), y: CGFloat(placement.y))
            ctx.rotate(by: CGFloat(placement.angle))
            attributed.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
            ctx.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    static func maskBounds(_ mask: CGImage) -> CGRect? {
        guard let bytes = grayBytes(mask) else { return nil }
        let w = mask.width, h = mask.height
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = y * w
            for x in 0..<w where bytes[row + x] > 16 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY,
                      width: maxX - minX + 1, height: maxY - minY + 1)
    }

    // MARK: - 调节 / 滤镜（可选蒙版）

    static func applyEffect(_ base: CGImage,
                            adjust: ImageAdjustParams?,
                            filter: ImageFilterPreset?,
                            mask: CGImage?) -> CGImage? {
        var pipeline = ImageEditPipeline()
        if let adjust, !adjust.isNeutral {
            _ = pipeline.append(.adjust(adjust))
        }
        if let filter, filter != .none {
            _ = pipeline.append(.filter(filter.rawValue))
        }
        guard pipeline.operations.isEmpty == false else { return base }
        if let mask {
            return ImagePipelineRenderer.renderWithCustomMask(base: base, pipeline: pipeline,
                                                              mask: mask)
        }
        return ImagePipelineRenderer.render(base: base, pipeline: pipeline)
    }

    // MARK: - 采样

    static func sampleColor(_ image: CGImage, at point: CGPoint) -> CGColor? {
        let x = Int(point.x.rounded()), y = Int(point.y.rounded())
        guard x >= 0, y >= 0, x < image.width, y < image.height else { return nil }
        guard let ctx = ImagePixelFormat.of(image).makeContext(width: image.width,
                                                               height: image.height)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = ctx.data else { return nil }
        let buffer = data.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        let offset = (y * image.width + x) * 4
        return CGColor(srgbRed: CGFloat(buffer[offset]) / 255,
                       green: CGFloat(buffer[offset + 1]) / 255,
                       blue: CGFloat(buffer[offset + 2]) / 255,
                       alpha: CGFloat(buffer[offset + 3]) / 255)
    }
}

// cgBlendMode 映射已移至 ImageEditorBlend（v0.8.54 扩展 17 种混合模式）。

// MARK: - 修饰工具（迭代 7：全部用绘制/CIImage 语义，不碰原始 buffer）

nonisolated extension ImageEditorRaster {

    /// 软边圆形灰度蒙版（白 = 生效），峰值 alpha 由 strength 控制。
    static func softMask(size: CGSize, center: CGPoint, radius: CGFloat,
                         strength: Double) -> CGImage? {
        let w = max(1, Int(size.width.rounded()))
        let h = max(1, Int(size.height.rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        // 文档 y-down → CG y-up
        let c = CGPoint(x: center.x, y: CGFloat(h) - center.y)
        let peak = CGFloat(max(0, min(1, strength)))
        let space = CGColorSpaceCreateDeviceGray()
        guard let gradient = CGGradient(colorsSpace: space,
                                        colors: [CGColor(gray: peak, alpha: 1),
                                                 CGColor(gray: peak, alpha: 1),
                                                 CGColor(gray: 0, alpha: 1)] as CFArray,
                                        locations: [0, 0.7, 1]) else { return nil }
        let r = max(1, radius)
        ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0,
                               endCenter: c, endRadius: r, options: [])
        return ctx.makeImage()
    }

    /// 一次修饰戳：生成"效果图"，再用软边圆蒙版混回。输入文档像素坐标。
    static func retouch(_ base: CGImage, mode: ImageRetouchMode,
                        at point: CGPoint, radius: CGFloat,
                        strength: Double, source: CGPoint? = nil) -> CGImage? {
        let size = CGSize(width: base.width, height: base.height)
        guard let mask = softMask(size: size, center: point, radius: radius,
                                  strength: strength) else { return nil }
        let effect: CGImage?
        switch mode {
        case .clone:
            guard let source else { return base }
            let w = base.width, h = base.height
            guard let ctx = ImagePixelFormat.of(base).makeContext(width: w, height: h)
            else { return nil }
            // 把 base 平移，使 source 区域落到 point：draw 在 y-up 里，文档 dy 取反。
            let dx = point.x - source.x
            let dy = point.y - source.y
            ctx.draw(base, in: CGRect(x: dx, y: -dy,
                                      width: CGFloat(w), height: CGFloat(h)))
            effect = ctx.makeImage()
        case .heal:
            // 修复画笔（v0.8.54 增强）：克隆源纹理后，把目标的**低频亮度**
            // 融合回效果（保纹理、保目标光照），再用蒙版混回——比纯克隆
            // 少"复制感"（E2E/视觉对照用的经典分离式修复）。
            guard let source else { return base }
            let dx = point.x - source.x
            let dy = point.y - source.y
            guard let ctx = ImagePixelFormat.of(base).makeContext(width: base.width,
                                                                    height: base.height)
            else { return nil }
            ctx.draw(base, in: CGRect(x: dx, y: -dy,
                                      width: CGFloat(base.width), height: CGFloat(base.height)))
            let cloned = ctx.makeImage() ?? base
            effect = lowFrequencyFused(original: base, cloned: cloned) ?? cloned
        case .dodge, .burn:
            effect = adjustedBrightness(base, amount: mode == .dodge ? 0.35 : -0.35)
        case .blur:
            effect = blurred(base, radius: max(1, radius * 0.35))
        case .sharpen:
            effect = sharpened(base, amount: 0.8)
        case .smudge:
            // 涂抹：源 = 上一落章位置（调用方给），把那里的内容拖到当前落章。
            // 与 clone 同机制，但源随笔画移动；蒙版峰值 = strength → 连续落章
            // 逐段搬运颜色，交界处形成中间色带而不是硬拷贝。
            guard let source, source != point else { return base }
            let w = base.width, h = base.height
            guard let ctx = ImagePixelFormat.of(base).makeContext(width: w, height: h)
            else { return nil }
            let dx = point.x - source.x
            let dy = point.y - source.y
            ctx.draw(base, in: CGRect(x: dx, y: -dy,
                                      width: CGFloat(w), height: CGFloat(h)))
            effect = ctx.makeImage()
        }
        guard let effect else { return base }
        return maskedBlend(base: base, effect: effect, mask: mask) ?? base
    }

    /// 低频亮度融合（heal 与 contentfill 共用）：把**原图**的低频亮度
    /// （大幅高斯模糊）以逐像素比值乘回克隆结果——保纹理、保光照。
    /// 失败（无 CI）返回 nil（调用方退回纯克隆）。
    private static func lowFrequencyFused(original: CGImage, cloned: CGImage) -> CGImage? {
        guard let lowOriginal = blurred(original, radius: 30),
              let lowCloned = blurred(cloned, radius: 30) else { return nil }
        // CI 产出的位图字节序/色彩空间平台相关，与 CG 位图直接逐字节混读
        // 会张冠李戴（v0.8.55 批 3 探针抓到）。统一规范成 RGBA 再算比值。
        guard let lowOriginalN = normalizedRGBA(lowOriginal),
              let lowClonedN = normalizedRGBA(lowCloned) else { return nil }
        // 公式本义：healed = 全分辨率克隆 × (模糊原图/模糊克隆)
        // ——保纹理（全分辨率）+ 迁移目标光照（低频比值）。
        // （heal 的旧调用把实参错位成"模糊克隆×(模糊原图/全分辨率克隆)"，
        // 小笔刷靠局部性掩盖，contentfill 大比值下花掉。）
        return healedTexture(cloned, lowOriginalN, lowClonedN)
    }

    /// 把任意位图画进指定格式（裸 buffer 核的输出回到文档格式）。
    static func normalized(_ image: CGImage, format: ImagePixelFormat) -> CGImage? {
        guard let ctx = format.makeContext(width: image.width, height: image.height)
        else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }

    /// 裸 buffer 核（修复/内容填充）的工作副本：显式 8 位 sRGB——核按
    /// 4 字节/像素写死，16 位文档在此局部降精度（混回文档格式时由上下文
    /// 完成色彩转换；v0.8.85 批 1 的已知取舍，区域精度 8 位）。
    private static func normalizedRGBA(_ image: CGImage) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: ImagePixelFormat.default.cgColorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0,
                                   width: CGFloat(image.width), height: CGFloat(image.height)))
        return ctx.makeImage()
    }

    /// 选区内容填充（内容感知·简化版，v0.8.55 批 3）：源区（`sourceOrigin`
    /// 为源区左上，通常 = 选区正上方同尺寸区域）纹理克隆进选区，再把原图
    /// 低频亮度融合回——分离式修复的区域化放大（保纹理、保周边光照）。
    /// 诚实边界：平滑/规则背景（天空、墙面、纯色地面）去水印/去杂物可用；
    /// 复杂纹理不做 patch 级合成。`mask` = 选区蒙版（白 = 选中，含椭圆/羽化）。
    static func contentFill(_ base: CGImage, bounds: CGRect, mask: CGImage,
                            sourceOrigin: CGPoint) -> CGImage? {
        let w = base.width, h = base.height
        // 平移语义与 heal 一致：源区内容移到选区位置（图像坐标）。
        let shift = CGPoint(x: bounds.minX - sourceOrigin.x,
                            y: bounds.minY - sourceOrigin.y)
        // 融合核（healedTexture/低频道）按 4 字节/像素：先在 8 位 sRGB 工作
        // 副本上算；maskedBlend 回收时画回 base 的文档格式（色彩转换保证，
        // 区域精度 8 位——v0.8.85 批 1 的已知取舍）。
        let workFormat = ImagePixelFormat(space: .sRGB, bitDepth: 8)
        guard let kernelBase = normalized(base, format: workFormat),
              let ctx = workFormat.makeContext(width: w, height: h)
        else { return nil }
        ctx.draw(kernelBase, in: CGRect(x: shift.x, y: -shift.y,
                                        width: CGFloat(w), height: CGFloat(h)))
        let cloned = ctx.makeImage() ?? kernelBase
        let fused = lowFrequencyFused(original: kernelBase, cloned: cloned) ?? cloned
        return maskedBlend(base: base, effect: fused, mask: mask) ?? base
    }

    /// 分离式修复：克隆纹理 + 目标低频亮度 = healed。
    /// 实现：healed = cloned（全分辨率克隆纹理）× (lowTarget / lowClone)
    /// （两张**模糊**图的逐像素比值；限制幅度防除零爆炸）。
    private static func healedTexture(_ cloned: CGImage, _ lowTarget: CGImage,
                                      _ lowClone: CGImage) -> CGImage? {
        // 裸 buffer 核：全部分量先规范成 8 位 RGBA（16 位/CI 位图直接逐字节
        // 读会张冠李戴——v0.8.55 批 3 的同类坑）。
        guard let cloned = normalizedRGBA(cloned) else { return nil }
        let w = cloned.width, h = cloned.height
        guard let cData = cloned.dataProvider?.data,
              let tData = lowTarget.dataProvider?.data,
              let lcData = lowClone.dataProvider?.data else { return nil }
        let bytesPerRow = 4 * w
        guard let cBuf = CFDataGetBytePtr(cData),
              let tBuf = CFDataGetBytePtr(tData),
              let lcBuf = CFDataGetBytePtr(lcData) else { return nil }
        let outBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: bytesPerRow * h)
        defer { outBuf.deallocate() }
        for y in 0..<h {
            for x in 0..<w {
                let o = y * bytesPerRow + x * 4
                for c in 0..<3 {
                    let cv = Double(cBuf[o + c])
                    let tv = Double(tBuf[o + c])
                    let lv = Double(lcBuf[o + c])
                    // 比值融合：低频比值（限制幅度防除零爆炸），乘克隆纹理
                    let ratio = lv < 8 ? 1.0 : min(2.0, max(0.5, tv / lv))
                    outBuf[o + c] = UInt8(max(0, min(255, cv * ratio)))
                }
                outBuf[o + 3] = cBuf[o + 3]
            }
        }
        guard let provider = CGDataProvider(dataInfo: nil, data: outBuf,
                                            size: bytesPerRow * h,
                                            releaseData: { _, _, _ in }) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow, space: ImagePixelFormat.default.cgColorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)
    }

    private static func adjustedBrightness(_ image: CGImage, amount: Double) -> CGImage? {
        guard let filter = CIFilter(name: "CIColorControls") else { return nil }
        filter.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
        filter.setValue(amount, forKey: kCIInputBrightnessKey)
        guard let output = filter.outputImage else { return nil }
        return ImagePipelineRenderer.context.createCGImage(output, from: output.extent)
    }

    static func blurred(_ image: CGImage, radius: CGFloat) -> CGImage? {
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage else { return nil }
        return ImagePipelineRenderer.context.createCGImage(
            output, from: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }

    static func sharpened(_ image: CGImage, amount: Double) -> CGImage? {
        guard let filter = CIFilter(name: "CISharpenLuminance") else { return nil }
        filter.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
        filter.setValue(amount, forKey: kCIInputSharpnessKey)
        guard let output = filter.outputImage else { return nil }
        return ImagePipelineRenderer.context.createCGImage(output, from: output.extent)
    }
}

// MARK: - 渐变（迭代 8）

nonisolated extension ImageEditorRaster {

    /// 在 base 上绘制线性/径向渐变（文档像素坐标，可被选区裁剪）。
    static func drawGradient(_ base: CGImage, from: CGPoint, to: CGPoint,
                             colors: [CGColor], radial: Bool,
                             clipMask: CGImage?, contentOffset: CGSize = .zero) -> CGImage? {
        guard colors.count >= 2,
              let ctx = drawingContext(base) else { return nil }
        if contentOffset != .zero {
            ctx.translateBy(x: -contentOffset.width, y: -contentOffset.height)
        }
        ctx.saveGState()
        // 选区裁剪：蒙版是 y-down 文档坐标，绘制上下文是 y-down（翻转后）
        if let clipMask, let alpha = alphaMask(from: clipMask) {
            ctx.clip(to: CGRect(x: 0, y: 0, width: base.width, height: base.height),
                     mask: alpha)
        }
        let space = ImagePixelFormat.of(base).cgColorSpace
        guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray,
                                        locations: nil) else { return base }
        if radial {
            ctx.drawRadialGradient(gradient, startCenter: from, startRadius: 0,
                                   endCenter: to, endRadius: max(1, hypot(to.x - from.x,
                                                                         to.y - from.y)),
                                   options: [.drawsAfterEndLocation])
        } else {
            ctx.drawLinearGradient(gradient, start: from, end: to,
                                   options: [.drawsBeforeStartLocation,
                                             .drawsAfterEndLocation])
        }
        ctx.restoreGState()
        return ctx.makeImage()
    }
}

// MARK: - 图层样式（迭代 9：剪影只在图层有透明像素时才有意义）

nonisolated extension ImageEditorRaster {

    static func silhouette(_ bitmap: CGImage) -> CGImage? {
        let w = bitmap.width, h = bitmap.height
        guard let ctx = ImagePixelFormat.of(bitmap).makeContext(width: w, height: h)
        else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        ctx.setBlendMode(.destinationIn)
        ctx.draw(bitmap, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage()
    }

    static func colorized(_ mask: CGImage, color: CGColor,
                          format: ImagePixelFormat = .default) -> CGImage? {
        let w = mask.width, h = mask.height
        guard let ctx = format.makeContext(width: w, height: h)
        else { return nil }
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        ctx.setBlendMode(.destinationIn)
        ctx.draw(mask, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage()
    }

    static func styled(_ bitmap: CGImage, style: ImageLayerStyle,
                       id: UUID? = nil) -> CGImage? {
        guard style.isActive else { return bitmap }
        if let id {
            styleLock.lock()
            if let hit = styleCache[id], hit.source === bitmap, hit.style == style {
                styleLock.unlock()
                return hit.image
            }
            styleLock.unlock()
        }
        let pad = Int(LayerEffectCore.padding(style).rounded(.up))
        let contentWidth = bitmap.width, contentHeight = bitmap.height
        let w = contentWidth + pad * 2, h = contentHeight + pad * 2
        let bounds = CGRect(x: pad, y: pad, width: contentWidth, height: contentHeight)
        let fullBounds = CGRect(x: 0, y: 0, width: w, height: h)
        let format = ImagePixelFormat.of(bitmap)
        guard let ctx = format.makeContext(width: w, height: h),
              let mask = silhouette(bitmap) else { return bitmap }

        func blurred(_ image: CGImage, radius: Double) -> CGImage? {
            guard radius > 0.1, let filter = CIFilter(name: "CIGaussianBlur") else { return image }
            filter.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
            filter.setValue(radius, forKey: kCIInputRadiusKey)
            guard let out = filter.outputImage else { return image }
            return ImagePipelineRenderer.context.createCGImage(out, from: fullBounds)
        }
        func dilated(_ image: CGImage, radius: Double) -> CGImage? {
            guard radius > 0.1, let filter = CIFilter(name: "CIMorphologyMaximum") else { return image }
            filter.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
            filter.setValue(radius, forKey: kCIInputRadiusKey)
            guard let out = filter.outputImage else { return image }
            return ImagePipelineRenderer.context.createCGImage(out, from: fullBounds)
        }
        func drawImage(_ image: CGImage?, dx: Double = 0, dy: Double = 0) {
            guard let image else { return }
            ctx.draw(image, in: bounds.offsetBy(dx: dx, dy: -dy))
        }

        if style.glowEnabled, let color = color(from: style.glowColor) {
            let base = colorized(mask, color: color, format: format) ?? mask
            drawImage(blurred(base, radius: style.glowRadius))
        }
        if style.shadowEnabled, let color = color(from: style.shadowColor) {
            let base = colorized(mask, color: color, format: format) ?? mask
            drawImage(blurred(base, radius: style.shadowRadius),
                      dx: style.shadowOffsetX, dy: style.shadowOffsetY)
        }
        if style.strokeEnabled, let color = color(from: style.strokeColor) {
            drawImage(colorized(dilated(mask, radius: style.strokeWidth) ?? mask,
                                color: color))
        }
        ctx.draw(bitmap, in: bounds)

        // v0.9.13 ⑥-1：颜色叠加 / 内阴影 / 斜面。效果仍在图层位图内，
        // 外扩渲染留到后续（当前先保证参数可见、可导出）。
        if style.colorOverlayEnabled, let color = color(from: style.colorOverlayColor) {
            ctx.saveGState()
            ctx.setAlpha(style.colorOverlayOpacity)
            ctx.setBlendMode(.color)
            ctx.draw(colorized(mask, color: color, format: format) ?? mask, in: bounds)
            ctx.restoreGState()
        }
        if style.innerShadowEnabled, let color = color(from: style.innerShadowColor) {
            ctx.saveGState()
            ctx.clip(to: bounds, mask: mask)
            ctx.setAlpha(style.innerShadowOpacity)
            ctx.setBlendMode(.multiply)
            drawImage(blurred(colorized(mask, color: color, format: format) ?? mask,
                              radius: style.innerShadowRadius),
                      dx: style.innerShadowOffsetX, dy: style.innerShadowOffsetY)
            ctx.restoreGState()
        }
        if style.bevelEnabled,
           let highlight = color(from: style.bevelHighlightColor),
           let shadow = color(from: style.bevelShadowColor) {
            ctx.saveGState()
            ctx.clip(to: bounds, mask: mask)
            ctx.setBlendMode(.softLight)
            ctx.setAlpha(0.55)
            drawImage(blurred(colorized(mask, color: highlight, format: format) ?? mask,
                              radius: style.bevelSize),
                      dx: -style.bevelDepth, dy: style.bevelDepth)
            drawImage(blurred(colorized(mask, color: shadow, format: format) ?? mask,
                              radius: style.bevelSize),
                      dx: style.bevelDepth, dy: -style.bevelDepth)
            ctx.restoreGState()
        }
        guard let image = ctx.makeImage() else { return nil }
        if let id {
            styleLock.lock()
            styleCache[id] = (bitmap, style, image)
            styleLock.unlock()
        }
        return image
    }
}

// MARK: - 直方图（迭代 16）

nonisolated extension ImageEditorRaster {

    /// RGB 三通道直方图（256 桶，步进采样大图）。
    static func histogram(_ image: CGImage) -> (r: [Int], g: [Int], b: [Int])? {
        let w = image.width, h = image.height
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: ImagePixelFormat.default.cgColorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        guard let data = ctx.data else { return nil }
        let buffer = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var r = [Int](repeating: 0, count: 256)
        var g = [Int](repeating: 0, count: 256)
        var b = [Int](repeating: 0, count: 256)
        let step = max(1, (w * h) / 200_000)
        var index = 0
        while index < w * h {
            let o = index * 4
            r[Int(buffer[o])] += 1
            g[Int(buffer[o + 1])] += 1
            b[Int(buffer[o + 2])] += 1
            index += step
        }
        return (r, g, b)
    }
}
