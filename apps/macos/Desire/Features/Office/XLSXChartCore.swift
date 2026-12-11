import Foundation

/// XLSX 原生图表的最小解析（v0.9.16 ⑦-1，Foundation-only）。
///
/// 只读：chart XML + drawing rels + sheet 引用。支持 2D bar/line/pie/area/
/// scatter；3D/组合/股票等返回 unsupported 原因，查看器隐藏图表但不阻断表格。
nonisolated enum XLSXChartCore {
    enum ChartType: String, Equatable, Sendable {
        case bar
        case line
        case pie
        case area
        case scatter
    }

    struct Series: Equatable, Sendable {
        var name: String?
        var categoriesRef: String?
        var valuesRef: String?
    }

    struct Chart: Equatable, Sendable {
        var type: ChartType
        var title: String?
        var series: [Series]
    }

    struct ChartRef: Equatable, Sendable {
        var relationshipID: String
        var chartPath: String
        var sheetName: String?
        var anchor: String?
    }

    struct ParsedChart: Equatable, Sendable {
        var chart: Chart?
        var unsupported: String?
    }

    static func parseChartXML(_ xml: String) -> ParsedChart {
        let type: ChartType?
        if xml.contains("<c:barChart") || xml.contains("<c:bar3DChart") {
            type = .bar
        } else if xml.contains("<c:lineChart") || xml.contains("<c:line3DChart") {
            type = .line
        } else if xml.contains("<c:pieChart") || xml.contains("<c:pie3DChart") {
            type = .pie
        } else if xml.contains("<c:areaChart") || xml.contains("<c:area3DChart") {
            type = .area
        } else if xml.contains("<c:scatterChart") {
            type = .scatter
        } else {
            type = nil
        }
        guard let type else {
            return ParsedChart(chart: nil,
                               unsupported: "Unsupported chart type")
        }
        if xml.contains("3DChart") || xml.contains("<c:stockChart")
            || xml.contains("<c:ofPieChart") {
            return ParsedChart(chart: nil,
                               unsupported: "3D/stock/of-pie charts are read-only in this version")
        }
        let title = firstMatch(#"(<c:title\b.*?</c:title>)"#, in: xml)
            .flatMap { firstMatch(#"<a:t>([^<]*)</a:t>"#, in: $0) }
        let seriesBlocks = allMatches(#"(<c:ser\b.*?</c:ser>)"#, in: xml)
        let series: [Series] = seriesBlocks.map { block in
            let name = firstMatch(#"(<c:tx\b.*?</c:tx>)"#, in: block)
                .flatMap { firstMatch(#"<c:f>([^<]*)</c:f>"#, in: $0)
                    ?? firstMatch(#"<c:v>([^<]*)</c:v>"#, in: $0) }
            let categories = firstMatch(#"(<c:cat\b.*?</c:cat>)"#, in: block)
                .flatMap { firstMatch(#"<c:f>([^<]*)</c:f>"#, in: $0) }
            let values = firstMatch(#"(<c:val\b.*?</c:val>)"#, in: block)
                .flatMap { firstMatch(#"<c:f>([^<]*)</c:f>"#, in: $0) }
            return Series(name: name, categoriesRef: categories,
                          valuesRef: values)
        }
        return ParsedChart(chart: Chart(type: type, title: title, series: series),
                           unsupported: nil)
    }

    /// drawing rels：rId → chart part path（已归一化到 xl/…）。
    static func chartRelationships(_ relsXML: String) -> [String: String] {
        var out: [String: String] = [:]
        for attrs in allMatches(#"<Relationship\b([^>]*)/?>"#, in: relsXML) {
            guard let id = attribute("Id", in: attrs),
                  let type = attribute("Type", in: attrs),
                  type.lowercased().hasSuffix("/chart"),
                  let target = attribute("Target", in: attrs) else { continue }
            out[id] = normalizeTarget(target)
        }
        return out
    }

    /// drawing XML：`<c:chart r:id="rId1">` + 锚点。
    static func chartRefs(inDrawingXML xml: String,
                          relationships: [String: String]) -> [ChartRef] {
        var refs: [ChartRef] = []
        let pattern = #"(<c:chart\b([^>]*)/?>)"#
        for attrs in allMatches(pattern, in: xml) {
            guard let rel = attribute("r:id", in: attrs),
                  let path = relationships[rel] else { continue }
            refs.append(ChartRef(relationshipID: rel, chartPath: path,
                                 sheetName: nil, anchor: nil))
        }
        return refs
    }

    /// `Sheet1!$A$1:$A$5` → (sheet, range)；无 sheet 前缀时用 fallback。
    static func parseRangeRef(_ raw: String,
                              fallbackSheet: String? = nil)
        -> (sheet: String, range: String)? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let bang = text.firstIndex(of: "!") {
            var sheet = String(text[..<bang])
            if sheet.hasPrefix("'") && sheet.hasSuffix("'") && sheet.count > 1 {
                sheet = String(sheet.dropFirst().dropLast())
            }
            let range = String(text[text.index(after: bang)...])
            guard !sheet.isEmpty, !range.isEmpty else { return nil }
            return (sheet, range)
        }
        guard let fallbackSheet, !fallbackSheet.isEmpty else { return nil }
        return (fallbackSheet, text)
    }

    /// `../charts/chart1.xml` → `xl/charts/chart1.xml`。
    static func normalizeTarget(_ target: String) -> String {
        var path = target
        while path.hasPrefix("../") { path.removeFirst(3) }
        if path.hasPrefix("/") { path.removeFirst() }
        if path.hasPrefix("xl/") { return path }
        return "xl/" + path
    }

    // MARK: - 小工具

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(
            in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func allMatches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .compactMap { match in
                guard match.numberOfRanges > 1,
                      let range = Range(match.range(at: 1), in: text) else {
                    return nil
                }
                return String(text[range])
            }
    }

    private static func attribute(_ name: String, in attrs: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: name + #"\s*=\s*"([^"]*)""#) else { return nil }
        let ns = attrs as NSString
        guard let match = regex.firstMatch(
            in: attrs, range: NSRange(location: 0, length: ns.length)),
              let range = Range(match.range(at: 1), in: attrs) else { return nil }
        return String(attrs[range])
    }
}
