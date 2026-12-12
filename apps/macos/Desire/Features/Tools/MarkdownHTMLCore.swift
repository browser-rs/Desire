import Foundation

/// 极简 Markdown → HTML（标题/列表/引用/图片/粗斜体/行内代码/链接/代码块/分隔线）。
/// 覆盖工具箱"预览/复制 HTML"与电子书 Markdown 阅读，不追求完整 GFM。
nonisolated enum MarkdownHTMLCore {
    static func html(_ markdown: String) -> String {
        let lines = markdown.components(separatedBy: "\n")
        var out: [String] = []
        var index = 0
        var inCode = false
        var codeBuffer: [String] = []
        var usedAnchors = Set<String>()
        while index < lines.count {
            let rawLine = lines[index]
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                if inCode {
                    out.append("<pre><code>" + escape(codeBuffer.joined(separator: "\n")) + "</code></pre>")
                    codeBuffer = []
                    inCode = false
                } else {
                    inCode = true
                }
                index += 1
                continue
            }
            if inCode {
                codeBuffer.append(lines[index])
                index += 1
                continue
            }
            if let heading = MarkdownOutlineCore.parseATX(line) {
                // v0.9.7 件 ⑦-1：标题带稳定 id，Markdown 工作台大纲点击可跳转。
                let anchor = MarkdownOutlineCore.uniqueSlug(heading.title, used: &usedAnchors)
                out.append("<h\(heading.level) id=\"\(anchor)\">"
                           + inline(heading.rawContent)
                           + "</h\(heading.level)>")
            }
            else if line == "---" || line == "***" || line == "___" { out.append("<hr>") }
            else if line.hasPrefix(">") {
                var quoted: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var content = String(candidate.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoted.append(inline(content))
                    index += 1
                }
                out.append("<blockquote><p>" + quoted.joined(separator: "<br>") + "</p></blockquote>")
                continue
            }
            else if listItem(rawLine) != nil {
                // v0.9.20 H2：按缩进建嵌套列表（此前先 trim 再判前缀，层级全丢）。
                var items: [(ordered: Bool, level: Int, content: String)] = []
                while index < lines.count, let item = listItem(lines[index]) {
                    items.append(item)
                    index += 1
                }
                var cursor = 0
                var html = ""
                while cursor < items.count {
                    html += renderListItems(items, &cursor, items[cursor].level)
                }
                out.append(html)
                continue
            }
            else if line.hasPrefix("|") {
                // GFM 表格（v0.9.3 件 7-3）：连续以 | 开头的行；第二行是
                // `| --- | :---: |` 分隔线（跳过）。单元格走 inline（转义/图片/链接）。
                var rows: [[String]] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix("|") else { break }
                    rows.append(tableCells(candidate))
                    index += 1
                }
                let body = rows.filter { !isTableSeparator($0) }
                if !body.isEmpty {
                    let header = body[0].map { inline($0) }
                    var table = "<table><thead><tr>"
                        + header.map { "<th>\($0)</th>" }.joined() + "</tr></thead>"
                    if body.count > 1 {
                        table += "<tbody>" + body.dropFirst().map { row in
                            "<tr>" + row.map { "<td>\(inline($0))</td>" }.joined() + "</tr>"
                        }.joined() + "</tbody>"
                    }
                    out.append(table + "</table>")
                }
                continue
            }
            else if line.isEmpty {
                out.append("")
            }
            else {
                // v0.9.20 H2：相邻文本行合并成一段（Markdown 的惰性续行）——
                // 此前一行一个 <p>，把折行的正文拆成一堆段落。列表/标题/表格/
                // 引用/代码围栏/分隔线都会打断段落。
                var parts = [line]
                var next = index + 1
                while next < lines.count {
                    let candidate = lines[next].trimmingCharacters(in: .whitespaces)
                    if candidate.isEmpty { break }
                    if candidate.hasPrefix("```") || candidate.hasPrefix("~~~") { break }
                    if candidate == "---" || candidate == "***" || candidate == "___" { break }
                    if candidate.hasPrefix(">") || candidate.hasPrefix("|") { break }
                    if MarkdownOutlineCore.parseATX(candidate) != nil { break }
                    if listItem(lines[next]) != nil { break }
                    parts.append(candidate)
                    next += 1
                }
                out.append("<p>" + inline(parts.joined(separator: " ")) + "</p>")
                index = next
                continue
            }
            index += 1
        }
        return out.joined(separator: "\n")
    }

    /// 列表项：`- / * / + ` 或 `N. `；level = 前导空白 / 2（Tab 记 2）。
    private static func listItem(_ raw: String) -> (ordered: Bool, level: Int, content: String)? {
        var indent = 0
        for ch in raw {
            if ch == " " { indent += 1 }
            else if ch == "\t" { indent += 2 }
            else { break }
        }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            return (false, indent / 2, String(trimmed.dropFirst(2)))
        }
        if let digits = firstDigits(trimmed), digits > 0,
           trimmed.dropFirst(String(digits).count).hasPrefix(". ") {
            return (true, indent / 2, String(trimmed.dropFirst(String(digits).count + 2)))
        }
        return nil
    }

    /// 递归渲染一个列表块（v0.9.20 H2）：同层同类型连续项进同一列表，更深层进
    /// 上一项的 `<li>` 内；同层换类型（ul ↔ ol）结束当前列表，由外层再开一个。
    private static func renderListItems(_ items: [(ordered: Bool, level: Int, content: String)],
                                        _ index: inout Int,
                                        _ level: Int) -> String {
        let ordered = items[index].ordered
        var html = ordered ? "<ol>" : "<ul>"
        while index < items.count, items[index].level >= level {
            let item = items[index]
            if item.level == level, item.ordered != ordered { break }
            if item.level > level {
                html += renderListItems(items, &index, item.level)
                continue
            }
            html += "<li>" + inline(item.content)
            index += 1
            if index < items.count, items[index].level > level {
                html += renderListItems(items, &index, items[index].level)
            }
            html += "</li>"
        }
        html += ordered ? "</ol>" : "</ul>"
        return html
    }

    private static func firstDigits(_ line: String) -> Int? {
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        return Int(digits)
    }

    /// 表格行 → 单元格（去掉首尾管道，保留中间空单元格）。
    private static func tableCells(_ line: String) -> [String] {
        var body = line
        if body.hasPrefix("|") { body.removeFirst() }
        if body.hasSuffix("|") { body.removeLast() }
        return body.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// `| --- | :---: |` 分隔线：去空白与管道后只剩 - 和 :。
    private static func isTableSeparator(_ cells: [String]) -> Bool {
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let stripped = cell.filter { !$0.isWhitespace }
            return !stripped.isEmpty
                && stripped.allSatisfy { $0 == "-" || $0 == ":" }
                && stripped.contains("-")
        }
    }

    private static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// 行内：先 HTML 转义，再处理图片、`code`、**粗体**、*斜体*、[文本](链接)。
    static func inline(_ text: String) -> String {
        var escaped = escape(text)
        // 行内代码优先（保护其中的星号）
        escaped = escaped.replacingOccurrences(
            of: "`([^`]+)`",
            with: "<code>$1</code>",
            options: .regularExpression)
        // 图片先于链接（否则 ![alt](src) 会被链接规则吃掉）
        escaped = escaped.replacingOccurrences(
            of: "!\\[([^\\]]*)\\]\\(([^)\\s]+)\\)",
            with: "<img src=\"$2\" alt=\"$1\">",
            options: .regularExpression)
        escaped = escaped.replacingOccurrences(
            of: "\\*\\*([^*]+)\\*\\*",
            with: "<strong>$1</strong>",
            options: .regularExpression)
        escaped = escaped.replacingOccurrences(
            of: "\\*([^*]+)\\*",
            with: "<em>$1</em>",
            options: .regularExpression)
        escaped = escaped.replacingOccurrences(
            of: "\\[([^\\]]+)\\]\\(([^)\\s]+)\\)",
            with: "<a href=\"$2\">$1</a>",
            options: .regularExpression)
        // 拒绝脚本类 scheme（v0.9.19 F17）：下载来的 .md 可能带
        // `javascript:` 链接，预览点一下就在页面上下文执行。
        escaped = escaped.replacingOccurrences(
            of: #"<a href="(?:javascript|data|vbscript):[^"]*">"#,
            with: "<a href=\"#\">",
            options: [.regularExpression, .caseInsensitive])
        return escaped
    }
}

/// Markdown 预览 HTML 文档（纯逻辑，harness 可测）：正文由 `MarkdownHTMLCore`
/// 渲染，外面套一层阅读样式（表格/图片/代码块）。
nonisolated enum MarkdownPreviewHTML {
    static func document(markdown: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="zh-Hans">
        <head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
          body { font-family: -apple-system, "PingFang SC", sans-serif; max-width: 780px;
                 margin: 0 auto; padding: 24px 20px 60px; color: #1f2328; line-height: 1.65;
                 background: #ffffff; }
          h1, h2, h3, h4 { line-height: 1.3; margin: 1.2em 0 0.5em; }
          h1 { font-size: 26px; border-bottom: 1px solid #d8dee4; padding-bottom: 6px; }
          h2 { font-size: 21px; border-bottom: 1px solid #eaeef2; padding-bottom: 4px; }
          h3 { font-size: 17px; }
          p { margin: 0.6em 0; }
          img { max-width: 100%; border-radius: 6px; }
          code { background: #f3f4f6; border-radius: 4px; padding: 1px 4px; font-size: 0.9em; }
          pre { background: #f6f8fa; border-radius: 8px; padding: 12px 14px; overflow-x: auto; }
          pre code { background: transparent; padding: 0; }
          blockquote { margin: 0.8em 0; padding: 2px 14px; border-left: 3px solid #d0d7de;
                       color: #57606a; }
          table { border-collapse: collapse; width: 100%; margin: 0.8em 0; font-size: 13.5px; }
          th, td { border: 1px solid #d8dee4; padding: 5px 9px; text-align: left; vertical-align: top; }
          th { background: #f6f8fa; }
          a { color: #0969da; }
          hr { border: none; border-top: 1px solid #d8dee4; margin: 1.4em 0; }
        </style>
        </head><body>
        \(MarkdownHTMLCore.html(markdown))
        </body></html>
        """
    }
}


/// Markdown 文档读写（v0.9.3 件 7-3）：保存前把旧文件复制成 `.bak`，
/// 原子写 UTF-8。纯 Foundation——harness 覆盖 .bak 与往返。
nonisolated enum MarkdownDocumentIO {
    static func load(_ url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    @discardableResult
    static func save(_ text: String, to url: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            let backup = url.appendingPathExtension("bak")
            try? fm.removeItem(at: backup)
            try? fm.copyItem(at: url, to: backup)
        }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }
}
