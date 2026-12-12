import Foundation

/// xlsx 工作表结构（v0.9.19 ⑦-1，纯逻辑进 harness）：
/// 合并单元格 / 列宽与隐藏 / 冻结窗格 / 行高 / 超链接（含 rels）。
///
/// 只认这一个子集，别扩展成通用 OOXML 编辑器：写回时按 Excel 的元素顺序
/// **重建** `<cols>` / `<mergeCells>` / `<hyperlinks>` 三个块，`<pane>` 只动
/// `<sheetView>`，其余 XML（sheetData、样式、条件格式…）原样保留。
nonisolated enum SpreadsheetStructureCore {
    // MARK: - 模型

    struct Merge: Equatable, Sendable {
        var firstRow: Int
        var firstCol: Int
        var lastRow: Int
        var lastCol: Int

        var ref: String {
            "\(SpreadsheetXLSXWriter.cellRef(row: firstRow, col: firstCol)):"
                + "\(SpreadsheetXLSXWriter.cellRef(row: lastRow, col: lastCol))"
        }

        func contains(row: Int, col: Int) -> Bool {
            (firstRow...lastRow).contains(row) && (firstCol...lastCol).contains(col)
        }

        func overlaps(_ other: Merge) -> Bool {
            firstRow <= other.lastRow && other.firstRow <= lastRow
                && firstCol <= other.lastCol && other.firstCol <= lastCol
        }
    }

    struct Column: Equatable, Sendable {
        var index: Int
        var width: Double?
        var hidden: Bool = false
    }

    struct Hyperlink: Equatable, Sendable {
        var ref: String
        var target: String
        var tooltip: String?
        /// 内部链接（`location`）没有 rels 条目。
        var internalLink: Bool = false
        var relationshipID: String?
    }

    struct Structure: Equatable, Sendable {
        var merges: [Merge] = []
        var columns: [Column] = []
        var frozenRows: Int = 0
        var frozenColumns: Int = 0
        var rowHeights: [Int: Double] = [:]
        var hyperlinks: [Hyperlink] = []

        var isEmpty: Bool {
            merges.isEmpty && columns.isEmpty && frozenRows == 0 && frozenColumns == 0
                && rowHeights.isEmpty && hyperlinks.isEmpty
        }
    }

    enum Edit: Equatable, Sendable {
        case setMerge(firstRow: Int, firstCol: Int, lastRow: Int, lastCol: Int)
        /// 按合并区里任意一格解除。
        case unmerge(row: Int, col: Int)
        /// width = nil 清除列宽覆盖。
        case setColumnWidth(index: Int, width: Double?)
        /// height = nil 清除行高覆盖。
        case setRowHeight(row: Int, height: Double?)
        case setFreeze(rows: Int, columns: Int)
        case addHyperlink(ref: String, target: String, tooltip: String?)
        case removeHyperlink(ref: String)
    }

    struct StructureEditError: Error, Equatable {
        var message: String
        init(_ message: String) { self.message = message }
    }

    struct ApplyResult: Equatable, Sendable {
        var sheetXML: String
        /// nil = 原文件没有 rels 且本次也没新建。
        var relsXML: String?
        var structure: Structure
    }

    // MARK: - 解析

    static func parse(sheetXML: String, relsXML: String?) -> Structure {
        var structure = Structure()
        let targets = relTargets(relsXML)

        for attrs in attributesBlocks(pattern: #"<mergeCell\b([^>]*)/?>"#, in: sheetXML) {
            guard let ref = attribute("ref", attrs),
                  let range = parseRange(ref) else { continue }
            structure.merges.append(range)
        }
        for attrs in attributesBlocks(pattern: #"<col\b([^>]*)/?>"#, in: sheetXML) {
            guard let minValue = Int(attribute("min", attrs) ?? ""),
                  let maxValue = Int(attribute("max", attrs) ?? "") else { continue }
            let width = attribute("width", attrs).flatMap(Double.init)
            let hidden = attribute("hidden", attrs).map { $0 == "1" || $0 == "true" } ?? false
            guard width != nil || hidden else { continue }
            let upper = min(maxValue, minValue + 512, 16_384)
            guard minValue <= upper else { continue }
            for index in minValue...upper {
                structure.columns.append(Column(index: index, width: width, hidden: hidden))
            }
        }
        if let attrs = attributesBlocks(pattern: #"<pane\b([^>]*)/?>"#, in: sheetXML).first {
            structure.frozenColumns = max(0, Int(attribute("xSplit", attrs) ?? "") ?? 0)
            structure.frozenRows = max(0, Int(attribute("ySplit", attrs) ?? "") ?? 0)
        }
        for attrs in attributesBlocks(pattern: #"<row\b([^>]*?)/?>"#, in: sheetXML) {
            guard let row = Int(attribute("r", attrs) ?? ""),
                  let height = attribute("ht", attrs).flatMap(Double.init) else { continue }
            structure.rowHeights[row] = height
        }
        for attrs in attributesBlocks(pattern: #"<hyperlink\b([^>]*)/?>"#, in: sheetXML) {
            guard let ref = attribute("ref", attrs) else { continue }
            let tooltip = attribute("tooltip", attrs)
            if let relID = attribute("r:id", attrs) ?? attribute("id", attrs) {
                guard let target = targets[relID] else { continue }
                structure.hyperlinks.append(Hyperlink(ref: ref, target: target,
                                                     tooltip: tooltip,
                                                     relationshipID: relID))
            } else if let location = attribute("location", attrs) {
                structure.hyperlinks.append(Hyperlink(ref: ref, target: location,
                                                     tooltip: tooltip,
                                                     internalLink: true))
            }
        }
        structure.columns.sort { $0.index < $1.index }
        structure.hyperlinks.sort { $0.ref < $1.ref }
        return structure
    }

    /// rId → Target（只取超链接关系里的）。
    static func relTargets(_ relsXML: String?) -> [String: String] {
        guard let relsXML else { return [:] }
        var out: [String: String] = [:]
        for attrs in attributesBlocks(pattern: #"<Relationship\b([^>]*)/?>"#, in: relsXML) {
            guard let id = attribute("Id", attrs),
                  let target = attribute("Target", attrs),
                  let type = attribute("Type", attrs),
                  type.hasSuffix("/hyperlink") else { continue }
            out[id] = target
        }
        return out
    }

    // MARK: - 应用

    static func apply(_ edits: [Edit], sheetXML: String,
                      relsXML: String?) -> Result<ApplyResult, StructureEditError> {
        var structure = parse(sheetXML: sheetXML, relsXML: relsXML)
        var rels = relsXML
        for edit in edits {
            switch edit {
            case let .setMerge(firstRow, firstCol, lastRow, lastCol):
                guard firstRow >= 1, firstCol >= 1, lastRow >= firstRow, lastCol >= firstCol,
                      firstRow <= 1_048_576, lastRow <= 1_048_576,
                      firstCol <= 16_384, lastCol <= 16_384 else {
                    return .failure(StructureEditError("merge range is out of bounds"))
                }
                let merge = Merge(firstRow: firstRow, firstCol: firstCol,
                                  lastRow: lastRow, lastCol: lastCol)
                if structure.merges.contains(merge) { continue }
                if let clash = structure.merges.first(where: { $0.overlaps(merge) }) {
                    return .failure(StructureEditError("merge range overlaps \(clash.ref)"))
                }
                structure.merges.append(merge)
            case let .unmerge(row, col):
                guard let index = structure.merges.firstIndex(where: {
                    $0.contains(row: row, col: col)
                }) else { return .failure(StructureEditError("no merged cell at that position")) }
                structure.merges.remove(at: index)
            case let .setColumnWidth(index, width):
                guard index >= 1, index <= 16_384 else {
                    return .failure(StructureEditError("column index must be 1…16384"))
                }
                if let width {
                    guard width >= 0, width <= 255 else {
                        return .failure(StructureEditError("column width must be 0…255"))
                    }
                    if let existing = structure.columns.firstIndex(where: { $0.index == index }) {
                        structure.columns[existing].width = width
                    } else {
                        structure.columns.append(Column(index: index, width: width))
                        structure.columns.sort { $0.index < $1.index }
                    }
                } else if let existing = structure.columns.firstIndex(where: {
                    $0.index == index
                }) {
                    if structure.columns[existing].hidden {
                        structure.columns[existing].width = nil
                    } else {
                        structure.columns.remove(at: existing)
                    }
                }
            case let .setRowHeight(row, height):
                guard row >= 1, row <= 1_048_576 else {
                    return .failure(StructureEditError("row must be 1…1048576"))
                }
                if let height {
                    guard height >= 0, height <= 409 else {
                        return .failure(StructureEditError("row height must be 0…409"))
                    }
                    structure.rowHeights[row] = height
                } else {
                    structure.rowHeights.removeValue(forKey: row)
                }
            case let .setFreeze(rows, columns):
                guard rows >= 0, columns >= 0, rows <= 1_048_575, columns <= 16_383 else {
                    return .failure(StructureEditError("freeze rows/columns are out of bounds"))
                }
                structure.frozenRows = rows
                structure.frozenColumns = columns
            case let .addHyperlink(ref, target, tooltip):
                guard validate(ref: ref) else { return .failure(StructureEditError("invalid cell reference '\(ref)'")) }
                guard !target.isEmpty else { return .failure(StructureEditError("hyperlink target is empty")) }
                if let existing = structure.hyperlinks.firstIndex(where: { $0.ref == ref }) {
                    if let relID = structure.hyperlinks[existing].relationshipID {
                        rels = removeRelationship(id: relID, in: rels,
                                                  keepingFor: structure.hyperlinks.filter {
                                                      $0.ref != ref
                                                  })
                    }
                    structure.hyperlinks.remove(at: existing)
                }
                if let same = structure.hyperlinks.first(where: {
                    !$0.internalLink && $0.target == target
                }) {
                    structure.hyperlinks.append(Hyperlink(ref: ref, target: target,
                                                         tooltip: tooltip,
                                                         relationshipID: same.relationshipID))
                } else {
                    let relID = nextRelationshipID(in: rels)
                    rels = appendRelationship(id: relID, target: target, to: rels)
                    structure.hyperlinks.append(Hyperlink(ref: ref, target: target,
                                                         tooltip: tooltip,
                                                         relationshipID: relID))
                }
                structure.hyperlinks.sort { $0.ref < $1.ref }
            case let .removeHyperlink(ref):
                guard let index = structure.hyperlinks.firstIndex(where: { $0.ref == ref }) else {
                    continue
                }
                let link = structure.hyperlinks.remove(at: index)
                if let relID = link.relationshipID {
                    rels = removeRelationship(id: relID, in: rels,
                                              keepingFor: structure.hyperlinks)
                }
            }
        }
        let xml = serialize(sheetXML: sheetXML, structure: structure)
        return .success(ApplyResult(sheetXML: xml, relsXML: rels, structure: structure))
    }

    // MARK: - 序列化

    static func serialize(sheetXML: String, structure: Structure) -> String {
        var xml = sheetXML
        xml = replaceBlock(pattern: #"<cols\b[^>]*?(?:/>|>.*?</cols>)"#,
                           in: xml, with: colsBlock(structure.columns),
                           before: #"<sheetData\b"#)
        let tail = mergeBlock(structure.merges) + hyperlinkBlock(structure.hyperlinks)
        xml = removeBlock(pattern: #"<mergeCells\b[^>]*?(?:/>|>.*?</mergeCells>)"#, in: xml)
        xml = removeBlock(pattern: #"<hyperlinks\b[^>]*?(?:/>|>.*?</hyperlinks>)"#, in: xml)
        if !tail.isEmpty {
            if let range = xml.range(of: "</sheetData>") {
                xml.replaceSubrange(range.lowerBound..<range.lowerBound, with: tail)
            } else if let empty = xml.range(of: "<sheetData/>") {
                xml.replaceSubrange(empty, with: "<sheetData>\(tail)</sheetData>")
            }
        }
        xml = applyPane(structure, to: xml)
        xml = applyRowHeights(structure.rowHeights, to: xml)
        return xml
    }

    private static func colsBlock(_ columns: [Column]) -> String {
        guard !columns.isEmpty else { return "" }
        var ranges: [(min: Int, max: Int, width: Double?, hidden: Bool)] = []
        for column in columns.sorted(by: { $0.index < $1.index }) {
            if let last = ranges.last, last.max + 1 == column.index,
               last.width == column.width, last.hidden == column.hidden {
                ranges[ranges.count - 1].max = column.index
            } else {
                ranges.append((column.index, column.index, column.width, column.hidden))
            }
        }
        let entries = ranges.map { range -> String in
            var attrs = " min=\"\(range.min)\" max=\"\(range.max)\""
            if let width = range.width {
                attrs += " width=\"\(format(width))\" customWidth=\"1\""
            }
            if range.hidden { attrs += " hidden=\"1\"" }
            return "<col\(attrs)/>"
        }.joined()
        return "<cols>\(entries)</cols>"
    }

    private static func mergeBlock(_ merges: [Merge]) -> String {
        guard !merges.isEmpty else { return "" }
        let entries = merges.sorted { lhs, rhs in
            lhs.firstRow != rhs.firstRow ? lhs.firstRow < rhs.firstRow
                : lhs.firstCol < rhs.firstCol
        }.map { "<mergeCell ref=\"\($0.ref)\"/>" }.joined()
        return "<mergeCells count=\"\(merges.count)\">\(entries)</mergeCells>"
    }

    private static func hyperlinkBlock(_ links: [Hyperlink]) -> String {
        guard !links.isEmpty else { return "" }
        let entries = links.sorted { $0.ref < $1.ref }.map { link -> String in
            var attrs = " ref=\"\(SpreadsheetXLSXWriter.escapeXML(link.ref))\""
            if link.internalLink {
                attrs += " location=\"\(SpreadsheetXLSXWriter.escapeXML(link.target))\""
            } else if let relID = link.relationshipID {
                attrs += " r:id=\"\(relID)\""
            }
            if let tooltip = link.tooltip, !tooltip.isEmpty {
                attrs += " tooltip=\"\(SpreadsheetXLSXWriter.escapeXML(tooltip))\""
            }
            return "<hyperlink\(attrs)/>"
        }.joined()
        return "<hyperlinks>\(entries)</hyperlinks>"
    }

    private static func applyPane(_ structure: Structure, to xml: String) -> String {
        let pane: String = {
            guard structure.frozenRows > 0 || structure.frozenColumns > 0 else { return "" }
            let active: String
            if structure.frozenRows > 0 && structure.frozenColumns > 0 {
                active = "bottomRight"
            } else if structure.frozenRows > 0 {
                active = "bottomLeft"
            } else {
                active = "topRight"
            }
            let topLeft = SpreadsheetXLSXWriter.cellRef(row: structure.frozenRows + 1,
                                                         col: structure.frozenColumns + 1)
            return "<pane xSplit=\"\(structure.frozenColumns)\" ySplit=\"\(structure.frozenRows)\""
                + " topLeftCell=\"\(topLeft)\" activePane=\"\(active)\" state=\"frozen\"/>"
        }()
        let sheetViewPattern = #"<sheetView\b([^>]*?)(?:/>|>(.*?)</sheetView>)"#
        if let regex = pattern(sheetViewPattern),
           let match = regex.firstMatch(in: xml,
                                        range: NSRange(location: 0, length: (xml as NSString).length)) {
            let ns = xml as NSString
            let attrs = ns.substring(with: match.range(at: 1))
            let inner = match.range(at: 2).location == NSNotFound
                ? "" : ns.substring(with: match.range(at: 2))
            var cleaned = inner.replacingOccurrences(of: #"<pane\b[^>]*/>"#,
                                                     with: "",
                                                     options: .regularExpression)
            if !pane.isEmpty {
                cleaned = pane + cleaned
            }
            let rebuilt = "<sheetView\(attrs)>\(cleaned)</sheetView>"
            return ns.replacingCharacters(in: match.range, with: rebuilt)
        }
        guard !pane.isEmpty else { return xml }
        let block = "<sheetViews><sheetView workbookViewId=\"0\">\(pane)</sheetView></sheetViews>"
        if let dimension = xml.range(of: #"<dimension\b[^>]*/>"#, options: .regularExpression) {
            return xml.replacingCharacters(in: dimension.upperBound..<dimension.upperBound,
                                           with: block)
        }
        if let open = xml.range(of: #"<worksheet\b[^>]*>"#, options: .regularExpression) {
            return xml.replacingCharacters(in: open.upperBound..<open.upperBound, with: block)
        }
        return xml
    }

    private static func applyRowHeights(_ heights: [Int: Double], to xml: String) -> String {
        guard !heights.isEmpty else { return xml }
        var result = xml
        for (row, height) in heights.sorted(by: { $0.key < $1.key }) {
            let rowPattern = #"<row\b([^>]*?)(/?>)"#
            guard let regex = pattern(rowPattern) else { continue }
            let ns = result as NSString
            let full = NSRange(location: 0, length: ns.length)
            var matched = false
            for match in regex.matches(in: result, range: full).reversed() {
                let attrs = ns.substring(with: match.range(at: 1))
                guard Int(attribute("r", attrs) ?? "") == row else { continue }
                var updated = attrs
                for key in ["ht", "customHeight"] {
                    updated = updated.replacingOccurrences(
                        of: #"\s\#(key)="[^"]*""#, with: "", options: .regularExpression)
                }
                updated += " ht=\"\(format(height))\" customHeight=\"1\""
                let tail = ns.substring(with: match.range(at: 2))
                result = ns.replacingCharacters(in: match.range,
                                                with: "<row\(updated)\(tail)")
                matched = true
                break
            }
            if !matched {
                result = insertEmptyRow(row: row, height: height, into: result)
            }
        }
        return result
    }

    private static func insertEmptyRow(row: Int, height: Double, into xml: String) -> String {
        let entry = "<row r=\"\(row)\" ht=\"\(format(height))\" customHeight=\"1\"/>"
        guard let regex = pattern(#"<row\b([^>]*?)/?>"#) else { return xml }
        let ns = xml as NSString
        for match in regex.matches(in: xml,
                                   range: NSRange(location: 0, length: ns.length)) {
            let attrs = ns.substring(with: match.range(at: 1))
            if let other = Int(attribute("r", attrs) ?? ""), other > row {
                return ns.replacingCharacters(in: match.range,
                                              with: entry + ns.substring(with: match.range))
            }
        }
        if let closing = xml.range(of: "</sheetData>") {
            return xml.replacingCharacters(in: closing.lowerBound..<closing.lowerBound,
                                           with: entry)
        }
        return xml
    }

    // MARK: - 小工具

    static func parseRange(_ ref: String) -> Merge? {
        let parts = ref.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let first = SpreadsheetReader.cellCoordinates(parts[0]),
              let last = SpreadsheetReader.cellCoordinates(parts[1]) else { return nil }
        return Merge(firstRow: first.row, firstCol: first.col,
                     lastRow: last.row, lastCol: last.col)
    }

    private static func validate(ref: String) -> Bool {
        SpreadsheetReader.cellCoordinates(ref) != nil
    }

    private static func format(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    private static func nextRelationshipID(in relsXML: String?) -> String {
        let ids = attributesBlocks(pattern: #"<Relationship\b([^>]*)/?>"#, in: relsXML ?? "")
            .compactMap { attribute("Id", $0) }
        let maxValue = ids.compactMap { id -> Int? in
            guard id.hasPrefix("rId") else { return nil }
            return Int(id.dropFirst(3))
        }.max() ?? 0
        return "rId" + String(maxValue + 1)
    }

    private static func appendRelationship(id: String, target: String,
                                           to relsXML: String?) -> String {
        let entry = "<Relationship Id=\"\(id)\""
            + " Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink\""
            + " Target=\"\(SpreadsheetXLSXWriter.escapeXML(target))\" TargetMode=\"External\"/>"
        if let relsXML, let closing = relsXML.range(of: "</Relationships>") {
            return relsXML.replacingCharacters(in: closing.lowerBound..<closing.lowerBound,
                                               with: entry)
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
            + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + entry + "</Relationships>"
    }

    /// 移除关系；`keepingFor` 里还有链接用这个 rId 时保留。
    private static func removeRelationship(id: String, in relsXML: String?,
                                           keepingFor links: [Hyperlink]) -> String? {
        guard let relsXML else { return nil }
        if links.contains(where: { $0.relationshipID == id }) { return relsXML }
        guard let regex = pattern(#"<Relationship\b[^>]*/>"#) else { return relsXML }
        let ns = relsXML as NSString
        for match in regex.matches(in: relsXML,
                                   range: NSRange(location: 0, length: ns.length)).reversed() {
            let tag = ns.substring(with: match.range)
            if attribute("Id", tag) == id {
                return ns.replacingCharacters(in: match.range, with: "")
            }
        }
        return relsXML
    }

    private static func replaceBlock(pattern patternString: String, in xml: String,
                                     with replacement: String, before anchor: String) -> String {
        let cleaned = removeBlock(pattern: patternString, in: xml)
        guard !replacement.isEmpty,
              let anchorRange = cleaned.range(of: anchor, options: .regularExpression) else {
            return cleaned
        }
        return cleaned.replacingCharacters(in: anchorRange.lowerBound..<anchorRange.lowerBound,
                                           with: replacement)
    }

    private static func removeBlock(pattern patternString: String, in xml: String) -> String {
        guard let regex = pattern(patternString) else { return xml }
        return regex.stringByReplacingMatches(
            in: xml, range: NSRange(location: 0, length: (xml as NSString).length),
            withTemplate: "")
    }

    private static func attributesBlocks(pattern patternString: String, in text: String) -> [String] {
        guard let regex = pattern(patternString) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
        }
    }

    private static func attribute(_ name: String, _ attrs: String) -> String? {
        guard let regex = pattern("\\b" + NSRegularExpression.escapedPattern(for: name)
                                  + "=\"([^\"]*)\"") else { return nil }
        let ns = attrs as NSString
        guard let match = regex.firstMatch(in: attrs,
                                           range: NSRange(location: 0, length: ns.length))
        else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    private static func pattern(_ source: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: source, options: [.dotMatchesLineSeparators])
    }
}
