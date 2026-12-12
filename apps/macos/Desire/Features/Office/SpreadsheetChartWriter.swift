import Foundation

/// 向既有 .xlsx 插入一张原生图表（v0.9.17 ⑦-1）。
///
/// 解包 → 只新增 `xl/charts/chartN.xml`、`xl/drawings/drawingN.xml` 与 rels →
/// 给目标 sheet 补 `<drawing>` 与关系 → 补 `[Content_Types].xml` → 重打包并
/// `unzip -t`。输出必须是新文件；已有 drawing 的 sheet 明确拒绝（Excel 只允许
/// 一张 drawing），避免覆盖用户已有图表。
nonisolated enum SpreadsheetChartWriter {
    struct Result: Equatable, Sendable {
        let sheetName: String
        let chartPath: String
        let drawingPath: String
        let chartCount: Int
    }

    enum InsertError: LocalizedError, Equatable {
        case unreadableSource
        case outputExists
        case samePath
        case malformedPackage(String)
        case unsupportedType(String)
        case sheetHasDrawing
        case ioFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "Could not read this .xlsx"
            case .outputExists: "Output already exists"
            case .samePath: "Output must differ from the source"
            case .malformedPackage(let reason): "This .xlsx is missing \(reason)"
            case .unsupportedType(let type):
                "Unsupported chart type '\(type)' (bar, line or pie)"
            case .sheetHasDrawing:
                "This sheet already has a drawing; insert the chart on another sheet"
            case .ioFailed(let reason):
                "Could not insert the chart: \(reason)"
            }
        }
    }

    static func insertChart(from source: URL, to output: URL,
                            sheetName: String?, range: String,
                            type: String, title: String?) throws -> Result {
        guard source.standardizedFileURL != output.standardizedFileURL else {
            throw InsertError.samePath
        }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw InsertError.outputExists
        }
        let chartType = type.lowercased()
        guard XLSXChartWriterCore.supportedTypes.contains(chartType) else {
            throw InsertError.unsupportedType(type)
        }
        let fm = FileManager.default
        let work = fm.temporaryDirectory
            .appendingPathComponent("xlsx-chart-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            try run("/usr/bin/unzip", ["-q", "-o", source.path, "-d", work.path])
        } catch {
            throw InsertError.unreadableSource
        }

        let workbookURL = work.appendingPathComponent("xl/workbook.xml")
        let workbookRelsURL = work.appendingPathComponent("xl/_rels/workbook.xml.rels")
        guard let workbook = readText(workbookURL),
              let workbookRels = readText(workbookRelsURL) else {
            throw InsertError.malformedPackage("xl/workbook.xml")
        }
        let sheets = parseSheets(workbook)
        guard !sheets.isEmpty else { throw InsertError.malformedPackage("a worksheet") }
        let selected = sheetName.flatMap { name in
            sheets.first { $0.name == name }
        } ?? (sheetName == nil ? sheets[0] : nil)
        guard let selected else {
            throw InsertError.malformedPackage("sheet '\(sheetName ?? "")'")
        }
        guard let target = workbookRelationshipTarget(workbookRels,
                                                      id: selected.relationshipID) else {
            throw InsertError.malformedPackage("the sheet relationship")
        }
        let sheetPath = target.hasPrefix("/") ? String(target.dropFirst())
            : "xl/" + target
        guard sheetPath.hasPrefix("xl/worksheets/") else {
            throw InsertError.malformedPackage("a worksheet path")
        }
        let sheetURL = work.appendingPathComponent(sheetPath)
        guard var sheetXML = readText(sheetURL) else {
            throw InsertError.malformedPackage(sheetPath)
        }
        guard !sheetXML.contains("<drawing") else {
            throw InsertError.sheetHasDrawing
        }
        guard let rangeParts = XLSXChartWriterCore.parseRange(range,
                                                              fallbackSheet: selected.name),
              rangeParts.sheet == selected.name,
              let chartXML = XLSXChartWriterCore.chartXML(
                  type: chartType, title: title, range: rangeParts) else {
            throw InsertError.malformedPackage("range '\(range)'")
        }

        let existing = try relativeFiles(in: work)
        let chartNumber = nextNumber(existing: existing, prefix: "xl/charts/chart",
                                     suffix: ".xml")
        let drawingNumber = nextNumber(existing: existing, prefix: "xl/drawings/drawing",
                                       suffix: ".xml")
        let chartPart = "chart\(chartNumber).xml"
        let drawingPart = "drawing\(drawingNumber).xml"
        let chartPath = "xl/charts/\(chartPart)"
        let drawingPath = "xl/drawings/\(drawingPart)"

        // sheet rels：rId 取现有最大值 +1（没有 rels 就新建）。
        let sheetBasename = (sheetPath as NSString).lastPathComponent
        let sheetRelsPath = "xl/worksheets/_rels/\(sheetBasename).rels"
        let sheetRelsURL = work.appendingPathComponent(sheetRelsPath)
        let existingSheetRels = readText(sheetRelsURL)
        let nextRel = nextRelationshipID(existingSheetRels)
        let relID = "rId\(nextRel)"

        try write(chartXML, to: work.appendingPathComponent(chartPath))
        try write(XLSXChartWriterCore.drawingXML(
            chartRelationshipID: "rId1",
            fromColumn: rangeParts.lastColumn + 1,
            fromRow: max(0, rangeParts.firstRow - 1),
            toColumn: rangeParts.lastColumn + 8,
            toRow: max(0, rangeParts.firstRow - 1) + 15),
                  to: work.appendingPathComponent(drawingPath))
        try write(XLSXChartWriterCore.drawingRelsXML(chartPath: chartPart),
                  to: work.appendingPathComponent(
                    "xl/drawings/_rels/\(drawingPart).rels"))
        try write(XLSXChartWriterCore.sheetRelsXML(
            existing: existingSheetRels, relationshipID: relID,
            drawingPath: drawingPart), to: sheetRelsURL)

        let contentTypesURL = work.appendingPathComponent("[Content_Types].xml")
        guard let contentTypes = readText(contentTypesURL) else {
            throw InsertError.malformedPackage("[Content_Types].xml")
        }
        try write(XLSXChartWriterCore.contentTypesXML(
            existing: contentTypes, chartPath: chartPart,
            drawingPath: drawingPart), to: contentTypesURL)

        if let close = sheetXML.range(of: "</worksheet>") {
            // `<drawing>` 必须排在 `<tableParts>`/`<extLst>` 之前（v0.9.19 F17；
            // 直接追加到 `</worksheet>` 前在含表格/扩展的工作表上顺序非法）。
            var insertAt = close.lowerBound
            let tailStart = sheetXML.index(close.lowerBound, offsetBy: -1200,
                                           limitedBy: sheetXML.startIndex) ?? sheetXML.startIndex
            let tail = sheetXML[tailStart..<close.lowerBound]
            if let boundary = tail.range(of: "<tableParts", options: .backwards)
                ?? tail.range(of: "<extLst", options: .backwards) {
                insertAt = boundary.lowerBound
            }
            sheetXML.insert(contentsOf: XLSXChartWriterCore.sheetDrawingXML(relationshipID: relID),
                            at: insertAt)
        } else {
            throw InsertError.malformedPackage("the worksheet closing tag")
        }
        try write(sheetXML, to: sheetURL)

        try? fm.removeItem(at: output)
        do {
            try run("/usr/bin/zip", ["-q", "-r", output.path, "."],
                    workingDirectory: work)
            let check = try run("/usr/bin/unzip", ["-t", output.path])
            guard check.status == 0 else {
                throw InsertError.ioFailed("unzip -t failed")
            }
        } catch let error as InsertError {
            throw error
        } catch {
            throw InsertError.ioFailed(error.localizedDescription)
        }
        let chartCount = (try relativeFiles(in: work)).filter {
            $0.hasPrefix("xl/charts/chart") && $0.hasSuffix(".xml")
        }.count
        return Result(sheetName: selected.name, chartPath: chartPath,
                      drawingPath: drawingPath, chartCount: chartCount)
    }

    // MARK: - 包结构

    private struct SheetEntry {
        var name: String
        var relationshipID: String
    }

    private static func parseSheets(_ xml: String) -> [SheetEntry] {
        allMatches(#"<sheet\b([^>]*)/?>"#, in: xml).compactMap { attrs in
            guard let name = attribute("name", in: attrs),
                  let rel = attribute("r:id", in: attrs) else { return nil }
            return SheetEntry(name: name, relationshipID: rel)
        }
    }

    private static func workbookRelationshipTarget(_ xml: String, id: String) -> String? {
        allMatches(#"<Relationship\b([^>]*)/?>"#, in: xml).first { attrs in
            attribute("Id", in: attrs) == id
        }.flatMap { attribute("Target", in: $0) }
    }

    private static func nextNumber(existing: Set<String>, prefix: String,
                                   suffix: String) -> Int {
        let numbers = existing.compactMap { path -> Int? in
            guard path.hasPrefix(prefix), path.hasSuffix(suffix) else { return nil }
            let middle = path.dropFirst(prefix.count).dropLast(suffix.count)
            return Int(middle)
        }
        return (numbers.max() ?? 0) + 1
    }

    private static func nextRelationshipID(_ xml: String?) -> Int {
        guard let xml else { return 1 }
        let numbers = allMatches(#"Id="rId([0-9]+)""#, in: xml).compactMap(Int.init)
        return (numbers.max() ?? 0) + 1
    }

    // MARK: - 文件

    private static func relativeFiles(in root: URL) throws -> Set<String> {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return []
        }
        var out = Set<String>()
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
            out.insert(url.path.replacingOccurrences(of: rootPath, with: ""))
        }
        return out
    }

    private static func readText(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func write(_ text: String, to url: URL) throws {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw InsertError.ioFailed(error.localizedDescription)
        }
    }

    @discardableResult
    private static func run(_ executable: String, _ arguments: [String],
                            workingDirectory: URL? = nil) throws -> ProcessTimeout.Output {
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: executable),
            arguments: arguments, timeout: 30,
            workingDirectory: workingDirectory), result.status == 0 else {
            throw InsertError.ioFailed("\(executable) failed")
        }
        return result
    }

    private static func attribute(_ name: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "\\b\(NSRegularExpression.escapedPattern(for: name))=\"([^\"]*)\"") else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let valueRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[valueRange])
    }

    private static func allMatches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let valueRange = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[valueRange])
        }
    }
}
