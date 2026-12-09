import Foundation

/// PPTX 表格单元格文字（v0.9.9 件 ⑦-1，Foundation-only）。
///
/// 只解析标准 `p:graphicFrame/a:graphic/a:graphicData/a:tbl`：
/// - 表格按部件内文档顺序编号（1-based）；单元格记录 row/col（1-based）。
/// - `gridSpan`/`rowSpan`/`hMerge`/`vMerge` 的合并格只读；图表/SmartArt 不是
///   `a:tbl`，天然不进来；嵌套表格跳过。
/// - 替换只改 `a:txBody/a:p` 内的 `<a:t>`：首段保留首个 run 的 `a:rPr`，
///   其余 run/段落清空文字；`a:tcPr`/边框/填充/行列结构原样保留。
nonisolated enum PptxTableCore {
    struct Cell: Equatable, Sendable {
        var row: Int
        var col: Int
        var text: String
        var paragraphs: [String]
        var merged: Bool
        var editable: Bool
        /// 不可编辑原因（merged / no text body / nested table）。
        var reason: String?
        /// 原 `<a:tc>…</a:tc>` 子串与在部件 XML 里的偏移/长度。
        var xml: String
        var location: Int
        var length: Int
    }

    struct Table: Equatable, Sendable {
        /// 部件内 1-based 表格序号。
        var index: Int
        var rows: Int
        var cols: Int
        var cells: [Cell]
    }

    static func tables(inPartXML xml: String) -> [Table] {
        let ns = xml as NSString
        var out: [Table] = []
        for (offset, range) in topLevelTableRanges(in: ns).enumerated() {
            let tableXML = ns.substring(with: range)
            let tableNS = tableXML as NSString
            let trs = directRanges("a:tr", in: tableNS)
            var cells: [Cell] = []
            var maxCol = 0
            for (rowIndex, tr) in trs.enumerated() {
                let trXML = tableNS.substring(with: tr)
                let trNS = trXML as NSString
                let tcs = directRanges("a:tc", in: trNS)
                var col = 1
                for tc in tcs {
                    let tcXML = trNS.substring(with: tc)
                    let opening = matches(#"<a:tc\b[^>]*>"#, in: tcXML as NSString).first
                        .map { (tcXML as NSString).substring(with: $0.range) } ?? ""
                    let gridSpan = max(1, intAttribute("gridSpan", in: opening) ?? 1)
                    let rowSpan = max(1, intAttribute("rowSpan", in: opening) ?? 1)
                    let hMerge = boolAttribute("hMerge", in: opening)
                        || tcXML.contains("<a:hMerge")
                    let vMerge = boolAttribute("vMerge", in: opening)
                        || tcXML.contains("<a:vMerge")
                    let nested = hasNestedTable(tcXML)
                    let txBody = matches(#"<a:txBody\b[^>]*>[\s\S]*?</a:txBody>"#,
                                         in: tcXML as NSString).first
                    let paragraphs = txBody.map {
                        paragraphTexts(in: (tcXML as NSString).substring(with: $0.range))
                    } ?? []
                    let merged = gridSpan > 1 || rowSpan > 1 || hMerge || vMerge
                    let reason: String?
                    if merged {
                        reason = "merged"
                    } else if nested {
                        reason = "nested table"
                    } else if txBody == nil {
                        reason = "no text body"
                    } else {
                        reason = nil
                    }
                    cells.append(Cell(
                        row: rowIndex + 1, col: col,
                        text: paragraphs.joined(separator: "\n"),
                        paragraphs: paragraphs,
                        merged: merged,
                        editable: reason == nil,
                        reason: reason,
                        xml: tcXML,
                        location: range.location + tr.location + tc.location,
                        length: tc.length))
                    maxCol = max(maxCol, col + gridSpan - 1)
                    col += gridSpan
                }
            }
            let gridCols = matches(#"<a:gridCol\b"#, in: tableNS).count
            out.append(Table(index: offset + 1,
                             rows: trs.count,
                             cols: max(gridCols, maxCol),
                             cells: cells))
        }
        return out
    }

    /// 定位 cell（row/col 1-based）；合并/无 txBody/不存在返回 nil。
    static func editableCell(in table: Table, row: Int, col: Int) -> Cell? {
        table.cells.first { $0.row == row && $0.col == col && $0.editable }
    }

    static func cell(in table: Table, row: Int, col: Int) -> Cell? {
        table.cells.first { $0.row == row && $0.col == col }
    }

    /// 只改单元格文字：首段用新值（保留首个 run 的 rPr），其余段落清空文字；
    /// 多行值按段落分配，超出段落数的行并入最后一段（不新增段落/行列）。
    static func replacing(cellXML: String, with text: String) -> String {
        let ns = cellXML as NSString
        let paragraphs = matches(#"<a:p\b[^>]*>[\s\S]*?</a:p>"#, in: ns)
        guard !paragraphs.isEmpty else {
            guard let close = matches("</a:txBody>", in: ns).first?.range.location else {
                return cellXML
            }
            let insert = "<a:p><a:r><a:t>\(PptxTextCore.escape(text))</a:t></a:r></a:p>"
            let result = NSMutableString(string: cellXML)
            result.insert(insert, at: close)
            return result as String
        }
        var lines = text.components(separatedBy: "\n")
        if lines.count > paragraphs.count, paragraphs.count > 1 {
            let head = lines.prefix(paragraphs.count - 1)
            let tail = lines.dropFirst(paragraphs.count - 1).joined(separator: "\n")
            lines = Array(head) + [tail]
        }
        if paragraphs.count == 1, let paragraph = paragraphs.first {
            let updated = PptxTextCore.replacing(
                paragraphXML: ns.substring(with: paragraph.range), with: text)
            let result = NSMutableString(string: cellXML)
            result.replaceCharacters(in: paragraph.range, with: updated)
            return result as String
        }
        let result = NSMutableString(string: cellXML)
        for (offset, paragraph) in paragraphs.enumerated().reversed() {
            let paragraphXML = ns.substring(with: paragraph.range)
            let value = offset < lines.count ? lines[offset] : ""
            let updated = PptxTextCore.replacing(paragraphXML: paragraphXML, with: value)
            result.replaceCharacters(in: paragraph.range, with: updated)
        }
        return result as String
    }

    static func escape(_ raw: String) -> String {
        PptxTextCore.escape(raw)
    }

    // MARK: - 内部

    private static func paragraphTexts(in xml: String) -> [String] {
        let ns = xml as NSString
        return matches(#"<a:p\b[^>]*>[\s\S]*?</a:p>"#, in: ns).map { paragraph in
            let paragraphXML = ns.substring(with: paragraph.range)
            return matches(#"<a:t\b[^>]*>([\s\S]*?)</a:t>"#, in: paragraphXML as NSString)
                .compactMap { match -> String? in
                    guard match.numberOfRanges > 1 else { return nil }
                    return PptxTextCore.unescape(
                        (paragraphXML as NSString).substring(with: match.range(at: 1)))
                }
                .joined()
        }
    }

    /// 顶层 `<a:tbl>` 范围；嵌套表会出现在 cell 里，单独标记只读。
    private static func topLevelTableRanges(in ns: NSString) -> [NSRange] {
        directRanges("a:tbl", in: ns)
    }

    /// 同名标签的**顶层**范围（嵌套同名标签只算外层）。`a:tr`/`a:tc` 用它，
    /// 避免 cell 里的嵌套表格把行/列结构算乱。
    private static func directRanges(_ tag: String, in ns: NSString) -> [NSRange] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<(/?)\#(tag)\b[^>]*>"#) else { return [] }
        var depth = 0
        var start = 0
        var out: [NSRange] = []
        for match in regex.matches(in: ns as String,
                                   range: NSRange(location: 0, length: ns.length)) {
            let raw = ns.substring(with: match.range)
            if raw.hasPrefix("</") {
                guard depth > 0 else { continue }
                depth -= 1
                if depth == 0 {
                    out.append(NSRange(location: start,
                                       length: NSMaxRange(match.range) - start))
                }
            } else if !raw.hasSuffix("/>") {
                if depth == 0 { start = match.range.location }
                depth += 1
            }
        }
        return out
    }

    private static func hasNestedTable(_ xml: String) -> Bool {
        let ns = xml as NSString
        return matches(#"<a:tbl\b"#, in: ns).isEmpty == false
    }

    private static func intAttribute(_ name: String, in tag: String) -> Int? {
        guard let raw = attribute(name, in: tag) else { return nil }
        return Int(raw)
    }

    private static func boolAttribute(_ name: String, in tag: String) -> Bool {
        guard let raw = attribute(name, in: tag)?.lowercased() else { return false }
        return raw == "1" || raw == "true"
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let ns = tag as NSString
        guard let regex = try? NSRegularExpression(
            pattern: #"\b\#(name)="([^"]*)""#),
            let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)),
            match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    private static func matches(_ pattern: String, in ns: NSString) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: ns as String,
                             range: NSRange(location: 0, length: ns.length))
    }
}
