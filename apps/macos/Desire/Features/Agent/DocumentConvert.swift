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

    /// A4 纵向渲染：加载完成后经打印通道分页写出（v0.9.19 F16）。
    static func renderHTMLToPDF(_ html: String, baseURL: URL? = nil, to dest: URL) async -> Bool {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 595, height: 842))
        let loadDelegate = LoadFinishCoordinator()
        webView.navigationDelegate = loadDelegate   // WKWebView 持 weak，局部强引用保活到函数尾
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            loadDelegate.onFinish = { cont.resume() }
            webView.loadHTMLString(html, baseURL: baseURL)
        }
        // 字体/图片布局稳定：最多等 2s（本地图已嵌 data URI；远程图不无限等）。
        _ = try? await webView.callAsyncJavaScript(
            "await Promise.race([new Promise(r => setTimeout(r, 2000)), (async function(){ if (document.fonts && document.fonts.ready) { try { await document.fonts.ready; } catch(e) {} } var imgs = Array.from(document.images || []); await Promise.all(imgs.map(function(img){ return img.complete ? 0 : new Promise(function(r){ img.onload = r; img.onerror = r; setTimeout(r, 2000); }); })); })()]); return true;",
            arguments: [:], in: nil, contentWorld: .page)
        try? await Task.sleep(for: .milliseconds(150))
        let height: CGFloat = await withCheckedContinuation { cont in
            webView.evaluateJavaScript("document.body.scrollHeight") { value, _ in
                cont.resume(returning: (value as? CGFloat) ?? 842)
            }
        }
        return await paginatedPDF(from: webView, contentHeight: height, to: dest)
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
