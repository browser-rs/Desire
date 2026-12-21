import AppKit
import os
import CoreFoundation
import CoreGraphics
import Foundation
import SwiftUI

/// ImagePro 命令 API（v0.8.46）：UI、桥、Agent 共用同一套动作。
/// 所有坐标 = **base 像素（左上原点、y 向下）**，与缩放/平移无关。
/// 入口：`POST /image/edit`、Agent 工具 `editImage`。
@MainActor
enum ImageEditorCommands {

    // MARK: - 入口

    /// 统一入口：先执行，成功后把可回放动作记进动作流（v0.8.86 批 3）。
    static func apply(_ body: [String: Any],
                      session: ImageEditorSession?) async -> [String: Any] {
        let result = await applyDispatch(body, session: session)
        if result["error"] == nil, let session,
           let action = (body["action"] as? String)?.lowercased() {
            ImageActionReplay.record(action: action, body: body,
                                     document: session.document)
        }
        return result
    }

    private static func applyDispatch(_ body: [String: Any],
                                      session: ImageEditorSession?) async -> [String: Any] {
        guard let session else {
            // 两种情况共用：① 根本没有打开的编辑器；② 显式给了 session/file
            // 但没匹配到（resolve 刻意不回落 active，防止静默改错文档）。
            return ["error": "No matching image editor. Omit file/session to target " +
                    "the active editor, or list open editors via /image/state (sessions)."]
        }
        guard let action = (body["action"] as? String)?.lowercased(), !action.isEmpty else {
            return ["error": "Missing action. See /image/edit for supported actions."]
        }
        let document = session.document
        if document.isActiveLayerLocked,
           ["brush", "stroke", "eraser", "shape", "fill", "mosaic",
            "move", "retouch"].contains(action) {
            return ["error": "Layer is locked"]
        }
        do {
            switch action {
            case "state":
                return state(session)
            case "actions":
                // 动作流（v0.8.86 批 3）：list / export / clear / replayfolder。
                let op = (body["op"] as? String)?.lowercased() ?? "list"
                switch op {
                case "list":
                    return ["ok": true, "count": document.replaySteps.count,
                            "steps": document.replaySteps.map {
                                ["action": $0["action"] ?? ""] as [String: Any]
                            }]
                case "clear":
                    document.clearReplay()
                    return ["ok": true, "count": 0]
                case "export":
                    guard let path = body["path"] as? String, !path.isEmpty else {
                        return ["error": "actions export needs path"]
                    }
                    let payload: [String: Any] = ["version": 1,
                                                  "steps": document.replaySteps]
                    guard let data = try? JSONSerialization.data(
                        withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
                    else { return ["error": "actions encode failed"] }
                    do {
                        try data.write(to: URL(fileURLWithPath: path))
                    } catch {
                        return ["error": "actions write failed: \(error.localizedDescription)"]
                    }
                    return ["ok": true, "path": path,
                            "count": document.replaySteps.count]
                case "replayfolder":
                    guard let folder = body["folder"] as? String,
                          let output = body["output"] as? String else {
                        return ["error": "replayfolder needs folder and output"]
                    }
                    var steps = document.replaySteps
                    if let stepsPath = body["stepsPath"] as? String,
                       let data = try? Data(contentsOf: URL(fileURLWithPath: stepsPath)),
                       let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let loaded = payload["steps"] as? [[String: Any]] {
                        steps = loaded
                    }
                    guard !steps.isEmpty else {
                        return ["error": "no recorded actions to replay"]
                    }
                    let summary = ImageActionReplay.replayFolder(
                        folder: URL(fileURLWithPath: (folder as NSString).expandingTildeInPath),
                        steps: steps,
                        outputDir: URL(fileURLWithPath: (output as NSString).expandingTildeInPath),
                        format: (body["format"] as? String) ?? "png")
                    return summary
                case "contactsheet":
                    guard let output = body["output"] as? String,
                          let paths = body["paths"] as? [String], !paths.isEmpty else {
                        return ["error": "contactsheet needs paths and output"]
                    }
                    let ok = ImageActionReplay.contactSheet(
                        paths: paths,
                        output: URL(fileURLWithPath: (output as NSString).expandingTildeInPath),
                        cell: Int(Self.number(body["cell"]) ?? 320),
                        cols: Int(Self.number(body["cols"]) ?? 3))
                    return ["ok": ok, "output": output]
                default:
                    return ["error": "actions op must be list|export|clear|replayfolder|contactsheet"]
                }
            case "load", "openfile":
                // 同会话换图（v0.8.87 胶片条/命令）：保留会话、清撤销与动作流。
                guard let path = body["path"] as? String, !path.isEmpty else {
                    return ["error": "load needs path"]
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                guard FileManager.default.fileExists(atPath: url.path) else {
                    return ["error": "file not found"]
                }
                let ok = session.loadFile(url)
                return ["ok": ok, "file": url.path, "name": url.lastPathComponent]
            case "project":
                let op = (body["op"] as? String)?.lowercased() ?? "save"
                guard let path = body["path"] as? String, !path.isEmpty else {
                    return ["error": "project needs path"]
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                switch op {
                case "save":
                    let outcome = session.saveProjectOutcome(to: url)
                    var out = outcome.bridgeJSON
                    out["path"] = url.path
                    return out
                case "open":
                    let ok = session.openProject(from: url)
                    return ["ok": ok, "path": url.path]
                case "recover":
                    return ImageProjectPackageService.recover(
                        path: url.path, confirm: body["confirm"] as? Bool ?? false)
                case "audit":
                    return ImageProjectAuditService.audit(path: url.path)
                case "collect":
                    guard let output = body["output"] as? String, !output.isEmpty else {
                        return ["error": "project collect needs output"]
                    }
                    return ImageProjectAuditService.collect(
                        path: url.path, output: output,
                        acceptChanged: body["acceptChanged"] as? Bool ?? false)
                default:
                    return ["error": "project op must be save|open|audit|collect|recover"]
                }
            case "settool", "tool":
                guard let name = body["tool"] as? String,
                      let tool = ImageEditorTool(rawValue: name.lowercased()) else {
                    return ["error": "Unknown tool"]
                }
                session.tool = tool
                return ["ok": true, "tool": tool.rawValue]
            case "brushpreset":
                return brushPreset(body, session: session)
            case "brush", "stroke":
                guard let raw = body["points"] as? [[Any]],
                      let points = Self.points(raw) else {
                    return ["error": "brush needs points: [[x,y], ...]"]
                }
                return try brush(points: points, body: body, session: session, document: document)
            case "eraser":
                guard let raw = body["points"] as? [[Any]],
                      let points = Self.points(raw) else {
                    return ["error": "eraser needs points: [[x,y], ...]"]
                }
                return try brush(points: points, body: body, session: session,
                                 document: document, erase: true)
            case "liquify":
                guard let raw = body["points"] as? [[Any]],
                      let points = Self.points(raw) else {
                    return ["error": "liquify needs points: [[x,y], ...]"]
                }
                return liquify(points: points, body: body, session: session,
                               document: document)
            case "perspective":
                // 透视校正（v0.8.54 批 8；v0.9.5 补 autoDetect + 四角校验）：
                // 4 角（[x,y]，任意顺序会被归一化为 TL/TR/BL/BR）→
                // CIPerspectiveCorrection 拉直 → 裁剪到校正后范围。
                let corners: [CGPoint]
                if (body["autoDetect"] as? Bool) == true {
                    guard let image = document.composite(),
                          let detected = PerspectiveDetector.detect(in: image) else {
                        return ["error": "No document rectangle detected — drag the corners manually"]
                    }
                    corners = detected
                } else {
                    guard let cornersRaw = body["corners"] as? [[Any]],
                          cornersRaw.count == 4 else {
                        return ["error": "perspective needs corners: [[x,y]×4] (TL/TR/BL/BR) or autoDetect:true"]
                    }
                    let rawCorners: [CGPoint] = cornersRaw.map { raw in
                        let x = Self.number(raw.count > 0 ? raw[0] : nil).map { CGFloat($0) } ?? 0
                        let y = Self.number(raw.count > 1 ? raw[1] : nil).map { CGFloat($0) } ?? 0
                        return CGPoint(x: x, y: y)
                    }
                    guard let ordered = PerspectiveCore.order(rawCorners) else {
                        return ["error": "perspective needs four corners"]
                    }
                    corners = ordered
                }
                if let issue = PerspectiveCore.issue(corners: corners,
                                                     size: document.canvasSize) {
                    switch issue {
                    case .concave:
                        return ["error": "corners must form a convex quadrilateral"]
                    case .outOfBounds:
                        return ["error": "corners must stay inside the image"]
                    case .degenerate:
                        return ["error": "corners are too close together or collinear"]
                    case .count:
                        return ["error": "perspective needs four corners"]
                    }
                }
                document.bakeActiveLayerGeometry()
                document.bakeActiveLayerEffects()
                guard let bitmap = document.activeBitmap else {
                    return ["error": "No active layer"]
                }
                let ciInput = CIImage(cgImage: bitmap)
                guard let filter = CIFilter(name: "CIPerspectiveCorrection") else {
                    return ["error": "CIPerspectiveCorrection unavailable"]
                }
                filter.setValue(ciInput, forKey: kCIInputImageKey)
                filter.setValue(CIVector(cgPoint: corners[0]), forKey: "inputTopLeft")
                filter.setValue(CIVector(cgPoint: corners[1]), forKey: "inputTopRight")
                filter.setValue(CIVector(cgPoint: corners[2]), forKey: "inputBottomLeft")
                filter.setValue(CIVector(cgPoint: corners[3]), forKey: "inputBottomRight")
                guard let output = filter.outputImage,
                      let rectified = ImagePipelineRenderer.context.createCGImage(
                        output, from: output.extent.integral),
                      // CIPerspectiveCorrection 的输出原点在左下；CGImage 直接
                      // 渲染出来是上下翻转的，先翻回左上原点（v0.9.5 实测）。
                      let rendered = ImageTransforms.flipped(rectified, horizontal: false) else {
                    return ["error": "perspective correction failed"]
                }
                document.replaceActiveBitmapAndResizeCanvas(rendered, title: "Perspective")
                let cornerText = corners.map { point in
                    "[\(Int(point.x)),\(Int(point.y))]"
                }.joined(separator: " ")
                return ["ok": true, "corners": cornerText]
            case "shape":
                return try shape(body: body, session: session, document: document)
            case "shapeboolean":
                // 矢量形状布尔（v0.9.23 ⑥-1）：结果烘焙成新 path 形状，源形状隐藏。
                let rawOp = (body["op"] as? String ?? "").lowercased()
                guard let op = ShapeBooleanCore.Operation(rawValue: rawOp) else {
                    return ["error": "shapeboolean needs op: union | subtract | intersect | exclude"]
                }
                if let rawIDs = body["ids"] as? [String] {
                    let ids = rawIDs.compactMap { UUID(uuidString: $0) }
                    guard ids.count == 2 else {
                        return ["error": "shapeboolean needs ids:[a,b]"]
                    }
                    document.selectLayer(ids[0])
                    document.selectLayer(ids[1], extending: true)
                }
                guard document.canBooleanSelectedLayers else {
                    return ["error": "select exactly two rectangle/ellipse shape layers"]
                }
                guard let newID = document.applyShapeBoolean(operation: op) else {
                    return ["error": "shapeboolean produced an empty result"]
                }
                return ["ok": true, "layer": newID.uuidString, "op": op.rawValue]
            case "text":
                return try text(body: body, session: session, document: document)
            case "textstyle":
                return textStyle(body: body, session: session, document: document)
            case "fill":
                return try fill(body: body, document: document)
            case "mosaic":
                return try mosaic(body: body, document: document)
            case "setclonesample":
                guard let at = Self.point(body["at"]) else { return ["error": "needs at:[x,y]"] }
                session.cloneSample = at
                return ["ok": true]
            case "gradient":
                guard let from = Self.point(body["from"]), let to = Self.point(body["to"]) else {
                    return ["error": "gradient needs from:[x,y] and to:[x,y]"]
                }
                document.bakeActiveLayerGeometry()
                document.bakeActiveLayerEffects()
                guard let bitmap = document.activeBitmap else { return ["error": "No active layer"] }
                let start = (body["start"] as? String).flatMap { ImageEditorRaster.color(from: $0) }
                    ?? ImageEditorRaster.color(from: NSColor(session.primaryColor))
                let end = (body["end"] as? String).flatMap { ImageEditorRaster.color(from: $0) }
                    ?? ImageEditorRaster.color(from: NSColor(session.secondaryColor))
                let radial = (body["radial"] as? Bool) ?? session.gradientRadial
                let mask = document.selectionMaskImage()
                guard let output = ImageEditorRaster.drawGradient(
                    bitmap, from: from, to: to, colors: [start, end], radial: radial,
                    clipMask: mask, contentOffset: document.activeLayerOffset) else {
                    return ["error": "gradient failed"]
                }
                document.replaceActiveBitmap(output, title: String(localized: "Gradient"))
                return ["ok": true]
            case "retouch":
                guard let rawMode = (body["mode"] as? String)?.lowercased(),
                      let mode = ImageRetouchMode(rawValue: rawMode) else {
                    return ["error": "retouch needs mode: clone|heal|dodge|burn|blur|sharpen|smudge"]
                }
                guard let raw = body["points"] as? [[Any]], let pts = Self.points(raw),
                      pts.isEmpty == false else {
                    return ["error": "retouch needs points: [[x,y], ...]"]
                }
                session.retouchMode = mode
                session.tool = .retouch
                document.bakeActiveLayerGeometry()
                document.bakeActiveLayerEffects()
                guard let bitmap = document.activeBitmap else { return ["error": "No active layer"] }
                let size = Self.number(body["size"]).map { CGFloat($0) } ?? session.brushSize
                let strength = Self.number(body["strength"]) ?? session.retouchStrength
                let sample = Self.point(body["sample"])
                var current = bitmap
                let first = pts[0]
                var previousPoint: CGPoint?
                for p in pts {
                    var source: CGPoint?
                    if mode == .smudge {
                        // 涂抹的源 = 上一落章点（不传 sample 也能工作）。
                        source = previousPoint
                    } else if let sample {
                        source = CGPoint(x: sample.x + (p.x - first.x),
                                         y: sample.y + (p.y - first.y))
                    }
                    if let next = ImageEditorRaster.retouch(current, mode: mode, at: p,
                                                            radius: max(1, size / 2),
                                                            strength: strength,
                                                            source: source) {
                        current = next
                    }
                    previousPoint = p
                }
                document.replaceActiveBitmap(current, title: mode.localizedTitle)
                return ["ok": true, "points": pts.count]
            case "dumpsubject":
                guard let path = body["path"] as? String else {
                    return ["error": "dumpsubject needs path"]
                }
                document.bakeActiveLayerGeometry()
                document.bakeActiveLayerEffects()
                guard let bitmap = document.activeBitmap else { return ["error": "No active layer"] }
                guard let mask = await ImageAICore.subjectMask(bitmap) else {
                    return ["error": "no mask"]
                }
                guard let data = NSBitmapImageRep(cgImage: mask)
                    .representation(using: .png, properties: [:]) else {
                    return ["error": "encode failed"]
                }
                try data.write(to: URL(fileURLWithPath: path))
                let bounds = ImageEditorRaster.maskBounds(mask)
                return ["ok": true, "path": path,
                        "width": mask.width, "height": mask.height,
                        "bounds": bounds.map {
                            [Double($0.minX), Double($0.minY),
                             Double($0.width), Double($0.height)] } ?? []]
            case "cutout":
                let mode = (body["mode"] as? String)?.lowercased() ?? "erase"
                document.bakeActiveLayerGeometry()
                document.bakeActiveLayerEffects()
                guard let bitmap = document.activeBitmap else { return ["error": "No active layer"] }
                guard let mask = await ImageAICore.subjectMask(bitmap) else {
                    return ["error": "No subject found (subject lifting returned no mask)"]
                }
                // 空蒙版（全黑）也要按"无主体"处理：否则会把整层擦成透明。
                guard let subjectBounds = ImageEditorRaster.maskBounds(mask),
                      subjectBounds.width >= 4, subjectBounds.height >= 4 else {
                    return ["error": "No subject found (empty mask)"]
                }
                guard let cut = ImageAICore.cutout(image: bitmap, mask: mask,
                                                   background: nil) else {
                    return ["error": "cutout failed"]
                }
                if mode == "layer" {
                    document.placeImage(cut, name: "Subject")
                } else {
                    document.replaceActiveBitmap(cut, title: "Remove Background")
                }
                return ["ok": true, "mode": mode]
            case "mask":
                // 蒙版工作台（v0.9.3 件 6-1）：选区/主体/色彩范围/亮度范围 →
                // 活动层蒙版或新图层，支持羽化与精修。蒙版源与 select 共用。
                let source = (body["source"] as? String ?? "selection").lowercased()
                let target = (body["target"] as? String ?? "layerMask").lowercased()
                guard ["selection", "subject", "color", "luminance"].contains(source) else {
                    return ["error": "mask source must be selection|subject|color|luminance"]
                }
                guard ["layermask", "newlayer"].contains(target) else {
                    return ["error": "mask target must be layerMask|newLayer"]
                }
                document.bakeActiveLayerGeometry()
                document.bakeActiveLayerEffects()
                let canvasSize = document.canvasSize
                var sourceMask: CGImage?
                switch source {
                case "selection":
                    sourceMask = document.selectionMaskImage()
                    if sourceMask == nil {
                        return ["error": "mask source=selection needs an active selection"]
                    }
                case "subject":
                    guard let composite = document.composite(),
                          let mask = await ImageAICore.subjectMask(composite) else {
                        return ["error": "No subject found (subject lifting returned no mask)"]
                    }
                    sourceMask = mask
                case "color":
                    guard let composite = document.composite() else {
                        return ["error": "No image to sample"]
                    }
                    var targetColor: CGColor?
                    if let hex = body["color"] as? String {
                        targetColor = ImageEditorRaster.color(from: hex)
                    } else if let at = Self.point(body["at"]) {
                        targetColor = ImageEditorRaster.sampleColor(composite, at: at)
                    }
                    guard let color = targetColor else {
                        return ["error": "mask source=color needs color hex or at:[x,y]"]
                    }
                    let ns = NSColor(cgColor: color)?.usingColorSpace(.sRGB) ?? .black
                    let tolerance = (Self.number(body["tolerance"]) ?? 32) / 255
                    guard let mask = ImageSelectionRange.colorRangeMask(
                        image: composite,
                        target: (Double(ns.redComponent), Double(ns.greenComponent),
                                 Double(ns.blueComponent)),
                        tolerance: tolerance) else {
                        return ["error": "color range failed"]
                    }
                    sourceMask = mask
                default: // luminance
                    guard let composite = document.composite() else {
                        return ["error": "No image to scan"]
                    }
                    let band = (body["band"] as? String) ?? "midtones"
                    guard let bounds = ImageSelectionRange.luminanceBounds(band: band) else {
                        return ["error": "luminance band must be shadows|midtones|highlights"]
                    }
                    let low = Self.number(body["low"]).map { $0 / 255 } ?? bounds.low
                    let high = Self.number(body["high"]).map { $0 / 255 } ?? bounds.high
                    guard let mask = ImageSelectionRange.luminanceMask(
                        image: composite, low: low, high: high) else {
                        return ["error": "luminance range failed"]
                    }
                    sourceMask = mask
                }
                guard var mask = sourceMask else {
                    return ["error": "mask source produced no mask"]
                }
                guard let bounds = ImageEditorRaster.maskBounds(mask),
                      bounds.width >= 2, bounds.height >= 2 else {
                    return ["error": "mask is empty — nothing to apply"]
                }
                var parameters = ImageMaskRefinement.Parameters()
                parameters.feather = min(20, max(0, Self.number(body["feather"]) ?? 0))
                parameters.radius = min(40, max(0, Self.number(body["radius"]) ?? 0))
                parameters.smooth = min(10, max(0, Self.number(body["smooth"]) ?? 0))
                parameters.contrast = min(1, max(-1, Self.number(body["contrast"]) ?? 0))
                parameters.shift = min(1, max(-1, Self.number(body["shift"]) ?? 0))
                let outputW = Int(canvasSize.width.rounded())
                let outputH = Int(canvasSize.height.rounded())
                if parameters.isActive {
                    let result = ImageMaskRefinement.refine(
                        mask: mask, guide: document.composite(), parameters: parameters,
                        previewMaxSide: 1536,
                        outputSize: CGSize(width: outputW, height: outputH))
                    guard let refined = result.mask else { return ["error": "mask refine failed"] }
                    mask = refined
                }
                if mask.width != outputW || mask.height != outputH {
                    guard let scaled = ImageMaskRefinement.upscaled(mask, width: outputW,
                                                                    height: outputH) else {
                        return ["error": "mask resize failed"]
                    }
                    mask = scaled
                }
                if target == "layermask" {
                    guard document.applyRefinedLayerMask(mask) else {
                        return ["error": "Active layer must match the canvas to take a mask — use target=newLayer"]
                    }
                } else {
                    guard let image = document.composite() else {
                        return ["error": "Could not render the layer"]
                    }
                    guard document.addRefinedLayer(bitmap: image, mask: mask,
                                                   name: "Masked") != nil else {
                        return ["error": "Could not add the masked layer"]
                    }
                }
                document.clearSelection()
                return ["ok": true, "source": source,
                        "target": target == "layermask" ? "layerMask" : "newLayer",
                        "feather": parameters.feather, "refined": parameters.isActive,
                        "bounds": [Double(bounds.minX), Double(bounds.minY),
                                   Double(bounds.width), Double(bounds.height)]]
            case "vectormask":
                // 矢量路径蒙版（v0.9.18 ⑥-1）：归一化闭合路径（左上原点）。
                guard let layer = document.activeLayer else {
                    return ["error": "vectormask needs an active layer"]
                }
                if body["clear"] as? Bool == true || body["points"] == nil {
                    guard document.setVectorMask(nil, for: layer.id) else {
                        return ["error": "layer not found"]
                    }
                    return ["ok": true, "vectorMask": NSNull()]
                }
                guard let raw = body["points"] as? [Any] else {
                    return ["error": "points must be an array of {x,y}"]
                }
                var points: [CGPoint] = []
                for item in raw {
                    if let dict = item as? [String: Any],
                       let x = (dict["x"] as? NSNumber)?.doubleValue,
                       let y = (dict["y"] as? NSNumber)?.doubleValue {
                        points.append(CGPoint(x: x, y: y))
                    } else if let pair = item as? [Any], pair.count == 2,
                              let x = (pair[0] as? NSNumber)?.doubleValue,
                              let y = (pair[1] as? NSNumber)?.doubleValue {
                        points.append(CGPoint(x: x, y: y))
                    } else {
                        return ["error": "each point needs numeric x and y"]
                    }
                }
                let mask = VectorMaskCore.Mask(
                    points: points,
                    feather: min(200, max(0, Self.number(body["feather"]) ?? 0)),
                    inverted: body["invert"] as? Bool ?? false)
                guard document.setVectorMask(mask, for: layer.id) else {
                    return ["error": "invalid path (3–64 finite points, non-zero area)"]
                }
                let saved = document.activeLayer?.vectorMask
                return ["ok": true, "vectorMask": saved.map {
                    ["points": $0.points.count, "feather": $0.feather,
                     "inverted": $0.inverted] as [String: Any]
                } ?? NSNull()]
            case "extractframe":
                guard let path = body["path"] as? String else {
                    return ["error": "extractframe needs path"]
                }
                let time = Self.number(body["time"]) ?? 1.0
                let result = ImageEditorVideo.extractFrame(from: path, time: time)
                if let error = result.error { return ["error": error] }
                guard let image = result.image else { return ["error": "no frame"] }
                document.placeImage(image, name: (path as NSString).lastPathComponent)
                if let export = body["output"] as? String,
                   let data = NSBitmapImageRep(cgImage: image)
                    .representation(using: .png, properties: [:]) {
                    try? data.write(to: URL(fileURLWithPath:
                        (export as NSString).expandingTildeInPath))
                }
                return ["ok": true, "width": image.width, "height": image.height]
            case "place":
                // 大图先问（v0.8.91 件 14）：确认框挂着时这个请求会等到用户/桥回答。
                guard let path = body["path"] as? String else {
                    return ["error": "place needs a readable image path"]
                }
                let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                guard FileManager.default.fileExists(atPath: url.path) else { return ["error": "file not found"] }
                guard let layerID = await LargeImageGuard.place(from: url, into: document) else {
                    return ["error": "place needs a readable image path", "cancelled": true]
                }
                if body["smart"] as? Bool == true,
                   let data = try? Data(contentsOf: url),
                   let image = NSImage(contentsOf: url),
                   let source = LayerSourceCore.makeEmbedded(
                    data: data, fileName: url.lastPathComponent,
                    pixelWidth: Int(image.size.width),
                    pixelHeight: Int(image.size.height)) {
                    document.setLayerSource(layerID, source: source)
                }
                return ["ok": true, "layers": document.layers.count,
                        "smart": document.layers.first(where: { $0.id == layerID })?.isSmartObject ?? false]
            case "template":
                let name = (body["name"] as? String)?.lowercased() ?? ""
                // 内置模板保持原路径；未命中再看自定义模板（UUID 或名称）。
                if let template = ImageEditorTemplate.all.first(where: {
                    $0.id == name || $0.name.lowercased().contains(name)
                }), name.isEmpty == false {
                    // 大图护栏（v0.8.91 件 14）：大画布先过确认框，被拒/取消如实回。
                    guard await session.makeNewDocument(size: template.size, name: template.name) else {
                        return ["ok": false, "cancelled": true]
                    }
                    return ["ok": true, "width": template.width, "height": template.height]
                }
                if name.isEmpty == false {
                    let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let custom = ImageTemplateStore.shared.templates.first(where: {
                        $0.id.uuidString.lowercased() == query
                            || $0.name.lowercased() == query
                    }) {
                        return await ImageTemplateService.applyTemplateToNewDocument(
                            custom, session: session)
                    }
                }
                return ["error": "unknown template '\(name)'. Options: "
                    + ImageEditorTemplate.all.map(\.id).joined(separator: ", ")]
            case "savetemplate":
                guard let rawName = body["name"] as? String else {
                    return ["error": "savetemplate needs name"]
                }
                let saved = ImageTemplateService.captureCurrentDocument(
                    session: session, name: rawName)
                if saved["ok"] as? Bool == true { return saved }
                let code = saved["code"] as? String ?? "invalid-template"
                return ["error": "Error: \(code)", "code": code]
            case "newdoc":
                let w = Self.number(body["width"]) ?? 1280
                let h = Self.number(body["height"]) ?? 720
                let name = (body["name"] as? String) ?? "Untitled"
                // 大图护栏（v0.8.91 件 14）：超过 100MP 先确认，超过 250MP 不建。
                guard await session.makeNewDocument(size: CGSize(width: w, height: h), name: name) else {
                    return ["ok": false, "cancelled": true,
                            "error": "canvas is too large (the limit is 250 megapixels) or the prompt was cancelled"]
                }
                return ["ok": true, "width": Int(session.canvasSize.width),
                        "height": Int(session.canvasSize.height)]
            case "canvassize":
                guard let w = Self.number(body["width"]),
                      let h = Self.number(body["height"]) else {
                    return ["error": "canvassize needs width and height"]
                }
                // 大图护栏（v0.9.3 件 6-2）：改画布与打开/新建走同一道确认。
                let targetPixels = Int(max(1, w.rounded())) * Int(max(1, h.rounded()))
                guard await LargeImageGuard.allowsCanvas(pixels: targetPixels) else {
                    return ["error": "canvas size cancelled by the large-image guard"]
                }
                document.resizeCanvas(to: CGSize(width: w, height: h))
                return ["ok": true, "width": Int(document.canvasSize.width),
                        "height": Int(document.canvasSize.height)]
            case "trimalpha":
                return await trimAlphaOp(body, session: session)
            case "setcrop":
                // 非破坏裁剪（v0.9.22 ⑥-1）：文档级 cropRect；传 null 还原。
                if body.keys.contains("rect") == false {
                    return ["error": "setcrop needs rect ([x,y,w,h]) or null"]
                }
                if body["rect"] is NSNull || body["rect"] == nil {
                    document.setCrop(nil)
                    document.recordReplay(action: "setcrop", params: ["rect": NSNull()])
                    return ["ok": true, "crop": NSNull(),
                            "cropRect": document.cropRect.map {
                ["x": $0.origin.x, "y": $0.origin.y,
                 "width": $0.size.width, "height": $0.size.height] as [String: Any]
            } ?? NSNull(),
            "width": Int(document.canvasSize.width),
                            "height": Int(document.canvasSize.height)]
                }
                guard let rect = Self.rect(body["rect"]) else {
                    return ["error": "setcrop needs rect: [x, y, width, height]"]
                }
                document.setCrop(rect)
                document.recordReplay(action: "setcrop",
                                      params: ["rect": [Double(rect.minX), Double(rect.minY),
                                                        Double(rect.width), Double(rect.height)]])
                return ["ok": true,
                        "crop": [Double(document.cropRect?.minX ?? 0),
                                 Double(document.cropRect?.minY ?? 0),
                                 Double(document.cropRect?.width ?? 0),
                                 Double(document.cropRect?.height ?? 0)],
                        "width": Int(document.canvasSize.width),
                        "height": Int(document.canvasSize.height),
                        "cropWidth": Int(document.cropRect?.width ?? document.canvasSize.width),
                        "cropHeight": Int(document.cropRect?.height ?? document.canvasSize.height)]
            case "flattencrop":
                let did = document.flattenCrop()
                return ["ok": did, "width": Int(document.canvasSize.width),
                        "height": Int(document.canvasSize.height)]
            case "crop":
                guard let rect = Self.rect(body["rect"]) else {
                    return ["error": "crop needs rect: [x, y, width, height]"]
                }
                // 拉直角度（v0.9.4 件 6-1）：与裁剪同一次 undo。
                let angle = min(45, max(-45, Self.number(body["angle"]) ?? 0))
                if abs(angle) > 0.01 {
                    guard document.straightenAndCrop(degrees: angle, to: rect) else {
                        return ["error": "straighten + crop failed (empty rect?)"]
                    }
                } else {
                    document.crop(to: rect)
                }
                return ["ok": true, "width": Int(document.canvasSize.width),
                        "height": Int(document.canvasSize.height)]
            case "resize":
                let w = Self.number(body["width"]).map { CGFloat($0) }
                let h = Self.number(body["height"]).map { CGFloat($0) }
                guard w != nil || h != nil else { return ["error": "resize needs width or height"] }
                let current = document.canvasSize
                let targetW = w ?? current.width * ((h ?? current.height) / current.height)
                let targetH = h ?? current.height * ((w ?? current.width) / current.width)
                // 放大才需要护栏（缩小不会增加常驻内存）；同一确认档/拒绝档。
                let targetPixels = Int(max(1, targetW.rounded())) * Int(max(1, targetH.rounded()))
                if targetPixels > Int(current.width * current.height) {
                    guard await LargeImageGuard.allowsCanvas(pixels: targetPixels) else {
                        return ["error": "resize cancelled by the large-image guard"]
                    }
                }
                document.resize(to: CGSize(width: targetW.rounded(), height: targetH.rounded()))
                return ["ok": true, "width": Int(document.canvasSize.width),
                        "height": Int(document.canvasSize.height)]
            case "rotate":
                let direction = (body["direction"] as? String)?.lowercased() ?? "cw"
                document.rotate(clockwise: direction != "ccw")
                return ["ok": true, "width": Int(document.canvasSize.width),
                        "height": Int(document.canvasSize.height)]
            case "move":
                let dx = Self.number(body["dx"]) ?? 0
                let dy = Self.number(body["dy"]) ?? 0
                document.nudgeActiveLayer(dx: CGFloat(dx), dy: CGFloat(dy))
                return ["ok": true, "dx": dx, "dy": dy]
            case "flip":
                let axis = (body["axis"] as? String)?.lowercased() ?? "h"
                document.flip(horizontal: axis != "v")
                return ["ok": true]
            case "batchjob":
                // 图片批处理后台 Job（v0.8.88 批 3 件 5）：start/status/cancel/list。
                let op = (body["op"] as? String)?.lowercased() ?? "status"
                switch op {
                case "start":
                    guard let folder = body["folder"] as? String, !folder.isEmpty,
                          let output = body["output"] as? String, !output.isEmpty else {
                        return ["error": "batchjob start needs folder and output"]
                    }
                    var steps = document.replaySteps
                    if let stepsPath = body["stepsPath"] as? String,
                       let data = try? Data(contentsOf: URL(fileURLWithPath: (stepsPath as NSString).expandingTildeInPath)),
                       let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let loaded = payload["steps"] as? [[String: Any]] {
                        steps = loaded
                    }
                    guard let id = ImageBatchJobStore.shared.start(
                        folder: URL(fileURLWithPath: (folder as NSString).expandingTildeInPath),
                        output: URL(fileURLWithPath: (output as NSString).expandingTildeInPath),
                        steps: steps,
                        format: (body["format"] as? String) ?? "png",
                        limit: Int(Self.number(body["limit"]) ?? 500)) else {
                        return ["error": "no recorded actions to replay"]
                    }
                    return ["ok": true, "id": id]
                case "status":
                    guard let id = body["id"] as? String,
                          let job = ImageBatchJobStore.shared.job(id: id) else {
                        return ["error": "batch job not found"]
                    }
                    return ["ok": true, "status": job.status,
                            "processed": job.processed, "total": job.total,
                            "failures": job.failures, "skippedSteps": job.skippedSteps,
                            "output": job.output, "manifest": job.manifestPath ?? ""]
                case "cancel":
                    guard let id = body["id"] as? String else {
                        return ["error": "batchjob cancel needs id"]
                    }
                    ImageBatchJobStore.shared.cancel(id: id)
                    return ["ok": true]
                case "list":
                    return ["ok": true, "jobs": ImageBatchJobStore.shared.jobs.map {
                        ["id": $0.id.uuidString, "status": $0.status,
                         "processed": $0.processed, "total": $0.total] as [String: Any]
                    }]
                default:
                    return ["error": "batchjob op must be start|status|cancel|list"]
                }
            case "exportpreset":
                // 导出预设（v0.8.88 批 2 件 8）：save/apply/list/delete/export/import。
                let op = (body["op"] as? String)?.lowercased() ?? "list"
                let store = ImageExportPresetStore.shared
                switch op {
                case "save":
                    guard let name = body["name"] as? String, !name.isEmpty else {
                        return ["error": "export preset save needs name"]
                    }
                    var preset = ImageExportPreset(name: name)
                    if let value = body["format"] as? String { preset.format = value }
                    preset.quality = Self.number(body["quality"])
                        ?? AppPrefs.defaults.double(forKey: "imagePro.exportQuality")
                    preset.scale = Self.number(body["scale"])
                        ?? AppPrefs.defaults.double(forKey: "imagePro.exportScale")
                    if let value = body["profile"] as? String { preset.profile = value }
                    preset.bitDepth = Int(Self.number(body["depth"])
                        ?? Double(AppPrefs.defaults.integer(forKey: "imagePro.exportDepth")))
                    preset.dpi = Self.number(body["dpi"])
                        ?? AppPrefs.defaults.double(forKey: "imagePro.exportDPI")
                    preset.outputSharpen = Self.number(body["sharpen"])
                        ?? AppPrefs.defaults.double(forKey: "imagePro.exportSharpen")
                    let saved = store.save(preset)
                    return ["ok": true, "id": saved.id.uuidString, "name": name]
                case "apply":
                    let preset = (body["id"] as? String).flatMap(UUID.init(uuidString:))
                        .flatMap { id in store.presets.first { $0.id == id } }
                        ?? (body["name"] as? String).flatMap { name in
                            store.presets.first { $0.name.lowercased() == name.lowercased() }
                        }
                    guard let preset else { return ["error": "export preset not found"] }
                    AppPrefs.defaults.set(preset.quality, forKey: "imagePro.exportQuality")
                    AppPrefs.defaults.set(preset.scale, forKey: "imagePro.exportScale")
                    AppPrefs.defaults.set(preset.profile, forKey: "imagePro.exportProfile")
                    AppPrefs.defaults.set(preset.bitDepth, forKey: "imagePro.exportDepth")
                    AppPrefs.defaults.set(preset.dpi, forKey: "imagePro.exportDPI")
                    AppPrefs.defaults.set(preset.outputSharpen, forKey: "imagePro.exportSharpen")
                    return ["ok": true, "preset": preset.name]
                case "list":
                    return ["ok": true, "presets": store.presets.map {
                        ["id": $0.id.uuidString, "name": $0.name] as [String: Any]
                    }]
                case "delete":
                    guard let id = (body["id"] as? String).flatMap(UUID.init(uuidString:)),
                          store.presets.contains(where: { $0.id == id }) else {
                        return ["error": "export preset not found"]
                    }
                    store.delete(id: id)
                    return ["ok": true]
                case "export":
                    guard let path = body["path"] as? String, !path.isEmpty,
                          let data = try? JSONEncoder().encode(store.presets) else {
                        return ["error": "export preset export needs path"]
                    }
                    do {
                        try data.write(to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
                        return ["ok": true, "count": store.presets.count]
                    } catch {
                        return ["error": "export preset write failed"]
                    }
                case "import":
                    guard let path = body["path"] as? String, !path.isEmpty,
                          let data = try? Data(contentsOf: URL(fileURLWithPath: (path as NSString).expandingTildeInPath)),
                          let imported = try? JSONDecoder().decode([ImageExportPreset].self, from: data) else {
                        return ["error": "export preset import failed"]
                    }
                    for preset in imported { _ = store.save(preset) }
                    return ["ok": true, "count": imported.count]
                default:
                    return ["error": "exportpreset op must be save|apply|list|delete|export|import"]
                }
            case "print":
                // 打印预检（v0.8.88 批 2 件 8）：物理打印只从 UI 发起。
                let paper = (body["paper"] as? String) ?? "A4"
                let landscape = (body["landscape"] as? Bool) ?? false
                let fit = (body["fit"] as? Bool) ?? true
                let margins = Self.number(body["margins"]) ?? 12
                guard let composite = document.composite() else {
                    return ["error": "No image to print"]
                }
                let info = ImagePrintCore.preflight(
                    imageWidth: composite.width, imageHeight: composite.height,
                    paper: paper, landscape: landscape, fit: fit, margins: margins)
                return ["ok": true, "paper": paper, "landscape": landscape,
                        "pageWidth": info.pageWidth, "pageHeight": info.pageHeight,
                        "scale": info.scale,
                        "imageWidth": composite.width, "imageHeight": composite.height]
            case "preset":
                // 调整预设（v0.8.88 批 2 件 2）：save/apply/list/delete/export/import。
                let op = (body["op"] as? String)?.lowercased() ?? "list"
                let store = ImageAdjustPresetStore.shared
                switch op {
                case "save":
                    guard let name = body["name"] as? String, !name.isEmpty else {
                        return ["error": "preset save needs name"]
                    }
                    let params = ImageAdjustParams.from(looseJSON: body)
                    let filter = (body["filter"] as? String)
                        .flatMap { ImageFilterPreset(rawValue: $0.lowercased()) }
                    let saved = store.save(name: name, params: params, filter: filter)
                    return ["ok": true, "id": saved.id.uuidString, "name": name]
                case "apply":
                    let preset = (body["id"] as? String).flatMap(UUID.init(uuidString:))
                        .flatMap { id in store.presets.first { $0.id == id } }
                        ?? (body["name"] as? String).flatMap { store.preset(named: $0) }
                    guard let preset else { return ["error": "preset not found"] }
                    guard let layer = document.addAdjustmentLayer(
                        adjust: preset.params,
                        filter: preset.filterRaw.flatMap { ImageFilterPreset(rawValue: $0) },
                        mask: nil, name: preset.name) else {
                        return ["error": "could not add adjustment layer"]
                    }
                    return ["ok": true, "adjustmentLayer": layer.uuidString,
                            "preset": preset.name]
                case "list":
                    return ["ok": true, "presets": store.presets.map {
                        ["id": $0.id.uuidString, "name": $0.name] as [String: Any]
                    }]
                case "delete":
                    // id 或 name 都行（与 apply 一致）：工具说明只写了 `name`，模型按
                    // 名字删却得到 "preset not found"（v0.8.91 E53 首跑抓到）。
                    let preset = (body["id"] as? String).flatMap(UUID.init(uuidString:))
                        .flatMap { id in store.presets.first { $0.id == id } }
                        ?? (body["name"] as? String).flatMap { store.preset(named: $0) }
                    guard let preset else { return ["error": "preset not found"] }
                    store.delete(id: preset.id)
                    return ["ok": true]
                case "export":
                    guard let path = body["path"] as? String, !path.isEmpty else {
                        return ["error": "preset export needs path"]
                    }
                    guard let data = try? JSONEncoder().encode(store.presets) else {
                        return ["error": "preset encode failed"]
                    }
                    do {
                        try data.write(to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
                        return ["ok": true, "count": store.presets.count]
                    } catch {
                        return ["error": "preset write failed: \(error.localizedDescription)"]
                    }
                case "import":
                    guard let path = body["path"] as? String, !path.isEmpty else {
                        return ["error": "preset import needs path"]
                    }
                    guard let data = try? Data(contentsOf: URL(fileURLWithPath: (path as NSString).expandingTildeInPath)),
                          let imported = try? JSONDecoder().decode([ImageAdjustPreset].self, from: data) else {
                        return ["error": "preset import failed"]
                    }
                    for preset in imported {
                        _ = store.save(name: preset.name, params: preset.params,
                                       filter: preset.filterRaw.flatMap { ImageFilterPreset(rawValue: $0) })
                    }
                    return ["ok": true, "count": imported.count]
                default:
                    return ["error": "preset op must be save|apply|list|delete|export|import"]
                }
            case "snapshot":
                // 文档快照（v0.8.88 批 2 件 2）：take/restore/delete/list。
                let op = (body["op"] as? String)?.lowercased() ?? "list"
                switch op {
                case "take":
                    let id = document.takeSnapshot(name: body["name"] as? String)
                    return ["ok": true, "id": id.uuidString,
                            "count": document.snapshots.count]
                case "restore":
                    guard let raw = body["id"] as? String,
                          let id = UUID(uuidString: raw) else {
                        return ["error": "snapshot restore needs id"]
                    }
                    return document.restoreSnapshot(id: id)
                        ? ["ok": true]
                        : ["error": "snapshot not found"]
                case "delete":
                    guard let raw = body["id"] as? String,
                          let id = UUID(uuidString: raw) else {
                        return ["error": "snapshot delete needs id"]
                    }
                    document.deleteSnapshot(id: id)
                    return ["ok": true]
                case "list":
                    return ["ok": true, "snapshots": document.snapshots.map {
                        ["id": $0.id.uuidString, "name": $0.name] as [String: Any]
                    }]
                default:
                    return ["error": "snapshot op must be take|restore|delete|list"]
                }
            case "refineselect":
                // 选区精修（v0.8.88 批 1）：start 抓当前选区开预览，apply 落地。
                // begin 会重置参数，所以先 begin 再写本次参数。
                let op = (body["op"] as? String)?.lowercased() ?? "start"
                if op == "start" {
                    guard session.beginRefine() else {
                        return ["error": "No selection to refine"]
                    }
                }
                if let value = Self.number(body["radius"]) {
                    session.refineParameters.radius = value
                }
                if let value = Self.number(body["smooth"]) {
                    session.refineParameters.smooth = value
                }
                if let value = Self.number(body["feather"]) {
                    session.refineParameters.feather = value
                }
                if let value = Self.number(body["contrast"]) {
                    session.refineParameters.contrast = value
                }
                if let value = Self.number(body["shift"]) {
                    session.refineParameters.shift = value
                }
                if let value = Self.number(body["decontaminate"]) {
                    session.refineParameters.decontaminate = value
                }
                if let raw = (body["output"] as? String)?.lowercased(),
                   let mode = ImageEditorSession.RefineOutput.allCases.first(where: {
                       $0.rawValue.lowercased() == raw
                   }) {
                    session.refineOutput = mode
                }
                if let raw = (body["background"] as? String)?.lowercased(),
                   let background = ImageMaskRefinement.Background(rawValue: raw) {
                    session.refineBackground = background
                }
                switch op {
                case "start":
                    session.scheduleRefinePreview(immediate: true)
                    return ["ok": true, "active": true]
                case "apply":
                    let applied = session.applyRefine()
                    return applied
                        ? ["ok": true]
                        : ["error": "Could not apply refinement (layer size or preview)"]
                case "cancel":
                    session.endRefine()
                    return ["ok": true]
                default:
                    return ["error": "refineselect op must be start|apply|cancel"]
                }
            case "select":
                return await select(body: body, session: session, document: document)
            case "preview":
                var params = ImageAdjustParams()
                params.brightness = Self.number(body["brightness"]) ?? 0
                params.contrast = Self.number(body["contrast"]) ?? 1
                params.saturation = Self.number(body["saturation"]) ?? 1
                params.exposure = Self.number(body["exposure"]) ?? 0
                params.temperature = Self.number(body["temperature"]) ?? 0
                params.tint = Self.number(body["tint"]) ?? 0
                params.highlights = Self.number(body["highlights"]) ?? 0
                params.shadows = Self.number(body["shadows"]) ?? 0
                params.vibrance = Self.number(body["vibrance"]) ?? 0
                params.clarity = Self.number(body["clarity"]) ?? 0
                params.sharpen = Self.number(body["sharpen"]) ?? 0
                params.vignette = Self.number(body["vignette"]) ?? 0
                params = ImageAdjustParams.clamped(params)
                let preset = (body["filter"] as? String).flatMap { ImageFilterPreset(rawValue: $0.lowercased()) }
                document.setPreview(adjust: params.isNeutral ? nil : params, filter: preset)
                return ["ok": true, "previewing": document.previewAdjust != nil || document.previewFilter != nil]
            case "cancelpreview":
                document.clearPreview()
                return ["ok": true]
            case "adjust":
                // 统一走宽松解码（v0.8.85 批 1 件 2）：标量字段 + levels* 别名
                // + hsl 分色数组；未知键忽略，最后 clamped。
                let params = ImageAdjustParams.from(looseJSON: body)
                guard params.isNeutral == false else { return ["error": "adjust params are neutral"] }
                if (body["asLayer"] as? Bool) == true {
                    // 显式调整图层：蒙版 = 选区（无选区则全图）。
                    let mask = document.selectionMaskImage()
                    let id = document.addAdjustmentLayer(
                        adjust: params, filter: nil, mask: mask,
                        name: body["name"] as? String)
                    return ["ok": true, "adjustmentLayer": id?.uuidString ?? ""]
                }
                document.applyAdjust(params)
                return ["ok": true, "hslBands": params.hslBands.count]
            case "filter":
                let name = (body["name"] as? String) ?? (body["preset"] as? String) ?? ""
                guard let preset = ImageFilterPreset(rawValue: name.lowercased()),
                      preset != .none else {
                    return ["error": "Unknown filter '\(name)'. Options: "
                        + ImageFilterPreset.allCases.map(\.rawValue).joined(separator: ", ")]
                }
                document.applyFilter(preset)
                return ["ok": true, "filter": preset.rawValue]
            case "profilter":
                return Self.proFilterOp(body, document: document)
            case "transformmode":
                // 画布 ⌘T 的桥入口（v0.8.85 批 3）：on=true 进入（记一步历史），
                // on=false 结束；commit=false 还原进入前状态（Esc 语义）。
                let on = (body["on"] as? Bool) ?? true
                let commit = (body["commit"] as? Bool) ?? true
                if on {
                    guard let layer = document.activeLayer else {
                        return ["error": "No active layer"]
                    }
                    if !session.isTransformMode {
                        session.transformEntry = (layer.offset, layer.scale,
                                                  layer.rotation, layer.skewX,
                                                  layer.skewY)
                        document.beginContinuousEdit("Transform")
                    }
                    session.isTransformMode = true
                } else {
                    if !commit, let entry = session.transformEntry,
                       let layer = document.activeLayer {
                        document.setLayerOffset(layer.id, entry.offset)
                        document.setLayerScale(layer.id, entry.scale)
                        document.setLayerRotation(layer.id, entry.rotation)
                        document.setLayerSkew(layer.id, x: entry.skewX,
                                              y: entry.skewY, record: false)
                    }
                    session.isTransformMode = false
                    session.transformEntry = nil
                }
                return ["ok": true, "transformMode": session.isTransformMode]
            case "portrait":
                // 人像四件（v0.8.86 批 1 件 2）：Vision 关键点 → 自动蒙版 →
                // 局部效果层（可隐藏/删除，不烙进原图层）。
                let op = (body["op"] as? String)?.lowercased() ?? ""
                guard ["redeye", "smooth", "teeth", "facebalance"].contains(op) else {
                    return ["error": "portrait op must be redeye|smooth|teeth|facebalance"]
                }
                guard let composite = document.composite() else {
                    return ["error": "No image to analyze"]
                }
                let geometries = await ImagePortraitTools.faceGeometries(composite)
                guard geometries.isEmpty == false,
                      let masks = ImagePortraitTools.masks(geometries: geometries,
                                                           canvas: document.canvasSize) else {
                    return ["error": "No face detected"]
                }
                guard let effect = ImagePortraitTools.effect(op, composite: composite,
                                                              masks: masks,
                                                              geometries: geometries) else {
                    return ["error": "portrait effect failed"]
                }
                let mask: CGImage = op == "redeye" ? masks.eyes
                    : (op == "teeth" ? masks.mouth : masks.skin)
                guard let blank = ImageEditorRaster.transparent(size: document.canvasSize,
                                                                format: document.pixelFormat),
                      let content = ImageEditorRaster.maskedBlend(base: blank, effect: effect,
                                                                  mask: mask) else {
                    return ["error": "portrait layer failed"]
                }
                let name = "Portrait · " + op
                guard let layerID = document.addLayer(name: name, bitmap: content) else {
                    return ["error": "portrait layer failed"]
                }
                let amount = min(1, max(0.1, Self.number(body["amount"]) ?? 0.8))
                document.setLayerOpacity(layerID, opacity: amount)
                return ["ok": true, "faces": geometries.count,
                        "layer": layerID.uuidString, "op": op]
            case "enhance":
                // 画质增强（v0.8.86 批 1）：超分 2× / 文档增强。
                guard let composite = document.composite() else {
                    return ["error": "Nothing to enhance"]
                }
                let op = (body["op"] as? String)?.lowercased() ?? "document"
                let result: CGImage?
                switch op {
                case "upscale":
                    let scale = min(4, max(1.5, Self.number(body["scale"]) ?? 2))
                    let engine = (body["engine"] as? String)?.lowercased() ?? "edge"
                    // 大图护栏（v0.9.3 件 6-2）：放大后的像素量先过阈值；
                    // 拒绝档直接报错（不拼一张注定 OOM 的位图），确认档问一次。
                    let targetPixels = Int(Double(composite.width * composite.height)
                                           * scale * scale)
                    switch LargeImagePolicy.decide(pixels: targetPixels) {
                    case .normal:
                        break
                    case .reject(let estimate):
                        return ["error": "upscale to \(estimate.megapixelsText)MP exceeds the large-image limit — export at a smaller scale"]
                    case .confirm(let estimate):
                        guard await LargeImageGuard.allowsCanvas(pixels: targetPixels) else {
                            return ["error": "upscale to \(estimate.megapixelsText)MP cancelled by the large-image guard"]
                        }
                    }
                    result = Self.upsampled(composite, scale: scale, engine: engine)
                case "document":
                    let amount = min(1, max(0.05, Self.number(body["amount"]) ?? 0.5))
                    guard let filter = CIFilter(name: "CIDocumentEnhancer") else {
                        return ["error": "CIDocumentEnhancer unavailable"]
                    }
                    filter.setValue(CIImage(cgImage: composite), forKey: kCIInputImageKey)
                    filter.setValue(amount, forKey: "inputAmount")
                    let format = ImagePixelFormat.of(composite)
                    if let out = filter.outputImage {
                        result = format.render(out, from: out.extent,
                                               using: CIContext(options: format.ciContextOptions))
                    } else {
                        result = nil
                    }
                case "auto":
                    // 自动增强（v0.9.3 件 6-1）：自动色阶 + 轻微饱和/清晰/锐化。
                    let params = ImageAICore.autoEnhance(composite)
                    var pipeline = ImageEditPipeline()
                    _ = pipeline.append(.adjust(params))
                    result = ImagePipelineRenderer.render(base: composite, pipeline: pipeline)
                default:
                    return ["error": "enhance op must be auto|upscale|document"]
                }
                guard let enhanced = result else { return ["error": "enhance failed"] }
                if (body["mode"] as? String)?.lowercased() == "layer" {
                    _ = document.addLayer(name: "Enhanced", bitmap: enhanced)
                } else {
                    // 整图增强 = 新文档基线（历史清空，原文件仍可 Revert）
                    document.reset(image: enhanced, name: session.displayName)
                    session.canvas.updateContent(display: document.canvasSize,
                                                 base: document.canvasSize, ops: [])
                    session.canvas.recomputeFit()
                }
                return ["ok": true, "width": Int(document.canvasSize.width),
                        "height": Int(document.canvasSize.height), "op": op]
            case "transform":
                // 自由变换（v0.8.85 批 3 件 5）：一次应用位移/缩放/旋转/斜切，
                // **一步历史**（画布 ⌘T 手柄与命令共用）。
                guard let id = (body["layer"] as? String)
                        .flatMap({ raw in document.layers.first {
                            $0.id.uuidString.lowercased() == raw.lowercased() }?.id })
                        ?? document.activeLayer?.id else {
                    return ["error": "No active layer"]
                }
                let reset = (body["reset"] as? Bool) == true
                document.beginContinuousEdit("Transform")
                if reset {
                    document.setLayerOffset(id, .zero)
                    document.setLayerScale(id, 1)
                    document.setLayerRotation(id, 0)
                    document.setLayerSkew(id, x: 0, y: 0, record: false)
                } else {
                    if let dx = Self.number(body["dx"]), let dy = Self.number(body["dy"]) {
                        let current = document.layers.first { $0.id == id }?.offset ?? .zero
                        document.setLayerOffset(id,
                            CGSize(width: current.width + CGFloat(dx),
                                   height: current.height + CGFloat(dy)))
                    }
                    if let scale = Self.number(body["scale"]) {
                        document.setLayerScale(id, scale)
                    }
                    if let rotation = Self.number(body["rotation"]) {
                        document.setLayerRotation(id, rotation)
                    }
                    if Self.number(body["skewX"]) != nil || Self.number(body["skewY"]) != nil {
                        document.setLayerSkew(id,
                            x: Self.number(body["skewX"]),
                            y: Self.number(body["skewY"]),
                            record: false)
                    }
                }
                let layer = document.layers.first { $0.id == id }
                return ["ok": true, "layer": id.uuidString,
                        "scale": layer?.scale ?? 1,
                        "rotation": layer?.rotation ?? 0,
                        "skewX": layer?.skewX ?? 0,
                        "skewY": layer?.skewY ?? 0,
                        "offset": [Double(layer?.offset.width ?? 0),
                                   Double(layer?.offset.height ?? 0)]]
            case "layer":
                return layer(body: body, document: document)
            case "dumpcomposite":
                guard let path = body["path"] as? String,
                      let image = document.composite(),
                      let data = NSBitmapImageRep(cgImage: image)
                        .representation(using: .png, properties: [:]) else {
                    return ["error": "no composite"]
                }
                try data.write(to: URL(fileURLWithPath: path))
                return ["ok": true, "path": path, "revision": document.revision,
                        "cachedRevision": document.debugCachedRevision]
            case "dumplayer":
                guard let path = body["path"] as? String,
                      let bitmap = document.activeBitmap,
                      let data = NSBitmapImageRep(cgImage: bitmap)
                        .representation(using: .png, properties: [:]) else {
                    return ["error": "no active layer"]
                }
                try data.write(to: URL(fileURLWithPath: path))
                return ["ok": true, "path": path,
                        "width": bitmap.width, "height": bitmap.height]
            case "dumpmask":
                // DEBUG 排障：把当前选区蒙版（无选区则活动层蒙版）写成 PNG。
                guard let path = body["path"] as? String,
                      let mask = document.selectionMaskImage()
                        ?? document.mask(for: document.activeLayerID),
                      let data = NSBitmapImageRep(cgImage: mask)
                        .representation(using: .png, properties: [:]) else {
                    return ["error": "no mask"]
                }
                try data.write(to: URL(fileURLWithPath: path))
                return ["ok": true, "path": path]
            case "undo":
                document.undo()
                return ["ok": true, "history": document.historyTitles.count]
            case "redo":
                document.redo()
                return ["ok": true, "history": document.historyTitles.count]
            case "save":
                let saved = session.saveInPlace()
                return ["ok": saved, "path": session.fileURL?.path ?? ""]
            case "draft":
                // v0.9.45 I-16：save 走结构化崩溃草稿（失败回退像素）；restore 优先
                // 结构化完整还原、坏/超限回退旧像素；status/discard 兼容旧键并追加
                // structured/legacy/layers/kind/bytes 等。
                let op = (body["op"] as? String)?.lowercased() ?? "status"
                switch op {
                case "save":
                    return (await session.saveDraftNow()).bridgeJSON
                case "restore":
                    return session.restoreDraftOutcome().bridgeJSON
                case "discard":
                    session.discardDraft()
                    return session.draftStatus().bridgeJSON
                default:
                    return session.draftStatus().bridgeJSON
                }
            case "revert":
                return ["ok": session.revertToSaved()]
            case "restoreall":
                // 一键还原到打开时的原图（区别于 revert=重新从磁盘读文件；
                // restoreall 用内存里的只读锚点，另存为/未保存文档也能还原）。
                let restored = document.restoreOriginal()
                return ["ok": true, "restored": restored]
            case "histogram":
                guard let image = document.composite(),
                      let hist = ImageEditorRaster.histogram(image) else {
                    return ["error": "histogram failed"]
                }
                func peak(_ bins: [Int]) -> Int { bins.firstIndex(of: bins.max() ?? 0) ?? 0 }
                return ["ok": true, "rPeak": peak(hist.r), "gPeak": peak(hist.g),
                        "bPeak": peak(hist.b),
                        "width": image.width, "height": image.height]
            case "lookimage", "look":
                // apply() 入口把 action 统一 lowercased——文档/工具面写
                // `lookImage`，到这里是 "lookimage"（camelCase 别名同义）。
                return lookImage(body: body, document: document)
            case "contentfill":
                return contentFill(body: body, session: session, document: document)
            case "copy":
                return ["ok": session.copyToClipboard()]
            case "paste":
                // 粘贴为图层（v0.9.7 件 ⑥-1）：path / base64 / 系统剪贴板三选一。
                // 与 ⌘V 同一条会话方法（降采样、fit、一步历史）。
                if let path = body["path"] as? String, !path.isEmpty {
                    let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
                    guard let image = ImageTransforms.load(from: url) else {
                        return ["error": "Couldn't load image: \(path)"]
                    }
                    guard let id = session.pasteImage(image, name: url.lastPathComponent) else {
                        return ["error": "Paste failed"]
                    }
                    return ["ok": true, "layer": id.uuidString]
                }
                if let base64 = body["base64"] as? String, !base64.isEmpty {
                    guard let data = Data(base64Encoded: base64,
                                          options: .ignoreUnknownCharacters),
                          let nsImage = NSImage(data: data),
                          let image = nsImage.cgImage(forProposedRect: nil,
                                                      context: nil, hints: nil),
                          let id = session.pasteImage(
                            image, name: String(localized: "Pasted Image")) else {
                        return ["error": "Invalid base64 image data"]
                    }
                    return ["ok": true, "layer": id.uuidString]
                }
                guard let id = session.pasteImageFromClipboard() else {
                    return ["error": "No image on the clipboard (or provide path/base64)"]
                }
                return ["ok": true, "layer": id.uuidString]
            case "frames":
                // 帧序列编辑（v0.9.26 ⑥-1）：list / move / delete / duplicate / delay / reset。
                let op = (body["op"] as? String ?? "list").lowercased()
                func payload() -> [String: Any] {
                    let frames = document.frameSequenceFrames()
                    let rows: [[String: Any]] = frames.map { frame in
                        var row: [String: Any] = ["id": frame.id.uuidString, "name": frame.name]
                        if let delay = frame.delay { row["delay"] = delay } else { row["delay"] = NSNull() }
                        return row
                    }
                    var out: [String: Any] = [
                        "ok": true, "frames": rows, "count": frames.count,
                        "hasSequence": document.frameSequence != nil,
                    ]
                    if let delays = document.frameDelays {
                        out["frameDelays"] = delays
                    } else {
                        out["frameDelays"] = NSNull()
                    }
                    return out
                }
                guard document.frameSequence != nil else {
                    if op == "list" { return payload() }
                    return ["error": FrameSequenceEditCore.Failure.noSequence.rawValue]
                }
                switch op {
                case "list":
                    return payload()
                case "move":
                    guard let from = Self.number(body["from"]).map({ Int($0) }),
                          let to = Self.number(body["to"]).map({ Int($0) }) else {
                        return ["error": "move needs from and to"]
                    }
                    if let failure = document.moveFrame(from: from, to: to) {
                        return ["error": failure.rawValue]
                    }
                    return payload()
                case "delete":
                    guard let index = Self.number(body["index"] ?? body["at"]).map({ Int($0) }) else {
                        return ["error": "delete needs index"]
                    }
                    if let failure = document.deleteFrame(at: index) {
                        return ["error": failure.rawValue]
                    }
                    return payload()
                case "duplicate":
                    guard let index = Self.number(body["index"] ?? body["at"]).map({ Int($0) }) else {
                        return ["error": "duplicate needs index"]
                    }
                    if let failure = document.duplicateFrame(at: index) {
                        return ["error": failure.rawValue]
                    }
                    return payload()
                case "delay":
                    guard let index = Self.number(body["index"] ?? body["at"]).map({ Int($0) }),
                          let seconds = Self.number(body["seconds"]) else {
                        return ["error": "delay needs index and seconds"]
                    }
                    if let failure = document.setFrameDelay(at: index, seconds: seconds) {
                        return ["error": failure.rawValue]
                    }
                    return payload()
                case "reset":
                    if let failure = document.resetFrameDelays() {
                        return ["error": failure.rawValue]
                    }
                    return payload()
                default:
                    return ["error": "frames op must be list|move|delete|duplicate|delay|reset"]
                }
            case "exportanimation":
                // 逐帧动画（v0.9.21 ⑥-1）：可见图层逐帧导出 GIF / APNG。
                guard let path = body["path"] as? String, !path.isEmpty else {
                    return ["error": "exportanimation needs path"]
                }
                guard let format = FrameAnimationCore.Format(
                    rawValue: ((body["format"] as? String) ?? "gif").lowercased()) else {
                    return ["error": "format must be gif|apng"]
                }
                let order = FrameAnimationCore.FrameOrder(
                    rawValue: ((body["order"] as? String) ?? "bottomup").lowercased()) ?? .bottomUp
                let frameDuration = Self.number(body["frameDuration"])
                    ?? Self.number(body["duration"]) ?? 0.1
                let loop = Int(Self.number(body["loop"]) ?? 0)
                let useUniform = (body["uniform"] as? Bool) == true
                let delays = useUniform ? nil : document.frameDelays
                do {
                    let result = try FrameAnimationExport.export(
                        document: document, format: format, order: order,
                        frameDuration: frameDuration, loop: loop, frameDelays: delays,
                        to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
                    var payload: [String: Any] = [
                        "ok": true, "path": result.url.path,
                        "format": result.format.rawValue, "frames": result.frames,
                        "width": result.width, "height": result.height,
                        "frameDuration": result.frameDuration, "loop": result.loop,
                        "usedFFmpeg": result.usedFFmpeg,
                        "uniform": result.frameDelays == nil,
                    ]
                    if let frameDelays = result.frameDelays {
                        payload["frameDelays"] = frameDelays
                    } else {
                        payload["frameDelays"] = NSNull()
                    }
                    return payload
                } catch {
                    return ["error": error.localizedDescription]
                }
            case "export":
                guard let path = body["path"] as? String, !path.isEmpty else {
                    return ["error": "export needs path"]
                }
                let format = (body["format"] as? String)
                    ?? (path as NSString).pathExtension.lowercased()
                let quality = Self.number(body["quality"]) ?? 0.92
                var scale = Self.number(body["scale"]) ?? 1
                if let width = Self.number(body["width"]), document.canvasSize.width > 0 {
                    scale = width / document.canvasSize.width
                }
                // 导出四选项（v0.8.85 批 1）：目标配置/位深/DPI/元数据。
                var options = ImageSaveOptions.default
                if let raw = (body["profile"] as? String)?.lowercased() {
                    switch raw {
                    case "srgb": options.profile = .sRGB
                    case "p3", "displayp3": options.profile = .displayP3
                    case "adobe", "adobergb": options.profile = .adobeRGB
                    default: options.profile = .preserve
                    }
                }
                if let depth = Self.number(body["depth"]) { options.bitDepth = Int(depth) }
                if let dpi = Self.number(body["dpi"]) { options.dpi = dpi }
                if let sharpen = Self.number(body["sharpen"]) {
                    options.outputSharpen = min(1, max(0, sharpen))
                }
                if let raw = (body["metadata"] as? String)?.lowercased() {
                    switch raw {
                    case "strip", "stripall": options.metadata = .stripAll
                    case "stripgps", "gps": options.metadata = .stripGPS
                    default: options.metadata = .preserve
                    }
                }
                var watermark: ImageWatermarkParams?
                if let raw = body["watermark"] as? [String: Any] {
                    let kind: ImageWatermarkParams.Kind = ((raw["kind"] as? String)?.lowercased() == "image") ? .image : .text
                    var params = ImageWatermarkParams(
                        kind: kind,
                        text: raw["text"] as? String ?? "",
                        imagePath: raw["imagePath"] as? String ?? "",
                        position: Int(Self.number(raw["position"]) ?? 8))
                    params.opacity = Self.number(raw["opacity"]) ?? 0.6
                    params.scale = Self.number(raw["scale"]) ?? 0.04
                    params.rotation = Self.number(raw["rotation"]) ?? 0
                    params.tile = (raw["tile"] as? Bool) ?? false
                    params.tileSpacing = Self.number(raw["tileSpacing"]) ?? 0.25
                    params.colorHex = raw["colorHex"] as? String ?? "#FFFFFF"
                    watermark = ImageWatermarkParams.clamped(params)
                }
                let ok = session.export(format: format,
                                        to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath),
                                        quality: quality, scale: scale,
                                        options: options, watermark: watermark)
                if !ok, let code = session.lastExportErrorCode {
                    return ["error": ImageWatermarkValidation.message(for: code),
                            "code": code]
                }
                if format.lowercased() == "psd" {
                    var payload: [String: Any] = [
                        "ok": ok, "path": path,
                        "downgradedTo8Bit": session.lastExportDowngradedTo8Bit,
                        "watermarkApplied": watermark != nil && ok,
                    ]
                    if let report = session.lastExportReport {
                        payload["exportReport"] = report.bridgeJSON
                    }
                    return payload
                }
                if format.lowercased() == "ora" {
                    let result = session.lastOpenRasterExport
                    var payload: [String: Any] = [
                        "ok": ok, "path": path,
                        "layers": result?.layers ?? 0,
                        "groups": result?.groups ?? 0,
                        "skipped": result?.skipped ?? 0,
                        "warnings": result?.warnings ?? [],
                        "downgradedTo8Bit": result?.downgradedTo8Bit ?? false,
                    ]
                    if let report = session.lastExportReport {
                        payload["exportReport"] = report.bridgeJSON
                    }
                    return payload
                }
                var payload: [String: Any] = ["ok": ok, "path": path]
                if watermark != nil { payload["watermarkApplied"] = ok }
                return payload
            case "zoom", "fit":
                if action == "fit" || (body["scale"] as? String) == "fit" {
                    session.canvas.fit()
                } else if let scale = Self.number(body["scale"]) {
                    session.canvas.zoom(to: CGFloat(scale), anchor: CGPoint(
                        x: session.canvas.containerSize.width / 2,
                        y: session.canvas.containerSize.height / 2))
                } else {
                    return ["error": "zoom needs scale (number or \"fit\")"]
                }
                return ["ok": true, "zoom": Double(session.canvas.zoom)]
            default:
                return ["error": "Unknown action '\(action)'"]
            }
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    // MARK: - 动作实现

    private struct CommandError: LocalizedError {
        let message: String
        init(_ m: String) { message = m }
        var errorDescription: String? { message }
    }

    private static func lockedError(_ document: ImageEditorDocument) -> [String: Any]? {
        document.isActiveLayerLocked ? ["error": "Layer is locked"] : nil
    }

    private static func brush(points: [CGPoint], body: [String: Any],
                              session: ImageEditorSession,
                              document: ImageEditorDocument,
                              erase: Bool = false) throws -> [String: Any] {
        document.bakeActiveLayerGeometry()
                document.bakeActiveLayerEffects()
        guard let bitmap = document.activeBitmap else { return ["error": "No active layer"] }
        guard points.isEmpty == false else { return ["error": "points is empty"] }
        // 蒙版绘制模式（v0.8.54 批 2）：画笔在图层蒙版上画黑/白，不碰内容位图。
        if session.paintOnMask, document.activeLayer?.hasMask == true {
            let radius = (Self.number(body["size"]).map { CGFloat($0) } ?? session.brushSize) / 2
            let gray: Double = erase ? 0 : 1
            for point in points.map({ clamp($0, to: document.canvasSize) }) {
                document.paintMask(at: point, radius: radius, gray: gray)
            }
            return ["ok": true, "paintedOn": "mask", "points": points.count]
        }
        let size = Self.number(body["size"]).map { CGFloat($0) } ?? session.brushSize
        let opacity = Self.number(body["opacity"]) ?? session.brushOpacity
        let hardness = Self.number(body["hardness"]) ?? session.brushHardness
        let brush = session.brushSettings
        let spacing = Self.number(body["spacing"]) ?? brush.spacing
        let flow = Self.number(body["flow"]) ?? brush.flow
        let roundness = Self.number(body["roundness"]) ?? brush.roundness
        let angle = Self.number(body["angle"]) ?? brush.angle
        let smooth = Self.number(body["smooth"]) ?? brush.smoothing
        let pressures: [CGFloat]? = (body["pressures"] as? [Any])?.compactMap {
            Self.number($0).map { CGFloat($0) }
        }
        let color = (body["color"] as? String).flatMap { ImageEditorRaster.color(from: $0) }
            ?? session.primaryCGColor
        let clamped = points.map { clamp($0, to: document.canvasSize) }
        let offset = document.activeLayerOffset
        // 纯矩形选区（无羽化/反选）走几何 clip：蒙版生成 + maskedBlend 全链
        // 在 96MP 上 ~600ms，几何 clip ~0ms，像素结果一致。
        var clipRect: CGRect?
        var clipMask: CGImage?
        if let rect = document.selection.rect, document.selection.feather == 0,
           document.selection.inverted == false, document.selection.isEllipse == false {
            clipRect = rect.offsetBy(dx: -offset.width, dy: -offset.height)
        } else {
            clipMask = document.selectionMaskImage()
        }
        guard let output = ImageEditorRaster.stroke(
            bitmap, points: BrushSmoothing.apply(clamped, strength: smooth),
            size: size, color: color, opacity: CGFloat(opacity),
            hardness: CGFloat(hardness), erase: erase,
            clipMask: clipMask, clipRect: clipRect, contentOffset: offset,
            spacing: CGFloat(spacing), flow: CGFloat(flow),
            roundness: CGFloat(roundness), angle: CGFloat(angle),
            pressures: pressures) else {
            return ["error": "stroke failed"]
        }
        // 脏矩形补丁（v0.8.85 批 3 件 20）：点集包围盒 + 最大半径。
        var bounds: CGRect?
        for point in clamped {
            bounds = bounds?.union(CGRect(origin: point, size: .zero))
                ?? CGRect(origin: point, size: .zero)
        }
        let maxPressure = pressures?.max() ?? 1
        let radius = size / 2 * max(0.05, maxPressure) + 2
        let dirty = bounds?.insetBy(dx: -radius, dy: -radius)
        document.replaceActiveBitmap(output, title: erase ? "Erase" : "Brush",
                                     dirtyRect: dirty)
        return ["ok": true, "points": clamped.count]
    }

    /// lookImage（v0.8.55 批 1）：修图闭环的"看"——把画布渲染成 dataURI
    /// 裸返（vision 通道与 screenshot 同机制；执行端按 `visionImage` 键
    /// 特判剥壳，见 BrowserToolProvider+Execution）。mode：
    /// `canvas` 当前合成（含蒙版/样式/组）｜`layer` 活动图层独立内容｜
    /// `before` 原图锚点｜`compare` before|now 同高并排（自检）。
    /// `maxSide` 控制长边（默认 1024，vision 通道的实用分辨率）。
    private static func lookImage(body: [String: Any],
                                  document: ImageEditorDocument) -> [String: Any] {
        let modeRaw = (body["mode"] as? String ?? "canvas").lowercased()
        let maxSide = min(1024, max(128, Self.number(body["maxSide"]).map { CGFloat($0) } ?? 1024))
        let rendered: CGImage?
        switch modeRaw {
        case "mask":
            // 选区/蒙版自检（v0.8.86 批 2）：白 = 选中，模型看得见自己选得准不准。
            let maskImage = document.selectionMaskImage()
                ?? document.mask(for: document.activeLayerID)
            guard let maskImage else {
                return ["error": "No selection or layer mask"]
            }
            rendered = ImageLookCompare.downscaled(maskImage, maxSide: maxSide)
        case "layer":
            rendered = document.activeBitmap.map { ImageLookCompare.downscaled($0, maxSide: maxSide) }
        case "before":
            rendered = document.originalImage.map { ImageLookCompare.downscaled($0, maxSide: maxSide) }
            if document.originalImage == nil {
                return ["error": "No original image anchor (use canvas instead)"]
            }
        case "compare":
            guard let before = document.originalImage else {
                return ["error": "No original image anchor (use canvas instead)"]
            }
            guard let now = document.displayComposite(maxSide: maxSide) else {
                return ["error": "composite failed"]
            }
            rendered = ImageLookCompare.compose(
                before: ImageLookCompare.downscaled(before, maxSide: maxSide), after: now)
        default:
            rendered = document.displayComposite(maxSide: maxSide)
        }
        guard let image = rendered else {
            return ["error": "lookImage render failed"]
        }
        guard let uri = ImageAttachment.dataURI(from: NSImage(cgImage: image,
                                                               size: CGSize(width: image.width,
                                                                            height: image.height))) else {
            return ["error": "lookImage encode failed"]
        }
        return ["ok": true, "mode": modeRaw,
                "visionImage": uri,
                "width": image.width, "height": image.height]
    }

    /// 选区内容填充（v0.8.55 批 3，内容感知·简化版）：源区纹理克隆进选区 +
    /// 原图低频亮度融合（ImageEditorRaster.contentFill）。源区缺省自动选：
    /// 选区正上方同尺寸 → 下方 → 左 → 右，最后钳进画布；`source: [x,y]`
    /// 显式指定源区左上。适用平滑背景去水印/去杂物（诚实边界见 Raster 注释）。
    private static func contentFill(body: [String: Any], session: ImageEditorSession,
                                    document: ImageEditorDocument) -> [String: Any] {
        guard !document.selection.isEmpty else {
            return ["error": "contentfill needs a selection"]
        }
        document.bakeActiveLayerGeometry()
        document.bakeActiveLayerEffects()
        guard let bitmap = document.activeBitmap else { return ["error": "No active layer"] }
        guard let mask = document.selectionMaskImage() else {
            return ["error": "contentfill: no selection mask"]
        }
        // selection.bounds(canvasSize:) 是 mutating（蒙版包围盒缓存）——命令层
        // 直接用 maskBounds 从蒙版现算（同一实现，含全选/反选/套索/魔棒）。
        guard let bounds = ImageEditorRaster.maskBounds(mask) else {
            return ["error": "contentfill: selection has no bounds"]
        }
        let canvasSize = document.canvasSize
        let sourceOrigin: CGPoint
        if let raw = body["source"] as? [Any], raw.count >= 2,
           let sx = Self.number(raw[0]).map({ CGFloat($0) }),
           let sy = Self.number(raw[1]).map({ CGFloat($0) }) {
            sourceOrigin = CGPoint(x: sx, y: sy)
        } else {
            let bw = bounds.width, bh = bounds.height
            if bounds.minY - bh >= 0 {
                sourceOrigin = CGPoint(x: bounds.minX, y: bounds.minY - bh)          // 上
            } else if bounds.maxY + bh <= canvasSize.height {
                sourceOrigin = CGPoint(x: bounds.minX, y: bounds.maxY)               // 下
            } else if bounds.minX - bw >= 0 {
                sourceOrigin = CGPoint(x: bounds.minX - bw, y: bounds.minY)          // 左
            } else {
                // 右 + 钳进画布（源区与选区可能部分重叠——低频融合仍能兜住平滑区）
                let x = min(bounds.maxX, canvasSize.width - bw)
                sourceOrigin = CGPoint(x: max(0, x), y: bounds.minY)
            }
        }
        guard let output = ImageEditorRaster.contentFill(
            bitmap, bounds: bounds, mask: mask, sourceOrigin: sourceOrigin) else {
            return ["error": "contentfill failed"]
        }
        document.replaceActiveBitmap(output, title: "Content Fill")
        return ["ok": true,
                "bounds": "[\(Int(bounds.minX)),\(Int(bounds.minY)) \(Int(bounds.width))×\(Int(bounds.height))]",
                "source": "[\(Int(sourceOrigin.x)),\(Int(sourceOrigin.y))]"]
    }

    /// 液化变形（v0.8.54 批 7）：brush 命令的 `mode: liquify-push|expand|pinch`
    /// 路径——逐段对内容位图做向前推挤/径向膨胀/收缩（软边位移，非破坏走历史）。
    private static func liquify(points: [CGPoint], body: [String: Any],
                                session: ImageEditorSession,
                                document: ImageEditorDocument) -> [String: Any] {
        document.bakeActiveLayerGeometry()
        document.bakeActiveLayerEffects()
        guard let bitmap = document.activeBitmap else { return ["error": "No active layer"] }
        guard points.count >= 2 else { return ["error": "liquify needs at least 2 points"] }
        let radius = (Self.number(body["size"]).map { CGFloat($0) } ?? session.brushSize) / 2
        let modeRaw = (body["liquifyMode"] as? String ?? "push").lowercased()
        let mode: LiquifyBrush.Mode
        switch modeRaw {
        case "expand": mode = .expand
        case "pinch": mode = .pinch
        default: mode = .push
        }
        var output = bitmap
        var applied = 0
        for i in 1..<points.count {
            let from = points[i - 1]
            let to = points[i]
            let delta = CGPoint(x: to.x - from.x, y: to.y - from.y)
            if let warped = LiquifyBrush.warp(output, center: to, radius: radius,
                                              mode: mode, delta: delta) {
                output = warped
                applied += 1
            }
        }
        guard applied > 0 else { return ["error": "liquify failed"] }
        document.replaceActiveBitmap(output, title: "Liquify")
        return ["ok": true, "mode": modeRaw, "segments": applied,
                "points": points.count]
    }

    private static func shape(body: [String: Any], session: ImageEditorSession,
                              document: ImageEditorDocument) throws -> [String: Any] {
        guard let from = Self.point(body["from"]), let to = Self.point(body["to"]) else {
            return ["error": "shape needs from:[x,y] and to:[x,y]"]
        }
        let rawKind = (body["kind"] as? String)?.lowercased() ?? "rectangle"
        guard let kind = ImageEditorShape(rawValue: rawKind) else {
            return ["error": "Unknown shape '\(rawKind)'. Options: rectangle, ellipse, line, arrow"]
        }
        let strokeHex = (body["stroke"] as? String)
            ?? ImageEditorRaster.hexString(from: session.primaryCGColor)
        let fillHex = body["fill"] as? String
        let width = Self.number(body["width"]) ?? Double(session.lineWidth)
        let cornerRadius = Self.number(body["cornerRadius"]) ?? 0
        let dashed = (body["dashed"] as? Bool) ?? false
        let spec = ImageShapeSpec(kind: rawKind,
                                  fromX: Double(from.x), fromY: Double(from.y),
                                  toX: Double(to.x), toY: Double(to.y),
                                  strokeHex: strokeHex, fillHex: fillHex,
                                  lineWidth: width, cornerRadius: cornerRadius,
                                  dashed: dashed)
        // 重编辑既有形状层（v0.8.85 批 2）
        if let rawID = body["layer"] as? String, let id = UUID(uuidString: rawID) {
            guard document.updateShapeLayer(id, spec: spec) else {
                return ["error": "layer is not a shape layer"]
            }
            return ["ok": true, "layer": rawID, "shape": rawKind]
        }
        // 默认建形状层（可再编辑）；asLayer=false 保留旧的烙像素语义。
        if (body["asLayer"] as? Bool) != false {
            guard let id = document.addShapeLayer(spec: spec) else {
                return ["error": "shape layer creation failed"]
            }
            return ["ok": true, "layer": id.uuidString, "shape": rawKind]
        }
        document.bakeActiveLayerGeometry()
        document.bakeActiveLayerEffects()
        guard let bitmap = document.activeBitmap else { return ["error": "No active layer"] }
        let stroke = ImageEditorRaster.color(from: strokeHex) ?? session.primaryCGColor
        let fill = fillHex.flatMap { ImageEditorRaster.color(from: $0) }
        guard let output = ImageEditorRaster.drawShape(
            bitmap, shape: kind, from: clamp(from, to: document.canvasSize),
            to: clamp(to, to: document.canvasSize), stroke: stroke, fill: fill,
            lineWidth: CGFloat(width),
            cornerRadius: CGFloat(cornerRadius),
            dashed: dashed,
            contentOffset: document.activeLayerOffset)
        else { return ["error": "shape failed"] }
        document.replaceActiveBitmap(output, title: kind.localizedTitle)
        return ["ok": true]
    }

    /// 画笔预设（v0.9.9 件 ⑥-1）：内置 8 个只读；用户预设按 id/名字应用。
    /// `save` 不给 settings 时从会话当前画笔捕获；`op` 缺省 = apply（兼容旧调用）。
    private static func brushPreset(_ body: [String: Any],
                                    session: ImageEditorSession) -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "apply"
        let store = ImageBrushPresetStore.shared
        let query = (body["name"] as? String) ?? (body["id"] as? String)
        switch op {
        case "list":
            return ["ok": true, "count": store.presets.count,
                    "presets": store.presets.map(brushPresetDict)]
        case "save":
            guard let name = body["name"] as? String,
                  !ImageBrushPresetCore.normalizedName(name).isEmpty else {
                return ["error": "brushpreset save needs name"]
            }
            let settings = Self.brushSettings(from: body, base: session.brushSettings)
            switch store.save(name: name, settings: settings) {
            case .saved(let preset, _):
                return ["ok": true, "preset": brushPresetDict(preset)]
            case .emptyName:
                return ["error": "brushpreset save needs name"]
            case .reservedName:
                return ["error": "brush preset name is reserved by a built-in preset"]
            case .limitReached:
                return ["error": "brush preset limit reached ("
                    + "\(ImageBrushPresetCore.maxCount))"]
            }
        case "apply":
            guard let query, !query.isEmpty else {
                return ["error": "brushpreset apply needs name"]
            }
            if let builtin = builtinBrushPreset(query) {
                session.applyBrushPreset(builtin)
                return ["ok": true, "kind": "builtin", "preset": builtin.id,
                        "name": builtin.name,
                        "settings": session.brushSettings.dictionary]
            }
            guard let preset = store.matching(query) else {
                return ["error": "Unknown brush preset. Options: "
                    + ImageBrushSettings.presets.map(\.id).joined(separator: ", ")
                    + (store.presets.isEmpty ? "" : ", "
                        + store.presets.map(\.name).joined(separator: ", "))]
            }
            session.applyBrushSettings(preset.settings)
            return ["ok": true, "kind": "user", "preset": preset.id.uuidString,
                    "name": preset.name,
                    "settings": session.brushSettings.dictionary]
        case "delete":
            guard let query, !query.isEmpty else {
                return ["error": "brushpreset delete needs name or id"]
            }
            if builtinBrushPreset(query) != nil {
                return ["error": "built-in brush presets are read-only"]
            }
            guard let preset = store.matching(query) else {
                return ["error": "no such brush preset"]
            }
            store.delete(id: preset.id)
            return ["ok": true, "deleted": preset.id.uuidString,
                    "count": store.presets.count]
        default:
            return ["error": "brushpreset op must be save|list|apply|delete"]
        }
    }

    private static func builtinBrushPreset(_ query: String) -> ImageBrushSettings.Preset? {
        let wanted = query.lowercased()
        return ImageBrushSettings.presets.first {
            $0.id.lowercased() == wanted || $0.name.lowercased() == wanted
        }
    }

    private static func brushPresetDict(_ preset: ImageBrushPreset) -> [String: Any] {
        ["id": preset.id.uuidString, "name": preset.name,
         "settings": preset.settings.dictionary]
    }

    /// 桥参数 → 画笔设置：`settings` 子字典优先，其次顶层同名字段；缺省继承
    /// 当前画笔（所以 `save {name}` 就是“保存当前画笔”）。
    private static func brushSettings(from body: [String: Any],
                                      base: ImageBrushSettings) -> ImageBrushSettings {
        let nested = body["settings"] as? [String: Any]
        func value(_ key: String) -> Any? { nested?[key] ?? body[key] }
        var settings = base
        if let v = number(value("size")) { settings.size = v }
        if let v = number(value("opacity")) { settings.opacity = v }
        if let v = number(value("hardness")) { settings.hardness = v }
        if let v = number(value("spacing")) { settings.spacing = v }
        if let v = number(value("flow")) { settings.flow = v }
        if let v = number(value("roundness")) { settings.roundness = v }
        if let v = number(value("angle")) { settings.angle = v }
        if let v = number(value("smoothing")) { settings.smoothing = v }
        if let v = value("pressureSize") as? Bool { settings.pressureSize = v }
        if let v = value("pressureFlow") as? Bool { settings.pressureFlow = v }
        return settings.clamped
    }

    /// 文字样式预设（v0.9.8 件 ⑥-1）：save 从层或会话当前样式抓取，apply 同时
    /// 更新会话默认（下一段文字）与目标文字层；delete/list 供 UI/Agent 管理。
    private static func textStyle(body: [String: Any], session: ImageEditorSession,
                                  document: ImageEditorDocument) -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "list"
        let store = ImageTextPresetStore.shared
        switch op {
        case "list":
            return ["ok": true, "count": store.presets.count,
                    "presets": store.presets.map(textPresetDict)]
        case "save":
            guard let name = body["name"] as? String,
                  !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return ["error": "textstyle save needs name"]
            }
            let spec: ImageTextSpec
            if let layerID = (body["layer"] as? String).flatMap(UUID.init(uuidString:)) {
                guard let stored = document.textSpec(of: layerID) else {
                    return ["error": "layer is not a text layer"]
                }
                spec = stored
            } else {
                spec = session.textStyleSpec()
            }
            guard let preset = store.save(name: name, from: spec) else {
                return ["error": "textstyle save rejected"]
            }
            return ["ok": true, "preset": textPresetDict(preset)]
        case "apply":
            guard let name = body["name"] as? String,
                  let preset = store.preset(named: name) else {
                return ["error": "no such text preset"]
            }
            let layerID = (body["layer"] as? String).flatMap(UUID.init(uuidString:))
            if let layerID, document.textSpec(of: layerID) == nil {
                return ["error": "layer is not a text layer"]
            }
            let applied = session.applyTextPreset(preset, to: layerID)
            if layerID != nil, applied == nil {
                return ["error": "text preset apply failed (locked layer?)"]
            }
            return ["ok": true, "preset": textPresetDict(preset),
                    "layer": applied?.uuidString ?? NSNull(),
                    "sessionUpdated": true]
        case "delete":
            guard let name = body["name"] as? String else {
                return ["error": "textstyle delete needs name"]
            }
            store.delete(name: name)
            return ["ok": true, "count": store.presets.count]
        default:
            return ["error": "textstyle op must be save|apply|list|delete"]
        }
    }

    private static func textPresetDict(_ preset: ImageTextPreset) -> [String: Any] {
        ["id": preset.id.uuidString, "name": preset.name,
         "fontName": preset.fontName ?? "", "weight": preset.weight,
         "fontSize": preset.fontSize, "colorHex": preset.colorHex,
         "alignment": preset.alignment, "lineSpacing": preset.lineSpacing,
         "strokeWidth": preset.strokeWidth, "strokeColorHex": preset.strokeColorHex,
         "shadow": preset.shadow, "backgroundHex": preset.backgroundHex ?? NSNull(),
         "maxWidth": preset.maxWidth, "tracking": preset.tracking,
         "vertical": preset.vertical]
    }

    /// 文字（可再编辑）：新建 = 自己的透明图层；`layer` = 重编辑该文字层
    /// （未给的字段继承原规格，锚点保留原位）。
    private static func text(body: [String: Any], session: ImageEditorSession,
                             document: ImageEditorDocument) throws -> [String: Any] {
        guard let value = body["text"] as? String, !value.isEmpty else {
            return ["error": "text needs text"]
        }
        // 起始规格：重编辑 = 原规格（未给字段保持原样）；新建 = 会话默认。
        var spec: ImageTextSpec
        let editID = (body["layer"] as? String).flatMap(UUID.init(uuidString:))
        if let editID {
            guard let stored = document.textSpec(of: editID) else {
                return ["error": "layer is not a text layer"]
            }
            guard !document.isLayerLocked(editID) else { return ["error": "Layer is locked"] }
            spec = stored
            spec.text = value
        } else {
            spec = ImageTextSpec(
                text: value,
                anchorX: Double((Self.point(body["at"]) ?? CGPoint(x: 20, y: 20)).x),
                anchorY: Double((Self.point(body["at"]) ?? CGPoint(x: 20, y: 20)).y))
            spec.fontName = session.textFontFamily
            spec.weight = session.textWeight
            spec.fontSize = Double(session.fontSize)
            spec.colorHex = ImageEditorRaster.hexString(from: session.primaryCGColor)
            spec.alignment = session.textAlignment
            spec.lineSpacing = session.textLineSpacing
            spec.strokeWidth = Double(session.textStrokeWidth)
            spec.shadow = session.textShadow
            spec.maxWidth = session.textMaxWidth
            spec.tracking = session.textTracking
            spec.vertical = session.textVertical
            if session.textBackground {
                spec.backgroundHex = ImageEditorRaster.hexString(
                    from: ImageEditorRaster.color(from: NSColor(session.textBackgroundColor)))
            }
        }
        if let at = Self.point(body["at"]) {
            let clamped = clamp(at, to: document.canvasSize)
            spec.anchorX = Double(clamped.x)
            spec.anchorY = Double(clamped.y)
        }
        if let v = body["font"] as? String { spec.fontName = v }
        if let v = body["weight"] as? String { spec.weight = v }
        if let v = Self.number(body["size"]) { spec.fontSize = v }
        if let v = body["color"] as? String { spec.colorHex = v }
        if let v = body["align"] as? String { spec.alignment = v }
        if let v = Self.number(body["lineSpacing"]) { spec.lineSpacing = v }
        if let v = Self.number(body["maxWidth"]) { spec.maxWidth = v }
        if let v = Self.number(body["tracking"]) { spec.tracking = v }
        if let v = body["vertical"] as? Bool { spec.vertical = v }
        // 路径文字（v0.9.4 件 6-2）：pathLayer = 形状层 id；空串 = 解开附着。
        if let raw = body["pathLayer"] as? String {
            if raw.isEmpty {
                spec.pathLayerID = nil
                spec.pathGeometry = nil
            } else if let id = UUID(uuidString: raw) {
                spec.pathLayerID = id
            } else {
                return ["error": "pathLayer must be a layer id"]
            }
        }
        if let v = Self.number(body["pathStartAngle"]) { spec.pathStartAngle = v }
        if let v = body["pathClockwise"] as? Bool { spec.pathClockwise = v }
        if let v = Self.number(body["pathOffset"]) { spec.pathOffset = v }
        if let v = Self.number(body["pathPadding"]) { spec.pathRadiusPadding = v }
        if let v = Self.number(body["strokeWidth"]) { spec.strokeWidth = v }
        if let v = body["strokeColor"] as? String { spec.strokeColorHex = v }
        if let v = body["shadow"] as? Bool { spec.shadow = v }
        if let v = body["background"] as? Bool {
            spec.backgroundHex = v
                ? (body["backgroundColor"] as? String)
                    ?? ImageEditorRaster.hexString(
                        from: ImageEditorRaster.color(from: NSColor(session.textBackgroundColor)))
                : nil
        } else if let v = body["backgroundColor"] as? String, v.isEmpty == false {
            spec.backgroundHex = v
        }
        if let editID {
            guard document.updateTextLayer(editID, spec: spec) else {
                return ["error": "text failed"]
            }
            return ["ok": true, "edited": true, "layer": editID.uuidString]
        }
        guard let id = document.addTextLayer(spec: spec) else {
            return ["error": "text failed"]
        }
        return ["ok": true, "layer": id.uuidString]
    }

    private static func fill(body: [String: Any], document: ImageEditorDocument) throws -> [String: Any] {
        guard document.activeBitmap != nil else { return ["error": "No active layer"] }
        guard let hex = body["color"] as? String else {
            return ["error": "fill needs color (hex)"]
        }
        let rect = Self.rect(body["rect"])
            ?? CGRect(origin: .zero, size: document.canvasSize)
        if let error = fillActiveLayer(document, colorHex: hex, rect: rect) {
            return ["error": error]
        }
        return ["ok": true]
    }

    /// 复用填充路径（v0.9.43 I-14）：模板背景色与 `fill` 命令同一文档 API。
    /// 返回 nil = 成功；非 nil = 错误文案。
    @discardableResult
    static func fillActiveLayer(_ document: ImageEditorDocument, colorHex: String,
                                rect: CGRect? = nil, title: String = "Fill") -> String? {
        guard let bitmap = document.activeBitmap else { return "No active layer" }
        guard let color = ImageEditorRaster.color(from: colorHex) else {
            return "fill needs color (hex)"
        }
        let target = rect ?? CGRect(origin: .zero, size: document.canvasSize)
        guard let ctx = ImageEditorRaster.drawingContext(bitmap) else {
            return "fill failed"
        }
        let offset = document.activeLayerOffset
        if offset != .zero {
            ctx.translateBy(x: -offset.width, y: -offset.height)
        }
        ctx.setFillColor(color)
        ctx.fill(target)
        guard let filled = ctx.makeImage() else { return "fill failed" }
        var output = filled
        if let mask = document.selectionMaskImage(),
           let blended = ImageEditorRaster.maskedBlend(base: bitmap, effect: filled,
                                                       mask: mask) {
            output = blended
        }
        document.replaceActiveBitmap(output, title: title)
        return nil
    }

    private static func mosaic(body: [String: Any], document: ImageEditorDocument) throws -> [String: Any] {
        guard let bitmap = document.activeBitmap else { return ["error": "No active layer"] }
        var selection = document.selection
        let rect = Self.rect(body["rect"])
            ?? selection.bounds(canvasSize: document.canvasSize)
        guard var target = rect else { return ["error": "mosaic needs rect or a selection"] }
        target = target.intersection(CGRect(origin: .zero, size: document.canvasSize))
        let block = Self.number(body["block"]).map { CGFloat($0) } ?? 12
        guard let output = ImageEditorRaster.mosaic(bitmap, rect: target, block: block,
                                               contentOffset: document.activeLayerOffset) else {
            return ["error": "mosaic failed"]
        }
        document.replaceActiveBitmap(output, title: "Mosaic")
        return ["ok": true]
    }

    private static func select(body: [String: Any], session: ImageEditorSession,
                               document: ImageEditorDocument) async -> [String: Any] {
        // 命令/Agent 改选区 → 画布提示脉冲（清除不算；UI 画布自绘不走这里）。
        let result = await selectCore(body: body, session: session, document: document)
        if result["error"] == nil,
           let selection = result["selection"] as? String, selection != "none" {
            session.pulseSelection()
        }
        return result
    }

    private static func selectCore(body: [String: Any], session: ImageEditorSession,
                                   document: ImageEditorDocument) async -> [String: Any] {
        let kind = (body["kind"] as? String)?.lowercased() ?? "rect"
        let feather = Self.number(body["feather"]) ?? session.selectionFeather
        let combine = ImageEditorRaster.SelectionCombine(
            rawValue: (body["mode"] as? String)?.lowercased() ?? "replace") ?? .replace
        switch kind {
        case "clear", "none", "deselect":
            document.clearSelection()
            return ["ok": true, "selection": "none"]
        case "all":
            document.selectAll()
            return ["ok": true, "selection": "all"]
        case "invert":
            document.invertSelection()
            return ["ok": true, "selection": document.selection.describe]
        case "rect", "ellipse":
            guard let rect = Self.rect(body["rect"]) else {
                return ["error": "select rect needs rect: [x, y, w, h]"]
            }
            document.setSelectionRect(rect, ellipse: kind == "ellipse",
                                      feather: feather, combine: combine)
            return ["ok": true, "selection": document.selection.describe]
        case "lasso":
            guard let raw = body["points"] as? [[Any]], let pts = Self.points(raw), pts.count >= 3 else {
                return ["error": "lasso needs points: [[x,y], ...]"]
            }
            let mask = ImageEditorRaster.polygonMask(points: pts,
                                                     size: document.canvasSize,
                                                     feather: 0)
            document.setSelectionMask(mask, feather: feather, combine: combine)
            return ["ok": true, "selection": document.selection.describe]
        case "wand", "magicwand":
            guard let at = Self.point(body["at"]) ?? Self.rect(body["rect"]).map({
                CGPoint(x: $0.midX, y: $0.midY)
            }) else { return ["error": "wand needs at:[x,y]"] }
            guard let composite = document.composite(),
                  let mask = ImageSelectionAdvanced.magicWandMask(
                      image: composite, start: at,
                      tolerance: Self.number(body["tolerance"]) ?? session.wandTolerance,
                      contiguous: true) else {
                return ["error": "wand failed"]
            }
            document.setSelectionMask(mask, feather: feather, combine: combine)
            return ["ok": true, "selection": document.selection.describe]
        case "color", "colorrange":
            // 色彩范围（v0.8.86 批 1）：目标色 = color 十六进制或 at 取样。
            guard let composite = document.composite() else {
                return ["error": "No image to sample"]
            }
            var target: CGColor?
            if let hex = body["color"] as? String {
                target = ImageEditorRaster.color(from: hex)
            } else if let at = Self.point(body["at"]) {
                target = ImageEditorRaster.sampleColor(composite, at: at)
            }
            guard let targetColor = target else {
                return ["error": "color range needs color hex or at:[x,y]"]
            }
            let ns = NSColor(cgColor: targetColor)?.usingColorSpace(.sRGB) ?? .black
            let tolerance = (Self.number(body["tolerance"]) ?? 32) / 255
            guard let mask = ImageSelectionRange.colorRangeMask(
                image: composite,
                target: (Double(ns.redComponent), Double(ns.greenComponent),
                         Double(ns.blueComponent)),
                tolerance: tolerance) else {
                return ["error": "color range failed"]
            }
            document.setSelectionMask(mask, feather: feather, combine: combine)
            return ["ok": true, "selection": document.selection.describe]
        case "luminance", "luminosity":
            guard let composite = document.composite() else {
                return ["error": "No image to scan"]
            }
            let band = (body["band"] as? String) ?? "midtones"
            guard let bounds = ImageSelectionRange.luminanceBounds(band: band) else {
                return ["error": "luminance band must be shadows|midtones|highlights"]
            }
            let low = Self.number(body["low"]).map { $0 / 255 } ?? bounds.low
            let high = Self.number(body["high"]).map { $0 / 255 } ?? bounds.high
            guard let mask = ImageSelectionRange.luminanceMask(
                image: composite, low: low, high: high) else {
                return ["error": "luminance range failed"]
            }
            document.setSelectionMask(mask, feather: feather, combine: combine)
            return ["ok": true, "selection": document.selection.describe]
        case "subject":
            // 选择主体（v0.8.86 批 1）：Vision 前景实例蒙版 → 选区。
            guard let composite = document.composite() else {
                return ["error": "No image to analyze"]
            }
            guard let mask = await ImageAICore.subjectMask(composite) else {
                return ["error": "No subject found"]
            }
            document.setSelectionMask(mask, feather: feather, combine: combine)
            return ["ok": true, "selection": document.selection.describe]
        default:
            return ["error": "Unknown selection kind '\(kind)'"]
        }
    }

    private static func layer(body: [String: Any], document: ImageEditorDocument) -> [String: Any] {
        let op = (body["op"] as? String)?.lowercased() ?? "add"
        switch op {
        case "add":
            _ = document.addLayer(name: body["name"] as? String)
            return ["ok": true, "layers": document.layers.count]
        case "duplicate":
            document.duplicateActiveLayer()
            return ["ok": true, "layers": document.layers.count]
        case "delete":
            document.deleteActiveLayer()
            return ["ok": true, "layers": document.layers.count]
        case "merge":
            document.mergeDown()
            return ["ok": true, "layers": document.layers.count]
        case "stack":
            // 自动对齐 + 堆栈（v0.9.20 ⑥-1）：选中层合成一个新图层（一次 undo）。
            guard let modeRaw = (body["mode"] as? String)?.lowercased(),
                  let mode = LayerStackCore.Mode(rawValue: modeRaw) else {
                return ["error": "stack needs mode mean|median|max|min|sharpest"]
            }
            let alignFlag: Bool
            if let flag = body["align"] as? Bool {
                alignFlag = flag
            } else if let raw = body["align"] as? String {
                alignFlag = !["off", "none", "false"].contains(raw.lowercased())
            } else {
                alignFlag = true
            }
            let transformFlag = (body["transform"] as? Bool)
                ?? ((body["align"] as? String)?.lowercased() == "full")
            guard let outcome = document.alignAndStackSelectedLayersDetailed(
                mode: mode, align: alignFlag, transform: transformFlag) else {
                return ["error": "stack needs 2+ selected pixel layers (alignment may also reject low-texture references)"]
            }
            let transforms: [[String: Any]] = outcome.transforms.map { item in
                ["dx": item.dx, "dy": item.dy,
                 "rotation": item.rotationDegrees, "scale": item.scale,
                 "confidence": item.confidence]
            }
            return ["ok": true, "layer": outcome.layerID.uuidString,
                    "layers": document.layers.count,
                    "transform": transformFlag, "transforms": transforms]
        case "flatten":
            document.flattenLayers()
            return ["ok": true, "layers": document.layers.count]
        case "style":
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            var style = document.activeLayer?.style ?? ImageLayerStyle()
            if let v = body["shadow"] as? Bool { style.shadowEnabled = v }
            if let v = Self.number(body["shadowRadius"]) { style.shadowRadius = v }
            if let v = Self.number(body["shadowOpacity"]) { style.shadowOpacity = v }
            if let v = Self.number(body["shadowOffsetX"]) { style.shadowOffsetX = v }
            if let v = Self.number(body["shadowOffsetY"]) { style.shadowOffsetY = v }
            if let v = body["shadowColor"] as? String { style.shadowColor = v }
            if let v = body["stroke"] as? Bool { style.strokeEnabled = v }
            if let v = Self.number(body["strokeWidth"]) { style.strokeWidth = v }
            if let v = body["strokeColor"] as? String { style.strokeColor = v }
            if let v = body["glow"] as? Bool { style.glowEnabled = v }
            if let v = Self.number(body["glowRadius"]) { style.glowRadius = v }
            if let v = Self.number(body["glowOpacity"]) { style.glowOpacity = v }
            if let v = body["glowColor"] as? String { style.glowColor = v }
            if let v = body["innerShadow"] as? Bool { style.innerShadowEnabled = v }
            if let v = Self.number(body["innerShadowRadius"]) { style.innerShadowRadius = v }
            if let v = Self.number(body["innerShadowOpacity"]) { style.innerShadowOpacity = v }
            if let v = Self.number(body["innerShadowOffsetX"]) { style.innerShadowOffsetX = v }
            if let v = Self.number(body["innerShadowOffsetY"]) { style.innerShadowOffsetY = v }
            if let v = body["innerShadowColor"] as? String { style.innerShadowColor = v }
            if let v = body["colorOverlay"] as? Bool { style.colorOverlayEnabled = v }
            if let v = body["colorOverlayColor"] as? String { style.colorOverlayColor = v }
            if let v = Self.number(body["colorOverlayOpacity"]) { style.colorOverlayOpacity = v }
            if let v = body["bevel"] as? Bool { style.bevelEnabled = v }
            if let v = Self.number(body["bevelSize"]) { style.bevelSize = v }
            if let v = Self.number(body["bevelDepth"]) { style.bevelDepth = v }
            if let v = body["bevelHighlightColor"] as? String { style.bevelHighlightColor = v }
            if let v = body["bevelShadowColor"] as? String { style.bevelShadowColor = v }
            document.setLayerStyle(id, style: style)
            return ["ok": true, "style": style.isActive,
                    "innerShadow": style.innerShadowEnabled,
                    "colorOverlay": style.colorOverlayEnabled,
                    "bevel": style.bevelEnabled]
        case "smart":
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            let mode = (body["mode"] as? String)?.lowercased() ?? "replace"
            if mode == "clear" {
                document.setLayerSource(id, source: nil)
                return ["ok": true, "smart": false]
            }
            if mode == "check" {
                guard let source = document.activeLayer?.source else {
                    return ["ok": true, "smart": false]
                }
                return Self.smartSourcePayload(source)
            }
            if mode == "relink" || mode == "update" {
                guard let existing = document.activeLayer?.source,
                      let url = body["path"].flatMap({ $0 as? String }).map({
                          URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)
                      }) ?? LayerSourceCore.resolveURL(existing) else {
                    return ["error": "\(mode) needs a path or a linked source"]
                }
                guard let image = ImageTransforms.load(from: url),
                      let linked = LayerSourceCore.link(
                        url: url, fileName: url.lastPathComponent,
                        pixelWidth: image.width, pixelHeight: image.height) else {
                    return ["error": "linked source is not a readable image"]
                }
                document.replaceBitmap(id, with: image,
                                       title: mode == "relink" ? "Relink Smart Object" : "Update Linked Source")
                document.setLayerSource(id, source: LayerSourceCore.replacing(existing, with: linked))
                return ["ok": true, "smart": true, "name": linked.fileName,
                        "kind": linked.kind.rawValue, "status": "unchanged"]
            }
            guard let path = body["path"] as? String else {
                return ["error": "smart replace needs path"]
            }
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard let image = ImageTransforms.load(from: url) else {
                return ["error": "smart replace needs a readable image path"]
            }
            if mode == "link" {
                guard let linked = LayerSourceCore.link(
                    url: url, fileName: url.lastPathComponent,
                    pixelWidth: image.width, pixelHeight: image.height) else {
                    return ["error": "link needs a readable image path"]
                }
                document.replaceBitmap(id, with: image, title: "Link Smart Object")
                document.setLayerSource(id, source: linked)
                return ["ok": true, "smart": true, "name": linked.fileName,
                        "kind": linked.kind.rawValue]
            }
            guard let data = try? Data(contentsOf: url),
                  let source = LayerSourceCore.makeEmbedded(
                    data: data, fileName: url.lastPathComponent,
                    pixelWidth: image.width, pixelHeight: image.height) else {
                return ["error": "smart replace needs a readable image path"]
            }
            document.replaceBitmap(id, with: image, title: "Replace Smart Object")
            document.setLayerSource(id, source: source)
            return ["ok": true, "smart": true, "name": source.fileName]
        case "smartsource":
            guard let source = document.activeLayer?.source else {
                return ["ok": true, "smart": false]
            }
            return Self.smartSourcePayload(source)
        case "scale":
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            document.setLayerScale(id, Self.number(body["scale"]) ?? 1)
            return ["ok": true]
        case "rotate":
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            document.setLayerRotation(id, Self.number(body["angle"]) ?? 0)
            return ["ok": true]
        case "resett": 
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            document.resetLayerTransform(id)
            return ["ok": true]
        case "lock":
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            document.setLayerLocked(id, locked: true)
            return ["ok": true, "locked": true]
        case "unlock":
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            document.setLayerLocked(id, locked: false)
            return ["ok": true, "locked": false]
        case "up":
            document.moveActiveLayer(up: true)
            return ["ok": true]
        case "down":
            document.moveActiveLayer(up: false)
            return ["ok": true]
        case "select":
            if let ids = body["ids"] as? [String], !ids.isEmpty {
                let resolved = ids.compactMap { query in
                    document.layers.first(where: {
                        $0.id.uuidString.lowercased() == query.lowercased()
                            || $0.name.lowercased() == query.lowercased()
                    })?.id
                }
                guard !resolved.isEmpty else { return ["error": "No layers matched ids"] }
                document.selectLayer(resolved[0])
                for id in resolved.dropFirst() {
                    document.selectLayer(id, extending: true)
                }
                return ["ok": true, "selected": resolved.map(\.uuidString),
                        "active": document.activeLayer?.name ?? ""]
            }
            guard let idString = body["id"] as? String,
                  let id = document.layers.first(where: {
                      $0.id.uuidString.lowercased() == idString.lowercased()
                          || $0.name.lowercased() == idString.lowercased()
                  })?.id else {
                return ["error": "No layer matches '\(body["id"] ?? "")'"]
            }
            document.selectLayer(id)
            return ["ok": true, "active": document.activeLayer?.name ?? ""]
        case "align":
            guard let raw = (body["mode"] as? String)?.lowercased(),
                  let mode = ImageLayerAlignCore.Align(rawValue: raw) else {
                return ["error": "align needs mode left|center|right|top|middle|bottom"]
            }
            let moved = document.alignSelectedLayers(mode)
            return ["ok": true, "moved": moved, "selected": document.selectedLayerIDs.count]
        case "distribute":
            guard let raw = (body["axis"] as? String)?.lowercased(),
                  let axis = ImageLayerAlignCore.Axis(rawValue: raw) else {
                return ["error": "distribute needs axis horizontal|vertical"]
            }
            let moved = document.distributeSelectedLayers(axis)
            return ["ok": true, "moved": moved, "selected": document.selectedLayerIDs.count]
        case "visible":
            // 默认管当前图层；给了 id（uuid 或名字）就点名——桥上的检查要能逐个隐藏。
            let requested = (body["id"] as? String).flatMap { raw -> UUID? in
                raw.isEmpty ? nil : document.layers.first(where: {
                    $0.id.uuidString.lowercased() == raw.lowercased()
                        || $0.name.lowercased() == raw.lowercased()
                })?.id
            }
            if let raw = body["id"] as? String, !raw.isEmpty, requested == nil {
                return ["error": "No layer matches '\(raw)'"]
            }
            guard let id = requested ?? document.activeLayer?.id else {
                return ["error": "No active layer"]
            }
            document.setLayerVisible(id, visible: body["visible"] as? Bool ?? true)
            return ["ok": true]
        case "opacity":
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            document.setLayerOpacity(id, opacity: Self.number(body["opacity"]) ?? 1)
            return ["ok": true]
        case "fill":
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            document.setLayerFill(id, fill: Self.number(body["fill"]) ?? 1)
            return ["ok": true]
        case "blend":
            // 大小写无关匹配（rawValue 多为驼峰：colorBurn / linearBurn……
            // 旧实现先 lowercased 再比 rawValue，多词模式经命令永远设不上）。
            guard let id = document.activeLayer?.id,
                  let raw = (body["blend"] as? String)?.lowercased(),
                  let blend = ImageEditorBlend.allCases.first(
                      where: { $0.rawValue.lowercased() == raw }) else {
                return ["error": "Unknown blend mode. Options: "
                    + ImageEditorBlend.allCases.map(\.rawValue).joined(separator: ", ")]
            }
            document.setLayerBlend(id, blend: blend)
            return ["ok": true]
        case "name":
            guard let id = document.activeLayer?.id,
                  let name = body["name"] as? String else {
                return ["error": "name needs name"]
            }
            document.renameLayer(id, name: name)
            return ["ok": true]
        case "clip", "unclip":
            guard let id = document.activeLayer?.id else { return ["error": "No active layer"] }
            let clipped = op == "clip" ? (body["clipped"] as? Bool ?? true) : false
            guard document.setLayerClipped(id, clipped: clipped) else {
                return ["error": "Clipping needs a visible pixel layer below in the same group"]
            }
            return ["ok": true, "clipped": clipped]
        default:
            return ["error": "Unknown layer op '\(op)'"]
        }
    }

    // MARK: - 状态

    private static func state(_ session: ImageEditorSession) -> [String: Any] {
        let document = session.document
        let layers: [[String: Any]] = document.layers.map { layer in
            [
                "id": layer.id.uuidString,
                "name": layer.name,
                "visible": layer.isVisible,
                "opacity": layer.opacity,
                "blend": layer.blend.rawValue,
                "offsetX": Double(layer.offset.width),
                "offsetY": Double(layer.offset.height),
                "scale": layer.scale,
                "rotation": layer.rotation,
                "locked": layer.isLocked,
                "active": layer.id == document.activeLayerID,
                "selected": document.selectedLayerIDs.contains(layer.id),
                "text": layer.textSpec != nil,
                "textStyle": layer.textSpec.map { spec -> [String: Any] in
                    ["fontName": spec.fontName ?? "", "weight": spec.weight,
                     "fontSize": spec.fontSize, "colorHex": spec.colorHex,
                     "alignment": spec.alignment, "lineSpacing": spec.lineSpacing,
                     "strokeWidth": spec.strokeWidth,
                     "strokeColorHex": spec.strokeColorHex,
                     "shadow": spec.shadow,
                     "backgroundHex": spec.backgroundHex ?? NSNull(),
                     "maxWidth": spec.maxWidth, "tracking": spec.tracking,
                     "vertical": spec.vertical]
                } ?? NSNull(),
                "pathText": layer.textSpec?.pathGeometry != nil,
                "style": layer.style?.isActive ?? false,
                "smart": layer.isSmartObject,
                "smartName": layer.source?.fileName ?? "",
                "smartMissing": layer.source?.kind == .missing,
                "adjust": layer.adjust?.isNeutral == false,
                "filter": (layer.filter != nil && layer.filter != ImageFilterPreset.none)
                    ? layer.filter!.rawValue : "",
                "adjustment": layer.isAdjustment,
                "shape": layer.shapeSpec != nil,
                "shapeKind": layer.shapeSpec?.kind ?? "",
                "booleanPath": !(layer.shapeSpec?.pathContours?.isEmpty ?? true),
                "fillOpacity": layer.fillOpacity,
                "mask": layer.hasMask,
                "vectorMask": layer.vectorMask.map {
                    ["points": $0.points.count, "feather": $0.feather,
                     "inverted": $0.inverted,
                     "pointData": $0.points.map { [$0.x, $0.y] }] as [String: Any]
                } ?? NSNull(),
                "textAnchor": layer.textSpec.map { spec -> [String: Any] in
                    var out: [String: Any] = [
                        "anchorX": spec.anchorX, "anchorY": spec.anchorY,
                        "inkBoxX": spec.inkBoxX, "inkBoxY": spec.inkBoxY,
                    ]
                    if let g = spec.pathGeometry {
                        out["pathX"] = g.x
                        out["pathY"] = g.y
                        out["pathWidth"] = g.width
                        out["pathHeight"] = g.height
                    }
                    return out
                } ?? NSNull(),
                "shapeGeometry": layer.shapeSpec.map { spec -> [String: Any] in
                    var out: [String: Any] = [
                        "kind": spec.kind, "fromX": spec.fromX, "fromY": spec.fromY,
                        "toX": spec.toX, "toY": spec.toY,
                    ]
                    if let contours = spec.pathContours {
                        out["pathContours"] = contours.map { contour in
                            contour.map { [$0.x, $0.y] }
                        }
                    }
                    return out
                } ?? NSNull(),
                "psdAdjustmentPresent": layer.psdAdjustment != nil,
                "clipped": layer.isClipped,
                "clipBase": layer.isClipped
                    ? (document.clippingBaseID(for: layer.id)?.uuidString ?? "")
                    : "",
            ]
        }
        return [
            "ok": true,
            "file": session.fileURL?.path ?? "",
            // 大图护栏（v0.8.91 件 14）：按缩小副本打开时是缩小前的"宽×高"。
            "downsampledFrom": session.downsampledFrom ?? NSNull(),
            "width": Int(document.canvasSize.width),
            "height": Int(document.canvasSize.height),
            "tool": session.tool.rawValue,
            "color": ImageEditorRaster.hexString(from: session.primaryCGColor),
            "secondaryColor": ImageEditorRaster.hexString(
                from: ImageEditorRaster.color(from: NSColor(session.secondaryColor))),
            "brushSize": Double(session.brushSize),
            "transformMode": session.isTransformMode,
            // 命令面自发现（v0.8.86 批 2）：动作清单与 capabilityActions 同源。
            "capabilities": Self.capabilityActions,
            // 画笔引擎设置（v0.8.85 批 3）：间距/流量/圆度/角度/平滑/压感。
            "brush": [
                "size": Double(session.brushSize),
                "opacity": session.brushOpacity,
                "hardness": session.brushHardness,
                "spacing": session.brushSpacing,
                "flow": session.brushFlow,
                "roundness": session.brushRoundness,
                "angle": session.brushAngle,
                "smoothing": session.brushSmoothing,
                "pressureSize": session.brushPressureSize,
                "pressureFlow": session.brushPressureFlow,
            ] as [String: Any],
            // 用户画笔预设（v0.9.9 件 ⑥-1）：内置 8 个仍只读，不在这里列。
            "userBrushPresets": ImageBrushPresetStore.shared.presets.map(brushPresetDict),
            "layerOffset": [Double(document.activeLayerOffset.width),
                            Double(document.activeLayerOffset.height)],
            "layerScale": document.activeLayer?.scale ?? 1,
            "layerRotation": document.activeLayer?.rotation ?? 0,
            "zoom": Double(session.canvas.zoom),
            "selection": document.selection.describe,
            "selectionEmpty": document.selection.isEmpty,
            "selectionEllipse": document.selection.isEllipse,
            "selectionPulse": session.selectionPulse,
            "refine": [
                "active": session.isRefineActive,
                "previewReady": session.refinePreviewReady,
                "compositeReady": session.refinePreviewComposite != nil,
                "output": session.refineOutput.rawValue,
                "background": session.refineBackground.rawValue,
                "radius": session.refineParameters.radius,
                "smooth": session.refineParameters.smooth,
                "feather": session.refineParameters.feather,
                "contrast": session.refineParameters.contrast,
                "shift": session.refineParameters.shift,
                "decontaminate": session.refineParameters.decontaminate,
            ] as [String: Any],
            "history": document.historyTitles,
            "snapshots": document.snapshots.map {
                ["id": $0.id.uuidString, "name": $0.name] as [String: Any]
            },
            "presets": ImageAdjustPresetStore.shared.presets.map {
                ["id": $0.id.uuidString, "name": $0.name] as [String: Any]
            },
            "export": [
                "quality": AppPrefs.defaults.double(forKey: "imagePro.exportQuality"),
                "scale": AppPrefs.defaults.double(forKey: "imagePro.exportScale"),
                "profile": AppPrefs.defaults.string(forKey: "imagePro.exportProfile") ?? "preserve",
                "depth": AppPrefs.defaults.integer(forKey: "imagePro.exportDepth"),
                "dpi": AppPrefs.defaults.double(forKey: "imagePro.exportDPI"),
                "sharpen": AppPrefs.defaults.double(forKey: "imagePro.exportSharpen"),
            ] as [String: Any],
            "redoCount": document.redoCount,
            "dirty": document.isDirty,
            // 文档像素格式（v0.8.85 批 1）：工作色域/位深/源配置——Agent 与
            // 回归套件据此断言色彩管线没降质。注意别与 `color`（前景色）混。
            "pixelFormat": [
                "workingSpace": document.pixelFormat.space.rawValue,
                "bitDepth": document.pixelFormat.clampedBitDepth,
                "sourceProfile": document.pixelFormat.sourceProfileName ?? "",
            ] as [String: Any],
            // 大图内存预算（v0.9.35 I-04）：当前文档尺寸/层数/位深/蒙版/选区的区间与假设（不含像素内容）。
            "memoryBudget": {
                let maskCount = document.layers.filter { $0.hasMask }.count
                if case .success(let budget) = LargeImagePolicy.budget(
                    width: Int(document.canvasSize.width),
                    height: Int(document.canvasSize.height),
                    layers: max(1, document.layers.count),
                    bitsPerComponent: document.pixelFormat.clampedBitDepth,
                    masks: maskCount,
                    hasSelection: !document.selection.isEmpty,
                    historySteps: nil, exportBuffer: true) {
                    return budget.bridgeJSON
                }
                return ["confidence": "low", "assumptions": [String(localized: "Invalid image dimensions.")]] as [String: Any]
            }() as [String: Any],
            // 有原图锚点且当前已偏离 = restoreall 有事可做
            "originalAvailable": document.originalImage != nil && document.hasEdits,
            "previewing": document.previewAdjust != nil || document.previewFilter != nil,
            "layers": layers,
            // 对象保持派生矩阵（v0.9.34 I-03 补）：逐层当前对象/操作/outcome + 全量矩阵。
            "objectPreservation": objectPreservationRows(document),
            "preservationMatrix": ImageGeometryTransformCore.matrix(),
            "frameSequenceCount": document.frameSequence?.count ?? 0,
            "frameDelayCount": document.frameDelays?.count ?? 0,
            "uniform": document.frameDelays == nil,
            "frameDelays": document.frameDelays ?? [],
            "frameWarning": document.frameLoadWarning ?? NSNull(),
            // 多窗口会话清单：AI/脚本据此发现全部打开的编辑器，再用
            // session=<id> / file=<路径> 定向（缺省仍打 active）。
            "sessions": ImageEditorSession.liveSessions.map { s in
                [
                    "id": s.id.uuidString,
                    "file": s.fileURL?.path ?? "",
                    "title": s.displayName,
                    "active": ImageEditorSession.active === s,
                ] as [String: Any]
            },
        ]
    }

    private static func objectPreservationRows(_ document: ImageEditorDocument) -> [[String: Any]] {
        var rows: [[String: Any]] = []
        for layer in document.layers {
            let rotated = abs(layer.rotation) > 0.0001 || abs(layer.scale - 1) > 0.0001
            let op = rotated ? "bakeRotatedOrScaled" : "flattenCrop"
            func append(_ object: String, _ operation: String) {
                let outcome = ImageGeometryTransformCore.outcome(operation: operation, object: object)
                rows.append([
                    "layerID": layer.id.uuidString,
                    "layer": layer.name,
                    "object": object,
                    "operation": operation,
                    "outcome": outcome.rawValue,
                    "editable": outcome == .preserved || outcome == .remapped,
                ])
            }
            if layer.textSpec != nil { append("text", op) }
            if layer.shapeSpec != nil { append("shape", op) }
            if layer.vectorMask != nil { append("vectorMask", op) }
            if layer.hasMask { append("rasterMask", op) }
            if layer.psdAdjustment != nil { append("psdAdjustment", "projectSaveReload") }
        }
        return rows
    }

    /// 2× 超分（v0.8.86 批 1）：EdgePreserve 用放大后的自身作尺寸引导、
    /// 原图作内容源（实测语义：输出 extent = inputImage）；lanczos 为对照。
    private static func upsampled(_ image: CGImage, scale: Double,
                                  engine: String) -> CGImage? {
        let targetW = Int((Double(image.width) * scale).rounded())
        let targetH = Int((Double(image.height) * scale).rounded())
        if engine == "lanczos" {
            return ImageTransforms.resized(image, width: targetW, height: targetH)
        }
        let ci = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIEdgePreserveUpsampleFilter") else {
            return ImageTransforms.resized(image, width: targetW, height: targetH)
        }
        let guide = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        filter.setValue(guide, forKey: "inputImage")
        filter.setValue(ci, forKey: "inputSmallImage")
        guard let output = filter.outputImage else { return nil }
        let format = ImagePixelFormat.of(image)
        return format.render(output, from: output.extent,
                             using: CIContext(options: format.ciContextOptions))
    }

    /// 命令面动作清单（v0.8.86 批 2）：`/image/state.capabilities` 的单一
    /// 真相——Agent 不必猜动作是否存在。**新增动作必须同步这里**，套件
    /// agent 节会断言关键动作齐全（防漂移）。
    static let capabilityActions: [String] = [
        "state", "settool", "brush", "eraser", "liquify", "perspective",
        "shape", "shapeboolean", "text", "fill", "mosaic", "setclonesample", "gradient",
        "retouch", "dumpsubject", "cutout", "mask", "vectormask",
        "extractframe", "place",
        "template", "savetemplate", "newdoc", "canvassize", "crop", "resize", "rotate",
        "move", "flip", "select", "preview", "cancelpreview", "adjust",
        "filter", "layer", "undo", "redo", "save", "draft", "revert",
        "restoreall", "histogram", "lookimage", "contentfill", "copy", "paste",
        "export", "zoom", "project", "load", "transform", "transformmode",
        "portrait", "enhance", "brushpreset", "actions", "refineselect",
        "preset", "snapshot", "exportpreset", "print", "batchjob",
        "textstyle", "trimalpha",
    ]

    // MARK: - 透明边自动裁切（v0.9.30 ⑥-1）

    private static func alphaTrimInt(_ raw: Any?) -> Int? {
        guard let raw, !(raw is NSNull) else { return nil }
        if let number = raw as? NSNumber {
            guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            let value = number.doubleValue
            guard value.isFinite, value == value.rounded(), abs(value) <= 1_000_000_000
            else { return nil }
            return Int(value)
        }
        if let value = raw as? Double, value.isFinite, value == value.rounded() {
            return Int(value)
        }
        if let text = raw as? String, let value = Double(text), value.isFinite,
           value == value.rounded() {
            return Int(value)
        }
        return nil
    }

    private static func alphaTrimRect(_ rect: ImageAlphaBoundsCore.PixelRect?) -> Any {
        guard let rect else { return NSNull() }
        return [rect.x, rect.y, rect.width, rect.height]
    }

    private static func trimAlphaOp(_ body: [String: Any],
                                    session: ImageEditorSession) async -> [String: Any] {
        let mode = (body["mode"] as? String)?.lowercased() ?? "preview"
        let threshold: Int
        if let raw = body["threshold"], !(raw is NSNull) {
            guard let value = alphaTrimInt(raw) else {
                return ["error": ImageAlphaBoundsCore.Failure.invalidThreshold.message,
                        "code": "invalid-threshold"]
            }
            threshold = value
        } else {
            threshold = 0
        }
        let padding: Int
        if let raw = body["padding"], !(raw is NSNull) {
            guard let value = alphaTrimInt(raw) else {
                return ["error": ImageAlphaBoundsCore.Failure.invalidPadding.message,
                        "code": "invalid-padding"]
            }
            padding = value
        } else {
            padding = 0
        }
        if let failure = ImageAlphaBoundsCore.validate(threshold: threshold, padding: padding) {
            return ["error": failure.message, "code": failure.code]
        }
        switch mode {
        case "preview":
            let fullCanvas = (body["fullCanvas"] as? Bool)
                ?? (body["scanFullCanvas"] as? Bool) ?? false
            let outcome = await session.alphaTrim.previewNow(
                threshold: threshold, padding: padding, scanFullCanvas: fullCanvas)
            switch outcome {
            case .failure(let failure):
                return ["error": failure.message, "code": failure.code]
            case .success(let previewValue):
                let result = previewValue.result
                let revision = previewValue.revision
                return ["ok": true,
                        "status": result.status.rawValue,
                        "canvasWidth": result.canvasWidth,
                        "canvasHeight": result.canvasHeight,
                        "scanRect": alphaTrimRect(result.scanRect),
                        "contentRect": alphaTrimRect(result.contentRect),
                        "suggestedCrop": alphaTrimRect(result.suggestedCrop),
                        "currentCrop": alphaTrimRect(result.currentCrop),
                        "outputWidth": result.outputWidth,
                        "outputHeight": result.outputHeight,
                        "threshold": result.threshold,
                        "padding": result.padding,
                        "revision": revision,
                        "generation": session.alphaTrim.previewGeneration]
            }
        case "apply":
            guard let expected = alphaTrimInt(body["expectedRevision"]) else {
                return ["error": "trimalpha apply needs expectedRevision (integer)",
                        "code": "stale"]
            }
            var expectedGeneration: Int?
            if let raw = body["generation"], !(raw is NSNull) {
                guard let value = alphaTrimInt(raw) else {
                    return ["error": "trimalpha apply generation must be an integer",
                            "code": "stale"]
                }
                expectedGeneration = value
            }
            let outcome = session.alphaTrim.apply(
                expectedRevision: expected, generation: expectedGeneration)
            switch outcome {
            case .failure(let failure):
                return ["error": failure.message, "code": failure.code]
            case .success(let applied):
                return ["ok": true,
                        "applied": applied.applied,
                        "status": applied.status.rawValue,
                        "crop": alphaTrimRect(applied.crop),
                        "canvasWidth": applied.canvasWidth,
                        "canvasHeight": applied.canvasHeight,
                        "outputWidth": applied.outputWidth,
                        "outputHeight": applied.outputHeight,
                        "revision": applied.revision,
                        "generation": session.alphaTrim.previewGeneration]
            }
        default:
            return ["error": "trimalpha mode must be preview | apply"]
        }
    }

    // MARK: - 解析

    /// 专业滤镜栈（v0.9.19 ⑥-1）：list / add / remove / move / toggle / clear。
    /// 作用于活动图层；顺序 = 应用顺序，toggle 只开关不丢参数。
    private static func proFilterOp(_ body: [String: Any],
                                    document: ImageEditorDocument) -> [String: Any] {
        guard document.activeLayer != nil else { return ["error": "No active layer"] }
        let op = (body["op"] as? String)?.lowercased() ?? "list"
        var stack = document.activeLayer?.proFilters ?? []

        func payload() -> [String: Any] {
            ["ok": true, "count": stack.count, "filters": stack.map { filter -> [String: Any] in
                ["kind": filter.kind.rawValue, "radius": filter.radius,
                 "intensity": filter.intensity, "angle": filter.angle,
                 "enabled": filter.enabled]
            }]
        }
        func integer(_ key: String) -> Int? {
            if let n = body[key] as? NSNumber { return n.intValue }
            if let s = body[key] as? String { return Int(s) }
            return nil
        }

        switch op {
        case "list":
            return payload()
        case "clear":
            document.setLayerProFilters(id: document.activeLayerID, filters: nil)
            stack = []
            return payload()
        case "add":
            let raw = ((body["kind"] as? String) ?? (body["name"] as? String) ?? "").lowercased()
            guard let kind = ImageProFilter.Kind.allCases.first(where: {
                $0.rawValue.lowercased() == raw
            }) else {
                return ["error": "profilter add needs kind ("
                        + ImageProFilter.Kind.allCases.map(\.rawValue).joined(separator: ", ") + ")"]
            }
            var filter = ImageProFilter(kind: kind)
            if let radius = Self.number(body["radius"]) { filter.radius = radius }
            if let intensity = Self.number(body["intensity"]) { filter.intensity = intensity }
            if let angle = Self.number(body["angle"]) { filter.angle = angle }
            guard let next = FilterStackCore.add(filter, to: stack) else {
                return ["error": "filter stack is full (max \(FilterStackCore.maxDepth)) "
                        + "or this filter is already applied \(FilterStackCore.maxPerKind) times"]
            }
            document.setLayerProFilters(id: document.activeLayerID, filters: next)
            stack = next
            return payload()
        case "remove":
            guard let index = integer("index") ?? integer("at"),
                  let next = FilterStackCore.remove(at: index, from: stack) else {
                return ["error": "profilter remove needs a valid index"]
            }
            document.setLayerProFilters(id: document.activeLayerID,
                                        filters: next.isEmpty ? nil : next)
            stack = next
            return payload()
        case "move":
            guard let from = integer("from") ?? integer("index"),
                  let to = integer("to"),
                  let next = FilterStackCore.move(from: from, to: to, in: stack) else {
                return ["error": "profilter move needs from/to indices inside the stack"]
            }
            document.setLayerProFilters(id: document.activeLayerID, filters: next)
            stack = next
            return payload()
        case "toggle":
            guard let index = integer("index") ?? integer("at") else {
                return ["error": "profilter toggle needs index"]
            }
            let next: [ImageProFilter]?
            if let enabled = body["enabled"] as? Bool {
                next = FilterStackCore.setEnabled(enabled, at: index, in: stack)
            } else {
                next = FilterStackCore.toggle(at: index, in: stack)
            }
            guard let next else { return ["error": "profilter toggle index out of range"] }
            document.setLayerProFilters(id: document.activeLayerID, filters: next)
            stack = next
            return payload()
        default:
            return ["error": "profilter op must be list|add|remove|move|toggle|clear"]
        }
    }

    static func number(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String { return Double(s) }
        return nil
    }

    static func point(_ value: Any?) -> CGPoint? {
        if let pair = value as? [Any], pair.count >= 2,
           let x = number(pair[0]), let y = number(pair[1]) {
            return CGPoint(x: x, y: y)
        }
        if let dict = value as? [String: Any],
           let x = number(dict["x"]), let y = number(dict["y"]) {
            return CGPoint(x: x, y: y)
        }
        return nil
    }

    static func points(_ raw: [[Any]]) -> [CGPoint]? {
        let pts = raw.compactMap { point($0) }
        return pts.count == raw.count ? pts : nil
    }

    static func rect(_ value: Any?) -> CGRect? {
        if let quad = value as? [Any], quad.count >= 4,
           let x = number(quad[0]), let y = number(quad[1]),
           let w = number(quad[2]), let h = number(quad[3]) {
            return CGRect(x: x, y: y, width: w, height: h)
        }
        if let dict = value as? [String: Any],
           let x = number(dict["x"]), let y = number(dict["y"]),
           let w = number(dict["width"]), let h = number(dict["height"]) {
            return CGRect(x: x, y: y, width: w, height: h)
        }
        return nil
    }

    private static func smartSourcePayload(_ source: LayerSource) -> [String: Any] {
        let status = LayerSourceCore.status(source)
        let statusText: String
        switch status {
        case .unchanged: statusText = "unchanged"
        case .changed: statusText = "changed"
        case .missing: statusText = "missing"
        case .unreadable: statusText = "unreadable"
        }
        return ["ok": true, "smart": true, "name": source.fileName,
                "kind": source.kind.rawValue,
                "missing": status == .missing,
                "status": statusText,
                "linkedPath": source.linkedPath ?? ""]
    }

    private static func clamp(_ point: CGPoint, to size: CGSize) -> CGPoint {
        CGPoint(x: min(max(0, point.x), max(0, size.width)),
                y: min(max(0, point.y), max(0, size.height)))
    }
}
