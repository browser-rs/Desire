import Foundation

/// Word / RTF 等富文本文档取文（端上）：走系统自带 `textutil`
/// （`/usr/bin/textutil -convert txt -stdout`），不引第三方解析器。
/// 覆盖 .docx（Word 2007+）、.doc（旧版二进制）、.rtf、.rtfd、.odt、.html/.htm。
///
/// 分工口径：PDF → `readPdf`；扫描件/截图 → `ocrImage`；表格 → `readSpreadsheet`；
/// 纯文本 → `readFile`。本工具只负责"富文本容器 → 纯文本"。
enum DocumentText {
    static let supportedExtensions: Set<String> = [
        "docx", "doc", "docm", "dotx", "rtf", "rtfd", "odt", "odp", "odg", "fodt", "fods", "fodp", "fb2", "mobi", "azw", "azw3", "xps", "oxps", "vsdx", "vsdm", "html", "htm", "wordml",
    ]

    /// 富文本 → 纯文本（最多 maxChars）；转换失败/空文档返回 nil。
    /// 子进程带 30s 超时（v0.9.19 F3；坏文档会卡住 textutil）。
    nonisolated static func extractPlainText(from url: URL, maxChars: Int = 60_000) -> String? {
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/textutil"),
            arguments: ["-convert", "txt", "-stdout", "-encoding", "UTF-8", url.path],
            timeout: 30, captureStdout: true),
              result.status == 0, !result.stdout.isEmpty,
              var text = String(data: result.stdout, encoding: .utf8) else { return nil }
        text = collapseBlankLines(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return text.count > maxChars ? String(text.prefix(maxChars)) + "…[truncated]" : text
    }

    /// 富文本 → HTML（textutil -convert html -stdout，保结构：标题/列表/粗体）。
    /// 文档转 PDF 的中间步；失败返回 nil。
    static func htmlContent(from url: URL) -> String? {
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/textutil"),
            arguments: ["-convert", "html", "-stdout", url.path],
            timeout: 30, captureStdout: true),
              result.status == 0, !result.stdout.isEmpty else { return nil }
        guard let html = String(data: result.stdout, encoding: .utf8), !html.isEmpty else { return nil }
        return html
    }

    /// 正向导出（v0.8.14 基础件 1；v0.9.34 O-06 显式源类型 + 本地图片嵌入）。
    /// textutil 双向可用；原子写；失败返回 false。
    @discardableResult
    static func exportDocument(content: String, format: String, to url: URL) -> Bool {
        exportDocumentDetailed(content: content, format: format, to: url).ok
    }

    /// 详细导出：返回 warnings（缺失/超限图片、源类型判定结果通过上下文处理）。
    static func exportDocumentDetailed(content: String, format: String, to url: URL,
                                       sourceKind: MarkdownExportCore.SourceKind? = nil,
                                       baseURL: URL? = nil) -> (ok: Bool, warnings: [String]) {
        let fmt: String
        switch format.lowercased() {
        case "docx": fmt = "docx"
        case "doc": fmt = "doc"
        case "rtf": fmt = "rtf"
        case "html": fmt = "html"
        default: return (false, [])
        }
        let kind = sourceKind ?? MarkdownExportCore.sourceKind(fileExtension: nil, content: content)
        let prepared = MarkdownExportCore.prepare(content: content, kind: kind, baseURL: baseURL)
        if fmt == "html" {
            do {
                try prepared.html.write(to: url, atomically: true, encoding: .utf8)
                return (true, prepared.warnings)
            } catch {
                return (false, prepared.warnings)
            }
        }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("doc-export-\(UUID().uuidString).html")
        try? prepared.html.write(to: tmp, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/textutil"),
            arguments: ["-convert", fmt, "-output", url.path, tmp.path],
            timeout: 30),
              result.status == 0,
              FileManager.default.fileExists(atPath: url.path) else {
            return (false, prepared.warnings)
        }
        return (true, prepared.warnings)
    }

    /// 内容看起来像 Markdown（标题/列表/引用/表格/代码围栏/粗体/链接）。
    /// 纯文本（硬折行的日志、散文）不走渲染器，保留逐行 <p> 的旧行为。
    static func looksLikeMarkdown(_ text: String) -> Bool {
        MarkdownExportCore.looksLikeMarkdown(text)
    }

    /// textutil 会把空段落摊平成连续空行——压到最多一个（省 token、保段落结构）。
    nonisolated static func collapseBlankLines(_ text: String) -> String {
        var out: [String] = []
        var lastBlank = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let blank = line.allSatisfy { $0 == "\r" || $0 == " " || $0 == "\t" }
            if blank, lastBlank { continue }
            // 空白行统一成空串（不留行内空格）；连续空行只留第一条。
            out.append(blank ? "" : String(line))
            lastBlank = blank
        }
        return out.joined(separator: "\n")
    }
}
