import AppKit
import Foundation
import PDFKit

/// PDF 注释/flatten 桥（v0.9.13 ⑦-2）。只操作当前工作台的 PDF；
/// 不提供表单 flatten/签名，输出必须是新文件。
extension AutomationServer {
    static func pdfAnnotationList() -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["ok": false, "error": "no PDF is open"]
        }
        let rows = model.allAnnotations().map { item -> [String: Any] in
            [
                "page": item.pageIndex,
                "type": item.annotation.type ?? "",
                "contents": item.annotation.contents ?? "",
                "color": hex(item.annotation.color),
                "bounds": [
                    "x": item.annotation.bounds.origin.x,
                    "y": item.annotation.bounds.origin.y,
                    "width": item.annotation.bounds.width,
                    "height": item.annotation.bounds.height,
                ],
            ]
        }
        return ["ok": true,
                "file": PDFWorkbenchRegistry.shared.fileURL?.path ?? "",
                "modelFile": model.fileURL?.path ?? "",
                "count": rows.count,
                "annotations": rows]
    }

    static func pdfAnnotationEdit(_ body: [String: Any]) -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["ok": false, "error": "no PDF is open"]
        }
        let action = (Self.string(body, "action") ?? "").lowercased()
        if action == "addink" || action == "add-ink" {
            guard let pageIndex = body["page"] as? Int,
                  let page = model.document.page(at: pageIndex),
                  let raw = body["points"] as? [[Double]] else {
                return ["ok": false, "error": "page and points [[x,y]] required"]
            }
            let points = raw.compactMap { pair -> CGPoint? in
                guard pair.count == 2 else { return nil }
                return CGPoint(x: pair[0], y: pair[1])
            }
            guard points.count >= 2 else {
                return ["ok": false, "error": "at least two points required"]
            }
            model.addInk(page: page, points: points,
                         color: color(body["color"] as? String) ?? .controlAccentColor)
            return ["ok": true, "added": 1]
        }
        if action == "update" {
            guard let index = body["index"] as? Int else {
                return ["ok": false, "error": "index required"]
            }
            let items = model.allAnnotations()
            guard items.indices.contains(index) else {
                return ["ok": false, "error": "annotation index out of range"]
            }
            model.updateAnnotation(
                items[index].annotation,
                color: color(body["color"] as? String),
                contents: body["contents"] as? String)
            return ["ok": true, "updated": 1]
        }
        return ["ok": false, "error": "action must be addInk or update"]
    }

    /// `POST /pdf/form/flatten`：把当前表单值烘进栅格副本并移除 widget；源文件不变。
    /// `POST /pdf/form/create`：添加文本/复选框字段（v0.9.18 ⑦-2）。
    static func pdfFormCreate(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        guard let rows = body["fields"] as? [[String: Any]], !rows.isEmpty else {
            return ["ok": false, "error": "fields required"]
        }
        let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: source.path) else {
            return ["ok": false, "error": "file not found"]
        }
        let output: URL
        if let raw = Self.string(body, "outPath"), !raw.isEmpty {
            output = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
        } else {
            let base = source.deletingPathExtension()
            output = URL(fileURLWithPath: base.path + "-fields.pdf")
        }
        var fields: [PDFFormCreateCore.Field] = []
        for row in rows {
            guard let name = row["name"] as? String,
                  let typeRaw = (row["type"] as? String)?.lowercased(),
                  let type = PDFFormCreateCore.FieldType(rawValue: typeRaw),
                  let page = row["page"] as? Int,
                  let rect = row["rect"] as? [String: Any] else {
                return ["ok": false, "error": "each field needs name/type/page/rect"]
            }
            let x = (rect["x"] as? NSNumber)?.doubleValue ?? 0
            let y = (rect["y"] as? NSNumber)?.doubleValue ?? 0
            let width = (rect["width"] as? NSNumber)?.doubleValue ?? 0
            let height = (rect["height"] as? NSNumber)?.doubleValue ?? 0
            fields.append(PDFFormCreateCore.Field(
                name: name, type: type, page: page,
                rect: CGRect(x: x, y: y, width: width, height: height),
                defaultValue: row["defaultValue"] as? String,
                checked: row["checked"] as? Bool))
        }
        do {
            let result = try PDFFormCreator.create(
                from: source, fields: fields, to: output)
            return ["ok": true, "output": result.output.path,
                    "pageCount": result.pageCount,
                    "fieldCount": result.fieldCount,
                    "added": result.addedNames]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    static func pdfFormFlatten(_ body: [String: Any]) -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["ok": false, "error": "no PDF is open"]
        }
        if let refusal = model.formFlattenRefusal {
            return ["ok": false, "error": refusal.message, "refusal": refusal.rawValue]
        }
        guard let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "error": "output path required"]
        }
        guard body["confirm"] as? Bool == true else {
            return ["ok": false, "error": "confirm:true is required (rasterizes text and removes widgets)"]
        }
        let source = PDFWorkbenchRegistry.shared.fileURL?.path ?? ""
        guard PDFAnnotationCore.outputIsDistinct(source: source, output: output) else {
            return ["ok": false, "error": "output must differ from the source PDF"]
        }
        let url = URL(fileURLWithPath: output)
        guard let pages = model.flattenForm(to: url) else {
            return ["ok": false, "error": "could not write the flattened copy"]
        }
        return ["ok": true, "pages": pages, "output": url.path,
                "note": "Rasterized form copy; widgets are removed and text is no longer searchable."]
    }

    static func pdfFlatten(_ body: [String: Any]) -> [String: Any] {
        guard let model = PDFWorkbenchRegistry.shared.model else {
            return ["ok": false, "error": "no PDF is open"]
        }
        guard let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "error": "output path required"]
        }
        guard body["confirm"] as? Bool == true else {
            return ["ok": false, "error": "confirm:true is required (rasterizes text)"]
        }
        let source = PDFWorkbenchRegistry.shared.fileURL?.path ?? ""
        guard PDFAnnotationCore.outputIsDistinct(source: source, output: output) else {
            return ["ok": false, "error": "output must differ from the source PDF"]
        }
        let url = URL(fileURLWithPath: output)
        guard let pages = model.flattenAnnotations(to: url) else {
            return ["ok": false, "error": "could not write the flattened copy"]
        }
        return ["ok": true, "pages": pages, "output": url.path,
                "note": "Rasterized copy; text is no longer searchable. Forms/signatures are not flattened."]
    }

    /// `POST /pdf/ocr-searchable`：扫描件 OCR → 带不可见文本层的新副本。
    static func pdfOCRSearchable(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty,
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "error": "path and output are required"]
        }
        let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let target = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        do {
            let result = try SearchablePDFWriter.makeSearchable(
                from: source, to: target)
            return ["ok": true, "pages": result.pages,
                    "textBlocks": result.textBlocks, "output": result.output.path]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    private static func hex(_ color: NSColor?) -> String {
        guard let color = color?.usingColorSpace(.sRGB) else { return "" }
        return String(format: "#%02X%02X%02X",
                      Int(round(color.redComponent * 255)),
                      Int(round(color.greenComponent * 255)),
                      Int(round(color.blueComponent * 255)))
    }

    private static func color(_ raw: String?) -> NSColor? {
        guard let raw, raw.hasPrefix("#"), raw.count == 7,
              let value = Int(raw.dropFirst(), radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                       green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255,
                       alpha: 1)
    }

    /// `POST /pdf/compress`（v0.9.23 ⑦-2）：按档位压缩 PDF 到新文件。
    /// 栅格档（raster150/raster96）文字变图不可搜索；structure 保留文字（收益有限）。
    static func compressPDF(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty,
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "error": "path and output are required"]
        }
        let presetID = Self.string(body, "preset")
        guard PDFCompressCore.preset(id: presetID) != nil else {
            return ["ok": false,
                    "error": "unknown preset (use raster150 | raster96 | structure)"]
        }
        let input = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let destination = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        guard input.pathExtension.lowercased() == "pdf",
              destination.pathExtension.lowercased() == "pdf" else {
            return ["ok": false, "error": "path and output must be .pdf files"]
        }
        do {
            let report = try PDFCompressor.compress(
                input: input, output: destination, presetID: presetID,
                password: Self.string(body, "password"))
            var payload = report.dictionary
            payload["ok"] = true
            payload["path"] = destination.path
            return payload
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }
}
