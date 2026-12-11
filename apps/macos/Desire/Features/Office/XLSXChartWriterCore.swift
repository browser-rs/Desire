import Foundation

/// XLSX 原生图表写入的最小编码（v0.9.17 ⑦-1，Foundation-only）。
///
/// 只生成 2D bar/line/pie 的合法 `chartSpace` 与 `twoCellAnchor` 绘图；
/// 序列引用取“首列分类 + 第二列数值 + 表头作序列名”。3D/组合/股票明确拒绝。
nonisolated enum XLSXChartWriterCore {
    struct RangeParts: Equatable, Sendable {
        var sheet: String
        var firstColumn: Int
        var firstRow: Int
        var lastColumn: Int
        var lastRow: Int
    }

    static let supportedTypes = ["bar", "line", "pie"]

    static func columnName(_ index: Int) -> String {
        var value = max(1, index)
        var name = ""
        while value > 0 {
            let remainder = (value - 1) % 26
            name = String(UnicodeScalar(65 + remainder)!) + name
            value = (value - 1) / 26
        }
        return name
    }

    static func columnIndex(_ name: String) -> Int? {
        var value = 0
        for scalar in name.uppercased().unicodeScalars {
            guard scalar.value >= 65, scalar.value <= 90 else { return nil }
            value = value * 26 + Int(scalar.value - 64)
        }
        return value > 0 ? value : nil
    }

    /// `Sheet1!A1:B4` / `A1:B4` → 结构；非法/单单元格返回 nil。
    static func parseRange(_ raw: String, fallbackSheet: String) -> RangeParts? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var sheet = fallbackSheet
        var body = text
        if let bang = text.firstIndex(of: "!") {
            sheet = String(text[..<bang])
            if sheet.hasPrefix("'") && sheet.hasSuffix("'") && sheet.count > 1 {
                sheet = String(sheet.dropFirst().dropLast())
            }
            body = String(text[text.index(after: bang)...])
        }
        let parts = body.replacingOccurrences(of: "$", with: "")
            .split(separator: ":", maxSplits: 1)
            .map(String.init)
        guard parts.count == 2 else { return nil }
        func cell(_ raw: String) -> (Int, Int)? {
            let letters = raw.prefix { $0.isLetter }
            let digits = raw.drop { !$0.isNumber }
            guard !letters.isEmpty, !digits.isEmpty,
                  let column = columnIndex(String(letters)),
                  let row = Int(digits), row > 0 else { return nil }
            return (column, row)
        }
        guard let first = cell(parts[0]), let last = cell(parts[1]),
              first.0 <= last.0, first.1 <= last.1,
              last.1 - first.1 >= 1, last.0 - first.0 >= 1 else { return nil }
        return RangeParts(sheet: sheet, firstColumn: first.0, firstRow: first.1,
                          lastColumn: last.0, lastRow: last.1)
    }

    static func escapeXML(_ text: String) -> String {
        // 公式里的单引号是 sheet 引用语法（'Sheet 1'!$A$1），不能转成 &apos;。
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func sheetReference(_ sheet: String) -> String {
        let quoted = "'" + sheet.replacingOccurrences(of: "'", with: "''") + "'"
        return quoted
    }

    static func formula(_ sheet: String, column: Int, row: Int, rowEnd: Int? = nil) -> String {
        let column = columnName(column)
        let endRow = rowEnd ?? row
        return "\(sheetReference(sheet))!$\(column)$\(row):$\(column)$\(endRow)"
    }

    static func chartXML(type: String, title: String?, range: RangeParts) -> String? {
        guard supportedTypes.contains(type) else { return nil }
        let categories = formula(range.sheet, column: range.firstColumn,
                                 row: range.firstRow + 1, rowEnd: range.lastRow)
        let values = formula(range.sheet, column: range.firstColumn + 1,
                             row: range.firstRow + 1, rowEnd: range.lastRow)
        let nameFormula = formula(range.sheet, column: range.firstColumn + 1,
                                  row: range.firstRow)
        let series = """
        <c:ser><c:idx val="0"/><c:order val="0"/>
        <c:tx><c:strRef><c:f>\(escapeXML(nameFormula))</c:f></c:strRef></c:tx>
        <c:cat><c:strRef><c:f>\(escapeXML(categories))</c:f></c:strRef></c:cat>
        <c:val><c:numRef><c:f>\(escapeXML(values))</c:f></c:numRef></c:val>
        </c:ser>
        """
        let plot: String
        switch type {
        case "bar":
            plot = """
            <c:barChart><c:barDir val="col"/><c:grouping val="clustered"/>
            <c:varyColors val="0"/>\(series)
            <c:axId val="100001"/><c:axId val="100002"/></c:barChart>
            <c:catAx><c:axId val="100001"/><c:scaling><c:orientation val="minMax"/></c:scaling>
            <c:delete val="0"/><c:axPos val="b"/><c:crossAx val="100002"/></c:catAx>
            <c:valAx><c:axId val="100002"/><c:scaling><c:orientation val="minMax"/></c:scaling>
            <c:delete val="0"/><c:axPos val="l"/><c:crossAx val="100001"/></c:valAx>
            """
        case "line":
            plot = """
            <c:lineChart><c:grouping val="standard"/><c:varyColors val="0"/>\(series)
            <c:axId val="100001"/><c:axId val="100002"/></c:lineChart>
            <c:catAx><c:axId val="100001"/><c:scaling><c:orientation val="minMax"/></c:scaling>
            <c:delete val="0"/><c:axPos val="b"/><c:crossAx val="100002"/></c:catAx>
            <c:valAx><c:axId val="100002"/><c:scaling><c:orientation val="minMax"/></c:scaling>
            <c:delete val="0"/><c:axPos val="l"/><c:crossAx val="100001"/></c:valAx>
            """
        default:
            plot = """
            <c:pieChart><c:varyColors val="1"/>\(series)</c:pieChart>
            """
        }
        let titleXML: String
        if let title, !title.isEmpty {
            titleXML = """
            <c:title><c:tx><c:rich><a:bodyPr/><a:lstStyle/>
            <a:p><a:r><a:t>\(escapeXML(title))</a:t></a:r></a:p></c:rich></c:tx>
            <c:overlay val="0"/></c:title>
            """
        } else {
            titleXML = "<c:autoTitleDeleted val=\"1\"/>"
        }
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <c:chartSpace xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <c:chart>\(titleXML)<c:plotArea><c:layout/>\(plot)</c:plotArea>
        <c:legend><c:legendPos val="r"/><c:overlay val="0"/></c:legend>
        <c:plotVisOnly val="1"/></c:chart></c:chartSpace>
        """
    }

    static func drawingXML(chartRelationshipID: String,
                           fromColumn: Int, fromRow: Int,
                           toColumn: Int, toRow: Int) -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <xdr:twoCellAnchor>
        <xdr:from><xdr:col>\(fromColumn)</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>\(fromRow)</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>
        <xdr:to><xdr:col>\(toColumn)</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>\(toRow)</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>
        <xdr:graphicFrame macro="">
        <xdr:nvGraphicFramePr><xdr:cNvPr id="2" name="Chart 1"/><xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr>
        <xdr:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/></xdr:xfrm>
        <a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/chart">
        <c:chart r:id="\(chartRelationshipID)"/></a:graphicData></a:graphic>
        </xdr:graphicFrame><xdr:clientData/></xdr:twoCellAnchor></xdr:wsDr>
        """
    }

    static func drawingRelsXML(chartPath: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/chart" Target="../charts/\(chartPath)"/>
        </Relationships>
        """
    }

    static func sheetDrawingXML(relationshipID: String) -> String {
        "<drawing r:id=\"\(relationshipID)\"/>"
    }

    static func sheetRelsXML(existing: String?, relationshipID: String,
                             drawingPath: String) -> String {
        let relationship = "<Relationship Id=\"\(relationshipID)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing\" Target=\"../drawings/\(drawingPath)\"/>"
        if var existing {
            if let range = existing.range(of: "</Relationships>") {
                existing.replaceSubrange(range, with: relationship + "</Relationships>")
                return existing
            }
            return existing
        }
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        \(relationship)
        </Relationships>
        """
    }

    static func contentTypesXML(existing: String,
                                chartPath: String, drawingPath: String) -> String {
        var xml = existing
        var additions = ""
        let chartEntry = "<Override PartName=\"/xl/charts/\(chartPath)\" ContentType=\"application/vnd.openxmlformats-officedocument.drawingml.chart+xml\"/>"
        if !xml.contains(chartEntry) {
            additions += chartEntry
        }
        let drawingEntry = "<Override PartName=\"/xl/drawings/\(drawingPath)\" ContentType=\"application/vnd.openxmlformats-officedocument.drawing+xml\"/>"
        if !xml.contains(drawingEntry) {
            additions += drawingEntry
        }
        if let range = xml.range(of: "</Types>") {
            xml.replaceSubrange(range, with: additions + "</Types>")
        }
        return xml
    }
}
