import Foundation

/// 白板 → 单文件 HTML 导出（0.6.7）：零外部依赖的静态 viewer——
/// mermaid/chart 以代码块呈现源码，note/table 渲染排版，image 内联
/// data URI 直接显示。产物双击即可在任意浏览器打开（无 Desire 机器可读）。
enum WhiteboardHTMLExport {
    /// 块文本 HTML 转义。
    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// markdown 表格 → HTML 表格（与白板渲染器的轻量解析同口径：
    /// `|` 分割、全分隔线行（`| --- | :---: |` 形态）跳过——0.7.1 走查
    /// 实测分隔线曾被当数据行渲染（文档声称跳过但实现缺失）。
    static func markdownTableHTML(_ content: String) -> String {
        // v0.9.34 O-06：与 Markdown/PPTX 共用表格解析（转义竖线/空单元/对齐）。
        let lines = content.components(separatedBy: "\n").filter {
            !$0.trimmingCharacters(in: .whitespaces).isEmpty
        }
        guard let table = MarkdownTableCore.parse(lines: lines) else {
            return "<pre class='src'>\(esc(content))</pre>"
        }
        func alignStyle(_ alignment: String) -> String {
            alignment == "none" ? "" : " style='text-align:\(alignment)'"
        }
        var out = "<table><thead><tr>"
        for (i, cell) in table.header.enumerated() {
            let a = i < table.alignments.count ? alignStyle(table.alignments[i]) : ""
            out += "<th\(a)>\(MarkdownHTMLCore.inline(cell))</th>"
        }
        out += "</tr></thead><tbody>"
        for row in table.rows {
            out += "<tr>" + row.enumerated().map { i, cell in
                let a = i < table.alignments.count ? alignStyle(table.alignments[i]) : ""
                return "<td\(a)>\(MarkdownHTMLCore.inline(cell))</td>"
            }.joined() + "</tr>"
        }
        out += "</tbody></table>"
        return out
    }

    /// mindmap 缩进文本 → 嵌套列表（两空格一级，`- ` 前缀可省）。
    static func mindmapHTML(_ content: String) -> String {
        final class Node {
            let text: String
            var children: [Node] = []
            init(_ text: String) { self.text = text }
        }
        var roots: [Node] = []
        var stack: [(indent: Int, node: Node)] = []
        for raw in content.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            var text = trimmed
            if text.hasPrefix("- ") { text = String(text.dropFirst(2)) }
            let indent = raw.prefix { $0 == " " }.count / 2
            let node = Node(text)
            while let last = stack.last, indent <= last.indent { stack.removeLast() }
            if let parent = stack.last { parent.node.children.append(node) } else { roots.append(node) }
            stack.append((indent, node))
        }
        func render(_ nodes: [Node]) -> String {
            "<ul>" + nodes.map { node in
                "<li>\(esc(node.text))\(node.children.isEmpty ? "" : render(node.children))</li>"
            }.joined() + "</ul>"
        }
        return roots.isEmpty ? "" : render(roots)
    }

    /// flow 节点图 JSON → 节点清单 + 边清单（解析失败退回源码块）。
    static func flowHTML(_ content: String) -> String {
        guard let data = content.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nodes = json["nodes"] as? [[String: Any]], !nodes.isEmpty else {
            return "<pre class='src'>\(esc(content))</pre>"
        }
        var labels: [String: String] = [:]
        var nodeItems = ""
        for node in nodes {
            let id = (node["id"] as? String) ?? ""
            let label = (node["label"] as? String) ?? id
            if !id.isEmpty { labels[id] = label }
            let shape = (node["shape"] as? String) ?? "process"
            nodeItems += "<li><span class='flow-shape'>\(esc(shape))</span>\(esc(label))</li>"
        }
        var edges = ""
        for edge in (json["edges"] as? [[String: Any]] ?? []) {
            let from = labels[(edge["from"] as? String) ?? ""] ?? (edge["from"] as? String) ?? "?"
            let to = labels[(edge["to"] as? String) ?? ""] ?? (edge["to"] as? String) ?? "?"
            let label = (edge["label"] as? String).map { " <em>\(esc($0))</em>" } ?? ""
            edges += "<li>\(esc(from)) → \(esc(to))\(label)</li>"
        }
        let direction = (json["direction"] as? String) ?? "LR"
        return "<div class='flow'><p class='flow-dir'>\(esc(direction))</p>"
            + "<ul class='flow-nodes'>\(nodeItems)</ul>"
            + (edges.isEmpty ? "" : "<ul class='flow-edges'>\(edges)</ul>") + "</div>"
    }

    /// 单块 → HTML 片段。
    static func blockHTML(_ block: WhiteboardBlock) -> String {
        var out = "<section class='block'>"
        if let title = block.title, !title.isEmpty {
            out += "<h3>\(esc(title))</h3>"
        }
        switch block.type {
        case WhiteboardBlock.Kind.mermaid:
            out += "<pre class='src mermaid-src'>\(esc(block.content))</pre>"
        case WhiteboardBlock.Kind.chart:
            out += "<pre class='src'>\(esc(block.content))</pre>"
        case WhiteboardBlock.Kind.table:
            out += markdownTableHTML(block.content)
        case WhiteboardBlock.Kind.image:
            out += "<img src='\(block.content)' alt='board image'>"
        case WhiteboardBlock.Kind.flow:
            out += flowHTML(block.content)
        case WhiteboardBlock.Kind.mindmap:
            out += mindmapHTML(block.content)
        default: // note — 与预览共用 Markdown 子集渲染
            out += "<div class='note'>\(MarkdownHTMLCore.html(block.content))</div>"
        }
        out += "</section>"
        return out
    }

    /// 整板 HTML 文档。
    static func document(for spec: WhiteboardSpec, includeComments: Bool = false) -> String {
        let body: String
        if spec.blocks.isEmpty {
            body = "<p class='empty'>（白板为空）</p>"
        } else {
            body = spec.blocks.map { blockHTML($0) }.joined(separator: "\n")
        }
        let title = esc(spec.title)
        var commentsHTML = ""
        if includeComments, let comments = spec.comments, !comments.isEmpty {
            commentsHTML = "<section class='comments'><h2>Comments</h2>"
                + WhiteboardComment.ordered(comments).map { c in
                    "<p><strong>\(esc(c.author))</strong> · \(esc(c.text))</p>"
                }.joined() + "</section>"
        }
        return """
        <!DOCTYPE html>
        <html lang="zh-Hans">
        <head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title)</title>
        <style>
          body { font-family: -apple-system, "PingFang SC", sans-serif; max-width: 760px;
                 margin: 0 auto; padding: 24px 16px; color: #211b13;
                 background: #f6f1e7; line-height: 1.6; }
          h1 { font-size: 22px; }
          h3 { font-size: 14px; margin: 0 0 6px; }
          section.block { background: #fffdf7; border: 1px solid #d8cfba;
                          border-radius: 8px; padding: 12px 16px; margin: 14px 0; }
          pre.src { background: #2d2a24; color: #f5efe0; padding: 10px 12px;
                    border-radius: 6px; overflow-x: auto; font-size: 12px; }
          pre.src code { all: unset; }
          img { max-width: 100%; border-radius: 6px; }
          table { border-collapse: collapse; width: 100%; font-size: 13px; }
          th, td { border: 1px solid #d8cfba; padding: 4px 8px; text-align: left; }
          th { background: #eee7d7; }
          .flow-dir { font-size: 10px; letter-spacing: 1px; color: #8a7f6f; margin: 0 0 6px; }
          .flow-nodes, .flow-edges { margin: 0 0 8px; padding-left: 18px; font-size: 13px; }
          .flow-shape { display: inline-block; font-size: 9px; text-transform: uppercase;
                        background: #eee7d7; border-radius: 3px; padding: 0 4px; margin-right: 6px; }
          .flow-edges em { color: #8a7f6f; font-style: normal; font-size: 11px; }
          ul ul { margin: 4px 0 4px 6px; }
          .empty { color: #8a7f6f; }
        </style>
        </head><body>
        <h1>\(title)</h1>
        \(body)
        \(commentsHTML)
        </body></html>
        """
    }
}
