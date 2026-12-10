import Foundation

/// DOCX 表格结构读取（v0.9.11 ⑦-1，Foundation-only）。
///
/// 只解析已有 `w:tbl`/`w:tr`/`w:tc`，把单元格映射回
/// `DocxParagraphCore` 的全局段落索引；合并/嵌套/内容控件等只读。只改文字，
/// 不新增/删除行列。
nonisolated enum DocxTableCore {
    struct Cell: Equatable, Sendable {
        var row: Int
        var column: Int
        var text: String
        /// 全局段落索引（1-based）；nil = 无可编辑段落。
        var paragraphIndex: Int?
        var editable: Bool
        var reason: String?
    }

    struct Row: Equatable, Sendable {
        var index: Int
        var cells: [Cell]
    }

    struct Table: Equatable, Sendable {
        var index: Int
        var rows: [Row]
    }

    static func tables(in xml: String) -> [Table] {
        let ns = xml as NSString
        let paragraphMap = Dictionary(uniqueKeysWithValues:
            DocxParagraphCore.paragraphs(in: xml).map { ($0.index, $0) })
        let pRegex = try? NSRegularExpression(pattern: #"<w:p\b"#)
        let rowRegex = try? NSRegularExpression(
            pattern: #"<w:tr\b[^>]*>.*?</w:tr>"#, options: [.dotMatchesLineSeparators])
        let cellRegex = try? NSRegularExpression(
            pattern: #"<w:tc\b[^>]*>.*?</w:tc>"#, options: [.dotMatchesLineSeparators])
        let pBlockRegex = try? NSRegularExpression(
            pattern: #"<w:p\b[^>]*>.*?</w:p>"#, options: [.dotMatchesLineSeparators])

        let tableRanges = topLevelRanges(in: ns, open: "<w:tbl", close: "</w:tbl>")
        var out: [Table] = []
        for (tableIndex, tableRange) in tableRanges.enumerated() {
            let tableBlock = ns.substring(with: tableRange)
            let tableNS = tableBlock as NSString
            guard let rowRegex, let cellRegex, let pBlockRegex else { continue }
            let rowMatches = rowRegex.matches(in: tableBlock,
                                              range: NSRange(location: 0, length: tableNS.length))
            var rows: [Row] = []
            for (rowIndex, rowMatch) in rowMatches.enumerated() {
                let rowBlock = tableNS.substring(with: rowMatch.range)
                let rowNS = rowBlock as NSString
                let cellMatches = cellRegex.matches(in: rowBlock,
                                                    range: NSRange(location: 0, length: rowNS.length))
                var cells: [Cell] = []
                for (colIndex, cellMatch) in cellMatches.enumerated() {
                    let cellBlock = rowNS.substring(with: cellMatch.range)
                    let cellNS = cellBlock as NSString
                    let absoluteCellStart = tableRange.location + rowMatch.range.location
                        + cellMatch.range.location
                    var reason: String?
                    if cellBlock.contains("<w:tbl") { reason = "nested table" }
                    else if cellBlock.contains("<w:sdt") { reason = "content control" }
                    else if cellBlock.contains("<w:fldChar") || cellBlock.contains("<w:instrText") {
                        reason = "field"
                    } else if cellBlock.contains("<w:ins ") || cellBlock.contains("<w:del ") {
                        reason = "tracked changes"
                    } else if cellBlock.contains("<w:gridSpan")
                                || cellBlock.contains("<w:vMerge") {
                        reason = "merged cell"
                    }
                    let pMatches = pBlockRegex.matches(in: cellBlock,
                                                        range: NSRange(location: 0, length: cellNS.length))
                    var paragraphIndex: Int?
                    var text = ""
                    if let first = pMatches.first {
                        let absolute = absoluteCellStart + first.range.location
                        let prefixRange = NSRange(location: 0, length: max(0, absolute))
                        let count = pRegex?.numberOfMatches(in: xml, range: prefixRange) ?? 0
                        let index = count + 1
                        paragraphIndex = index
                        text = paragraphMap[index]?.text ?? ""
                        if let mapped = paragraphMap[index], !mapped.editable, reason == nil {
                            reason = mapped.reason ?? "read-only"
                        }
                        if pMatches.count > 1, reason == nil {
                            reason = "multiple paragraphs — first paragraph only"
                        }
                    } else {
                        reason = reason ?? "empty cell"
                    }
                    let editable = reason == nil && paragraphIndex != nil
                    cells.append(Cell(row: rowIndex, column: colIndex, text: text,
                                      paragraphIndex: paragraphIndex,
                                      editable: editable, reason: reason))
                }
                rows.append(Row(index: rowIndex, cells: cells))
            }
            out.append(Table(index: tableIndex, rows: rows))
        }
        return out
    }

    static func listing(_ tables: [Table]) -> String {
        var lines: [String] = []
        for table in tables {
            lines.append("Table \(table.index + 1)")
            for row in table.rows {
                var cells: [String] = []
                for cell in row.cells {
                    let prefix = "R\(row.index + 1)C\(cell.column + 1)"
                    if cell.editable {
                        cells.append("\(prefix) \(cell.text)")
                    } else {
                        cells.append("\(prefix) [read-only: \(cell.reason ?? "unsupported")]")
                    }
                }
                lines.append("  " + cells.joined(separator: " | "))
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 同层 `<w:tbl>` 范围；嵌套表不单独成表（由外层单元格标记只读）。
    private static func topLevelRanges(in ns: NSString, open: String,
                                       close: String) -> [NSRange] {
        let tokenRegex = try? NSRegularExpression(
            pattern: "\(NSRegularExpression.escapedPattern(for: open))\\b|\(NSRegularExpression.escapedPattern(for: close))")
        guard let tokenRegex else { return [] }
        let matches = tokenRegex.matches(in: ns as String,
                                         range: NSRange(location: 0, length: ns.length))
        var depth = 0
        var start = 0
        var out: [NSRange] = []
        for match in matches {
            let token = ns.substring(with: match.range)
            if token.hasPrefix("<w:tbl") {
                if depth == 0 { start = match.range.location }
                depth += 1
            } else {
                depth = max(0, depth - 1)
                if depth == 0 {
                    out.append(NSRange(location: start,
                                       length: match.range.location + match.range.length - start))
                }
            }
        }
        return out
    }
}
