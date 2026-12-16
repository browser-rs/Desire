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

    /// 正向导出（v0.8.14 基础件 1）：txt/md/html → docx/rtf/html。
    /// textutil 双向可用——此前只用了读取半边。原子写；失败返回 nil。
    static func exportDocument(content: String, format: String, to url: URL) -> Bool {
        let fmt: String
        switch format.lowercased() {
        case "docx": fmt = "docx"
        case "doc": fmt = "doc"
        case "rtf": fmt = "rtf"
        case "html": fmt = "html"
        default: return false
        }
        // 中间产物：md 内容先包成 HTML（textutil 对 html 的标题/列表保真优于
        // 纯文本换行），纯文本直接喂。
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("doc-export-\(UUID().uuidString).html")
        var html: String
        if content.contains("<h") || content.contains("<p>") || content.contains("<ul") {
            html = content   // 已是 html
        } else if looksLikeMarkdown(content) {
            // v0.9.20 H1：Markdown 源**一律**走真渲染器——此前只有含表格的文档
            // 才走，其余按行拼 `<p>`，`**粗体**`、`[文字](链接)`、行内代码原样
            // 留在 Word 里。
            html = MarkdownPreviewHTML.document(markdown: content)
        } else {
            let escaped = content
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
            // 纯文本行级转换：# 标题 → h1-h3；连续 `- ` 条目并进同一个 <ul>
            //（此前每条目各包一对 <ul>）；其余 → p。
            var body = ""
            var inList = false
            for line in escaped.split(separator: "\n", omittingEmptySubsequences: false) {
                let l = String(line)
                if l.hasPrefix("- ") {
                    if !inList { body += "<ul>"; inList = true }
                    body += "<li>\(l.dropFirst(2))</li>"
                    continue
                }
                if inList { body += "</ul>"; inList = false }
                if l.hasPrefix("### ") { body += "<h3>\(l.dropFirst(4))</h3>" }
                else if l.hasPrefix("## ") { body += "<h2>\(l.dropFirst(3))</h2>" }
                else if l.hasPrefix("# ") { body += "<h1>\(l.dropFirst(2))</h1>" }
                else if l.trimmingCharacters(in: .whitespaces).isEmpty { body += "<br>" }
                else { body += "<p>\(l)</p>" }
            }
            if inList { body += "</ul>" }
            html = "<!doctype html><html><head><meta charset=\"utf-8\"><style>body{font-family:-apple-system;}</style></head><body>\(body)</body></html>"
        }
        try? html.write(to: tmp, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmp) }
        // 30s 超时（v0.9.19 F3）。
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/textutil"),
            arguments: ["-convert", fmt, "-output", url.path, tmp.path],
            timeout: 30),
              result.status == 0,
              FileManager.default.fileExists(atPath: url.path) else { return false }
        return true
    }

    /// 内容看起来像 Markdown（标题/列表/引用/表格/代码围栏/粗体/链接）。
    /// 纯文本（硬折行的日志、散文）不走渲染器，保留逐行 <p> 的旧行为。
    static func looksLikeMarkdown(_ text: String) -> Bool {
        if text.contains("```") || text.contains("~~~") { return true }
        if text.contains("**") || text.contains("](") { return true }
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("# ") || t.hasPrefix("## ") || t.hasPrefix("### ") { return true }
            if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("+ ") { return true }
            if t.hasPrefix("|") || t.hasPrefix(">") { return true }
        }
        return false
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
