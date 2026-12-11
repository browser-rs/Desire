import Foundation

/// 从 .xlsx 读原生图表 + 缓存值（v0.9.16 ⑦-1）。
///
/// 只读：unzip 取 chart XML / rels，用 `XLSXChartCore` 解析，再按 series 的
/// `c:f` 引用从工作表缓存值取数。失败/不支持的图表跳过，不阻断表格。
enum XLSXChartReader {
    struct Series: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var values: [Double]
        var categories: [String]
    }

    struct Card: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var type: XLSXChartCore.ChartType
        var sheetName: String
        var series: [Series]
    }

    static func cards(for url: URL) -> [Card] {
        guard let entries = entryList(url) else { return [] }
        let sheetNames = SpreadsheetReader.sheetList(of: url)
        let charts = entries.filter {
            $0.hasPrefix("xl/charts/chart") && $0.hasSuffix(".xml")
        }.sorted().prefix(8)
        var out: [Card] = []
        for path in charts {
            guard let xml = readEntry(url, path: path) else { continue }
            let parsed = XLSXChartCore.parseChartXML(xml)
            guard let chart = parsed.chart, !chart.series.isEmpty else { continue }
            let sheetName = chart.series.compactMap {
                $0.valuesRef.flatMap { XLSXChartCore.parseRangeRef($0)?.sheet }
            }.first ?? sheetNames.first?.name ?? ""
            let sheetIndex = sheetNames.first(where: { $0.name == sheetName })?.index ?? 1
            let sheet = SpreadsheetReader.readXLSX(
                from: url, sheetIndex: sheetIndex, maxRows: 2_000, maxCols: 100)
            let series = chart.series.prefix(8).map { item -> Series in
                let values = numericValues(ref: item.valuesRef, sheet: sheet)
                let categories = categoryValues(ref: item.categoriesRef, sheet: sheet)
                return Series(name: item.name ?? "Series", values: values,
                              categories: categories)
            }.filter { !$0.values.isEmpty }
            guard !series.isEmpty else { continue }
            out.append(Card(title: chart.title ?? "Chart \(out.count + 1)",
                            type: chart.type, sheetName: sheetName,
                            series: Array(series)))
        }
        return out
    }

    // MARK: - 引用取数

    private static func numericValues(ref: String?,
                                      sheet: SpreadsheetReader.Sheet?) -> [Double] {
        guard let ref, let sheet,
              let range = XLSXChartCore.parseRangeRef(ref),
              let bounds = a1Bounds(range.range) else { return [] }
        var values: [Double] = []
        for row in bounds.rows {
            guard row < sheet.rows.count else { continue }
            for col in bounds.cols {
                guard col < sheet.rows[row].count else { continue }
                let text = sheet.rows[row][col]
                    .replacingOccurrences(of: ",", with: "")
                    .trimmingCharacters(in: .whitespaces)
                if let value = Double(text) { values.append(value) }
            }
        }
        return Array(values.prefix(200))
    }

    private static func categoryValues(ref: String?,
                                       sheet: SpreadsheetReader.Sheet?) -> [String] {
        guard let ref, let sheet,
              let range = XLSXChartCore.parseRangeRef(ref),
              let bounds = a1Bounds(range.range) else { return [] }
        var values: [String] = []
        for row in bounds.rows {
            guard row < sheet.rows.count else { continue }
            for col in bounds.cols {
                guard col < sheet.rows[row].count else { continue }
                values.append(sheet.rows[row][col])
            }
        }
        return Array(values.prefix(200))
    }

    private struct Bounds {
        var rows: [Int]
        var cols: [Int]
    }

    /// `$A$2:$A$4` / `A2:A4` / 单格 `B2` → 0-based 行列。
    private static func a1Bounds(_ raw: String) -> Bounds? {
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        guard let start = a1Cell(parts[0]) else { return nil }
        let end = parts.count > 1 ? a1Cell(parts[1]) ?? start : start
        let rowRange = min(start.row, end.row)...max(start.row, end.row)
        let colRange = min(start.col, end.col)...max(start.col, end.col)
        return Bounds(rows: Array(rowRange), cols: Array(colRange))
    }

    private static func a1Cell(_ raw: String) -> (row: Int, col: Int)? {
        let text = raw.replacingOccurrences(of: "$", with: "").uppercased()
        guard text.range(of: #"^([A-Z]+)([0-9]+)$"#,
                         options: .regularExpression) != nil else { return nil }
        let letters = text.prefix { $0.isLetter }
        let digits = text.drop { !$0.isNumber }
        guard let row = Int(digits), row > 0 else { return nil }
        var col = 0
        for scalar in letters.unicodeScalars {
            col = col * 26 + Int(scalar.value - 64)
        }
        return (row - 1, max(0, col - 1))
    }

    // MARK: - zip

    private static func entryList(_ url: URL) -> [String]? {
        guard let output = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-Z1", url.path], timeout: 20, captureStdout: true),
            output.status == 0 else { return nil }
        return String(data: output.stdout, encoding: .utf8)?
            .split(separator: "\n").map(String.init)
    }

    private static func readEntry(_ url: URL, path: String) -> String? {
        guard let output = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-p", url.path, path], timeout: 20,
            captureStdout: true), output.status == 0 else { return nil }
        return String(data: output.stdout, encoding: .utf8)
    }
}
