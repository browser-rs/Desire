import Foundation

/// XLSX 打印区域/页面设置解析与打印表格纯逻辑（v0.9.53 O-26，Foundation-only 进 harness）。
///
/// 解析 workbook `<definedNames>` 的 `_xlnm.Print_Area` / `_xlnm.Print_Titles` 与 sheet 的
/// `<pageMargins>` / `<pageSetup>` / `<printOptions>`；裁剪区域到已加载行/列；
/// 生成打印 HTML（thead 重复标题行、网格线、行列标题、水平居中、横向 @page）。
/// 只读解析；不写回 xlsx；不解析 oddHeader/oddFooter；标题列不横向重复（仅透传）。
nonisolated enum XLSXPrintSetupCore {
    static let maxAreas = 8
    static let maxRows = 20_000
    static let maxCols = 200
    static let maxColIndex = 16_384
    static let maxRowIndex = 1_048_576

    struct CellRange: Equatable, Sendable {
        enum Kind: String, Sendable { case cells, rows, cols }
        var kind: Kind
        var firstRow: Int
        var firstCol: Int
        var lastRow: Int
        var lastCol: Int

        var ref: String {
            switch kind {
            case .rows: return "\(firstRow):\(lastRow)"
            case .cols: return "\(columnName(firstCol)):\(columnName(lastCol))"
            case .cells:
                return "\(columnName(firstCol))\(firstRow):\(columnName(lastCol))\(lastRow)"
            }
        }
    }

    struct Margins: Equatable, Sendable {
        var left: Double = 0.7
        var right: Double = 0.7
        var top: Double = 0.75
        var bottom: Double = 0.75
        var header: Double = 0.3
        var footer: Double = 0.3
    }

    struct PrintOptions: Equatable, Sendable {
        var horizontalCentered: Bool = false
        var verticalCentered: Bool = false
        var gridLines: Bool = false
        var headings: Bool = false
        /// true 当 XML 显式给了 gridLines 属性（用于覆盖默认网格线行为）。
        var gridLinesExplicit: Bool = false
    }

    struct Setup: Equatable, Sendable {
        var printAreas: [CellRange] = []
        var titleRows: [ClosedRange<Int>] = []
        var titleColumns: [ClosedRange<Int>] = []
        var orientation: String? = nil
        var paperSize: Int? = nil
        var fitToWidth: Int? = nil
        var fitToHeight: Int? = nil
        var scale: Int? = nil
        var margins: Margins? = nil
        var printOptions: PrintOptions? = nil
        var warnings: [String] = []

        var effectiveOrientation: String { orientation ?? "portrait" }
    }

    struct RowSource: Equatable, Sendable {
        var values: [[String]]
        var physicalRowNumbers: [Int]
    }

    struct Section: Equatable, Sendable {
        var rangeRef: String?
        var headerRows: [[String]]
        var rows: [[String]]
        var rowNumbers: [Int]
    }

    struct PrintTable: Equatable, Sendable {
        var sections: [Section]
        var rowsIncluded: Int
        var columnsIncluded: Int
        var truncated: Bool
        var warnings: [String]
        var titleColumnsSummary: [String]
    }

    // MARK: - Column naming

    static func columnName(_ index: Int) -> String {
        var n = max(1, index)
        var letters = ""
        repeat {
            let r = (n - 1) % 26
            letters = String(UnicodeScalar(UInt8(65 + r))) + letters
            n = (n - 1) / 26
        } while n > 0
        return letters
    }

    static func columnIndex(_ raw: String) -> Int? {
        let upper = raw.uppercased()
        guard !upper.isEmpty, upper.count <= 3,
              upper.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        var result = 0
        for scalar in upper.unicodeScalars {
            guard scalar.value >= 65, scalar.value <= 90 else { return nil }
            result = result * 26 + Int(scalar.value - 64)
        }
        guard (1...maxColIndex).contains(result) else { return nil }
        return result
    }

    // MARK: - Cell reference parsing

    /// 解析 A1 引用（可选 `$`）；返回 (row, col)。
    static func parseCellRef(_ raw: String) -> (row: Int, col: Int)? {
        let cleaned = raw.replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let scalars = Array(cleaned)
        var i = 0
        while i < scalars.count, scalars[i].isLetter { i += 1 }
        guard i > 0, i < scalars.count else { return nil }
        let colPart = String(scalars[0..<i])
        let rowPart = String(scalars[i...])
        guard let col = columnIndex(colPart), let row = Int(rowPart),
              row >= 1, row <= maxRowIndex else { return nil }
        return (row, col)
    }

    /// 解析区域/单格（支持 `$A$1:$B$2`、`A1`、`1:3`、`$A:$B`）。
    static func parseRange(_ raw: String) -> CellRange? {
        let cleaned = raw.replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.contains(":") {
            let parts = cleaned.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            let a = parts[0].trimmingCharacters(in: .whitespaces)
            let b = parts[1].trimmingCharacters(in: .whitespaces)
            // rows: "1:3"
            if let r1 = Int(a), let r2 = Int(b) {
                guard r1 >= 1, r2 >= 1, r1 <= maxRowIndex, r2 <= maxRowIndex else { return nil }
                let lo = min(r1, r2), hi = max(r1, r2)
                return CellRange(kind: .rows, firstRow: lo, firstCol: 1,
                                 lastRow: hi, lastCol: maxCols)
            }
            // cols: "A:C"
            if let c1 = columnIndex(a), let c2 = columnIndex(b) {
                let lo = min(c1, c2), hi = max(c1, c2)
                return CellRange(kind: .cols, firstRow: 1, firstCol: lo,
                                 lastRow: maxRows, lastCol: hi)
            }
            guard let p1 = parseCellRef(a), let p2 = parseCellRef(b) else { return nil }
            let r1 = min(p1.row, p2.row), r2 = max(p1.row, p2.row)
            let c1 = min(p1.col, p2.col), c2 = max(p1.col, p2.col)
            return CellRange(kind: .cells, firstRow: r1, firstCol: c1, lastRow: r2, lastCol: c2)
        }
        guard let p = parseCellRef(cleaned) else { return nil }
        return CellRange(kind: .cells, firstRow: p.row, firstCol: p.col,
                         lastRow: p.row, lastCol: p.col)
    }

    // MARK: - XML helpers

    private static func firstAttribute(_ name: String, in attrs: String) -> String? {
        let pattern = "(?i)\\b" + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*"([^"]*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = attrs as NSString
        guard let m = regex.firstMatch(in: attrs, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func boolAttr(_ name: String, in attrs: String) -> Bool? {
        guard let raw = firstAttribute(name, in: attrs) else { return nil }
        let v = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if v == "1" || v == "true" { return true }
        if v == "0" || v == "false" { return false }
        return nil
    }

    private static func tags(_ name: String, in xml: String) -> [(attrs: String, body: String)] {
        let pattern = "<" + name + #"(?:\s+([^>]*?))?(?:/>|>(.*?)</"# + name + ">)"
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let ns = xml as NSString
        var out: [(String, String)] = []
        for m in regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let attrs = m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound
                ? ns.substring(with: m.range(at: 1)) : ""
            let body = m.numberOfRanges > 2 && m.range(at: 2).location != NSNotFound
                ? ns.substring(with: m.range(at: 2)) : ""
            out.append((attrs, body))
        }
        return out
    }

    static func xmlUnescape(_ raw: String) -> String {
        var out = raw
        for (key, value) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
                             ("&apos;", "'"), ("&amp;", "&")] {
            out = out.replacingOccurrences(of: key, with: value)
        }
        return out
    }

    // MARK: - Parsing

    private static func splitSheetRefs(_ raw: String) -> [(sheet: String, ref: String)] {
        // "Sheet1!$A$1:$B$2,'My Sheet'!$1:$2" — split on commas outside single quotes.
        var pieces: [String] = []
        var current = ""
        var inQuote = false
        var i = raw.startIndex
        while i < raw.endIndex {
            let ch = raw[i]
            if ch == "'" {
                // escaped '' inside quoted name
                let next = raw.index(after: i)
                if inQuote, next < raw.endIndex, raw[next] == "'" {
                    current.append("''")
                    i = raw.index(after: next)
                    continue
                }
                inQuote.toggle()
                current.append(ch)
            } else if ch == "," && !inQuote {
                pieces.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            i = raw.index(after: i)
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces.compactMap { piece in
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let bang = trimmed.lastIndex(of: "!") else { return nil }
            var sheet = String(trimmed[..<bang]).trimmingCharacters(in: .whitespaces)
            if sheet.hasPrefix("'"), sheet.hasSuffix("'"), sheet.count >= 2 {
                sheet = String(sheet.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
            }
            let ref = String(trimmed[trimmed.index(after: bang)...]).trimmingCharacters(in: .whitespaces)
            return (sheet, ref)
        }
    }

    struct DefinedNameResult: Equatable, Sendable {
        var printAreas: [CellRange] = []
        var titleRows: [ClosedRange<Int>] = []
        var titleColumns: [ClosedRange<Int>] = []
        var warnings: [String] = []
    }

    /// 解析 workbook definedNames 中与目标表（0-based `sheetZeroBased`）匹配的打印名称。
    static func parseDefinedNames(workbookXML: String, sheetZeroBased: Int,
                                  sheetName: String) -> DefinedNameResult {
        var result = DefinedNameResult()
        let nameTags = tags("definedName", in: workbookXML)
        guard !nameTags.isEmpty else { return result }
        let targetLower = sheetName.lowercased()
        for tag in nameTags {
            guard let name = firstAttribute("name", in: tag.attrs) else { continue }
            let local = firstAttribute("localSheetId", in: tag.attrs).flatMap { Int($0) }
            let body = xmlUnescape(tag.body).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            let pieces = splitSheetRefs(body)
            let matched = pieces.filter { piece in
                if let local {
                    // localSheetId should match; also allow name match when id present and equals
                    return local == sheetZeroBased
                }
                return piece.sheet.lowercased() == targetLower
            }
            if name.caseInsensitiveCompare("_xlnm.Print_Area") == .orderedSame {
                for piece in matched {
                    if let area = parseRange(piece.ref) {
                        if result.printAreas.count < maxAreas {
                            result.printAreas.append(area)
                        } else if !result.warnings.contains("print-area-truncated") {
                            result.warnings.append("print-area-truncated")
                        }
                    } else if !result.warnings.contains("invalid-print-area") {
                        result.warnings.append("invalid-print-area")
                    }
                }
            } else if name.caseInsensitiveCompare("_xlnm.Print_Titles") == .orderedSame {
                for piece in matched {
                    let cleaned = piece.ref.replacingOccurrences(of: "$", with: "")
                    let parts = cleaned.split(separator: ":", maxSplits: 1).map(String.init)
                    if parts.count == 2, let r1 = Int(parts[0]), let r2 = Int(parts[1]),
                       r1 >= 1, r2 >= 1, r1 <= maxRowIndex, r2 <= maxRowIndex {
                        result.titleRows.append(min(r1, r2)...max(r1, r2))
                    } else if parts.count == 2,
                              let c1 = columnIndex(parts[0]), let c2 = columnIndex(parts[1]) {
                        result.titleColumns.append(min(c1, c2)...max(c1, c2))
                    } else if !result.warnings.contains("invalid-print-titles") {
                        result.warnings.append("invalid-print-titles")
                    }
                }
            }
        }
        return result
    }

    struct SheetSetupResult: Equatable, Sendable {
        var orientation: String? = nil
        var paperSize: Int? = nil
        var fitToWidth: Int? = nil
        var fitToHeight: Int? = nil
        var scale: Int? = nil
        var margins: Margins? = nil
        var printOptions: PrintOptions? = nil
        var warnings: [String] = []
    }

    static func parseSheet(sheetXML: String) -> SheetSetupResult {
        var out = SheetSetupResult()
        if let tag = tags("pageMargins", in: sheetXML).first {
            var m = Margins()
            var any = false
            func read(_ name: String, _ fallback: Double, _ assign: (Double) -> Void) -> Bool {
                guard let raw = firstAttribute(name, in: tag.attrs),
                      let value = Double(raw), value.isFinite, value >= 0, value <= 10 else {
                    return false
                }
                assign(value)
                return true
            }
            // 逐个读取；任一非法忽略并 warning（其余仍生效）
            if firstAttribute("left", in: tag.attrs) != nil {
                if read("left", m.left, { m.left = $0 }) { any = true }
                else if !out.warnings.contains("invalid-page-margins") { out.warnings.append("invalid-page-margins") }
            }
            if firstAttribute("right", in: tag.attrs) != nil {
                if read("right", m.right, { m.right = $0 }) { any = true }
                else if !out.warnings.contains("invalid-page-margins") { out.warnings.append("invalid-page-margins") }
            }
            if firstAttribute("top", in: tag.attrs) != nil {
                if read("top", m.top, { m.top = $0 }) { any = true }
                else if !out.warnings.contains("invalid-page-margins") { out.warnings.append("invalid-page-margins") }
            }
            if firstAttribute("bottom", in: tag.attrs) != nil {
                if read("bottom", m.bottom, { m.bottom = $0 }) { any = true }
                else if !out.warnings.contains("invalid-page-margins") { out.warnings.append("invalid-page-margins") }
            }
            if firstAttribute("header", in: tag.attrs) != nil {
                if read("header", m.header, { m.header = $0 }) { any = true }
                else if !out.warnings.contains("invalid-page-margins") { out.warnings.append("invalid-page-margins") }
            }
            if firstAttribute("footer", in: tag.attrs) != nil {
                if read("footer", m.footer, { m.footer = $0 }) { any = true }
                else if !out.warnings.contains("invalid-page-margins") { out.warnings.append("invalid-page-margins") }
            }
            if any { out.margins = m }
        }
        if let tag = tags("pageSetup", in: sheetXML).first {
            if let raw = firstAttribute("orientation", in: tag.attrs)?.lowercased() {
                if raw == "portrait" || raw == "landscape" {
                    out.orientation = raw
                } else if !out.warnings.contains("invalid-page-setup") {
                    out.warnings.append("invalid-page-setup")
                }
            }
            if let raw = firstAttribute("paperSize", in: tag.attrs) {
                if let v = Int(raw), v >= 1, v <= 200 { out.paperSize = v }
                else if !out.warnings.contains("invalid-page-setup") { out.warnings.append("invalid-page-setup") }
            }
            if let raw = firstAttribute("fitToWidth", in: tag.attrs) {
                if let v = Int(raw), v >= 0, v <= 1000 { out.fitToWidth = v }
            }
            if let raw = firstAttribute("fitToHeight", in: tag.attrs) {
                if let v = Int(raw), v >= 0, v <= 1000 { out.fitToHeight = v }
            }
            if let raw = firstAttribute("scale", in: tag.attrs) {
                if let v = Int(raw), v >= 10, v <= 400 { out.scale = v }
                else if !out.warnings.contains("invalid-page-setup") { out.warnings.append("invalid-page-setup") }
            }
        }
        if let tag = tags("printOptions", in: sheetXML).first {
            var opts = PrintOptions()
            if let v = boolAttr("horizontalCentered", in: tag.attrs) { opts.horizontalCentered = v }
            if let v = boolAttr("verticalCentered", in: tag.attrs) { opts.verticalCentered = v }
            if let v = boolAttr("gridLines", in: tag.attrs) { opts.gridLines = v; opts.gridLinesExplicit = true }
            if let v = boolAttr("headings", in: tag.attrs) { opts.headings = v }
            out.printOptions = opts
        }
        return out
    }

    static func parse(workbookXML: String?, sheetXML: String, sheetZeroBased: Int,
                      sheetName: String) -> Setup {
        var setup = Setup()
        let sheet = parseSheet(sheetXML: sheetXML)
        setup.orientation = sheet.orientation
        setup.paperSize = sheet.paperSize
        setup.fitToWidth = sheet.fitToWidth
        setup.fitToHeight = sheet.fitToHeight
        setup.scale = sheet.scale
        setup.margins = sheet.margins
        setup.printOptions = sheet.printOptions
        setup.warnings.append(contentsOf: sheet.warnings)
        if let workbookXML {
            let names = parseDefinedNames(workbookXML: workbookXML,
                                          sheetZeroBased: sheetZeroBased, sheetName: sheetName)
            setup.printAreas = names.printAreas
            setup.titleRows = names.titleRows
            setup.titleColumns = names.titleColumns
            for warning in names.warnings where !setup.warnings.contains(warning) {
                setup.warnings.append(warning)
            }
        }
        return setup
    }

    // MARK: - Table construction

    private static func physicalRow(_ index: Int, in source: RowSource) -> Int {
        source.physicalRowNumbers.indices.contains(index) ? source.physicalRowNumbers[index] : index + 1
    }

    private static func trimmedRow(_ row: [String], firstCol: Int, lastCol: Int) -> [String] {
        var out: [String] = []
        out.reserveCapacity(lastCol - firstCol + 1)
        for col in firstCol...lastCol {
            let idx = col - 1
            out.append(idx >= 0 && idx < row.count ? row[idx] : "")
        }
        return out
    }

    /// 构造打印表格：按 printAreas 分 section；titleRows 作为 headerRows 并跨页重复；
    /// 无区域 = 全部已加载数据；越界裁剪并标 truncated。
    static func makeTable(source: RowSource, setup: Setup,
                          firstRowIsHeader: Bool) -> PrintTable {
        let values = source.values
        var warnings = setup.warnings
        let titleRowSet = Set(setup.titleRows.flatMap { Array($0) })
        let maxPhysical = {
            var best = 0
            for (idx, _) in values.enumerated() {
                best = max(best, physicalRow(idx, in: source))
            }
            return best
        }()
        let loadedMaxCol = values.map(\.count).max() ?? 0

        func headerFor(titleRanges: Bool) -> [[String]] {
            if titleRanges && !titleRowSet.isEmpty {
                var headers: [[String]] = []
                for range in setup.titleRows {
                    for idx in values.indices where range.contains(physicalRow(idx, in: source)) {
                        headers.append(values[idx])
                    }
                }
                if !headers.isEmpty { return headers }
            }
            if firstRowIsHeader, let first = values.first {
                return [first]
            }
            return []
        }

        func buildSection(range: CellRange?) -> Section {
            var headerRows: [[String]] = []
            var bodyRows: [[String]] = []
            var rowNumbers: [Int] = []
            var colLo = 1
            var colHi = loadedMaxCol
            var rowLo = 1
            var rowHi = maxPhysical
            if let range {
                colLo = max(1, range.kind == .rows ? 1 : range.firstCol)
                colHi = range.kind == .rows ? max(loadedMaxCol, 1) : min(range.lastCol, loadedMaxCol)
                rowLo = range.kind == .cols ? 1 : range.firstRow
                rowHi = range.kind == .cols ? maxPhysical : min(range.lastRow, maxPhysical)
                if colHi < colLo || rowHi < rowLo {
                    warnings.append("print-area-empty")
                    return Section(rangeRef: range.ref, headerRows: [], rows: [], rowNumbers: [])
                }
                if (range.kind != .rows && range.lastCol > loadedMaxCol)
                    || (range.kind != .cols && range.lastRow > maxPhysical) {
                    warnings.append("print-area-truncated-to-loaded")
                }
            }
            colHi = min(colHi, maxCols)
            if let range, range.kind != .rows, range.lastCol > maxCols {
                warnings.append("print-area-columns-clamped")
            }
            var headerPhysical = Set<Int>()
            if let range, !titleRowSet.isEmpty, range.kind != .cols {
                // include title rows within the range (or above it if outside range? only inside)
                for idx in values.indices {
                    let pr = physicalRow(idx, in: source)
                    guard titleRowSet.contains(pr) else { continue }
                    if pr >= rowLo && pr <= rowHi {
                        headerRows.append(trimmedRow(values[idx], firstCol: colLo, lastCol: colHi))
                        headerPhysical.insert(pr)
                    }
                }
            } else if range == nil {
                let headers = headerFor(titleRanges: true)
                for raw in headers {
                    headerRows.append(trimmedRow(raw, firstCol: colLo, lastCol: colHi))
                }
                if !titleRowSet.isEmpty {
                    for idx in values.indices where titleRowSet.contains(physicalRow(idx, in: source)) {
                        headerPhysical.insert(physicalRow(idx, in: source))
                    }
                } else if firstRowIsHeader, let first = values.first {
                    if let idx = values.firstIndex(of: first) {
                        headerPhysical.insert(physicalRow(idx, in: source))
                    }
                }
            }
            var count = 0
            for idx in values.indices {
                let pr = physicalRow(idx, in: source)
                guard pr >= rowLo, pr <= rowHi else { continue }
                if headerPhysical.contains(pr) { continue }
                bodyRows.append(trimmedRow(values[idx], firstCol: colLo, lastCol: colHi))
                rowNumbers.append(pr)
                count += 1
                if count >= maxRows { break }
            }
            return Section(rangeRef: range?.ref, headerRows: headerRows,
                           rows: bodyRows, rowNumbers: rowNumbers)
        }

        var sections: [Section] = []
        if setup.printAreas.isEmpty {
            let section = buildSection(range: nil)
            sections.append(section)
        } else {
            for area in setup.printAreas {
                let section = buildSection(range: area)
                if !section.rows.isEmpty || !section.headerRows.isEmpty || section.rangeRef == nil {
                    sections.append(section)
                }
            }
        }
        let rowsIncluded = sections.reduce(0) { $0 + $1.rows.count }
        let columnsIncluded = sections.map { section -> Int in
            max(section.headerRows.map(\.count).max() ?? 0, section.rows.map(\.count).max() ?? 0)
        }.max() ?? 0
        let truncated = warnings.contains("print-area-truncated-to-loaded")
            || warnings.contains("print-area-empty")
        var seen = Set<String>()
        let dedupWarnings = warnings.filter { seen.insert($0).inserted }
        let titleCols = setup.titleColumns.map { "\(columnName($0.lowerBound)):\(columnName($0.upperBound))" }
        return PrintTable(sections: sections, rowsIncluded: rowsIncluded,
                          columnsIncluded: columnsIncluded, truncated: truncated,
                          warnings: dedupWarnings, titleColumnsSummary: titleCols)
    }

    // MARK: - HTML

    private static func escape(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// 生成打印 HTML。缺省（printOptions 缺失或未显式给 gridLines）网格线 = true（保持旧观感）。
    static func printHTML(table: PrintTable, setup: Setup,
                          pageTitle: String, defaultGridLines: Bool = true) -> String {
        let opts = setup.printOptions
        let grid = opts?.gridLinesExplicit == true ? (opts?.gridLines ?? defaultGridLines) : defaultGridLines
        let headings = opts?.headings ?? false
        let centered = opts?.horizontalCentered ?? false
        let landscape = setup.effectiveOrientation == "landscape"
        var css = """
        body { font-family: -apple-system, sans-serif; font-size: 11px; }
        table { border-collapse: collapse; width: \(centered ? "auto" : "100%"); \(centered ? "margin-left:auto; margin-right:auto;" : "") }
        th, td { padding: 4px 6px; text-align: left; \(grid ? "border: 1px solid #bbb;" : "") }
        th { background: #eee; }
        tr { page-break-inside: avoid; }
        .note { font-size: 9px; color: #777; margin-top: 6px; }
        .page-break { page-break-after: always; }
        """
        if landscape {
            css += "\n@page { size: landscape; }"
        }
        var body = ""
        for (index, section) in table.sections.enumerated() {
            body += "<table>"
            var colCount = section.headerRows.first?.count ?? section.rows.first?.count ?? 0
            if headings {
                let headerCols = max(colCount, section.headerRows.map(\.count).max() ?? 0)
                var headRow = "<tr>"
                if !section.rows.isEmpty || !section.headerRows.isEmpty {
                    headRow += "<th></th>"
                }
                for col in 1...max(1, headerCols) {
                    headRow += "<th>\(columnName(col))</th>"
                }
                headRow += "</tr>"
                body += "<thead>\(headRow)"
                for row in section.headerRows {
                    var tr = "<tr>"
                    if headings { tr += "<td></td>" }
                    for cell in row { tr += "<th>\(escape(cell))</th>" }
                    tr += "</tr>"
                    body += tr
                }
                body += "</thead>"
                colCount = headerCols
            } else if !section.headerRows.isEmpty {
                body += "<thead>"
                for row in section.headerRows {
                    body += "<tr>" + row.map { "<th>\(escape($0))</th>" }.joined() + "</tr>"
                }
                body += "</thead>"
            }
            body += "<tbody>"
            for (rowIndex, row) in section.rows.enumerated() {
                var tr = "<tr>"
                if headings {
                    let num = section.rowNumbers.indices.contains(rowIndex)
                        ? section.rowNumbers[rowIndex] : rowIndex + 1
                    tr += "<th>\(num)</th>"
                }
                for cell in row { tr += "<td>\(escape(cell))</td>" }
                tr += "</tr>"
                body += tr
            }
            body += "</tbody></table>"
            if !table.warnings.isEmpty || table.truncated {
                let note = table.warnings.joined(separator: " · ")
                body += "<p class=\"note\">\(escape(note))</p>"
            }
            if index < table.sections.count - 1 {
                body += "<div class=\"page-break\"></div>"
            }
        }
        return """
        <!doctype html><html><head><meta charset="utf-8"><title>\(escape(pageTitle))</title><style>
        \(css)
        </style></head><body>\(body)</body></html>
        """
    }
}
