import AppKit
import Foundation
import PDFKit
import WebKit

/// 一体文档转换（v0.8.15 融合）：UI「转换为…」菜单与 Agent convertDocument
/// 工具共用的管道。路由按源类型：
/// - pdf → md/txt/docx/rtf/html（PDFTextExtractor 取文；富格式走 exportDocument）
/// - docx/doc/rtf/odt/html → pdf（textutil 取 HTML → 离屏 WKWebView pdf()）
/// - 图片 png/jpg/heic/tiff/gif/webp → pdf（多路径按序合成一份）
/// - csv/tsv/xlsx → md/csv/tsv（SpreadsheetReader 读 + SpreadsheetBuffer 序列化）
/// 全部端上完成，无网络；产物写入白名单路径由调用方 resolve。
@MainActor
enum DocumentConvert {

    struct Outcome {
        let ok: Bool
        let message: String
    }

    /// 允许的目标格式全集（工具描述里按源类型收窄）。
    static let formats = ["md", "txt", "docx", "rtf", "html", "pdf", "csv", "tsv", "xlsx"]

    static func convert(sources: [URL], format: String, to dest: URL) async -> Outcome {
        let fmt = format.lowercased()
        guard !sources.isEmpty else { return Outcome(ok: false, message: "no source") }
        let primary = sources[0]
        switch primary.pathExtension.lowercased() {
        case "pdf":
            return convertPDF(primary, format: fmt, to: dest)
        case "docx", "doc", "rtf", "rtfd", "odt", "html", "htm":
            if fmt == "pdf" {
                let ok = await htmlToPDF(from: primary, to: dest)
                return Outcome(ok: ok, message: ok ? "document → pdf" : "html→pdf conversion failed")
            }
            return Outcome(ok: false, message: "documents convert to pdf only (use exportDocument for md/docx/rtf output)")
        case "png", "jpg", "jpeg", "heic", "tiff", "gif", "webp":
            if fmt == "pdf" {
                let ok = imagesToPDF(sources, to: dest)
                return Outcome(ok: ok, message: ok ? "\(sources.count) image(s) → pdf" : "image → pdf failed (unreadable image?)")
            }
            return Outcome(ok: false, message: "images convert to pdf only")
        case "csv", "tsv", "xlsx":
            return convertTable(primary, format: fmt, to: dest)
        case "pptx":
            return await convertPresentation(primary, format: fmt, to: dest)
        case "json", "jsonl", "ndjson":
            return convertJSON(primary, format: fmt, to: dest)
        case "md", "markdown":
            // Markdown 工作台（v0.9.3 件 7-3）：md → docx/rtf/html/pdf/txt。
            return await convertMarkdown(primary, format: fmt, to: dest)
        default:
            return Outcome(ok: false, message: "unsupported source type .\(primary.pathExtension)")
        }
    }

    // MARK: - Markdown（v0.9.3 件 7-3）

    /// md 源：docx/rtf/html 走 textutil 正向转换；pdf 经预览 HTML 渲染。
    private static func convertMarkdown(_ src: URL, format: String,
                                        to dest: URL) async -> Outcome {
        guard let text = try? String(contentsOf: src, encoding: .utf8) else {
            return Outcome(ok: false, message: "could not read the Markdown file")
        }
        switch format {
        case "txt":
            do {
                try text.write(to: dest, atomically: true, encoding: .utf8)
                return Outcome(ok: true, message: "md → txt")
            } catch {
                return Outcome(ok: false, message: "write failed: \(error.localizedDescription)")
            }
        case "docx", "rtf", "html":
            let base = src.deletingLastPathComponent()
            let result = DocumentText.exportDocumentDetailed(
                content: text, format: format, to: dest,
                sourceKind: .markdown, baseURL: base)
            guard result.ok else {
                return Outcome(ok: false, message: "md → \(format) conversion failed"
                    + (result.warnings.isEmpty ? "" : " · " + result.warnings.prefix(2).joined(separator: "; ")))
            }
            let warn = result.warnings.isEmpty ? "" : " · " + result.warnings.prefix(2).joined(separator: "; ")
            return Outcome(ok: true, message: "md → \(format)" + warn)
        case "pdf":
            let base = src.deletingLastPathComponent()
            let prepared = MarkdownExportCore.prepare(content: text, kind: .markdown, baseURL: base)
            let ok = await renderHTMLToPDF(prepared.html, baseURL: base, to: dest)
            let warn = prepared.warnings.isEmpty ? "" : " · " + prepared.warnings.prefix(2).joined(separator: "; ")
            return Outcome(ok: ok, message: (ok ? "md → pdf" : "md → pdf rendering failed") + warn)
        default:
            return Outcome(ok: false, message: "md converts to docx/rtf/html/pdf/txt")
        }
    }

    // MARK: - 演示文稿（v0.8.26）

    private static func convertPresentation(_ src: URL, format: String,
                                             to dest: URL) async -> Outcome {
        switch PresentationReader.read(url: src, maxSlides: 500, includeNotes: true) {
        case .failure(let error):
            return Outcome(ok: false, message: error.message)
        case .success(let document):
            let markdown = PresentationReaderCore.markdown(title: document.title,
                                                           slides: document.slides,
                                                           includeNotes: true)
            switch format {
            case "md", "txt":
                do {
                    try markdown.write(to: dest, atomically: true, encoding: .utf8)
                    return Outcome(ok: true, message: "pptx → \(format) (\(document.slides.count) slides)")
                } catch {
                    return Outcome(ok: false, message: "write failed: \(error.localizedDescription)")
                }
            case "html":
                let html = PresentationReaderCore.html(title: document.title,
                                                       slides: document.slides,
                                                       includeNotes: true)
                do {
                    try html.write(to: dest, atomically: true, encoding: .utf8)
                    return Outcome(ok: true, message: "pptx → html (\(document.slides.count) slides)")
                } catch {
                    return Outcome(ok: false, message: "write failed: \(error.localizedDescription)")
                }
            case "docx", "rtf":
                guard DocumentText.exportDocument(content: markdown, format: format, to: dest) else {
                    return Outcome(ok: false, message: "document conversion failed")
                }
                return Outcome(ok: true, message: "pptx → \(format) (\(document.slides.count) slides)")
            case "pdf":
                let html = PresentationReaderCore.html(title: document.title,
                                                       slides: document.slides,
                                                       includeNotes: true)
                let ok = await renderHTMLToPDF(html, to: dest)
                return Outcome(ok: ok, message: ok ? "pptx → pdf (\(document.slides.count) slides)"
                                                    : "pdf rendering failed")
            default:
                return Outcome(ok: false, message: "pptx converts to md/txt/html/docx/rtf/pdf")
            }
        }
    }

    // MARK: - JSON（v0.8.26）

    private static func convertJSON(_ src: URL, format: String, to dest: URL) -> Outcome {
        guard let raw = try? String(contentsOf: src, encoding: .utf8) else {
            return Outcome(ok: false, message: "cannot read the file as UTF-8 text")
        }
        let isJSONL = ["jsonl", "ndjson"].contains(src.pathExtension.lowercased())
            || JSONFormatterCore.looksLikeJSONL(raw)
        let pretty: String
        switch JSONFormatterCore.format(raw, indent: 2, jsonl: isJSONL) {
        case .failure(let failure):
            return Outcome(ok: false, message: "invalid JSON at line \(failure.line), column \(failure.column): \(failure.message)")
        case .success(let text):
            pretty = text
        }
        switch format {
        case "md":
            let fenced = "```json\n" + pretty + "\n```"
            do {
                try fenced.write(to: dest, atomically: true, encoding: .utf8)
                return Outcome(ok: true, message: "json → md (\(pretty.count) chars)")
            } catch {
                return Outcome(ok: false, message: "write failed: \(error.localizedDescription)")
            }
        case "txt":
            do {
                try pretty.write(to: dest, atomically: true, encoding: .utf8)
                return Outcome(ok: true, message: "json → txt (\(pretty.count) chars)")
            } catch {
                return Outcome(ok: false, message: "write failed: \(error.localizedDescription)")
            }
        case "csv", "xlsx":
            let object: Any
            if isJSONL {
                switch JSONFormatterCore.parseJSONL(raw) {
                case .failure(let failure):
                    return Outcome(ok: false, message: "invalid JSONL at line \(failure.line): \(failure.message)")
                case .success(let objects):
                    object = objects
                }
            } else {
                switch JSONFormatterCore.parse(raw) {
                case .failure(let failure):
                    return Outcome(ok: false, message: "invalid JSON: \(failure.message)")
                case .success(let parsed):
                    object = parsed
                }
            }
            guard let table = JSONFormatterCore.table(from: object) else {
                return Outcome(ok: false, message: "this JSON has no tabular shape (array of objects/arrays)")
            }
            if format == "csv" {
                do {
                    try JSONFormatterCore.csvText(table).write(to: dest, atomically: true, encoding: .utf8)
                    return Outcome(ok: true, message: "json → csv (\(table.rows.count) rows)")
                } catch {
                    return Outcome(ok: false, message: "write failed: \(error.localizedDescription)")
                }
            }
            let ok = SpreadsheetXLSXWriter.write(rows: [table.header] + table.rows,
                                                 sheetName: "JSON", to: dest)
            return Outcome(ok: ok, message: ok ? "json → xlsx (\(table.rows.count) rows)"
                                                : "xlsx write failed")
        default:
            return Outcome(ok: false, message: "json converts to md/txt/csv/xlsx")
        }
    }

    // MARK: - PDF → 文本/文档

    private static func convertPDF(_ src: URL, format: String, to dest: URL) -> Outcome {
        let fm = FileManager.default
        guard fm.fileExists(atPath: src.path) else {
            return Outcome(ok: false, message: "source not found")
        }
        var scannedNote = ""
        let text: String
        if let extracted = PDFTextExtractor.extractText(from: src, maxChars: 200_000) {
            text = extracted
        } else if let ocr = PDFTextExtractor.ocrText(from: src, maxChars: 100_000) {
            text = ocr
            scannedNote = " [scanned — OCR, first 20 pages]"
        } else {
            return Outcome(ok: false, message: "no text layer and OCR found nothing (image-only PDF?)")
        }
        _ = scannedNote
        switch format {
        case "md", "txt":
            do {
                try text.write(to: dest, atomically: true, encoding: .utf8)
                return Outcome(ok: true, message: "pdf → \(format) (\(text.count) chars)\(scannedNote)")
            } catch {
                return Outcome(ok: false, message: "write failed: \(error.localizedDescription)")
            }
        case "docx", "rtf", "html":
            guard DocumentText.exportDocument(content: text, format: format, to: dest) else {
                return Outcome(ok: false, message: "textutil conversion failed")
            }
            return Outcome(ok: true, message: "pdf → \(format) (\(text.count) chars)\(scannedNote)")
        default:
            return Outcome(ok: false, message: "PDF converts to md/txt/docx/rtf/html only")
        }
    }

    // MARK: - 文档 → PDF（离屏 WKWebView）

    struct PDFPaginationInfo: Equatable {
        var mode: String
        var pages: Int
        var avoidedSplits: Int
        var splitCount: Int
        var splitIDs: [String]
        var fallbackReason: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "pagination": mode,
                "pages": pages,
                "avoidedSplits": avoidedSplits,
                "splitCount": splitCount,
                "splitIDs": splitIDs,
            ]
            if let fallbackReason { out["fallbackReason"] = fallbackReason }
            return out
        }
    }

    struct PDFExportOutcome {
        let ok: Bool
        let pagination: PDFPaginationInfo
    }

    private static func htmlToPDF(from src: URL, to dest: URL) async -> Bool {
        guard let html = DocumentText.htmlContent(from: src) else { return false }
        return await renderHTMLToPDF(html, to: dest)
    }

    /// 按 A4 逐页切片写成 PDF（v0.9.19 F16）。旧实现用
    /// `WKPDFConfiguration.rect = 全文高度`——只能出一张长页；打印通道
    /// （`jobDisposition = .save`）在离屏 WKWebView 上会挂住，不用。
    /// 每片都请求整页高度（最后一片补白），保证每页都是 A4。
    @MainActor
    static func paginatedPDF(from webView: WKWebView, contentHeight: CGFloat,
                             to dest: URL) async -> Bool {
        let pageWidth = webView.bounds.width > 1 ? webView.bounds.width : 595.28
        let pageHeight: CGFloat = 841.89
        let total = max(contentHeight, 1)
        let combined = PDFDocument()
        var offset: CGFloat = 0
        while offset < total {
            let config = WKPDFConfiguration()
            config.rect = CGRect(x: 0, y: offset, width: pageWidth, height: pageHeight)
            guard let data = try? await webView.pdf(configuration: config),
                  let page = PDFDocument(data: data)?.page(at: 0) else { return false }
            combined.insert(page, at: combined.pageCount)
            offset += pageHeight
        }
        return combined.write(to: dest)
    }

    /// 先量内容高度再分页（查看器导出用）。
    @MainActor
    static func paginatedPDF(from webView: WKWebView, to dest: URL) async -> Bool {
        let height: CGFloat = await withCheckedContinuation { cont in
            webView.evaluateJavaScript("document.body.scrollHeight") { value, _ in
                cont.resume(returning: (value as? CGFloat) ?? 842)
            }
        }
        return await paginatedPDF(from: webView, contentHeight: height, to: dest)
    }

    /// A4 纵向渲染：加载完成后尝试按 DOM 块边界分页（v0.9.35 O-08），
    /// 坐标不可信/空/超限/失败时退回固定几何切片并标 geometric-fallback。
    static func renderHTMLToPDF(_ html: String, baseURL: URL? = nil, to dest: URL) async -> Bool {
        await renderHTMLToPDFDetailed(html, baseURL: baseURL, to: dest).ok
    }

    static func renderHTMLToPDFDetailed(_ html: String, baseURL: URL? = nil,
                                        to dest: URL) async -> PDFExportOutcome {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 595, height: 842))
        let loadDelegate = LoadFinishCoordinator()
        webView.navigationDelegate = loadDelegate
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            loadDelegate.onFinish = { cont.resume() }
            webView.loadHTMLString(html, baseURL: baseURL)
        }
        _ = try? await webView.callAsyncJavaScript(
            "await Promise.race([new Promise(r => setTimeout(r, 2000)), (async function(){ if (document.fonts && document.fonts.ready) { try { await document.fonts.ready; } catch(e) {} } var imgs = Array.from(document.images || []); await Promise.all(imgs.map(function(img){ return img.complete ? 0 : new Promise(function(r){ img.onload = r; img.onerror = r; setTimeout(r, 2000); }); })); })()]); return true;",
            arguments: [:], in: nil, contentWorld: .page)
        try? await Task.sleep(for: .milliseconds(150))
        let height: CGFloat = await withCheckedContinuation { cont in
            webView.evaluateJavaScript("document.body.scrollHeight") { value, _ in
                cont.resume(returning: (value as? CGFloat) ?? 842)
            }
        }
        let pageWidth = webView.bounds.width > 1 ? webView.bounds.width : 595.28
        let pageHeight: CGFloat = 841.89
        let blocksScript = """
        (function(){
          var out = [];
          var topOffset = window.scrollY || document.documentElement.scrollTop || 0;
          function visible(el) {
            var r = el.getBoundingClientRect();
            if (r.width <= 0 || r.height <= 0) return false;
            var s = getComputedStyle(el);
            return s.display !== 'none' && s.visibility !== 'hidden' && s.visibility !== 'collapse' && parseFloat(s.opacity || '1') > 0;
          }
          function add(el, allowSplit) {
            var r = el.getBoundingClientRect();
            var top = r.top + topOffset, bottom = r.bottom + topOffset;
            if (!isFinite(top) || !isFinite(bottom) || bottom <= top) return;
            out.push({ id: el.id || (el.tagName.toLowerCase() + '-' + out.length), top: Math.max(0, top), bottom: bottom, allowSplit: !!allowSplit });
          }
          var children = document.body ? Array.prototype.slice.call(document.body.children) : [];
          if (children.length === 1 && children[0].children && children[0].children.length > 0) {
            children = Array.prototype.slice.call(children[0].children);
          }
          children.forEach(function(el){
            var tag = (el.tagName || '').toUpperCase();
            if (['SCRIPT','STYLE','NOSCRIPT','TEMPLATE'].indexOf(tag) >= 0) return;
            if (!visible(el)) return;
            if (tag === 'TABLE') {
              var rows = el.querySelectorAll('tr');
              if (rows.length > 0) {
                for (var i = 0; i < rows.length; i++) { if (visible(rows[i])) add(rows[i], false); }
                return;
              }
            }
            if (tag === 'PRE') { add(el, true); return; }
            add(el, false);
          });
          if (out.length === 0) {
            var leaves = document.querySelectorAll('p,li,h1,h2,h3,h4,h5,h6,pre,tr');
            for (var j = 0; j < leaves.length && out.length <= 2000; j++) {
              if (visible(leaves[j])) add(leaves[j], leaves[j].tagName === 'PRE');
            }
          }
          out.sort(function(a,b){ return a.top - b.top || a.bottom - b.bottom; });
          var truncated = out.length > 2000;
          var contentHeight = Math.max(document.body ? document.body.scrollHeight : 0,
                                       document.documentElement ? document.documentElement.scrollHeight : 0);
          return JSON.stringify({ blocks: out.slice(0, 2000), truncated: truncated, contentHeight: contentHeight });
        })()
        """
        let raw = (try? await webView.evaluateJavaScript(blocksScript)) as? String ?? ""
        let contentHeight = max(Double(height), 1)
        var fallbackReason: String? = nil
        var avoided = 0
        var splitIDs: [String] = []
        var exactSlices: [PrintPaginationCore.PageSlice]? = nil
        if let data = raw.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rows = object["blocks"] as? [[String: Any]],
           (object["truncated"] as? Bool) != true, !rows.isEmpty {
            let atomics: [PrintPaginationCore.Atomic] = rows.compactMap { row in
                guard let top = (row["top"] as? NSNumber)?.doubleValue,
                      let bottom = (row["bottom"] as? NSNumber)?.doubleValue else { return nil }
                return PrintPaginationCore.Atomic(
                    id: row["id"] as? String, top: top, bottom: bottom,
                    allowSplit: (row["allowSplit"] as? Bool) ?? false)
            }
            if atomics.count == rows.count {
                switch PrintPaginationCore.plan(
                    atomics: atomics, contentHeight: contentHeight,
                    pageWidth: Double(pageWidth), pageHeight: Double(pageHeight)) {
                case .success(let plan):
                    if plan.mode == .exact, !plan.slices.isEmpty {
                        avoided = plan.avoidedSplits
                        splitIDs = plan.splitAtomicIDs
                        exactSlices = plan.slices
                    } else {
                        fallbackReason = plan.fallbackReason ?? "no-atoms"
                    }
                case .failure(let error):
                    fallbackReason = error.code
                }
            } else {
                fallbackReason = "invalid-atomic-rows"
            }
        } else {
            fallbackReason = (raw.isEmpty ? "js-unavailable" : "no-atoms-or-truncated")
        }
        if let slices = exactSlices {
            if let count = await composeA4PDF(slices: slices, webView: webView,
                                              pageWidth: pageWidth, pageHeight: pageHeight,
                                              to: dest) {
                return PDFExportOutcome(ok: true, pagination: PDFPaginationInfo(
                    mode: "block-boundary", pages: count, avoidedSplits: avoided,
                    splitCount: splitIDs.count, splitIDs: splitIDs, fallbackReason: nil))
            }
            fallbackReason = "pdf-compose-failed"
        }
        // Fallback：固定 A4 几何切片（确保不丢内容）。
        let ok = await paginatedPDF(from: webView, contentHeight: CGFloat(contentHeight), to: dest)
        let pages = max(1, Int(ceil(contentHeight / Double(pageHeight))))
        return PDFExportOutcome(ok: ok, pagination: PDFPaginationInfo(
            mode: "geometric-fallback", pages: pages, avoidedSplits: 0,
            splitCount: 0, splitIDs: [], fallbackReason: fallbackReason ?? "geometric"))
    }

    /// 把块边界切片（每片可短于 A4）贴到 A4 页面顶部，保证输出仍为 A4 页面
    /// （旧回归依赖每页 595×841.89），空白补在页面下方，不重复内容。
    private static func composeA4PDF(slices: [PrintPaginationCore.PageSlice],
                                     webView: WKWebView, pageWidth: CGFloat,
                                     pageHeight: CGFloat, to dest: URL) async -> Int? {
        let outData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
        guard let consumer = CGDataConsumer(data: outData as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return nil }
        var renderedPages = 0
        for slice in slices {
            let height = max(1, min(CGFloat(slice.height), pageHeight))
            let config = WKPDFConfiguration()
            config.rect = CGRect(x: 0, y: CGFloat(slice.top), width: pageWidth, height: height)
            guard let data = try? await webView.pdf(configuration: config),
                  let doc = PDFDocument(data: data),
                  let page = doc.page(at: 0),
                  let pdfData = doc.dataRepresentation(),
                  let provider = CGDataProvider(data: pdfData as CFData),
                  let cgDoc = CGPDFDocument(provider),
                  let cgPage = cgDoc.page(at: 1) else { return nil }
            let pageBox = page.bounds(for: .mediaBox)
            let scale = pageWidth / max(1, pageBox.width)
            let drawHeight = pageBox.height * scale
            context.beginPDFPage(nil)
            context.saveGState()
            context.translateBy(x: 0, y: pageHeight - drawHeight)
            context.scaleBy(x: scale, y: scale)
            context.drawPDFPage(cgPage)
            context.restoreGState()
            context.endPDFPage()
            renderedPages += 1
        }
        context.closePDF()
        guard renderedPages > 0, !outData.isEmpty else { return nil }
        do {
            try (outData as Data).write(to: dest, options: [.atomic])
            return renderedPages
        } catch {
            return nil
        }
    }

    private final class LoadFinishCoordinator: NSObject, WKNavigationDelegate {
        var onFinish: (() -> Void)?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onFinish?() }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { onFinish?() }
    }

    // MARK: - 图片 → PDF（多图按序合成）

    private static func imagesToPDF(_ sources: [URL], to dest: URL) -> Bool {
        let doc = PDFDocument()
        var inserted = 0
        for src in sources {
            guard let image = NSImage(contentsOf: src), let page = PDFPage(image: image) else { continue }
            doc.insert(page, at: inserted)
            inserted += 1
        }
        guard inserted > 0 else { return false }
        return doc.write(to: dest)
    }

    // MARK: - 表格 → md/csv/tsv

    private static func convertTable(_ src: URL, format: String, to dest: URL) -> Outcome {
        let ext = src.pathExtension.lowercased()
        let sheet: SpreadsheetReader.Sheet?
        if ext == "xlsx" {
            sheet = SpreadsheetReader.readXLSX(from: src, maxRows: 20_000, maxCols: 200)
        } else {
            sheet = SpreadsheetReader.readCSV(from: src, maxRows: 20_000, maxCols: 200)
        }
        guard let sheet, !sheet.rows.isEmpty else {
            return Outcome(ok: false, message: "could not read table (empty or malformed)")
        }
        // 如实告知截断（v0.9.19 F9）：只探测到"还有更多"时记 1。
        let truncatedNote = sheet.truncatedRows > 0
            ? " — table truncated: only the first \(sheet.rows.count) rows were processed"
            : ""
        switch format {
        case "csv", "tsv":
            let delim = format == "tsv" ? "\t" : ","
            let body = sheet.rows.map { row in
                row.map { field in
                    delim == "\t"
                        ? field.replacingOccurrences(of: "\t", with: " ")
                        : SpreadsheetBuffer.csvLine([field])
                }
                .joined(separator: delim)
            }
            .joined(separator: "\n")
            do {
                try (body + "\n").write(to: dest, atomically: true, encoding: .utf8)
                return Outcome(ok: true, message: "\(ext) → \(format) (\(sheet.rows.count) row(s))\(truncatedNote)")
            } catch {
                return Outcome(ok: false, message: "write failed: \(error.localizedDescription)")
            }
        case "xlsx":
            let name = sheet.name == src.lastPathComponent ? "Sheet1" : sheet.name
            guard SpreadsheetXLSXWriter.write(rows: sheet.rows, sheetName: name, to: dest) else {
                return Outcome(ok: false, message: "xlsx write failed")
            }
            return Outcome(ok: true, message: "\(ext) → xlsx (\(sheet.rows.count) row(s), values only)\(truncatedNote)")
        case "md":
            let header = sheet.rows[0]
            var md = "| " + header.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |\n"
            md += "|" + header.map { _ in " --- " }.joined(separator: "|") + "|\n"
            for row in sheet.rows.dropFirst() {
                let padded = row + Array(repeating: "", count: max(0, header.count - row.count))
                md += "| " + padded.prefix(header.count)
                    .map { $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ") }
                    .joined(separator: " | ") + " |\n"
            }
            do {
                try md.write(to: dest, atomically: true, encoding: .utf8)
                return Outcome(ok: true, message: "\(ext) → md (\(max(0, sheet.rows.count - 1)) data row(s))\(truncatedNote)")
            } catch {
                return Outcome(ok: false, message: "write failed: \(error.localizedDescription)")
            }
        default:
            return Outcome(ok: false, message: "tables convert to md/csv/tsv only")
        }
    }
}
