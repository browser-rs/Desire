import Foundation

/// Markdown/纯文本/HTML 导出准备（v0.9.34 O-06，Foundation-only 进 harness）。
/// 明确源类型（不再用 `<h/<p/<ul` 子串猜 HTML）、解析本地相对图片并嵌入为 data URI。
nonisolated enum MarkdownExportCore {
    enum SourceKind: String, Codable, Equatable, Sendable {
        case markdown
        case html
        case plainText = "plain-text"
    }

    struct Prepared {
        var html: String
        var warnings: [String]
        var warningsKeys: [String]
        var embeddedImages: Int
        var skippedImages: Int
    }

    static func sourceKind(fileExtension: String?, content: String) -> SourceKind {
        let ext = (fileExtension ?? "").lowercased()
        if ext == "md" || ext == "markdown" { return .markdown }
        if ext == "html" || ext == "htm" { return .html }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("<!doctype html") || trimmed.hasPrefix("<html") { return .html }
        if ext.isEmpty && looksLikeMarkdown(content) { return .markdown }
        return .plainText
    }

    static func looksLikeMarkdown(_ text: String) -> Bool {
        if text.contains("```") || text.contains("~~~") { return true }
        if text.contains("**") || text.contains("](") { return true }
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix(">") { return true }
            if t.hasPrefix("|") && t.contains("|") { return true }
            if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("+ ") { return true }
            if let hashes = t.prefix(while: { $0 == "#" }).first, hashes == "#" {
                let count = t.prefix(while: { $0 == "#" }).count
                if (1...6).contains(count), t.dropFirst(count).hasPrefix(" ") { return true }
            }
            if let range = t.range(of: #"^\d+\.\s+"#, options: .regularExpression),
               range.lowerBound == t.startIndex { return true }
        }
        return false
    }

    static func prepare(content: String, kind: SourceKind, baseURL: URL? = nil) -> Prepared {
        var warnings: [String] = []
        var keys: [String] = []
        var html: String
        switch kind {
        case .html:
            html = content
        case .markdown:
            html = MarkdownPreviewHTML.document(markdown: content)
        case .plainText:
            html = plainTextDocument(content)
        }
        let embedded = embedLocalImages(in: html, baseURL: baseURL,
                                        warnings: &warnings, warningKeys: &keys)
        return Prepared(html: embedded.html, warnings: warnings, warningsKeys: keys,
                        embeddedImages: embedded.embedded, skippedImages: embedded.skipped)
    }

    static func plainTextDocument(_ content: String) -> String {
        var body = ""
        var inList = false
        for raw in content.components(separatedBy: "\n") {
            let line = escape(raw)
            if raw.hasPrefix("- ") {
                if !inList { body += "<ul>"; inList = true }
                body += "<li>\(String(line.dropFirst(2)))</li>"
                continue
            }
            if inList { body += "</ul>"; inList = false }
            if raw.hasPrefix("### ") { body += "<h3>\(String(line.dropFirst(4)))</h3>" }
            else if raw.hasPrefix("## ") { body += "<h2>\(String(line.dropFirst(3)))</h2>" }
            else if raw.hasPrefix("# ") { body += "<h1>\(String(line.dropFirst(2)))</h1>" }
            else if raw.trimmingCharacters(in: .whitespaces).isEmpty { body += "<br>" }
            else { body += "<p>\(line)</p>" }
        }
        if inList { body += "</ul>" }
        return "<!doctype html><html><head><meta charset=\"utf-8\"><style>body{font-family:-apple-system,\"PingFang SC\",sans-serif;line-height:1.6;}</style></head><body>\(body)</body></html>"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static let maxImageBytes = 20 * 1024 * 1024
    static let maxTotalImageBytes = 64 * 1024 * 1024

    /// 把 `<img src="相对路径">` 读入并替换为 data URI；远程/data URL 原样保留；
    /// 缺失/超限/非法路径保留原标签并记录 warning（不静默当成功）。
    static func embedLocalImages(in html: String, baseURL: URL?,
                                 warnings: inout [String], warningKeys: inout [String])
        -> (html: String, embedded: Int, skipped: Int) {
        guard let baseURL else { return (html, 0, 0) }
        let pattern = #"(<img\b[^>]*?\bsrc=")([^"]+)(")"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return (html, 0, 0)
        }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var output = html
        var totalBytes = 0
        var embedded = 0
        var skipped = 0
        for match in matches.reversed() {
            let src = ns.substring(with: match.range(at: 2))
            if src.hasPrefix("data:") || src.hasPrefix("http://") || src.hasPrefix("https://") {
                continue
            }
            if src.contains(":") {
                skipped += 1
                warnings.append("Skipped unsupported image source: \(src)")
                warningKeys.append("skipped-image")
                continue
            }
            let decoded = src.removingPercentEncoding ?? src
            let fileURL = baseURL.appendingPathComponent(decoded).standardizedFileURL
            // 只读普通文件，拒绝目录/设备与符号链接逃逸到目录外
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else {
                skipped += 1
                warnings.append("Missing local image: \(decoded)")
                warningKeys.append("missing-image")
                continue
            }
            let basePath = baseURL.standardizedFileURL.path
            let targetPath = fileURL.path
            guard targetPath.hasPrefix(basePath + "/") else {
                skipped += 1
                warnings.append("Image outside document folder: \(decoded)")
                warningKeys.append("unsafe-image")
                continue
            }
            guard let data = try? Data(contentsOf: fileURL) else {
                skipped += 1
                warnings.append("Could not read image: \(decoded)")
                warningKeys.append("unreadable-image")
                continue
            }
            guard data.count <= maxImageBytes, totalBytes + data.count <= maxTotalImageBytes else {
                skipped += 1
                warnings.append("Image too large to embed: \(decoded)")
                warningKeys.append("oversized-image")
                continue
            }
            totalBytes += data.count
            let ext = fileURL.pathExtension.lowercased()
            let mime: String
            switch ext {
            case "png": mime = "image/png"
            case "jpg", "jpeg": mime = "image/jpeg"
            case "gif": mime = "image/gif"
            case "webp": mime = "image/webp"
            case "svg": mime = "image/svg+xml"
            case "tif", "tiff": mime = "image/tiff"
            default: mime = "application/octet-stream"
            }
            let replacement = "\(ns.substring(with: match.range(at: 1)))data:\(mime);base64,\(data.base64EncodedString())\(ns.substring(with: match.range(at: 3)))"
            if let range = Range(match.range, in: output) {
                output.replaceSubrange(range, with: replacement)
            }
            embedded += 1
        }
        return (output, embedded, skipped)
    }
}
