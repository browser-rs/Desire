import Foundation

/// 表格取数（端上，零第三方依赖）：`.xlsx`（zip + XML 直接解析）与
/// `.csv` / `.tsv` 文本表格 → 规整行数组 → Markdown 表交给模型。
///
/// 口径（诚实标注，写进工具返回的头）：
/// - xlsx 取**指定工作表**（默认第 1 个）的**缓存值**——公式读的是上次保存的
///   计算结果；日期/货币可能是 Excel 序列号或原样数字（不做样式解析）。
/// - 行列超上限截断并标注，避免大表撑爆上下文。
/// - `.numbers` / 旧版 `.xls` 不支持（私有格式 / 未收录），提示用户另存。
nonisolated enum SpreadsheetReader {
    struct Sheet {
        var name: String
        var rows: [[String]]
        /// 因上限被截掉的行数（0 = 全量）。
        var truncatedRows: Int = 0
        /// 公式单元格（key = 大写 A1 引用，如 "B3"）。值仍是缓存值。
        var formulas: [String: CellFormula] = [:]
        /// 按单元格数字格式渲染的显示值（v0.9.8 件 ⑦-1；nil = 无格式/未计算）。
        /// 与 `rows` 同形；编辑预填/保存仍用 `rows` 的原始值。
        var displayRows: [[String]]? = nil
        /// 工作簿日期系统（1904 = true）。
        var date1904: Bool = false
        /// 每行对应的**物理行号**（v0.9.19 F8）：Excel 会省略整行空白，位置 r
        /// 不等于 `<row r>`；写回、公式查找与行号标签都靠这张映射。空 = 按位置
        /// 从 1 递增（CSV / 老调用方）。
        var rowNumbers: [Int] = []
        /// 结构（v0.9.19 ⑦-1）：合并/列宽/冻结/行高/超链接；空 = nil。
        var structure: SpreadsheetStructureCore.Structure? = nil
        /// 条件格式（v0.9.22 ⑦-1）：只读渲染用；空 = 无规则。
        var conditional: [XlsxConditionalCore.Rule] = []
        /// workbook.xml calcPr（v0.9.31 O-02）：只读显示公式缓存/重算设置。
        var calcSettings: SpreadsheetFormulaCore.CalcSettings = .init()
        /// CSV/TSV 读取方言（v0.9.46 O-21）：分隔符/编码/BOM/换行/末尾换行；
        /// xlsx 与旧调用方为 nil（保存时回落默认）。
        var textDialect: SpreadsheetTextDialectCore.SpreadsheetTextDialect? = nil
        /// 工作表保护（v0.9.51 O-24）：`sheetProtection` 原始摘要；nil = 旧调用方/无。
        var protection: XLSXSheetProtectionCore.SheetProtection? = nil

        var isProtected: Bool { protection?.isEnabled == true }
    }

    /// 单元格公式（v0.9.6 件 7-1）：共享/数组公式首版只读，不尝试求值。
    struct CellFormula: Equatable, Sendable {
        var text: String
        var shared: Bool = false
        var array: Bool = false
    }

    // MARK: - 读取（IO）

    /// .csv / .tsv：分隔符嗅探（逗号 / 分号 / 制表符），UTF-8 失败回退 GB18030
    /// （中文表格导出常见）。
    nonisolated static func readCSV(from url: URL, maxRows: Int = 200, maxCols: Int = 40) -> Sheet? {
        guard let data = FileManager.default.contents(atPath: url.path) else { return nil }
        // 方言检测复用 Core（v0.9.46 O-21）：UTF-8 BOM / UTF-8 / GB18030 回退、
        // 首行引号外分隔符与换行风格（读取结果/单元格文本与旧路径一致）。
        guard let detected = SpreadsheetTextDialectCore.detect(from: data) else { return nil }
        let text = detected.text
        let delimiter = detected.dialect.delimiter
        let all = parseDelimited(text, delimiter: delimiter)
        let rows = capped(all, maxRows: maxRows, maxCols: maxCols)
        return Sheet(name: url.lastPathComponent, rows: rows,
                     truncatedRows: all.count > maxRows ? 1 : 0,
                     rowNumbers: rows.isEmpty ? [] : Array(1...rows.count),
                     textDialect: detected.dialect)
    }

    /// .xlsx：`unzip -p` 取 sharedStrings / 工作表 XML，XMLParser 直接解析。
    /// 系统自带 `/usr/bin/unzip`；条目缺失（inline string 工作簿没有
    /// sharedStrings.xml）按空表处理。
    /// 工作表清单（v0.8.13 基础件 1）：sheetIndex → 显示名（workbook.xml 顺序）。
    /// 表格查看器底部标签栏的数据源；非 xlsx 返回空。
    static func sheetList(of url: URL) -> [(index: Int, name: String)] {
        guard let xml = unzipEntry(url, "xl/workbook.xml"),
              let rels = unzipEntry(url, "xl/_rels/workbook.xml.rels") else { return [] }
        if case .success(let info) = XLSXSheetStructureCore.parseWorkbook(
            workbookXML: String(decoding: xml, as: UTF8.self),
            relsXML: String(decoding: rels, as: UTF8.self)) {
            return info.sheets.enumerated().map { (index: $0.offset + 1, name: $0.element.name) }
        }
        return parseSheetNames(xml: xml).enumerated()
            .map { (index: $0.offset + 1, name: $0.element) }
    }

    /// 返回带稳定 partPath 的工作表引用（v0.9.48 O-19）。
    static func sheetRefs(of url: URL) -> [XLSXSheetStructureCore.SheetRef] {
        guard let xml = unzipEntry(url, "xl/workbook.xml"),
              let rels = unzipEntry(url, "xl/_rels/workbook.xml.rels") else { return [] }
        guard case .success(let info) = XLSXSheetStructureCore.parseWorkbook(
            workbookXML: String(decoding: xml, as: UTF8.self),
            relsXML: String(decoding: rels, as: UTF8.self)) else { return [] }
        return info.sheets
    }

    nonisolated static func readXLSX(from url: URL, sheetIndex: Int = 1, maxRows: Int = 200, maxCols: Int = 40) -> Sheet? {
        let index = max(1, sheetIndex)
        let shared = unzipEntry(url, "xl/sharedStrings.xml").map(parseSharedStrings) ?? []
        let workbookXML = unzipEntry(url, "xl/workbook.xml")
        let workbookText = workbookXML.map { String(decoding: $0, as: UTF8.self) }
        let relsText = unzipEntry(url, "xl/_rels/workbook.xml.rels").map { String(decoding: $0, as: UTF8.self) }
        let partPath = XLSXSheetStructureCore.partPath(
            workbookXML: workbookText, relsXML: relsText, ordinal: index)
        guard let sheetXML = unzipEntry(url, partPath) else { return nil }
        let calcSettings = SpreadsheetFormulaCore.parseCalcSettings(workbookText)
        // 上限随调用方的 maxRows 走（v0.9.19 F9）：此前 parseSheet 默认 5,000
        // 静默封顶，20,000/100,000 的请求被挡在半路，xlsx→csv 丢行且无提示。
        // 多解析一行用来判断"后面还有没有"。
        let parsed = parseSheet(xml: sheetXML, sharedStrings: shared,
                                rowCap: max(1, maxRows + 1))
        let rows = capped(parsed.rows, maxRows: maxRows, maxCols: maxCols)
        let truncated = parsed.rows.count > maxRows ? 1 : 0
        let names = workbookXML.map(parseSheetNames) ?? []
        let name = names.indices.contains(index - 1) ? names[index - 1] : "sheet\(index)"
        // 只保留落在可见行列范围内的公式，避免大表把公式字典撑爆。
        let visibleCols = maxCols
        let visibleRows = maxRows
        let formulas = parsed.formulas.filter { key, _ in
            guard let coords = cellCoordinates(key) else { return false }
            return coords.row <= visibleRows && coords.col <= visibleCols
        }
        // 数字格式只算显示值；超大读取（工具/批量）不展开，避免内存翻倍。
        let styles = unzipEntry(url, "xl/styles.xml").map(SpreadsheetNumberFormatCore.parseStyles)
            ?? SpreadsheetNumberFormatCore.Styles()
        let date1904 = workbookXML.map(SpreadsheetNumberFormatCore.parseDate1904) ?? false
        let formats = parsed.formats.prefix(maxRows).map { Array($0.prefix(maxCols)) }
        let hasFormatting = formats.contains { row in row.contains { $0 != nil } }
        let cellCount = rows.reduce(0) { $0 + $1.count }
        let displayRows: [[String]]? = hasFormatting && cellCount <= SpreadsheetLimitsCore.maxDisplayFormatCells
            ? SpreadsheetNumberFormatCore.displayRows(rows: rows, formats: formats,
                                                       styles: styles, date1904: date1904)
            : nil
        let structure = Self.parseStructure(
            sheetXML: String(decoding: sheetXML, as: UTF8.self),
            relsXML: unzipEntry(url, "xl/worksheets/_rels/sheet\(index).xml.rels")
                .map { String(decoding: $0, as: UTF8.self) })
        let sheetText = String(decoding: sheetXML, as: UTF8.self)
        let stylesXML = unzipEntry(url, "xl/styles.xml")
            .map { String(decoding: $0, as: UTF8.self) }
        let conditional = XlsxConditionalCore.parse(sheetXML: sheetText, stylesXML: stylesXML)
        let protection = XLSXSheetProtectionCore.parseSheetProtection(sheetXML: sheetText)
        return Sheet(name: name, rows: rows, truncatedRows: truncated,
                     formulas: formulas, displayRows: displayRows, date1904: date1904,
                     rowNumbers: Array(parsed.rowNumbers.prefix(maxRows)),
                     structure: structure.isEmpty ? nil : structure,
                     conditional: conditional,
                     calcSettings: calcSettings,
                     protection: protection)
    }

    /// 结构（v0.9.19 ⑦-1）：只解析、不判断空。
    nonisolated static func parseStructure(sheetXML: String,
                                           relsXML: String?) -> SpreadsheetStructureCore.Structure {
        SpreadsheetStructureCore.parse(sheetXML: sheetXML, relsXML: relsXML)
    }

    /// 只读结构入口（桥 GET 用）：空结构 = nil。
    nonisolated static func readStructure(from url: URL,
                                          sheetIndex: Int = 1) -> SpreadsheetStructureCore.Structure? {
        let index = max(1, sheetIndex)
        guard let sheetXML = unzipEntry(url, "xl/worksheets/sheet\(index).xml") else {
            return nil
        }
        let structure = parseStructure(
            sheetXML: String(decoding: sheetXML, as: UTF8.self),
            relsXML: unzipEntry(url, "xl/worksheets/_rels/sheet\(index).xml.rels")
                .map { String(decoding: $0, as: UTF8.self) })
        return structure.isEmpty ? nil : structure
    }

    /// v0.9.53 O-26：只读解析工作表的打印设置（Print_Area / Print_Titles /
    /// pageMargins / pageSetup / printOptions）。非 xlsx 或缺件返回 setup=nil。
    nonisolated static func printSetup(of url: URL, sheetIndex: Int,
                                       sheetName: String?) -> (setup: XLSXPrintSetupCore.Setup?,
                                                               warnings: [String]) {
        guard url.pathExtension.lowercased() == "xlsx" else {
            return (nil, [])
        }
        let index = max(1, sheetIndex)
        guard let workbookData = unzipEntry(url, "xl/workbook.xml"),
              let workbookXML = String(data: workbookData, encoding: .utf8) else {
            return (nil, ["malformed-workbook"])
        }
        let refs = sheetRefs(of: url)
        let name: String
        let partPath: String
        if let ref = refs.first(where: { $0.ordinal == index }) {
            name = ref.name
            partPath = ref.partPath
        } else {
            name = sheetName ?? sheetList(of: url).first(where: { $0.index == index })?.name
                ?? "sheet\(index)"
            partPath = "xl/worksheets/sheet\(index).xml"
        }
        guard let sheetData = unzipEntry(url, partPath),
              let sheetXML = String(data: sheetData, encoding: .utf8) else {
            return (nil, ["malformed-workbook"])
        }
        let setup = XLSXPrintSetupCore.parse(workbookXML: workbookXML, sheetXML: sheetXML,
                                             sheetZeroBased: index - 1, sheetName: name)
        return (setup, [])
    }

    private static func capped(_ rows: [[String]], maxRows: Int, maxCols: Int) -> [[String]] {
        var out: [[String]] = []
        for row in rows.prefix(maxRows) {
            out.append(Array(row.prefix(maxCols)))
        }
        return out
    }

    /// `unzip -p <archive> <entry>` → 数据；条目不存在/工具缺失返回 nil。
    /// 注：整个条目读进内存（工作表 XML 量级为 MB～数十 MB，可接受）；
    /// 行数上限在解析层用 abortParsing 提前止损。
    nonisolated static func unzipEntry(_ archive: URL, _ entry: String) -> Data? {
        // 60s 超时（v0.9.19 F3；坏包会卡住 unzip）。
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-p", archive.path, entry],
            timeout: 60, captureStdout: true),
              result.status == 0, !result.stdout.isEmpty else { return nil }
        return result.stdout
    }

    // MARK: - 渲染

    /// Markdown 表（首行当表头）。总长封顶，截断处标注。
    nonisolated static func markdown(from sheet: Sheet, maxChars: Int = 40_000) -> String {
        let rows = sheet.displayRows ?? sheet.rows
        guard let header = rows.first else { return "(empty sheet)" }
        func esc(_ cell: String) -> String {
            cell.replacingOccurrences(of: "|", with: "\\|")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
        }
        var lines: [String] = [
            "| " + header.map(esc).joined(separator: " | ") + " |",
            "| " + header.map { _ in "---" }.joined(separator: " | ") + " |",
        ]
        var chars = lines.reduce(0) { $0 + $1.count }
        var droppedBody = 0
        for row in rows.dropFirst() {
            let line = "| " + row.map(esc).joined(separator: " | ") + " |"
            if chars + line.count > maxChars {
                droppedBody = rows.count - 1 - (lines.count - 2)
                break
            }
            lines.append(line)
            chars += line.count
        }
        if droppedBody > 0 { lines.append("…[\(droppedBody) more row(s) truncated]") }
        return lines.joined(separator: "\n")
    }

    // MARK: - 纯逻辑（tests/run.sh 直测）

    /// RFC 4180 风格：引号包裹字段、字段内 `""` 转义引号、引号内可含换行
    /// 与分隔符；`\r\n` / `\r` / `\n` 均算行分隔。末尾换行不产生空行。
    nonisolated static func parseDelimited(_ text: String, delimiter: Character) -> [[String]] {
        // Swift 的 String 迭代按字素簇走——"\r\n" 是**单个 Character**，
        // 逐字符匹配 "\r"/"\n" 分支都不会命中（实测：整段 CRLF 输入被当成
        // 一行一个字段）。入口统一归一化成 "\n"。
        let text = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var hasContent = false
        var iter = text.makeIterator()
        var pending: Character?
        func endField() {
            row.append(field)
            field = ""
        }
        func endRow() {
            endField()
            rows.append(row)
            row = []
            hasContent = false
        }
        while true {
            let ch: Character
            if let p = pending { ch = p; pending = nil }
            else if let next = iter.next() { ch = next }
            else { break }
            if inQuotes {
                if ch == "\"" {
                    // 预读：`""` = 字面引号；否则结束引用段
                    if let next = iter.next() {
                        if next == "\"" { field.append("\"") }
                        else { inQuotes = false; pending = next }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
            } else {
                switch ch {
                case "\"":
                    inQuotes = true
                    hasContent = true
                case delimiter:
                    endField()
                    hasContent = true
                case "\n":
                    endRow()
                case "\r":
                    if let next = iter.next(), next != "\n" { pending = next }
                    endRow()
                default:
                    field.append(ch)
                    hasContent = true
                }
            }
        }
        if hasContent || !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }

    /// 首行（引号外）里出现最多的候选分隔符。
    nonisolated static func sniffDelimiter(_ text: String) -> Character {
        // 同 parseDelimited：CRLF 先归一化，否则"首行结束"判定永远不命中。
        let text = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let candidates: [Character] = [",", ";", "\t"]
        var counts: [Character: Int] = [:]
        var inQuotes = false
        var firstLineDone = false
        for ch in text {
            if firstLineDone { break }
            if ch == "\"" { inQuotes.toggle() }
            else if !inQuotes, ch == "\n" { firstLineDone = true }
            else if !inQuotes, candidates.contains(ch) { counts[ch, default: 0] += 1 }
        }
        return candidates.max(by: { (counts[$0] ?? 0) < (counts[$1] ?? 0) })
            .flatMap { counts[$0, default: 0] > 0 ? $0 : nil } ?? ","
    }

    /// "C12" → (col: 3, row: 12)（1 基）。非法返回 nil。
    nonisolated static func cellCoordinates(_ ref: String) -> (col: Int, row: Int)? {
        var col = 0
        var row = 0
        var sawLetters = false
        var sawDigits = false
        for ch in ref.uppercased() {
            if ch >= "A", ch <= "Z" {
                guard !sawDigits else { return nil }
                sawLetters = true
                col = col * 26 + Int(ch.asciiValue! - 64)
            } else if ch >= "0", ch <= "9" {
                sawDigits = true
                row = row * 10 + Int(ch.asciiValue! - 48)
            } else {
                return nil
            }
        }
        guard sawLetters, sawDigits, col > 0, row > 0 else { return nil }
        return (col, row)
    }

    /// xl/sharedStrings.xml → 字符串表。`<si>` 内所有 `<t>` 顺序拼接；
    /// `<rPh>`（东亚注音）内的 `<t>` 丢弃。
    nonisolated static func parseSharedStrings(xml: Data) -> [String] {
        let delegate = SharedStringsDelegate()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        parser.parse()
        return delegate.strings
    }

    /// xl/worksheets/sheetN.xml → 行数组（按单元格 r 引用补空位）。
    /// `rowCap` 兜底：超大表提前 abortParsing（已收的行仍然可用）。
    nonisolated static func parseSheetRows(xml: Data, sharedStrings: [String], rowCap: Int = 20_000) -> [[String]] {
        parseSheet(xml: xml, sharedStrings: sharedStrings, rowCap: rowCap).rows
    }

    /// 行列 + 公式一起解析（v0.9.6 件 7-1）。
    nonisolated static func parseSheet(xml: Data, sharedStrings: [String],
                                       rowCap: Int = 20_000) -> (rows: [[String]],
                                                                formulas: [String: CellFormula],
                                                                formats: [[Int?]],
                                                                rowNumbers: [Int]) {
        let delegate = SheetDelegate(sharedStrings: sharedStrings, rowCap: rowCap)
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        parser.parse()
        return (delegate.rows, delegate.formulas, delegate.formats, delegate.rowNumbers)
    }

    /// xl/workbook.xml → 工作表名（按出现顺序，与 sheetN 文件序号对应）。
    nonisolated static func parseSheetNames(xml: Data) -> [String] {
        let delegate = SheetNamesDelegate()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        parser.parse()
        return delegate.names
    }

    // MARK: - XML 委托（私有实现细节）

    nonisolated private final class SharedStringsDelegate: NSObject, XMLParserDelegate {
        var strings: [String] = []
        private var current: String?
        private var inPhonetic = 0

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            switch elementName {
            case "si": current = ""
            case "rPh": inPhonetic += 1
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard inPhonetic == 0, current != nil else { return }
            current? += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?) {
            switch elementName {
            case "si":
                strings.append(current ?? "")
                current = nil
            case "rPh":
                inPhonetic = max(0, inPhonetic - 1)
            default: break
            }
        }
    }

    nonisolated private final class SheetDelegate: NSObject, XMLParserDelegate {
        let sharedStrings: [String]
        let rowCap: Int
        var rows: [[String]] = []
        var formulas: [String: CellFormula] = [:]
        var formats: [[Int?]] = []
        /// 物理行号（v0.9.19 F8）：`<row r>` 缺失时按上一行 +1。
        var rowNumbers: [Int] = []
        private var currentRowNumber: Int?
        private var cells: [String] = []
        private var cellFormats: [Int?] = []
        private var cellRef: String?
        private var cellType: String?
        private var cellStyleID: Int?
        private var cellValue: String?
        private var inlineText: String?
        private var inInline = false
        private var cellFormula: String?
        private var inFormula = false
        private var formulaShared = false
        private var formulaArray = false

        init(sharedStrings: [String], rowCap: Int) {
            self.sharedStrings = sharedStrings
            self.rowCap = rowCap
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            switch elementName {
            case "row":
                cells = []
                cellFormats = []
                currentRowNumber = Int(attributes["r"] ?? "")
            case "c":
                cellRef = attributes["r"]
                cellType = attributes["t"]
                cellStyleID = Int(attributes["s"] ?? "")
                cellValue = nil
                inlineText = nil
                cellFormula = nil
                formulaShared = false
                formulaArray = false
            case "f":
                cellFormula = ""
                inFormula = true
                let type = attributes["t"] ?? ""
                formulaShared = type == "shared"
                formulaArray = type == "array"
            case "is":
                inInline = true
                inlineText = ""
            case "v":
                cellValue = ""
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inFormula { cellFormula? += string }
            else if cellValue != nil, !inInline { cellValue? += string }
            else if inInline { inlineText? += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?) {
            switch elementName {
            case "f":
                inFormula = false
            case "c":                let raw = cellValue?.trimmingCharacters(in: .whitespacesAndNewlines)
                let text: String
                switch cellType {
                case "s":
                    let idx = Int(raw ?? "") ?? -1
                    text = sharedStrings.indices.contains(idx) ? sharedStrings[idx] : raw ?? ""
                case "inlineStr":
                    text = inlineText ?? ""
                case "b":
                    text = raw == "1" ? "TRUE" : "FALSE"
                default:
                    text = raw ?? ""
                }
                // 只有数字单元格应用数字格式；字符串/布尔/内联文本即使带 s= 也
                // 不当数字（否则 "00123" 会被格式化）。
                let numericKind = cellType == nil || cellType == "n"
                let formatID = numericKind ? cellStyleID : nil
                if let ref = cellRef, let coords = SpreadsheetReader.cellCoordinates(ref) {
                    let col = coords.col - 1
                    while cells.count < col {
                        cells.append("")
                        cellFormats.append(nil)
                    }
                    if cells.count == col {
                        cells.append(text)
                        cellFormats.append(formatID)
                    } else {
                        cells[col] = text
                        cellFormats[col] = formatID
                    }
                    let formulaText = (cellFormula ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !formulaText.isEmpty || formulaShared || formulaArray {
                        formulas[ref.uppercased()] = CellFormula(
                            text: formulaText, shared: formulaShared, array: formulaArray)
                    }
                } else {
                    cells.append(text)
                    cellFormats.append(formatID)
                }
                cellRef = nil
                cellType = nil
                cellStyleID = nil
                cellValue = nil
                cellFormula = nil
                formulaShared = false
                formulaArray = false
            case "is":
                inInline = false
            case "row":
                rows.append(cells)
                formats.append(cellFormats)
                rowNumbers.append(currentRowNumber ?? ((rowNumbers.last ?? 0) + 1))
                currentRowNumber = nil
                if rows.count >= rowCap { parser.abortParsing() }
            default: break
            }
        }
    }

    nonisolated private final class SheetNamesDelegate: NSObject, XMLParserDelegate {
        var names: [String] = []
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            if elementName == "sheet", let name = attributes["name"] { names.append(name) }
        }
    }
}
