import Foundation

/// 共享 Markdown 表格纯逻辑（v0.9.34 O-06，Foundation-only 进 harness）。
/// Markdown 预览、DOCX/PDF 导出与白板 HTML/PPTX/Markdown 共用同一份语义：
/// 转义竖线 `\|`、行内代码 span 内的 `|`、空单元格、对齐、无分隔行不判表。
nonisolated enum MarkdownTableCore {
    struct Table: Equatable, Sendable {
        var header: [String]
        var rows: [[String]]
        var alignments: [String]
    }

    static func splitCells(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") && !trimmed.hasSuffix("\\|") { trimmed.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        var inCode = false
        let chars = Array(trimmed)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if escaped {
                if ch == "|" { current.append("|") }
                else { current.append("\\"); current.append(ch) }
                escaped = false
                i += 1
                continue
            }
            if ch == "\\" {
                escaped = true
                i += 1
                continue
            }
            if ch == "`" {
                inCode.toggle()
                current.append(ch)
                i += 1
                continue
            }
            if ch == "|" && !inCode {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                i += 1
                continue
            }
            current.append(ch)
            i += 1
        }
        if escaped { current.append("\\") }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    static func parseSeparator(_ line: String) -> [String]? {
        let cells = splitCells(line)
        guard !cells.isEmpty else { return nil }
        var aligns: [String] = []
        for cell in cells {
            let stripped = cell.filter { !$0.isWhitespace }
            guard stripped.count >= 3,
                  stripped.allSatisfy({ $0 == "-" || $0 == ":" }),
                  stripped.contains("-") else { return nil }
            if stripped.hasPrefix(":") && stripped.hasSuffix(":") { aligns.append("center") }
            else if stripped.hasPrefix(":") { aligns.append("left") }
            else if stripped.hasSuffix(":") { aligns.append("right") }
            else { aligns.append("none") }
        }
        return aligns
    }

    /// 从连续行解析表格；没有合法“表头 + 分隔行”返回 nil（当作普通段落）。
    static func parse(lines: [String]) -> Table? {
        guard lines.count >= 2 else { return nil }
        guard let aligns = parseSeparator(lines[1]) else { return nil }
        let header = splitCells(lines[0])
        guard !header.isEmpty else { return nil }
        let columns = max(header.count, aligns.count, lines.dropFirst(2).map { splitCells($0).count }.max() ?? 0)
        var normalizedHeader = header
        while normalizedHeader.count < columns { normalizedHeader.append("") }
        var normalizedAligns = aligns
        while normalizedAligns.count < columns { normalizedAligns.append("none") }
        var rows: [[String]] = []
        for line in lines.dropFirst(2) {
            var cells = splitCells(line)
            while cells.count < columns { cells.append("") }
            rows.append(cells)
        }
        return Table(header: normalizedHeader, rows: rows, alignments: normalizedAligns)
    }

    static func escapeCell(_ value: String) -> String {
        value.replacingOccurrences(of: "|", with: "\\|")
    }

    static func serialize(_ table: Table) -> String {
        func alignMark(_ alignment: String) -> String {
            switch alignment {
            case "center": return ":---:"
            case "left": return ":---"
            case "right": return "---:"
            default: return "---"
            }
        }
        var lines: [String] = []
        lines.append("| " + table.header.map(escapeCell).joined(separator: " | ") + " |")
        lines.append("| " + table.alignments.map(alignMark).joined(separator: " | ") + " |")
        for row in table.rows {
            lines.append("| " + row.map(escapeCell).joined(separator: " | ") + " |")
        }
        return lines.joined(separator: "\n")
    }
}
