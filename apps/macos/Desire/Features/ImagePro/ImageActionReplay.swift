import AppKit
import CoreGraphics
import Foundation

/// 动作录制与回放（v0.8.86 批 3 件 9）：历史之外的一条**可重放命令流**。
///
/// 设计取舍：
/// - 命令路径（桥/Agent/UI 菜单）由 `ImageEditorCommands.apply` 统一钩子录制；
///   画布交互（笔画/裁剪/形状/变换）在提交点补录（渲染快照存不出参数，历史
///   条目本身不可重放）；
/// - 回放只走**文档级白名单**：坐标/参数与缩放平移无关（编辑器铁律），所以
///   同一序列对任意同尺寸图片确定；液化/修饰/人像/增强等慢或黑箱步骤
///   **记录但不回放**（执行器返回 false，汇报里标 skipped）；
/// - 文件夹回放 v1 同步执行（≤100 张），大批量后台 Job 留后续批。
@MainActor
enum ImageActionReplay {

    /// 会被录制的动作（其余读操作/导出/撤销等不进动作流）。
    static let recordable: Set<String> = [
        "crop", "resize", "rotate", "flip", "fill", "mosaic", "gradient",
        "adjust", "filter", "profilter", "select", "text", "shape", "brush", "stroke",
        "eraser", "liquify", "retouch", "place", "transform", "layer",
        "contentfill", "cutout", "perspective", "portrait", "enhance",
        "canvassize", "move",
    ]

    /// 命令入口录制钩子（body 已脱敏：去掉 session/file）。
    static func record(action: String, body: [String: Any],
                       document: ImageEditorDocument) {
        guard recordable.contains(action.lowercased()) else { return }
        var params = body
        params.removeValue(forKey: "session")
        params.removeValue(forKey: "file")
        params.removeValue(forKey: "action")
        document.recordReplay(action: action.lowercased(), params: params)
    }

    /// 单步回放（文档级）。返回 false = 该步不支持回放（如液化/人像）。
    @discardableResult
    static func apply(_ step: [String: Any],
                      to document: ImageEditorDocument) -> Bool {
        guard let action = (step["action"] as? String)?.lowercased() else { return false }
        let params = (step["params"] as? [String: Any]) ?? [:]
        func number(_ key: String) -> Double? {
            if let d = params[key] as? Double { return d }
            if let n = params[key] as? NSNumber { return n.doubleValue }
            if let s = params[key] as? String { return Double(s) }
            return nil
        }
        func point(_ key: String) -> CGPoint? {
            guard let raw = params[key] as? [Any], raw.count >= 2 else { return nil }
            func value(_ any: Any) -> Double? {
                if let d = any as? Double { return d }
                if let n = any as? NSNumber { return n.doubleValue }
                if let s = any as? String { return Double(s) }
                return nil
            }
            guard let x = value(raw[0]), let y = value(raw[1]) else { return nil }
            return CGPoint(x: x, y: y)
        }
        func rect(_ key: String) -> CGRect? {
            guard let raw = params[key] as? [Any], raw.count >= 4 else { return nil }
            let values = raw.compactMap { any -> Double? in
                if let d = any as? Double { return d }
                if let n = any as? NSNumber { return n.doubleValue }
                if let s = any as? String { return Double(s) }
                return nil
            }
            guard values.count == 4 else { return nil }
            return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
        }

        switch action {
        case "setcrop":
            if params["rect"] is NSNull || params["rect"] == nil {
                document.setCrop(nil)
                return true
            }
            guard let value = rect("rect") else { return false }
            document.setCrop(value)
            return true
        case "crop":
            guard let value = rect("rect") else { return false }
            let angle = min(45, max(-45, number("angle") ?? 0))
            if abs(angle) > 0.01 {
                return document.straightenAndCrop(degrees: angle, to: value)
            }
            document.crop(to: value)
            return true
        case "canvassize":
            guard let w = number("width"), let h = number("height") else { return false }
            // 回放是无人值守路径：超限直接跳过（不弹窗）。
            if LargeImagePolicy.decide(pixels: Int(max(1, w.rounded())) * Int(max(1, h.rounded())))
                != .normal { return false }
            document.resizeCanvas(to: CGSize(width: w, height: h))
            return true
        case "resize":
            guard number("width") != nil || number("height") != nil else { return false }
            let current = document.canvasSize
            let targetW = number("width") ?? current.width * ((number("height") ?? current.height) / current.height)
            let targetH = number("height") ?? current.height * ((number("width") ?? current.width) / current.width)
            let targetPixels = Int(max(1, targetW.rounded())) * Int(max(1, targetH.rounded()))
            if targetPixels > Int(current.width * current.height),
               LargeImagePolicy.decide(pixels: targetPixels) != .normal { return false }
            document.resize(to: CGSize(width: targetW, height: targetH))
            return true
        case "rotate":
            document.rotate(clockwise: ((params["direction"] as? String) ?? "cw").lowercased() != "ccw")
            return true
        case "flip":
            document.flip(horizontal: ((params["axis"] as? String) ?? "h").lowercased() != "v")
            return true
        case "adjust":
            let adjust = ImageAdjustParams.from(looseJSON: params)
            guard !adjust.isNeutral else { return false }
            if (params["asLayer"] as? Bool) == true {
                _ = document.addAdjustmentLayer(adjust: adjust, filter: nil,
                                                mask: document.selectionMaskImage())
            } else {
                document.applyAdjust(adjust)
            }
            return true
        case "filter":
            guard let raw = (params["name"] as? String) ?? (params["preset"] as? String),
                  let preset = ImageFilterPreset.allCases.first(where: {
                      $0.rawValue.lowercased() == raw.lowercased()
                  }) else { return false }
            document.applyFilter(preset)
            return true
        case "profilter":
            let op = (params["op"] as? String)?.lowercased() ?? "list"
            let id = document.activeLayerID
            let stack = document.activeLayer?.proFilters ?? []
            switch op {
            case "clear":
                document.setLayerProFilters(id: id, filters: nil)
                return true
            case "add":
                guard let raw = ((params["kind"] as? String) ?? (params["name"] as? String))?.lowercased(),
                      let kind = ImageProFilter.Kind.allCases.first(where: {
                          $0.rawValue.lowercased() == raw
                      }) else { return false }
                var filter = ImageProFilter(kind: kind)
                if let radius = number("radius") { filter.radius = radius }
                if let intensity = number("intensity") { filter.intensity = intensity }
                if let angle = number("angle") { filter.angle = angle }
                guard let next = FilterStackCore.add(filter, to: stack) else { return false }
                document.setLayerProFilters(id: id, filters: next)
                return true
            case "remove":
                guard let index = number("index").map(Int.init)
                        ?? number("at").map(Int.init),
                      let next = FilterStackCore.remove(at: index, from: stack) else {
                    return false
                }
                document.setLayerProFilters(id: id, filters: next.isEmpty ? nil : next)
                return true
            case "move":
                guard let from = number("from").map(Int.init) ?? number("index").map(Int.init),
                      let to = number("to").map(Int.init),
                      let next = FilterStackCore.move(from: from, to: to, in: stack) else {
                    return false
                }
                document.setLayerProFilters(id: id, filters: next)
                return true
            case "toggle":
                guard let index = number("index").map(Int.init) ?? number("at").map(Int.init),
                      let next = FilterStackCore.toggle(at: index, in: stack) else {
                    return false
                }
                document.setLayerProFilters(id: id, filters: next)
                return true
            default:
                return false
            }
        case "select":
            return applySelection(params, to: document, rect: rect("rect"),
                                  point: point("at"),
                                  number: number)
        case "text":
            guard let text = params["text"] as? String, !text.isEmpty else { return false }
            let anchor = point("at") ?? CGPoint(x: 20, y: 20)
            var spec = ImageTextSpec(text: text, anchorX: Double(anchor.x),
                                     anchorY: Double(anchor.y))
            if let value = number("size") { spec.fontSize = value }
            if let value = params["font"] as? String { spec.fontName = value }
            if let value = params["weight"] as? String { spec.weight = value }
            if let value = params["align"] as? String { spec.alignment = value }
            if let value = params["color"] as? String { spec.colorHex = value }
            _ = document.addTextLayer(spec: spec)
            return true
        case "shape":
            guard let from = point("from"), let to = point("to") else { return false }
            var spec = ImageShapeSpec(kind: (params["kind"] as? String) ?? "rectangle",
                                      fromX: Double(from.x), fromY: Double(from.y),
                                      toX: Double(to.x), toY: Double(to.y))
            if let value = params["stroke"] as? String { spec.strokeHex = value }
            spec.fillHex = params["fill"] as? String
            if let value = number("width") { spec.lineWidth = value }
            if let value = number("cornerRadius") { spec.cornerRadius = value }
            spec.dashed = (params["dashed"] as? Bool) ?? false
            _ = document.addShapeLayer(spec: spec)
            return true
        case "transform":
            guard let layer = document.activeLayer else { return false }
            document.beginContinuousEdit("Transform")
            if (params["reset"] as? Bool) == true {
                document.setLayerOffset(layer.id, .zero)
                document.setLayerScale(layer.id, 1)
                document.setLayerRotation(layer.id, 0)
                document.setLayerSkew(layer.id, x: 0, y: 0, record: false)
            }
            if let dx = number("dx"), let dy = number("dy") {
                let current = document.layers.first { $0.id == layer.id }?.offset ?? .zero
                document.setLayerOffset(layer.id,
                    CGSize(width: current.width + CGFloat(dx),
                           height: current.height + CGFloat(dy)))
            }
            if let value = number("scale") { document.setLayerScale(layer.id, value) }
            if let value = number("rotation") { document.setLayerRotation(layer.id, value) }
            if number("skewX") != nil || number("skewY") != nil {
                document.setLayerSkew(layer.id, x: number("skewX"),
                                      y: number("skewY"), record: false)
            }
            return true
        case "layer":
            guard let op = (params["op"] as? String)?.lowercased(),
                  let layer = document.activeLayer else { return false }
            switch op {
            case "add": _ = document.addLayer(); return true
            case "duplicate": document.duplicateActiveLayer(); return true
            case "delete": document.deleteActiveLayer(); return true
            case "merge": document.mergeDown(); return true
            case "flatten": document.flattenLayers(); return true
            case "opacity":
                if let value = number("opacity") {
                    document.setLayerOpacity(layer.id, opacity: value)
                    return true
                }
                return false
            case "blend":
                guard let raw = (params["blend"] as? String)?.lowercased(),
                      let blend = ImageEditorBlend.allCases.first(where: {
                          $0.rawValue.lowercased() == raw
                      }) else { return false }
                document.setLayerBlend(layer.id, blend: blend)
                return true
            default:
                return false
            }
        case "brush", "stroke", "eraser":
            return applyStroke(params, to: document, erase: action == "eraser",
                               point: point)
        case "move":
            if let dx = number("dx"), let dy = number("dy") {
                document.nudgeActiveLayer(dx: CGFloat(dx), dy: CGFloat(dy))
                return true
            }
            return false
        case "place":
            guard let path = params["path"] as? String else { return false }
            let url = URL(fileURLWithPath: path)
            if LargeImageGuard.needsPrompt(for: url) {
                // 大图回放也要过护栏（v0.8.91 件 14）：这里只能异步问，不阻塞回放。
                Task { @MainActor in await LargeImageGuard.place(from: url, into: document) }
                return true
            }
            guard let image = ImageTransforms.load(from: url),
                  let layerID = document.placeImage(image, name: url.lastPathComponent)
            else { return false }
            _ = layerID
            return true
        default:
            // 液化/修饰/人像/增强/内容填充/透视/抠图：记录但不回放（慢或黑箱）。
            return false
        }
    }

    private static func applySelection(_ params: [String: Any],
                                       to document: ImageEditorDocument,
                                       rect: CGRect?, point: CGPoint?,
                                       number: (String) -> Double?) -> Bool {
        let kind = (params["kind"] as? String)?.lowercased() ?? "rect"
        let combine = ImageEditorRaster.SelectionCombine(
            rawValue: (params["mode"] as? String)?.lowercased() ?? "replace") ?? .replace
        let feather = number("feather") ?? 0
        switch kind {
        case "clear", "none", "deselect":
            document.clearSelection()
            return true
        case "all":
            document.selectAll()
            return true
        case "invert":
            document.invertSelection()
            return true
        case "rect", "ellipse":
            guard let rect else { return false }
            document.setSelectionRect(rect, ellipse: kind == "ellipse",
                                      feather: feather, combine: combine)
            return true
        case "lasso":
            guard let raw = params["points"] as? [Any], raw.count >= 3 else { return false }
            let points: [CGPoint] = raw.compactMap { entry in
                guard let pair = entry as? [Any], pair.count >= 2 else { return nil }
                func value(_ any: Any) -> Double? {
                    if let d = any as? Double { return d }
                    if let n = any as? NSNumber { return n.doubleValue }
                    if let s = any as? String { return Double(s) }
                    return nil
                }
                guard let x = value(pair[0]), let y = value(pair[1]) else { return nil }
                return CGPoint(x: x, y: y)
            }
            guard points.count == raw.count,
                  let mask = ImageEditorRaster.polygonMask(points: points,
                                                           size: document.canvasSize,
                                                           feather: 0) else { return false }
            document.setSelectionMask(mask, feather: feather, combine: combine)
            return true
        case "color", "colorrange":
            guard let composite = document.composite() else { return false }
            var target: CGColor?
            if let hex = params["color"] as? String {
                target = ImageEditorRaster.color(from: hex)
            } else if let point {
                target = ImageEditorRaster.sampleColor(composite, at: point)
            }
            guard let target,
                  let ns = NSColor(cgColor: target)?.usingColorSpace(.sRGB),
                  let mask = ImageSelectionRange.colorRangeMask(
                      image: composite,
                      target: (Double(ns.redComponent), Double(ns.greenComponent),
                               Double(ns.blueComponent)),
                      tolerance: (number("tolerance") ?? 32) / 255) else { return false }
            document.setSelectionMask(mask, feather: feather, combine: combine)
            return true
        case "luminance", "luminosity":
            guard let composite = document.composite(),
                  let bounds = ImageSelectionRange.luminanceBounds(
                      band: (params["band"] as? String) ?? "midtones") else { return false }
            let low = number("low").map { $0 / 255 } ?? bounds.low
            let high = number("high").map { $0 / 255 } ?? bounds.high
            guard let mask = ImageSelectionRange.luminanceMask(image: composite,
                                                               low: low, high: high)
            else { return false }
            document.setSelectionMask(mask, feather: feather, combine: combine)
            return true
        default:
            return false
        }
    }

    private static func applyStroke(_ params: [String: Any],
                                    to document: ImageEditorDocument,
                                    erase: Bool,
                                    point: (String) -> CGPoint?) -> Bool {
        guard let raw = params["points"] as? [Any], !raw.isEmpty else { return false }
        let points: [CGPoint] = raw.compactMap { entry in
            guard let pair = entry as? [Any], pair.count >= 2 else { return nil }
            func value(_ any: Any) -> Double? {
                if let d = any as? Double { return d }
                if let n = any as? NSNumber { return n.doubleValue }
                if let s = any as? String { return Double(s) }
                return nil
            }
            guard let x = value(pair[0]), let y = value(pair[1]) else { return nil }
            return CGPoint(x: x, y: y)
        }
        guard points.count == raw.count else { return false }
        let size = Double((params["size"] as? NSNumber)?.doubleValue ?? 30)
        let opacity = Double((params["opacity"] as? NSNumber)?.doubleValue ?? 1)
        let hardness = Double((params["hardness"] as? NSNumber)?.doubleValue ?? 0.8)
        let colorHex = (params["color"] as? String) ?? "#FF0000"
        let spacing = Double((params["spacing"] as? NSNumber)?.doubleValue ?? 0.25)
        let flow = Double((params["flow"] as? NSNumber)?.doubleValue ?? 1)
        let roundness = Double((params["roundness"] as? NSNumber)?.doubleValue ?? 1)
        let angle = Double((params["angle"] as? NSNumber)?.doubleValue ?? 0)
        let pressures = (params["pressures"] as? [Any])?.compactMap { entry -> CGFloat? in
            if let d = entry as? Double { return CGFloat(d) }
            if let n = entry as? NSNumber { return CGFloat(n.doubleValue) }
            return nil
        }
        document.bakeActiveLayerGeometry()
        document.bakeActiveLayerEffects()
        guard let bitmap = document.activeBitmap,
              let color = ImageEditorRaster.color(from: colorHex),
              let output = ImageEditorRaster.stroke(
                  bitmap, points: points, size: CGFloat(size), color: color,
                  opacity: CGFloat(opacity), hardness: CGFloat(hardness),
                  erase: erase, clipMask: document.selectionMaskImage(),
                  contentOffset: document.activeLayerOffset,
                  spacing: CGFloat(spacing), flow: CGFloat(flow),
                  roundness: CGFloat(roundness), angle: CGFloat(angle),
                  pressures: pressures) else { return false }
        document.replaceActiveBitmap(output, title: erase ? "Erase" : "Brush")
        return true
    }

    /// 对比图（contact sheet，v0.8.86 批 3 件 10）：把多张结果按网格拼一张，
    /// 进产物中心给人一眼看批量效果。cell = 单元格最长边，gap = 间隔。
    static func contactSheet(paths: [String], output: URL,
                             cell: Int = 320, cols: Int = 3) -> Bool {
        let images = paths.compactMap { ImageTransforms.load(from: URL(fileURLWithPath: $0)) }
        guard !images.isEmpty else { return false }
        let columns = max(1, min(cols, images.count))
        let rows = (images.count + columns - 1) / columns
        let gap = 8
        let width = columns * cell + (columns + 1) * gap
        let height = rows * cell + (rows + 1) * gap
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: ImagePixelFormat.default.cgColorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        for (index, image) in images.enumerated() {
            let column = index % columns
            let row = index / columns
            let scale = min(Double(cell) / Double(image.width),
                            Double(cell) / Double(image.height))
            let drawW = Double(image.width) * scale
            let drawH = Double(image.height) * scale
            let x = Double(gap + column * (cell + gap)) + (Double(cell) - drawW) / 2
            // 行从顶部往下排：CG 原点在左下，换算 y。
            let y = Double(height - gap - (row + 1) * cell - row * gap) + (Double(cell) - drawH) / 2
            ctx.draw(image, in: CGRect(x: x, y: y, width: drawW, height: drawH))
        }
        guard let sheet = ctx.makeImage() else { return false }
        return (try? ImageTransforms.save(sheet, to: output, options: .default,
                                          sourceProperties: nil)) != nil
    }

    /// 文件夹回放（v1 同步，≤100 张）：逐张装载 → 依序回放 → 导出。
    static func replayFolder(folder: URL, steps: [[String: Any]],
                             outputDir: URL, format: String = "png",
                             limit: Int = 100) -> [String: Any] {
        let fm = FileManager.default
        let extensions: Set<String> = ["png", "jpg", "jpeg", "tif", "tiff",
                                       "heic", "psd"]
        guard let entries = try? fm.contentsOfDirectory(at: folder,
                                                        includingPropertiesForKeys: nil)
        else { return ["error": "folder not readable"] }
        let files = entries.filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .prefix(max(1, min(limit, 100)))
        guard !files.isEmpty else { return ["error": "no image files in folder"] }
        try? fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        var processed = 0
        var failures: [String] = []
        var skippedSteps = 0
        var outputs: [String] = []
        for file in files {
            guard let image = ImageTransforms.load(from: file) else {
                failures.append(file.lastPathComponent)
                continue
            }
            let document = ImageEditorDocument(image: image,
                                               name: file.lastPathComponent)
            for step in steps where apply(step, to: document) == false {
                skippedSteps += 1
            }
            guard let composite = document.composite() else {
                failures.append(file.lastPathComponent)
                continue
            }
            let outURL = outputDir.appendingPathComponent(
                file.deletingPathExtension().lastPathComponent + "." + format)
            do {
                try ImageTransforms.save(composite, to: outURL,
                                         options: .default, sourceProperties: nil)
                outputs.append(outURL.path)
                processed += 1
            } catch {
                failures.append(file.lastPathComponent)
            }
        }
        return ["ok": true, "processed": processed, "failed": failures,
                "skippedSteps": skippedSteps, "outputs": outputs]
    }
}
