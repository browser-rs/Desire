import AppKit
import Foundation
import os
import WebKit

/// `AutomationServer` 的Office/文档端点实现（v0.9.10 ⑧-1 按域拆分）。
/// 仅搬移原 `AutomationServer.swift` 的同名方法；行为、路由和响应不变。
extension AutomationServer {
    /// `POST /documents/presentation`。响应的 `hidden` 是隐藏页的页号（1 起，放映顺序）——
    /// 与查看器看到的一致：认幻灯片部件根元素上的 `show="0"`，也认 v0.9.20 留在 `<p:sldId>` 上的旧标记。
    static func readPresentationEndpoint(_ body: [String: Any]) throws -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let maxSlides = max(1, (body["maxSlides"] as? Int) ?? 60)
        let includeNotes = (body["notes"] as? Bool) ?? true
        switch PresentationReader.read(url: URL(fileURLWithPath: path),
                                       maxSlides: maxSlides, includeNotes: includeNotes) {
        case .failure(let error):
            return ["ok": false, "error": error.message]
        case .success(let document):
            let markdown = PresentationReaderCore.markdown(title: document.title,
                                                           slides: document.slides,
                                                           includeNotes: includeNotes)
            let imageDetails: [[String: Any]] = document.slides.flatMap { slide in
                slide.images.enumerated().map { index, image in
                    var row: [String: Any] = [
                        "slide": slide.index, "index": index,
                        "mediaPath": image.mediaPath, "name": image.name,
                        "altText": image.altText,
                    ]
                    if let crop = image.crop {
                        row["crop"] = ["l": crop.left, "t": crop.top,
                                       "r": crop.right, "b": crop.bottom]
                    } else {
                        row["crop"] = NSNull()
                    }
                    return row
                }
            }
            let commentRows: [[String: Any]] = document.slides.flatMap { slide in
                slide.comments.map { comment -> [String: Any] in
                    ["slide": slide.index, "id": comment.id,
                     "authorId": comment.authorId, "author": comment.author,
                     "text": comment.text,
                     "date": comment.date ?? NSNull()]
                }
            }
            return ["ok": true,
                    "title": document.title,
                    "slides": document.slides.count,
                    "hidden": document.slides.filter(\.hidden).map(\.index),
                    "images": document.slides.reduce(0) { $0 + $1.images.count },
                    "imageSlides": document.slides.filter { !$0.images.isEmpty }.map(\.index),
                    "imageDetails": imageDetails,
                    "comments": commentRows,
                    "commentCount": commentRows.count,
                    "commentsUnsupported": document.slides.filter(\.commentsUnsupported).map(\.index),
                    "markdown": String(markdown.prefix(40_000))]
        }
    }

    /// `GET /documents/xlsx/conditional`（v0.9.22 ⑦-1）：条件格式规则清单
    /// （颜色/阈值/操作符；只读，写回不在本版）。
    static func xlsxConditional(_ query: [String: String]) -> [String: Any] {
        guard let path = Self.string(query, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard url.pathExtension.lowercased() == "xlsx" else {
            return ["ok": false, "error": "path must be an .xlsx"]
        }
        let sheet = max(1, Int(Self.string(query, "sheet") ?? "") ?? 1)
        guard let data = SpreadsheetReader.readXLSX(from: url, sheetIndex: sheet,
                                                    maxRows: 200, maxCols: 40) else {
            return ["ok": false, "error": "could not read this workbook"]
        }
        let rules: [[String: Any]] = data.conditional.map(Self.xlsxConditionalRuleDict)
        return ["ok": true, "sheet": data.name, "rules": rules]
    }

    static func xlsxConditionalRuleDict(_ rule: XlsxConditionalCore.Rule) -> [String: Any] {
        var row: [String: Any] = [
            "type": rule.type, "priority": rule.priority, "sqref": rule.sqref,
            "colors": rule.colors, "formulas": rule.formulas,
            "thresholds": rule.thresholds.map { ["type": $0.type, "value": $0.value ?? ""] },
        ]
        if let fill = rule.fill { row["fill"] = fill }
        if let op = rule.operatorName { row["operator"] = op }
        if let icon = rule.iconSet { row["iconSet"] = icon }
        if let rank = rule.rank { row["rank"] = rank }
        if rule.percent { row["percent"] = true }
        if rule.bottom { row["bottom"] = true }
        return row
    }

    /// `POST /documents/xlsx/conditional`（v0.9.23 ⑦-1）：写回条件格式。
    /// body: {path, sheet?, output?, add?: [rule], remove?: [ruleIndex]}。
    /// 原地写先留 `.bak`；写后重读返回最新规则（与 GET 同口径）。
    static func xlsxConditionalWrite(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard source.pathExtension.lowercased() == "xlsx" else {
            return ["ok": false, "error": "path must be an .xlsx"]
        }
        let sheet = max(1, (body["sheet"] as? Int) ?? 1)
        var adding: [XlsxConditionalCore.Rule] = []
        for raw in body["add"] as? [[String: Any]] ?? [] {
            guard let rule = Self.xlsxConditionalRule(raw) else {
                return ["ok": false,
                        "error": "invalid rule (need sqref + type: colorScale|dataBar|iconSet|cellIs|top10|expression)"]
            }
            adding.append(rule)
        }
        let removing = ((body["remove"] as? [Any]) ?? []).compactMap {
            ($0 as? Int) ?? Int(($0 as? String) ?? "")
        }
        guard !adding.isEmpty || !removing.isEmpty else {
            return ["ok": false, "error": "nothing to do: pass add:[rule] and/or remove:[ruleIndex]"]
        }
        let output: URL? = Self.string(body, "output").flatMap {
            $0.isEmpty ? nil : URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)
        }
        if SpreadsheetReader.readXLSX(from: source, sheetIndex: sheet,
                                      maxRows: 1, maxCols: 1)?.isProtected == true {
            return ["ok": false, "code": "sheet-protected", "scope": "sheet",
                    "error": "Error: sheet-protected",
                    "message": String(localized: "This worksheet is protected — changes are read-only here.")]
        }
        do {
            let outcome = try SpreadsheetXLSXWriter.patchConditional(
                file: source, sheetIndex: sheet, adding: adding, removing: removing,
                output: output)
            let destination = output ?? source
            let data = SpreadsheetReader.readXLSX(from: destination, sheetIndex: sheet,
                                                  maxRows: 200, maxCols: 40)
            let rules = (data?.conditional ?? []).map(Self.xlsxConditionalRuleDict)
            return ["ok": true, "path": outcome.outputURL.path,
                    "added": outcome.applied.addedRuleCount,
                    "total": outcome.applied.totalRuleCount,
                    "rules": rules]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    /// 桥/工具共用的规则字典解析（与 `xlsxConditionalRuleDict` 互逆）。
    static func xlsxConditionalRule(_ raw: [String: Any]) -> XlsxConditionalCore.Rule? {
        let sqref = ((raw["sqref"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let type = (raw["type"] as? String) ?? ""
        guard !sqref.isEmpty, !type.isEmpty else { return nil }
        let colors = (raw["colors"] as? [String]) ?? []
        let thresholds = (raw["thresholds"] as? [[String: Any]] ?? []).map { item in
            let value = (item["value"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (item["val"] as? String)
            return XlsxConditionalCore.Threshold(type: (item["type"] as? String) ?? "min",
                                                 value: value)
        }
        let fill = raw["fill"] as? String
        switch type {
        case "colorScale":
            guard colors.count >= 2 else { return nil }
            return XlsxConditionalCore.makeColorScale(sqref: sqref, colors: colors,
                                                      thresholds: thresholds)
        case "dataBar":
            guard let color = colors.first ?? fill else { return nil }
            return XlsxConditionalCore.makeDataBar(sqref: sqref, color: color)
        case "iconSet":
            return XlsxConditionalCore.makeIconSet(
                sqref: sqref, iconSet: (raw["iconSet"] as? String) ?? "3TrafficLights1")
        case "cellIs":
            let formulas = (raw["formulas"] as? [String]) ?? []
            let value = (raw["value"] as? String) ?? formulas.first ?? ""
            guard !value.isEmpty, let fill else { return nil }
            return XlsxConditionalCore.makeCellIs(
                sqref: sqref, operatorName: (raw["operator"] as? String) ?? "greaterThan",
                value: value, fill: fill)
        case "top10":
            guard let fill else { return nil }
            return XlsxConditionalCore.makeTop10(
                sqref: sqref, rank: (raw["rank"] as? Int) ?? 10,
                percent: (raw["percent"] as? Bool) ?? false,
                bottom: (raw["bottom"] as? Bool) ?? false, fill: fill)
        case "expression":
            guard let formula = (raw["formulas"] as? [String])?.first, let fill else {
                return nil
            }
            return XlsxConditionalCore.Rule(
                type: "expression", priority: 0, ranges: XlsxConditionalCore.decodeRanges(sqref),
                sqref: sqref, operatorName: nil, formulas: [formula], thresholds: [],
                colors: [], fill: fill, iconSet: nil, rank: nil, percent: false, bottom: false)
        default:
            return nil
        }
    }

    /// `POST /documents/presentation/export-pdf`（v0.9.22 ⑦-2）：按查看器版式把
    /// 可见幻灯片（含图片）导出为 PDF 或自包含 HTML。`format=html` 时不渲染。
    static func presentationExportRendered(_ body: [String: Any]) async -> [String: Any] {
        guard let source = Self.string(body, "path"), !source.isEmpty,
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "error": "path and output are required"]
        }
        let format = (Self.string(body, "format") ?? "pdf").lowercased()
        guard format == "pdf" || format == "html" else {
            return ["ok": false, "error": "format must be pdf or html"]
        }
        let sourceURL = URL(fileURLWithPath: (source as NSString).expandingTildeInPath)
        let outputURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        guard sourceURL.standardizedFileURL != outputURL.standardizedFileURL else {
            return ["ok": false, "error": "output must differ from the source"]
        }
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            return ["ok": false, "error": "output already exists"]
        }
        guard case .success(let document) = PresentationReader.read(url: sourceURL,
                                                                   maxSlides: 200) else {
            return ["ok": false, "error": "could not read this .pptx"]
        }
        let slides = document.slides.filter { !$0.hidden }
        var imageData: [String: PresentationReaderCore.ImagePayload] = [:]
        for path in Array(Set(slides.flatMap { $0.images.map(\.mediaPath) })).prefix(40) {
            guard let data = PresentationReader.mediaData(url: sourceURL, path: path),
                  data.count <= 8 * 1_024 * 1_024 else { continue }
            let ext = (path as NSString).pathExtension.lowercased()
            let mime = ext == "png" ? "image/png"
                : (ext == "gif" ? "image/gif"
                   : (ext == "webp" ? "image/webp" : "image/jpeg"))
            imageData[path] = PresentationReaderCore.ImagePayload(data: data, mime: mime)
        }
        let html = PresentationReaderCore.html(title: document.title, slides: slides,
                                               includeNotes: (body["notes"] as? Bool) ?? true,
                                               imageData: imageData)
        if format == "html" {
            do {
                try html.data(using: .utf8)?.write(to: outputURL, options: .atomic)
            } catch {
                return ["ok": false, "error": "could not write the HTML"]
            }
            return ["ok": true, "path": outputURL.path, "format": format,
                    "slides": slides.count, "images": imageData.count]
        }
        guard await DocumentConvert.renderHTMLToPDF(html, to: outputURL) else {
            return ["ok": false, "error": "PDF export failed"]
        }
        return ["ok": true, "path": outputURL.path, "format": format,
                "slides": slides.count, "images": imageData.count]
    }

    /// `POST /documents/presentation/reexport`：把 PPTX 原样复制到新文件
    /// （E2E/自动化；不覆盖源）。v0.9.15 ⑦-2：查看器不编辑内存内容，原样复制
    /// 才能保证未编辑 slide 的 `<p:pic>`、rels、media 与主题逐字节一致。
    static func presentationReexport(_ body: [String: Any]) -> [String: Any] {
        guard let source = Self.string(body, "path"), !source.isEmpty,
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "error": "path and output are required"]
        }
        let sourceURL = URL(fileURLWithPath: (source as NSString).expandingTildeInPath)
        let outputURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        guard sourceURL.standardizedFileURL != outputURL.standardizedFileURL else {
            return ["ok": false, "error": "output must differ from the source"]
        }
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            return ["ok": false, "error": "output already exists"]
        }
        guard case .success(let document) = PresentationReader.read(url: sourceURL) else {
            return ["ok": false, "error": "could not read this .pptx"]
        }
        do {
            try FileManager.default.copyItem(at: sourceURL, to: outputURL)
        } catch {
            return ["ok": false, "error": "could not write the presentation"]
        }
        return ["ok": true, "path": outputURL.path,
                "slides": document.slides.count,
                "images": document.slides.reduce(0) { $0 + $1.images.count }]
    }

    /// `POST /documents/presentation/image-slide`：向现有 PPTX 追加一页全屏
    /// 图片，输出到新文件（v0.9.15 ⑦-2）。
    static func presentationInsertImage(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty,
              let imagePath = Self.string(body, "imagePath"), !imagePath.isEmpty,
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "error": "path, imagePath and output are required"]
        }
        let sourceURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let imageURL = URL(fileURLWithPath: (imagePath as NSString).expandingTildeInPath)
        let outputURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        do {
            let result = try PresentationImageInsert.insert(
                from: sourceURL, image: imageURL, to: outputURL)
            return ["ok": true, "path": outputURL.path,
                    "slides": result.slides, "images": result.images,
                    "slidePath": result.slidePath, "mediaPath": result.mediaPath]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    /// `POST /documents/presentation/text-slide`（v0.9.47 O-20）：插入纯文字页。
    static func presentationInsertTextSlide(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty,
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "code": "invalid-input", "error": "path and output are required"]
        }
        if body["body"] != nil && body["bodyLines"] != nil {
            return ["ok": false, "code": "invalid-input", "error": "use body or bodyLines, not both"]
        }
        let title = Self.string(body, "title") ?? ""
        let bodyText: String
        if let lines = body["bodyLines"] as? [String] {
            bodyText = lines.joined(separator: "\n")
        } else if let raw = body["body"] as? String {
            bodyText = raw
        } else if body["bodyLines"] != nil {
            return ["ok": false, "code": "invalid-input", "error": "bodyLines must be an array of strings"]
        } else {
            bodyText = ""
        }
        let afterRaw = (body["after"] as? NSNumber)?.intValue
        let afterIndex: Int? = {
            guard let afterRaw, afterRaw > 0 else { return nil }
            return afterRaw - 1
        }()
        let sourceURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let outputURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        do {
            let result = try PresentationTextSlideInsert.insert(
                from: sourceURL, title: title, body: bodyText,
                afterSlideIndex: afterIndex, to: outputURL)
            return ["ok": true, "path": outputURL.path, "slides": result.slides,
                    "slidePath": result.slidePath, "position": result.position]
        } catch let error as PresentationTextSlideInsert.InsertError {
            let code: String
            switch error {
            case .samePath: code = "same-path"
            case .outputExists: code = "output-exists"
            case .unreadableSource, .malformedPackage: code = "malformed-package"
            case .slideIndexOutOfRange: code = "invalid-input"
            case .invalidContent: code = "invalid-input"
            case .ioFailed: code = "io-failed"
            }
            return ["ok": false, "code": code, "error": error.localizedDescription]
        } catch {
            return ["ok": false, "code": "io-failed", "error": error.localizedDescription]
        }
    }

    /// `POST /documents/presentation/replace-image`：替换既有 slide 的一张
    /// 图片，保留 `<p:pic>` 的 xfrm/crop；输出新文件（v0.9.18 ⑦-1）。
    static func presentationReplaceImage(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty,
              let imagePath = Self.string(body, "imagePath"), !imagePath.isEmpty,
              let output = Self.string(body, "output"), !output.isEmpty else {
            return ["ok": false, "error": "path, imagePath and output are required"]
        }
        let sourceURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let imageURL = URL(fileURLWithPath: (imagePath as NSString).expandingTildeInPath)
        let outputURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        let slide = Int((body["slide"] as? NSNumber)?.intValue ?? 1)
        let picture = Int((body["picture"] as? NSNumber)?.intValue ?? 0)
        do {
            let result = try PresentationImageReplacer.replace(
                from: sourceURL, image: imageURL, slideIndex: slide,
                pictureIndex: picture, pictureName: Self.string(body, "name"),
                to: outputURL)
            return ["ok": true, "path": outputURL.path,
                    "slide": result.slideIndex, "picture": result.pictureIndex,
                    "mediaPath": result.mediaPath,
                    "overwroteMedia": result.overwroteMedia,
                    "slidePath": result.slidePath]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    /// `GET /documents/presentation/theme?path=`：clrScheme 色板（不联网）。
    static func presentationTheme(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "file not found"]
        }
        let colors = PresentationImageReplacer.theme(of: url)
        return ["ok": true, "path": url.path,
                "colors": colors.map { ["name": $0.name, "hex": $0.hex] }]
    }

    static func docxParts(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "file not found"]
        }
        guard let parts = DocxTextPatcher.parts(in: url) else {
            return ["ok": false, "error": "could not read this .docx"]
        }
        let tables = DocxTextPatcher.tables(in: url)
        return ["ok": true, "path": url.path,
                "parts": parts.map { part -> [String: Any] in
                    ["part": part.part, "label": part.label,
                     "paragraphs": part.paragraphs.map {
                         ["index": $0.index, "text": $0.text,
                          "editable": $0.editable, "reason": $0.reason ?? NSNull(),
                          "kind": $0.kind.rawValue,
                          "canInsertDelete": $0.canInsertDelete,
                          "fieldInstruction": $0.fieldInstruction ?? NSNull(),
                          "isTextBox": $0.isTextBox,
                          "textBoxDepth": $0.textBoxDepth]
                     }]
                },
                "tables": tables.map { table -> [String: Any] in
                    ["table": table.index,
                     "rows": table.rows.map { row -> [String: Any] in
                         ["row": row.index,
                          "cells": row.cells.map { cell -> [String: Any] in
                              ["row": cell.row, "col": cell.column,
                               "text": cell.text,
                               "paragraph": cell.paragraphIndex ?? NSNull(),
                               "editable": cell.editable,
                               "reason": cell.reason ?? NSNull()]
                          }]
                     }]
                }]
    }

    /// `POST /documents/docx/paragraph-ops`：插入/删除顶层正文纯文本段（v0.9.24 ⑦-2）。
    static func docxParagraphOps(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        if let error = OfficeSourceVersionIO.precheck(body, at: url) { return error }
        guard url.pathExtension.lowercased() == "docx",
              FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "path must be an existing .docx"]
        }
        let raw = body["ops"] as? [[String: Any]] ?? []
        var ops: [DocxParagraphCore.ParagraphOp] = []
        for row in raw {
            let op = (row["op"] as? String ?? "").lowercased()
            guard let paragraph = row["paragraph"] as? Int, paragraph >= 1 else {
                return ["ok": false, "error": "each op needs paragraph (1-based)"]
            }
            switch op {
            case "insertbefore", "insertafter":
                guard let text = row["text"] as? String else {
                    return ["ok": false, "error": "insert ops need text"]
                }
                ops.append(op == "insertbefore"
                           ? .insertBefore(paragraph: paragraph, text: text)
                           : .insertAfter(paragraph: paragraph, text: text))
            case "delete":
                ops.append(.delete(paragraph: paragraph))
            default:
                return ["ok": false, "error": "op must be insertBefore|insertAfter|delete"]
            }
        }
        guard !ops.isEmpty else { return ["ok": false, "error": "ops required"] }
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginResult(for: url) {
        case .failure(let error): return error
        case .success(let value): receipt = value
        }
        switch DocxTextPatcher.editParagraphs(file: url, ops: ops) {
        case .success(let applied):
            OfficeBackupHistoryService.commitBackup(receipt)
            return OfficeSourceVersionIO.attachSourceSHA(
                ["ok": true, "applied": applied, "path": url.path, "backup": receipt.backup.path], at: url)
        case .failure(let error):
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    static func docxEdit(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        if let error = OfficeSourceVersionIO.precheck(body, at: url) { return error }
        guard url.pathExtension.lowercased() == "docx",
              FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "path must be an existing .docx"]
        }
        let raw = (body["edits"] as? [[String: Any]]) ?? [body]
        var edits: [DocxTextPatcher.PartEdit] = []
        var cellEdits: [DocxTextPatcher.CellEdit] = []
        for row in raw {
            if let table = row["table"] as? Int, let cellRow = row["row"] as? Int,
               let col = row["col"] as? Int, let value = row["value"] as? String {
                cellEdits.append(DocxTextPatcher.CellEdit(
                    table: max(1, table) - 1,
                    row: max(1, cellRow) - 1,
                    column: max(1, col) - 1, text: value))
                continue
            }
            guard let paragraph = row["paragraph"] as? Int,
                  let value = row["value"] as? String else {
                return ["ok": false, "error": "each edit needs paragraph/value or table/row/col/value"]
            }
            edits.append(DocxTextPatcher.PartEdit(
                part: (row["part"] as? String) ?? "body",
                paragraph: max(1, paragraph), text: value))
        }
        guard !edits.isEmpty || !cellEdits.isEmpty else {
            return ["ok": false, "error": "edits required"]
        }
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginResult(for: url) {
        case .failure(let error): return error
        case .success(let value): receipt = value
        }
        let trackChanges = body["trackChanges"] as? Bool ?? false
        let author = Self.string(body, "author") ?? "Desire"
        let skippedCells = trackChanges ? cellEdits.count : 0
        guard let applied = DocxTextPatcher.update(
            file: url, partEdits: edits, cellEdits: cellEdits,
            trackChanges: trackChanges, author: author) else {
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return ["ok": false, "error": "could not update this .docx in place; nothing changed"]
        }
        OfficeBackupHistoryService.commitBackup(receipt)
        return OfficeSourceVersionIO.attachSourceSHA(
            ["ok": true, "applied": applied, "path": url.path,
             "backup": receipt.backup.path, "trackChanges": trackChanges,
             "skippedCells": skippedCells], at: url)
    }


    /// `GET /documents/docx/revisions`：修订元数据 + 批注只读列表。
    static func docxRevisions(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "file not found"]
        }
        let revisions = DocxTextPatcher.revisions(in: url)
        let comments = DocxTextPatcher.comments(in: url)
        return ["ok": true, "path": url.path,
                "revisions": revisions.map {
                    ["id": $0.id, "kind": $0.kind.rawValue,
                     "author": $0.author, "date": $0.date,
                     "text": $0.text,
                     "paragraph": $0.paragraphIndex,
                     "simple": $0.isSimple]
                },
                "comments": comments.map {
                    ["id": $0.id, "author": $0.author, "date": $0.date,
                     "text": $0.text,
                     "paragraph": $0.paragraphIndex.map { $0 as Any } ?? NSNull(),
                     "paraID": $0.paraID ?? "",
                     "parentID": $0.parentID ?? ""]
                }]
    }

    /// `POST /documents/docx/revisions`：接受/拒绝简单修订（ids 可选 = 全部）。
    static func docxEditRevisions(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        if let error = OfficeSourceVersionIO.precheck(body, at: url) { return error }
        guard url.pathExtension.lowercased() == "docx",
              FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "path must be an existing .docx"]
        }
        let action = (Self.string(body, "action") ?? "").lowercased()
        guard action == "accept" || action == "reject" else {
            return ["ok": false, "error": "action must be accept or reject"]
        }
        let ids = body["ids"] as? [String]
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginResult(for: url) {
        case .failure(let error): return error
        case .success(let value): receipt = value
        }
        switch DocxTextPatcher.editRevisions(
            file: url,
            action: action == "accept" ? .accept : .reject,
            ids: ids) {
        case .success(let result):
            OfficeBackupHistoryService.commitBackup(receipt)
            return OfficeSourceVersionIO.attachSourceSHA(
                ["ok": true, "applied": result.applied, "skipped": result.skipped,
                 "path": url.path, "backup": receipt.backup.path], at: url)
        case .failure(let error):
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    /// `POST /documents/docx/comment`：在第 N 个正文段落上新增批注（.bak + zip 校验）。
    static func docxAddComment(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        if let error = OfficeSourceVersionIO.precheck(body, at: url) { return error }
        guard url.pathExtension.lowercased() == "docx",
              FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "path must be an existing .docx"]
        }
        guard let paragraph = body["paragraph"] as? Int else {
            return ["ok": false, "error": "paragraph is required (0-based, body)"]
        }
        guard let text = Self.string(body, "text"), !text.isEmpty else {
            return ["ok": false, "error": "text is required"]
        }
        let author = Self.string(body, "author") ?? NSFullUserName()
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginResult(for: url) {
        case .failure(let error): return error
        case .success(let value): receipt = value
        }
        switch DocxTextPatcher.addComment(file: url, paragraphIndex: paragraph,
                                          author: author, text: text) {
        case .success(let result):
            OfficeBackupHistoryService.commitBackup(receipt)
            return OfficeSourceVersionIO.attachSourceSHA(
                ["ok": true, "id": result.id, "paragraph": result.paragraphIndex,
                 "path": url.path, "backup": receipt.backup.path], at: url)
        case .failure(let error):
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    /// `POST /documents/docx/format`：词句级粗体 / 斜体 / 下划线（v0.9.21 ⑦-2）。
    /// 与 `editDocument op:"format"` 同一套实现：`.bak` + 重打包 `unzip -t`。
    static func docxFormatRuns(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        if let error = OfficeSourceVersionIO.precheck(body, at: url) { return error }
        guard url.pathExtension.lowercased() == "docx",
              FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "path must be an existing .docx"]
        }
        guard let paragraph = body["paragraph"] as? Int, paragraph >= 1 else {
            return ["ok": false, "error": "paragraph is required (1-based)"]
        }
        guard let text = Self.string(body, "text"), !text.isEmpty else {
            return ["ok": false, "error": "text is required"]
        }
        guard let format = Self.string(body, "format").flatMap(
            { DocxRunFormatCore.RunFormat(rawValue: $0.lowercased()) }) else {
            return ["ok": false, "error": "format must be bold|italic|underline"]
        }
        let on = (body["on"] as? Bool) ?? true
        let occurrence = max(1, (body["occurrence"] as? Int) ?? 1)
        let part = Self.string(body, "part") ?? "body"
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginResult(for: url) {
        case .failure(let error): return error
        case .success(let value): receipt = value
        }
        guard let changed = DocxTextPatcher.formatRuns(
            file: url, part: part, paragraph: paragraph, text: text,
            occurrence: occurrence, format: format, on: on) else {
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return ["ok": false,
                    "error": "passage not found, or the paragraph is read-only (tabs, links, images, fields, tracked changes)"]
        }
        OfficeBackupHistoryService.commitBackup(receipt)
        return OfficeSourceVersionIO.attachSourceSHA(
            ["ok": true, "changedRuns": changed, "paragraph": paragraph,
             "format": format.rawValue, "on": on, "occurrence": occurrence,
             "path": url.path, "backup": receipt.backup.path], at: url)
    }

    /// `POST /documents/docx/comment/reply`：回复已有批注（commentsExtended）。
    static func docxReplyComment(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        if let error = OfficeSourceVersionIO.precheck(body, at: url) { return error }
        guard url.pathExtension.lowercased() == "docx",
              FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "path must be an existing .docx"]
        }
        guard let commentID = body["commentID"] as? Int else {
            return ["ok": false, "error": "commentID is required"]
        }
        guard let text = Self.string(body, "text"), !text.isEmpty else {
            return ["ok": false, "error": "text is required"]
        }
        let author = Self.string(body, "author") ?? NSFullUserName()
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginResult(for: url) {
        case .failure(let error): return error
        case .success(let value): receipt = value
        }
        switch DocxTextPatcher.addReply(file: url, commentID: commentID,
                                         author: author, text: text) {
        case .success(let result):
            OfficeBackupHistoryService.commitBackup(receipt)
            return OfficeSourceVersionIO.attachSourceSHA(
                ["ok": true, "id": result.id, "paraID": result.paraID,
                 "parentCommentID": result.parentCommentID,
                 "path": url.path, "backup": receipt.backup.path], at: url)
        case .failure(let error):
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    /// `POST /documents/docx/comment/delete`：按 id 删除批注与正文锚点。
    static func docxDeleteComment(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        if let error = OfficeSourceVersionIO.precheck(body, at: url) { return error }
        guard url.pathExtension.lowercased() == "docx",
              FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "path must be an existing .docx"]
        }
        guard let id = body["id"] as? Int else {
            return ["ok": false, "error": "id is required"]
        }
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginResult(for: url) {
        case .failure(let error): return error
        case .success(let value): receipt = value
        }
        switch DocxTextPatcher.deleteComment(file: url, id: id) {
        case .success(let removed):
            OfficeBackupHistoryService.commitBackup(receipt)
            return OfficeSourceVersionIO.attachSourceSHA(
                ["ok": true, "removed": removed, "path": url.path,
                 "backup": receipt.backup.path], at: url)
        case .failure(let error):
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    /// `POST /documents/docx/table/edit`：简单表结构编辑（1-based 行列）。
    static func docxTableEdit(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        if let error = OfficeSourceVersionIO.precheck(body, at: url) { return error }
        guard url.pathExtension.lowercased() == "docx",
              FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "path must be an existing .docx"]
        }
        guard let table = body["table"] as? Int, table > 0 else {
            return ["ok": false, "error": "table is required (1-based)"]
        }
        let op = (body["op"] as? String ?? "").lowercased()
        let row = max(1, (body["row"] as? Int) ?? 1) - 1
        let col = max(1, (body["col"] as? Int) ?? 1) - 1
        let span = max(2, (body["span"] as? Int) ?? 2)
        let operation: DocxTableEditCore.Operation
        switch op {
        case "insertrow": operation = .insertRow(after: row)
        case "deleterow": operation = .deleteRow(row)
        case "insertcolumn": operation = .insertColumn(after: col)
        case "deletecolumn": operation = .deleteColumn(col)
        case "merge": operation = .merge(row: row, column: col, span: span)
        case "split": operation = .split(row: row, column: col)
        default:
            return ["ok": false, "error": "op must be insertRow|deleteRow|insertColumn|deleteColumn|merge|split"]
        }
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginResult(for: url) {
        case .failure(let error): return error
        case .success(let value): receipt = value
        }
        switch DocxTextPatcher.editTables(file: url, tableIndex: table - 1,
                                           operations: [operation]) {
        case .success(let applied):
            OfficeBackupHistoryService.commitBackup(receipt)
            return OfficeSourceVersionIO.attachSourceSHA(
                ["ok": true, "applied": applied, "path": url.path,
                 "backup": receipt.backup.path], at: url)
        case .failure(let error):
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return ["ok": false, "error": error.localizedDescription]
        }
    }

    /// `GET /presentation/tables`：标准 `a:tbl` 单元格清单（只读，不改文件）。
    static func presentationTables(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "file not found"]
        }
        guard let parts = PptxTextPatcher.tables(in: url) else {
            return ["ok": false, "error": "could not read this .pptx"]
        }
        var tables: [[String: Any]] = []
        for part in parts {
            for table in part.tables {
                let cells: [[String: Any]] = table.cells.map { cell in
                    ["row": cell.row, "col": cell.col, "text": cell.text,
                     "paragraphs": cell.paragraphs, "merged": cell.merged,
                     "editable": cell.editable,
                     "reason": cell.reason ?? NSNull()]
                }
                tables.append(["slide": part.slide, "notes": part.notes,
                               "table": table.index, "rows": table.rows,
                               "cols": table.cols, "cells": cells])
            }
        }
        return ["ok": true, "path": url.path, "count": tables.count,
                "tables": tables]
    }

    /// `POST /presentation/tables/edit`：只改目标 `<a:t>`，合并/嵌套格拒绝。
    static func presentationTableEdit(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let url = URL(fileURLWithPath: path)
        if let error = OfficeSourceVersionIO.precheck(body, at: url) { return error }
        guard url.pathExtension.lowercased() == "pptx",
              FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "path must be an existing .pptx"]
        }
        let raw = (body["edits"] as? [[String: Any]]) ?? [body]
        var edits: [PptxTextPatcher.TableEdit] = []
        for row in raw {
            guard let slide = row["slide"] as? Int,
                  let table = row["table"] as? Int,
                  let cellRow = row["row"] as? Int,
                  let col = row["col"] as? Int,
                  let value = row["value"] as? String else {
                return ["ok": false,
                        "error": "each edit needs slide, table, row, col and value"]
            }
            edits.append(PptxTextPatcher.TableEdit(
                slide: max(1, slide), notes: (row["notes"] as? Bool) ?? false,
                table: max(1, table), row: max(1, cellRow), col: max(1, col),
                text: value))
        }
        guard !edits.isEmpty else {
            return ["ok": false, "error": "edits required"]
        }
        guard let parts = PptxTextPatcher.tables(in: url) else {
            return ["ok": false, "error": "could not read this .pptx"]
        }
        for edit in edits {
            guard let part = parts.first(where: {
                $0.slide == edit.slide && $0.notes == edit.notes
            }) else {
                return ["ok": false, "error": "table not found (slide \(edit.slide))"]
            }
            guard let table = part.tables.first(where: { $0.index == edit.table }) else {
                return ["ok": false,
                        "error": "table not found (slide \(edit.slide) table \(edit.table))"]
            }
            guard let cell = PptxTableCore.cell(in: table,
                                                row: edit.row, col: edit.col) else {
                return ["ok": false,
                        "error": "cell not found (row \(edit.row), col \(edit.col))"]
            }
            guard cell.editable else {
                let reason = cell.reason ?? "unsupported"
                return ["ok": false,
                        "error": reason == "merged" ? "cell is merged"
                            : "cell text is not editable (\(reason))"]
            }
        }
        let receipt: OfficeBackupHistoryService.BackupReceipt
        switch OfficeBackupHistoryService.beginResult(for: url) {
        case .failure(let error): return error
        case .success(let value): receipt = value
        }
        guard let applied = PptxTextPatcher.update(file: url, edits: [],
                                                   tableEdits: edits) else {
            OfficeBackupHistoryService.rollbackBackup(receipt)
            return ["ok": false,
                    "error": "could not update this .pptx in place; nothing changed"]
        }
        OfficeBackupHistoryService.commitBackup(receipt)
        return OfficeSourceVersionIO.attachSourceSHA(
            ["ok": true, "applied": applied, "path": url.path,
             "backup": receipt.backup.path], at: url)
    }

    /// `POST /markdown/save`：Markdown 工作台的保存路径（.bak + 原子写，件 7-3）。
    static func markdownSaveEndpoint(_ body: [String: Any]) throws -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        guard let content = body["content"] as? String else {
            return ["ok": false, "error": "content required"]
        }
        let url = URL(fileURLWithPath: path)
        let existed = FileManager.default.fileExists(atPath: url.path)
        guard MarkdownDocumentIO.save(content, to: url) else {
            return ["ok": false, "error": "write failed"]
        }
        return ["ok": true, "path": url.path,
                "backup": existed ? url.appendingPathExtension("bak").path : ""]
    }

    /// `POST /documents/presentation/export`：Markdown outline → .pptx（件 7-2）。
    static func exportPresentationEndpoint(_ body: [String: Any]) throws -> [String: Any] {
        guard let outline = Self.string(body, "outline"), !outline.isEmpty else {
            return ["ok": false, "error": "outline required"]
        }
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        let deck = PresentationDeck.fromMarkdownOutline(outline, title: Self.string(body, "title") ?? "")
        guard !deck.slides.isEmpty else {
            return ["ok": false, "error": "outline produced no slides (add '## Slide title')"]
        }
        let url = URL(fileURLWithPath: path)
        guard url.pathExtension.lowercased() == "pptx" else {
            return ["ok": false, "error": "path must end with .pptx"]
        }
        guard !FileManager.default.fileExists(atPath: url.path) else {
            return ["ok": false, "error": "destination exists — choose a new path"]
        }
        guard PresentationWriter.write(deck, to: url) else {
            return ["ok": false, "error": "pptx write failed"]
        }
        RecentLocalFiles.record(url: url)
        return ["ok": true, "path": url.path, "slides": deck.slides.count,
                "bytes": (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0]
    }


    /// `POST /documents/email/attachments`（v0.9.23 ⑫-1）：把 .eml/.msg/.mbox 的
    /// 附件落到目录（消毒命名/重名 -1/不覆盖）；返回每条 name/size/path。
    static func saveEmailAttachmentsEndpoint(_ body: [String: Any]) async -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty,
              let dir = Self.string(body, "dir") ?? Self.string(body, "outputDir")
                ?? Self.string(body, "attachmentsDir"), !dir.isEmpty else {
            return ["ok": false, "error": "path and dir are required"]
        }
        let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        let target = URL(fileURLWithPath: (dir as NSString).expandingTildeInPath)
        guard ["eml", "msg", "mbox"].contains(source.pathExtension.lowercased()) else {
            return ["ok": false, "error": "path must be an .eml, .msg or .mbox file"]
        }
        guard FileManager.default.fileExists(atPath: source.path) else {
            return ["ok": false, "error": "file not found: \(source.path)"]
        }
        do {
            let value = try await SidecarClient.run(
                "document",
                args: ["path": source.path, "maxChars": 1_000,
                       "attachmentsDir": target.path],
                timeout: 60)
            let list = (value["attachments"] as? [[String: Any]]) ?? []
            return ["ok": true, "dir": target.path, "count": list.count,
                    "attachments": list]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }
}


extension AutomationServer {
    /// `POST /documents/pdf/compare`（v0.9.25 ⑦-1）。
    static func pdfCompareEndpoint(_ body: [String: Any]) async -> [String: Any] {
        guard let aRaw = Self.string(body, "a"), !aRaw.isEmpty,
              let bRaw = Self.string(body, "b"), !bRaw.isEmpty else {
            return ["ok": false, "error": "a and b (PDF paths) are required"]
        }
        let aURL = URL(fileURLWithPath: (aRaw as NSString).expandingTildeInPath)
        let bURL = URL(fileURLWithPath: (bRaw as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: aURL.path) else {
            return ["ok": false, "error": "File not found: \(aURL.path)"]
        }
        guard FileManager.default.fileExists(atPath: bURL.path) else {
            return ["ok": false, "error": "File not found: \(bURL.path)"]
        }
        let options = PDFCompareCore.Options(
            ignoreWhitespace: (body["ignoreWhitespace"] as? Bool) ?? true,
            ignoreCase: (body["ignoreCase"] as? Bool) ?? false)
        switch await PDFCompareService.compare(aURL: aURL, bURL: bURL, options: options) {
        case .failure(let failure):
            return ["ok": false, "error": failure.localizedDescription]
        case .success(let report):
            let summary = report.summary
            let pages: [[String: Any]] = report.pages.map { page in
                ["index": page.index,
                 "status": page.status.rawValue,
                 "oldLineCount": page.oldLineCount,
                 "newLineCount": page.newLineCount,
                 "added": page.added,
                 "removed": page.removed,
                 "truncated": page.truncated,
                 "textless": page.textless,
                 "lines": page.lines.map { line -> [String: Any] in
                    var row: [String: Any] = ["kind": line.kind.rawValue, "text": line.text]
                    if let old = line.oldLine { row["oldLine"] = old }
                    if let new = line.newLine { row["newLine"] = new }
                    return row
                 }]
            }
            let markdown = PDFCompareCore.reportMarkdown(report,
                                                         titleA: aURL.lastPathComponent,
                                                         titleB: bURL.lastPathComponent)
            var payload: [String: Any] = [
                "ok": true,
                "summary": ["same": summary.same, "changed": summary.changed,
                            "added": summary.added, "removed": summary.removed,
                            "totalAddedLines": summary.totalAddedLines,
                            "totalRemovedLines": summary.totalRemovedLines],
                "textlessPages": report.textlessPages,
                "pages": pages,
                "markdown": String(markdown.prefix(60_000)),
            ]
            if (body["visual"] as? Bool) == true {
                switch await PDFVisualDiffService.compare(aURL: aURL, bURL: bURL) {
                case .success(let visual):
                    payload["visual"] = Self.pdfVisualPayload(visual)
                case .failure(let failure):
                    payload["visualError"] = failure.localizedDescription
                }
            }
            return payload
        }
    }

    /// 视觉对比报告 → 桥 JSON（v0.9.28 ⑦-1）：summary/maxPages/longEdge/pages boxes。
    static func pdfVisualPayload(_ report: PDFVisualDiffCore.Report) -> [String: Any] {
        let summary = report.summary
        return [
            "summary": ["same": summary.same, "changed": summary.changed,
                        "added": summary.added, "removed": summary.removed,
                        "unavailable": summary.unavailable, "skipped": summary.skipped,
                        "total": summary.total],
            "maxPages": report.maxPages,
            "longEdge": report.longEdge,
            "pages": report.pages.map { page -> [String: Any] in
                [
                    "index": page.index,
                    "status": page.status.rawValue,
                    "changedPixels": page.changedPixels,
                    "changedFraction": page.changedFraction,
                    "boxes": page.boxes.map { box -> [String: Any] in
                        ["x": box.x, "y": box.y, "width": box.width, "height": box.height]
                    },
                    "boxesOverflow": page.boxesOverflow,
                ]
            },
        ]
    }
}


extension AutomationServer {
    /// `POST /documents/pptx/crop-image`（v0.9.25 ⑦-2）。
    static func pptxCropEndpoint(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        guard let slide = body["slide"] as? Int, slide >= 1 else {
            return ["ok": false, "error": "slide (1-based) required"]
        }
        guard let imageIndex = body["imageIndex"] as? Int, imageIndex >= 0 else {
            return ["ok": false, "error": "imageIndex (0-based) required"]
        }
        var crop: PPTXCropCore.Crop? = nil
        if let raw = body["crop"] as? [String: Any] {
            let l = (raw["l"] as? NSNumber)?.doubleValue ?? 0
            let t = (raw["t"] as? NSNumber)?.doubleValue ?? 0
            let r = (raw["r"] as? NSNumber)?.doubleValue ?? 0
            let b = (raw["b"] as? NSNumber)?.doubleValue ?? 0
            let candidate = PPTXCropCore.Crop(left: l, top: t, right: r, bottom: b)
            if let failure = PPTXCropCore.validate(candidate) {
                return ["ok": false, "error": failure.rawValue]
            }
            crop = candidate.isZero ? nil : candidate
        } else if body["crop"] == nil || body["crop"] is NSNull {
            crop = nil
        } else {
            return ["ok": false, "error": "crop must be {l,t,r,b} fractions or null"]
        }
        let inPlace = (body["inPlace"] as? Bool) ?? true
        let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        if let error = OfficeSourceVersionIO.precheck(body, at: source) { return error }
        guard FileManager.default.fileExists(atPath: source.path) else {
            return ["ok": false, "error": "File not found: \(source.path)"]
        }
        var outputURL: URL? = nil
        if !inPlace {
            if let outRaw = Self.string(body, "output"), !outRaw.isEmpty {
                outputURL = URL(fileURLWithPath: (outRaw as NSString).expandingTildeInPath)
            } else {
                let base = source.deletingPathExtension().lastPathComponent
                outputURL = source.deletingLastPathComponent()
                    .appendingPathComponent("\(base)-cropped.pptx")
            }
        }
        do {
            let result = try PresentationImageCropper.crop(
                from: source, slideIndex: slide, pictureIndex: imageIndex,
                crop: crop, inPlace: inPlace, output: outputURL)
            var payload: [String: Any] = [
                "ok": true, "path": result.path, "slide": result.slideIndex,
                "imageIndex": result.pictureIndex,
                "crop": ["l": result.crop.left, "t": result.crop.top,
                         "r": result.crop.right, "b": result.crop.bottom],
            ]
            if let backup = result.backupPath { payload["backup"] = backup }
            return OfficeSourceVersionIO.attachSourceSHA(payload, at: source)
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }
}


extension AutomationServer {
    /// `POST /documents/pptx/comments`（v0.9.27 ⑦-1）：add / delete legacy 批注。
    static func pptxCommentsEndpoint(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return ["ok": false, "error": "path required"]
        }
        guard let slide = body["slide"] as? Int, slide >= 1 else {
            return ["ok": false, "error": "slide (1-based) required"]
        }
        let op = (Self.string(body, "op") ?? "").lowercased()
        let inPlace = (body["inPlace"] as? Bool) ?? true
        let source = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        if let error = OfficeSourceVersionIO.precheck(body, at: source) { return error }
        guard FileManager.default.fileExists(atPath: source.path) else {
            return ["ok": false, "error": "File not found: \(source.path)"]
        }
        var outputURL: URL?
        if !inPlace {
            if let outRaw = Self.string(body, "output"), !outRaw.isEmpty {
                outputURL = URL(fileURLWithPath: (outRaw as NSString).expandingTildeInPath)
            } else {
                let base = source.deletingPathExtension().lastPathComponent
                outputURL = source.deletingLastPathComponent()
                    .appendingPathComponent("\(base)-commented.pptx")
            }
        }
        do {
            let result: PPTXCommentPatcher.Result
            switch op {
            case "add":
                guard let text = Self.string(body, "text") else {
                    return ["ok": false, "error": "text required for add"]
                }
                result = try PPTXCommentPatcher.add(
                    from: source, slideIndex: slide, text: text,
                    author: Self.string(body, "author"),
                    inPlace: inPlace, output: outputURL)
            case "delete":
                guard let idx = body["idx"] as? Int else {
                    return ["ok": false, "error": "idx (1-based comment index) required for delete"]
                }
                result = try PPTXCommentPatcher.delete(
                    from: source, slideIndex: slide, idx: idx,
                    inPlace: inPlace, output: outputURL)
            default:
                return ["ok": false, "error": "op must be add|delete"]
            }
            var payload: [String: Any] = [
                "ok": true, "path": result.path, "slide": result.slideIndex,
                "comments": result.comments.map { comment -> [String: Any] in
                    ["slide": comment.slideIndex, "id": comment.id,
                     "authorId": comment.authorId, "author": comment.author,
                     "text": comment.text, "date": comment.date ?? NSNull()]
                },
            ]
            if let backup = result.backupPath { payload["backup"] = backup }
            return OfficeSourceVersionIO.attachSourceSHA(payload, at: source)
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }
}
