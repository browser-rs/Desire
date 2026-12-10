import Foundation

/// DOCX 简单表结构编辑（v0.9.12 ⑦-1，Foundation-only）。
///
/// 只支持无嵌套、无垂直合并的表；行/列插入删除与水平合并/拆分。列宽同步
/// `w:tblGrid`；克隆行清空文字并剥离 bookmark/comment id。复杂表明确拒绝，
/// 不写半张表。
nonisolated enum DocxTableEditCore {
    enum Operation: Equatable, Sendable {
        case insertRow(after: Int)      // 0-based; -1 = prepend
        case deleteRow(Int)
        case insertColumn(after: Int)   // 0-based; -1 = prepend
        case deleteColumn(Int)
        case merge(row: Int, column: Int, span: Int)
        case split(row: Int, column: Int)
    }

    enum EditError: Error, Equatable, LocalizedError {
        case tableNotFound
        case rowNotFound
        case columnNotFound
        case unsupported(String)
        case lastRowOrColumn

        var errorDescription: String? {
            switch self {
            case .tableNotFound: return "Table not found."
            case .rowNotFound: return "Row not found."
            case .columnNotFound: return "Column not found."
            case .unsupported(let reason): return "This table is not supported for structural edits: \(reason)"
            case .lastRowOrColumn: return "A table must keep at least one row and one column."
            }
        }
    }

    static func apply(xml: String, tableIndex: Int,
                      operation: Operation) -> Result<String, EditError> {
        let ns = xml as NSString
        let ranges = topLevelRanges(in: ns, open: "<w:tbl", close: "</w:tbl>")
        guard ranges.indices.contains(tableIndex) else { return .failure(.tableNotFound) }
        let tableRange = ranges[tableIndex]
        var table = ns.substring(with: tableRange)
        let tableNS = table as NSString
        let rows = matches(pattern: #"<w:tr\b[^>]*>.*?</w:tr>"#, in: table)
        if matches(pattern: #"<w:tbl(?=[\s>])"#, in: table).count > 1 {
            return .failure(.unsupported("nested table"))
        }
        if table.contains("<w:vMerge") {
            return .failure(.unsupported("vertical merge"))
        }

        switch operation {
        case .insertRow(let after):
            guard !rows.isEmpty else { return .failure(.rowNotFound) }
            let anchor = min(max(after, -1), rows.count - 1)
            let sourceIndex = max(0, anchor)
            guard rows.indices.contains(sourceIndex) else { return .failure(.rowNotFound) }
            let rowBlock = tableNS.substring(with: rows[sourceIndex].range)
            let blank = emptyRow(from: rowBlock)
            let insertAt = anchor < 0 ? 0 : NSMaxRange(rows[anchor].range)
            table = (table as NSString).replacingCharacters(
                in: NSRange(location: insertAt, length: 0), with: blank)

        case .deleteRow(let index):
            guard rows.indices.contains(index) else { return .failure(.rowNotFound) }
            guard rows.count > 1 else { return .failure(.lastRowOrColumn) }
            table = (table as NSString).replacingCharacters(in: rows[index].range, with: "")

        case .insertColumn(let after):
            guard !rows.isEmpty else { return .failure(.rowNotFound) }
            let cellsInFirst = matches(pattern: #"<w:tc\b[^>]*>.*?</w:tc>"#,
                                       in: tableNS.substring(with: rows[0].range))
            guard !cellsInFirst.isEmpty else { return .failure(.columnNotFound) }
            if table.contains("<w:gridSpan") {
                return .failure(.unsupported("horizontal merge; split first"))
            }
            let anchor = min(max(after, -1), cellsInFirst.count - 1)
            guard cellsInFirst.indices.contains(anchor) || anchor == -1 else {
                return .failure(.columnNotFound)
            }
            var rebuilt = ""
            var cursor = 0
            for row in rows {
                let rowRange = row.range
                // 保留两行之间/表格前缀
                rebuilt += tableNS.substring(with: NSRange(location: cursor,
                                                           length: rowRange.location - cursor))
                let rowBlock = tableNS.substring(with: rowRange)
                let rowNS = rowBlock as NSString
                let cells = matches(pattern: #"<w:tc\b[^>]*>.*?</w:tc>"#, in: rowBlock)
                guard cells.indices.contains(anchor) else { return .failure(.columnNotFound) }
                let insert = anchor < 0
                    ? cells[0].range.location
                    : NSMaxRange(cells[anchor].range)
                rebuilt += rowNS.replacingCharacters(
                    in: NSRange(location: insert, length: 0),
                    with: "<w:tc><w:p/></w:tc>")
                cursor = NSMaxRange(rowRange)
            }
            rebuilt += tableNS.substring(from: cursor)
            table = rebuildGrid(in: rebuilt, insertAfter: anchor)

        case .deleteColumn(let index):
            guard !rows.isEmpty else { return .failure(.rowNotFound) }
            let cellsInFirst = matches(pattern: #"<w:tc\b[^>]*>.*?</w:tc>"#,
                                       in: tableNS.substring(with: rows[0].range))
            guard cellsInFirst.indices.contains(index) else { return .failure(.columnNotFound) }
            guard cellsInFirst.count > 1 else { return .failure(.lastRowOrColumn) }
            if table.contains("<w:gridSpan") {
                return .failure(.unsupported("horizontal merge; split first"))
            }
            var rebuilt = ""
            var cursor = 0
            for row in rows {
                let rowRange = row.range
                rebuilt += tableNS.substring(with: NSRange(location: cursor,
                                                           length: rowRange.location - cursor))
                let rowBlock = tableNS.substring(with: rowRange)
                let cells = matches(pattern: #"<w:tc\b[^>]*>.*?</w:tc>"#, in: rowBlock)
                guard cells.indices.contains(index) else { return .failure(.columnNotFound) }
                var rowCopy = rowBlock
                rowCopy = (rowCopy as NSString).replacingCharacters(in: cells[index].range, with: "")
                rebuilt += rowCopy
                cursor = NSMaxRange(rowRange)
            }
            rebuilt += tableNS.substring(from: cursor)
            table = rebuildGrid(in: rebuilt, insertAfter: nil, removeAt: index)

        case .merge(let row, let column, let span):
            guard rows.indices.contains(row) else { return .failure(.rowNotFound) }
            guard span >= 2 else { return .failure(.unsupported("span must be >= 2")) }
            let rowBlock = tableNS.substring(with: rows[row].range)
            let rowNS = rowBlock as NSString
            let cells = matches(pattern: #"<w:tc\b[^>]*>.*?</w:tc>"#, in: rowBlock)
            guard cells.indices.contains(column),
                  column + span <= cells.count else { return .failure(.columnNotFound) }
            if rowBlock.contains("<w:gridSpan") {
                return .failure(.unsupported("already merged"))
            }
            var merged = rowNS.substring(with: cells[column].range)
            for offset in 1..<span {
                let removed = rowNS.substring(with: cells[column + offset].range)
                let paragraphs = matches(pattern: #"<w:p\b[^>]*>.*?</w:p>"#, in: removed)
                for paragraph in paragraphs {
                    let text = (removed as NSString).substring(with: paragraph.range)
                    if let end = merged.range(of: "</w:tc>", options: .backwards) {
                        merged.insert(contentsOf: text, at: end.lowerBound)
                    }
                }
            }
            let spanXML = #"<w:gridSpan w:val="\#(span)"/>"#
            if let tcPr = merged.range(of: "</w:tcPr>", options: .backwards) {
                merged.insert(contentsOf: spanXML, at: tcPr.lowerBound)
            } else if let open = merged.range(of: "<w:tc>") {
                merged.insert(contentsOf: "<w:tcPr>" + spanXML + "</w:tcPr>",
                              at: open.upperBound)
            } else {
                return .failure(.unsupported("cell properties"))
            }
            var rowCopy = rowBlock
            for offset in (1..<span).reversed() {
                rowCopy = (rowCopy as NSString).replacingCharacters(in: cells[column + offset].range,
                                                                    with: "")
            }
            rowCopy = (rowCopy as NSString).replacingCharacters(in: cells[column].range,
                                                                with: merged)
            table = tableNS.replacingCharacters(in: rows[row].range, with: rowCopy)

        case .split(let row, let column):
            guard rows.indices.contains(row) else { return .failure(.rowNotFound) }
            let rowBlock = tableNS.substring(with: rows[row].range)
            let rowNS = rowBlock as NSString
            let cells = matches(pattern: #"<w:tc\b[^>]*>.*?</w:tc>"#, in: rowBlock)
            guard cells.indices.contains(column) else { return .failure(.columnNotFound) }
            var cell = rowNS.substring(with: cells[column].range)
            guard let spanRange = cell.range(of: #"<w:gridSpan[^>]*/>"#, options: .regularExpression),
                  let valueRange = cell.range(of: #"w:val="(\d+)""#, options: .regularExpression),
                  let span = Int(cell[valueRange].replacingOccurrences(of: "w:val=\"", with: "")
                    .replacingOccurrences(of: "\"", with: "")), span > 1 else {
                return .failure(.unsupported("cell is not horizontally merged"))
            }
            cell.removeSubrange(spanRange)
            let extra = String(repeating: "<w:tc><w:p/></w:tc>", count: span - 1)
            if let end = cell.range(of: "</w:tc>", options: .backwards) {
                cell.insert(contentsOf: extra, at: end.upperBound)
            }
            table = tableNS.replacingCharacters(in: rows[row].range,
                                                with: rowNS.replacingCharacters(
                                                    in: cells[column].range, with: cell))
        }

        let output = ns.replacingCharacters(in: tableRange, with: table)
        return .success(output)
    }

    // MARK: - XML helpers

    private static func emptyRow(from row: String) -> String {
        var out = row
        out = out.replacingOccurrences(of: #"<w:bookmarkStart\b[^>]*/>"#, with: "",
                                       options: .regularExpression)
        out = out.replacingOccurrences(of: #"<w:bookmarkEnd\b[^>]*/>"#, with: "",
                                       options: .regularExpression)
        out = out.replacingOccurrences(of: #"<w:commentRangeStart\b[^>]*/>"#, with: "",
                                       options: .regularExpression)
        out = out.replacingOccurrences(of: #"<w:commentRangeEnd\b[^>]*/>"#, with: "",
                                       options: .regularExpression)
        out = out.replacingOccurrences(of: #"<w:commentReference\b[^>]*/>"#, with: "",
                                       options: .regularExpression)
        out = out.replacingOccurrences(
            of: #"<w:p\b[^>]*>.*?</w:p>"#, with: "<w:p/>", options: .regularExpression)
        return out
    }

    private static func rebuildGrid(in table: String, insertAfter: Int?,
                                    removeAt: Int? = nil) -> String {
        guard let range = table.range(of: #"<w:tblGrid\b[^>]*>.*?</w:tblGrid>"#,
                                      options: .regularExpression) else { return table }
        let grid = String(table[range])
        let cols = grid.components(separatedBy: "<w:gridCol")
        // components[0] 是 "<w:tblGrid...>" 前缀，之后每段是一条 gridCol。
        var entries = Array(cols.dropFirst())
        if let removeAt, entries.indices.contains(removeAt) {
            entries.remove(at: removeAt)
        }
        if let insertAfter {
            let at = insertAfter < 0 ? 0 : min(insertAfter + 1, entries.count)
            entries.insert(" w:w=\"1000\"/>", at: at)
        }
        let rebuilt = cols[0] + entries.map { "<w:gridCol" + $0 }.joined()
        return table.replacingCharacters(in: range, with: rebuilt)
    }

    private static func matches(pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.dotMatchesLineSeparators]) else {
            return []
        }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    private static func countOccurrences(of needle: String, in text: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        return text.components(separatedBy: needle).count - 1
    }

    private static func topLevelRanges(in ns: NSString, open: String,
                                       close: String) -> [NSRange] {
        let pattern = "\(NSRegularExpression.escapedPattern(for: open))\\b|\(NSRegularExpression.escapedPattern(for: close))"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let matches = regex.matches(in: ns as String,
                                    range: NSRange(location: 0, length: ns.length))
        var depth = 0
        var start = 0
        var out: [NSRange] = []
        for match in matches {
            let token = ns.substring(with: match.range)
            if token.hasPrefix(open) {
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
