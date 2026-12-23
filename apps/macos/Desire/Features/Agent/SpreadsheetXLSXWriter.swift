import Foundation

/// 最小 xlsx 写入器（v0.8.16 基础件 3）：SpreadsheetBuffer 行数组 →
/// inlineStr/数值单元格的极简工作簿（zip 打包，零第三方依赖）。
/// 只写值不写公式——"xlsx 写缓存值"既有口径的写侧；无样式/多表/共享字符串。
/// XML 拼装为纯逻辑进 tests/run.sh；roundtrip（写 → SpreadsheetReader 读回）
/// 也在 harness 直测（ditto/unzip 系统自带，runner 可用）。
nonisolated enum SpreadsheetXLSXWriter {

    // MARK: - XML parts（纯逻辑）

    /// "B3" 风格引用（row/col 均 1-based）。
    nonisolated static func cellRef(row: Int, col: Int) -> String {
        var n = col
        var letters = ""
        repeat {
            let r = (n - 1) % 26
            letters = String(UnicodeScalar(UInt8(65 + r))) + letters
            n = (n - 1) / 26
        } while n > 0
        return letters + String(row)
    }

    nonisolated static func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// 工作表 XML：数值-looking 单元格写数字（Excel 可计算），其余 inlineStr。
    nonisolated static func sheetXML(rows: [[String]]) -> String {
        var body = ""
        for (r, row) in rows.enumerated() {
            var cells = ""
            for (c, field) in row.enumerated() {
                let ref = cellRef(row: r + 1, col: c + 1)
                if let formula = formulaText(field) {
                    cells += "<c r=\"\(ref)\"><f>\(escapeXML(formula))</f></c>"
                } else if let number = numericValue(field) {
                    cells += "<c r=\"\(ref)\"><v>\(number)</v></c>"
                } else {
                    cells += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escapeXML(field))</t></is></c>"
                }
            }
            body += "<row r=\"\(r + 1)\">\(cells)</row>"
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
            + "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
            + "<sheetData>\(body)</sheetData></worksheet>"
    }

    /// 前导 `=` = 公式（v0.9.6 件 7-1）：返回去掉 `=` 的公式体；空公式返回 nil。
    nonisolated static func formulaText(_ field: String) -> String? {
        let trimmed = field.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("=") else { return nil }
        let body = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? nil : body
    }

    /// 数值-looking → 按数值写（整数无前导零；小数含 `.`/`e`）；
    /// 其余（"007"、编号、电话带前导零等）按文本写。
    nonisolated static func numericValue(_ field: String) -> String? {
        let cleaned = field.replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty else { return nil }
        if let i = Int(cleaned) {
            return String(i) == cleaned ? cleaned : nil   // "007" 保持文本
        }
        if let d = Double(cleaned), d.isFinite,
           cleaned.contains(".") || cleaned.contains("e") || cleaned.contains("E") {
            return cleaned
        }
        return nil
    }

    /// 工作表名清洗：Excel 禁用 `: \ / ? * [ ]`、≤31 字符；空名回落。
    nonisolated static func sanitizedName(_ raw: String, fallback: String) -> String {
        let banned = CharacterSet(charactersIn: ":\\/?*[]")
        var name = raw.components(separatedBy: banned).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        name = String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        if name.isEmpty { name = fallback }
        return String(name.prefix(31))
    }

    /// 新工作簿的 OOXML 部件（纯逻辑）：多工作表、值级、无共享字符串。
    /// `sheetN.xml` 序号 1-based，顺序 = 数组顺序。
    nonisolated static func parts(
        sheets: [(name: String, rows: [[String]])]
    ) -> [(path: String, content: String)] {
        let names = sheets.enumerated().map { index, sheet in
            sanitizedName(sheet.name, fallback: "Sheet\(index + 1)")
        }
        var contentTypes = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
            + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
            + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
            + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            + "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>"
        var sheetEntries = ""
        var relEntries = ""
        for (offset, name) in names.enumerated() {
            let n = offset + 1
            contentTypes += "<Override PartName=\"/xl/worksheets/sheet\(n).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
            sheetEntries += "<sheet name=\"\(escapeXML(name))\" sheetId=\"\(n)\" r:id=\"rId\(n)\"/>"
            relEntries += "<Relationship Id=\"rId\(n)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(n).xml\"/>"
        }
        contentTypes += "</Types>"
        var out: [(String, String)] = [
            ("[Content_Types].xml", contentTypes),
            ("_rels/.rels",
             "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
                 + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
                 + "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/>"
                 + "</Relationships>"),
            ("xl/workbook.xml",
             "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
                 + "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""
                 + " xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">"
                 + "<sheets>\(sheetEntries)</sheets></workbook>"),
            ("xl/_rels/workbook.xml.rels",
             "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
                 + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
                 + "\(relEntries)</Relationships>"),
        ]
        for (offset, sheet) in sheets.enumerated() {
            out.append(("xl/worksheets/sheet\(offset + 1).xml", sheetXML(rows: sheet.rows)))
        }
        return out
    }

    /// 多工作表 → 新 xlsx 文件（temp 目录摆 parts → zip 封包）。
    @discardableResult
    static func write(sheets: [(name: String, rows: [[String]])], to url: URL) -> Bool {
        guard !sheets.isEmpty else { return false }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xlsx-write-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else {
            return false
        }
        for part in parts(sheets: sheets) {
            let target = dir.appendingPathComponent(part.path)
            do {
                try fm.createDirectory(at: target.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)
                try part.content.write(to: target, atomically: true, encoding: .utf8)
            } catch {
                return false
            }
        }
        try? fm.removeItem(at: url)
        let entries = ["[Content_Types].xml", "_rels", "xl"]
        guard let zip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/zip"),
            arguments: ["-q", "-r", url.path] + entries,
            timeout: 30, workingDirectory: dir), zip.status == 0,
            fm.fileExists(atPath: url.path) else { return false }
        return true
    }

    /// 行数组 → 单表 xlsx（既有调用方兼容层）。
    @discardableResult
    static func write(rows: [[String]], sheetName: String, to url: URL) -> Bool {
        write(sheets: [(name: sheetName, rows: rows)], to: url)
    }

    /// 共享/数组公式单元格（v0.9.6）：首版只读，任何编辑都会破坏组语义。
    nonisolated static func lockedFormulaCells(in sheetXML: String) -> Set<String> {
        guard let cellRegex = try? NSRegularExpression(
            pattern: #"<c\b([^>]*?)(?:/>|>(.*?)</c>)"#,
            options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = sheetXML as NSString
        var locked: Set<String> = []
        for match in cellRegex.matches(in: sheetXML,
                                       range: NSRange(location: 0, length: ns.length)) {
            let attrs = ns.substring(with: match.range(at: 1))
            guard let refRange = attrs.range(of: #"\br="([A-Z]+[0-9]+)""#,
                                             options: .regularExpression),
                  match.range(at: 2).location != NSNotFound else { continue }
            let inner = ns.substring(with: match.range(at: 2))
            guard inner.range(of: #"<f\b[^>]*\bt="(shared|array)""#,
                              options: .regularExpression) != nil else { continue }
            let ref = attrs[refRange]
                .replacingOccurrences(of: "r=\"", with: "")
                .replacingOccurrences(of: "\"", with: "")
            locked.insert(ref.uppercased())
        }
        return locked
    }

    /// 与基线不同的单元格引用（大写 A1）。`rowNumbers` = 位置 → 物理行号
    /// （v0.9.19 F8；缺省按位置 +1）。
    nonisolated static func changedRefs(rows: [[String]],
                                        originalRows: [[String]],
                                        rowNumbers: [Int]? = nil) -> Set<String> {
        var refs: Set<String> = []
        for (r, row) in rows.enumerated() {
            let physical = rowNumbers.flatMap { $0.indices.contains(r) ? $0[r] : nil } ?? (r + 1)
            for (c, field) in row.enumerated() {
                let old = r < originalRows.count && c < originalRows[r].count
                    ? originalRows[r][c] : ""
                if old != field {
                    refs.insert(cellRef(row: physical, col: c + 1).uppercased())
                }
            }
        }
        return refs
    }

    /// 编辑表的值级补丁（v0.9.4 件 7-2；v0.9.5 按格更新）：
    /// `originalRows == nil` 走旧的全表重建（调用方声明行数组完整）；否则
    /// **只改与基线不同的单元格**，原 `<row>` 块、未编辑格的 `<f>`/样式/
    /// 共享字符串原样保留——查看器只载入 5000 行时，后面的行不会再被丢掉。
    nonisolated static func patchSheetXML(original: String,
                                          rows: [[String]],
                                          originalRows: [[String]]?,
                                          rowNumbers: [Int]? = nil) -> String? {
        guard let originalRows else {
            return legacyRebuildSheetXML(original: original, rows: rows)
        }
        var changes: [Int: [Int: String]] = [:]
        for (r, row) in rows.enumerated() {
            // 物理行号（v0.9.19 F8）：省略了空行的表，位置 r ≠ 行号。
            let physical = rowNumbers.flatMap { $0.indices.contains(r) ? $0[r] : nil } ?? (r + 1)
            for (c, field) in row.enumerated() {
                let old = r < originalRows.count && c < originalRows[r].count
                    ? originalRows[r][c] : ""
                if old != field {
                    changes[physical, default: [:]][c + 1] = field
                }
            }
        }
        guard !changes.isEmpty else { return original }
        return applyCellChanges(original: original, changes: changes)
    }

    /// 旧行为：把 rows 当作完整表重建 `<sheetData>`（`originalRows == nil`
    /// 的显式调用约定；查看器/Agent 都传基线，不走这里）。
    private nonisolated static func legacyRebuildSheetXML(original: String,
                                                          rows: [[String]]) -> String {
        func regex(_ pattern: String) -> NSRegularExpression? {
            try? NSRegularExpression(pattern: pattern,
                                     options: [.dotMatchesLineSeparators])
        }
        var originalCells: [String: String] = [:]
        if let cellRegex = regex(#"<c\b([^>]*?)(?:/>|>(.*?)</c>)"#) {
            let ns = original as NSString
            for match in cellRegex.matches(in: original,
                                           range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: match.range(at: 1))
                guard let refRange = attrs.range(of: #"\br="([A-Z]+[0-9]+)""#,
                                                 options: .regularExpression) else { continue }
                let ref = attrs[refRange]
                    .replacingOccurrences(of: "r=\"", with: "")
                    .replacingOccurrences(of: "\"", with: "")
                originalCells[ref] = ns.substring(with: match.range)
            }
        }
        var rowAttrs: [Int: String] = [:]
        if let rowRegex = regex(#"<row\b([^>]*?)>"#) {
            let ns = original as NSString
            for match in rowRegex.matches(in: original,
                                          range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: match.range(at: 1))
                guard let rRange = attrs.range(of: #"\br="([0-9]+)""#,
                                               options: .regularExpression) else { continue }
                let r = Int(attrs[rRange]
                    .replacingOccurrences(of: "r=\"", with: "")
                    .replacingOccurrences(of: "\"", with: "")) ?? 0
                if r > 0 { rowAttrs[r] = attrs }
            }
        }
        var body = ""
        for (r, row) in rows.enumerated() {
            let rowNumber = r + 1
            let attrs = rowAttrs[rowNumber] ?? " r=\"\(rowNumber)\""
            var cells = ""
            for (c, field) in row.enumerated() {
                let ref = cellRef(row: rowNumber, col: c + 1)
                if let formula = formulaText(field) {
                    cells += "<c r=\"\(ref)\"><f>\(escapeXML(formula))</f></c>"
                } else if let number = numericValue(field) {
                    cells += "<c r=\"\(ref)\"><v>\(number)</v></c>"
                } else {
                    cells += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escapeXML(field))</t></is></c>"
                }
            }
            body += "<row\(attrs)>\(cells)</row>"
        }
        guard let dataRegex = regex(#"(<sheetData\s*/>|<sheetData[^>]*>).*?(</sheetData>)"#) else {
            return original
        }
        let ns = original as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = dataRegex.firstMatch(in: original, range: range) else { return original }
        let open = ns.substring(with: match.range(at: 1))
            .replacingOccurrences(of: "/>", with: ">")
        let replacement = "\(open)\(body)</sheetData>"
        return ns.replacingCharacters(in: match.range, with: replacement)
    }

    /// 只改指定单元格：未编辑的行保持原 XML 块；被改的行走"原 cell XML +
    /// 变更"重建；新增行按行号插入。`changes[row][col] = 新值`（row/col 1-based）。
    /// nil = 这个工作表的布局无法安全补丁（有 `<row>`/`<c>` 不带 `r`）——
    /// 调用方必须放弃保存，不能悄悄丢掉这些行（v0.9.19 F8）。
    private nonisolated static func applyCellChanges(
        original: String, changes: [Int: [Int: String]]
    ) -> String? {
        func regex(_ pattern: String) -> NSRegularExpression? {
            try? NSRegularExpression(pattern: pattern,
                                     options: [.dotMatchesLineSeparators])
        }
        let ns = original as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        guard let dataRegex = regex(#"(<sheetData\s*/>|<sheetData[^>]*>)(.*?)(</sheetData>)"#),
              let dataMatch = dataRegex.firstMatch(in: original, range: fullRange),
              let rowRegex = regex(#"<row\b([^>]*?)(?:/>|>(.*?)</row>)"#)
        else { return original }
        let open = ns.substring(with: dataMatch.range(at: 1))
            .replacingOccurrences(of: "/>", with: ">")
        let inner = ns.substring(with: dataMatch.range(at: 2))
        // 缺 `r` 的行/格是规范允许的（按位置解释），但本补丁按行号定位——
        // 宁可拒绝保存也不能把它们丢掉。

        struct RowBlock {
            var number: Int
            var attrs: String
            var xml: String
            var inner: String
        }
        var rows: [RowBlock] = []
        let innerNS = inner as NSString
        for match in rowRegex.matches(in: inner, range: NSRange(location: 0, length: innerNS.length)) {
            let attrs = innerNS.substring(with: match.range(at: 1))
            guard let rRange = attrs.range(of: #"\br="([0-9]+)""#,
                                           options: .regularExpression) else { return nil }
            let number = Int(attrs[rRange]
                .replacingOccurrences(of: "r=\"", with: "")
                .replacingOccurrences(of: "\"", with: "")) ?? 0
            guard number > 0 else { return nil }
            let innerXML = match.range(at: 2).location == NSNotFound ? ""
                : innerNS.substring(with: match.range(at: 2))
            rows.append(RowBlock(number: number, attrs: attrs,
                                 xml: innerNS.substring(with: match.range),
                                 inner: innerXML))
        }

        var existing = Dictionary(uniqueKeysWithValues: rows.map { ($0.number, $0) })
        for (rowNumber, cells) in changes {
            if var block = existing[rowNumber] {
                guard let rebuilt = rebuiltRowInner(block.inner, rowNumber: rowNumber,
                                                    changes: cells) else { return nil }
                block.inner = rebuilt
                block.xml = "<row\(block.attrs)>\(block.inner)</row>"
                existing[rowNumber] = block
            } else {
                guard let innerXML = rebuiltRowInner("", rowNumber: rowNumber,
                                                     changes: cells) else { return nil }
                existing[rowNumber] = RowBlock(number: rowNumber,
                                               attrs: " r=\"\(rowNumber)\"",
                                               xml: "<row r=\"\(rowNumber)\">\(innerXML)</row>",
                                               inner: innerXML)
            }
        }
        let merged = existing.values.sorted { $0.number < $1.number }
            .map(\.xml).joined()
        var patched = ns.replacingCharacters(in: dataMatch.range,
                                             with: "\(open)\(merged)</sheetData>")
        patched = expandDimension(in: patched, changes: changes)
        return patched
    }

    private nonisolated static func rebuiltRowInner(_ inner: String, rowNumber: Int,
                                                    changes: [Int: String]) -> String? {
        func regex(_ pattern: String) -> NSRegularExpression? {
            try? NSRegularExpression(pattern: pattern,
                                     options: [.dotMatchesLineSeparators])
        }
        var cells: [Int: String] = [:]
        if let cellRegex = regex(#"<c\b([^>]*?)(?:/>|>(.*?)</c>)"#) {
            let ns = inner as NSString
            for match in cellRegex.matches(in: inner,
                                           range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: match.range(at: 1))
                guard let refRange = attrs.range(of: #"\br="([A-Z]+)([0-9]+)""#,
                                                 options: .regularExpression) else { return nil }
                let ref = attrs[refRange]
                    .replacingOccurrences(of: "r=\"", with: "")
                    .replacingOccurrences(of: "\"", with: "")
                guard let col = columnNumber(from: ref) else { return nil }
                cells[col] = ns.substring(with: match.range)
            }
        }
        for (col, value) in changes {
            let ref = cellRef(row: rowNumber, col: col)
            if value.isEmpty {
                if let existing = cells[col],
                   let attrs = cellAttributes(existing), !attrs.isEmpty {
                    cells[col] = "<c r=\"\(ref)\" \(attrs)/>"
                } else {
                    cells[col] = nil
                }
            } else {
                let attrs = cells[col].flatMap(cellAttributes) ?? ""
                let suffix = attrs.isEmpty ? "" : " \(attrs)"
                if let formula = formulaText(value) {
                    cells[col] = "<c r=\"\(ref)\"\(suffix)><f>\(escapeXML(formula))</f></c>"
                } else if let number = numericValue(value) {
                    cells[col] = "<c r=\"\(ref)\"\(suffix)><v>\(number)</v></c>"
                } else {
                    cells[col] = "<c r=\"\(ref)\"\(suffix) t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escapeXML(value))</t></is></c>"
                }
            }
        }
        return cells.keys.sorted().compactMap { cells[$0] }.joined()
    }

    /// cell XML 的属性（去掉 r/t，保留样式等）；空 = 无属性。
    private nonisolated static func cellAttributes(_ cellXML: String) -> String? {
        guard let openEnd = cellXML.firstIndex(of: ">") else { return nil }
        let head = String(cellXML[cellXML.startIndex..<cellXML.index(after: openEnd)])
        guard head.hasPrefix("<c") else { return nil }
        var attrs = String(head.dropFirst(2))
        attrs = attrs.replacingOccurrences(of: "/>", with: "")
            .replacingOccurrences(of: ">", with: "")
        attrs = attrs.replacingOccurrences(of: #"\s+r="[^"]*""#,
                                           with: "", options: .regularExpression)
        attrs = attrs.replacingOccurrences(of: #"\s+t="[^"]*""#,
                                           with: "", options: .regularExpression)
        return attrs.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func columnNumber(from ref: String) -> Int? {
        var value = 0
        for scalar in ref.uppercased().unicodeScalars {
            guard (65...90).contains(scalar.value) else { break }
            value = value * 26 + Int(scalar.value - 64)
        }
        return value > 0 ? value : nil
    }

    private nonisolated static func expandDimension(in xml: String,
                                                    changes: [Int: [Int: String]]) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"<dimension\b[^>]*ref="([^"]+)""#),
              let match = regex.firstMatch(in: xml,
                                           range: NSRange(location: 0, length: (xml as NSString).length))
        else { return xml }
        let ns = xml as NSString
        let current = ns.substring(with: match.range(at: 1))
        let parts = current.split(separator: ":", maxSplits: 1).map(String.init)
        guard let start = parts.first else { return xml }
        let end = parts.count > 1 ? parts[1] : start
        var maxRow = rowNumber(from: end) ?? 1
        var maxCol = columnNumber(from: end) ?? 1
        for (row, cells) in changes {
            maxRow = max(maxRow, row)
            maxCol = max(maxCol, cells.keys.max() ?? 1)
        }
        let expanded = "\(start):\(cellRef(row: maxRow, col: maxCol))"
        guard expanded != current else { return xml }
        return ns.replacingCharacters(in: match.range(at: 1), with: expanded)
    }

    private nonisolated static func rowNumber(from ref: String) -> Int? {
        let digits = ref.drop { !$0.isNumber }
        return Int(digits)
    }

    /// workbook.xml 设 fullCalcOnLoad="1"（v0.9.4 件 7-2；v0.9.6 公式写回同样依赖）：
    /// 打开时让 Excel/LibreOffice 重算公式缓存值。
    nonisolated static func workbookXMLWithRecalc(_ original: String) -> String {
        let pattern = #"<calcPr\b[^>]*?/>"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: original,
                                        range: NSRange(location: 0, length: (original as NSString).length)) {
            let ns = original as NSString
            let tag = ns.substring(with: match.range)
            let updated: String
            if tag.contains("fullCalcOnLoad=") {
                updated = tag.replacingOccurrences(
                    of: #"fullCalcOnLoad="[^"]*""#, with: #"fullCalcOnLoad="1""#,
                    options: .regularExpression)
            } else {
                updated = tag.replacingOccurrences(of: "/>", with: " fullCalcOnLoad=\"1\"/>")
            }
            return ns.replacingCharacters(in: match.range, with: updated)
        }
        guard let closing = original.range(of: "</workbook>") else { return original }
        return original.replacingCharacters(in: closing,
                                            with: "<calcPr fullCalcOnLoad=\"1\"/></workbook>")
    }

    /// 在既有 .xlsx 上写回若干工作表的**值**：解包 → 只替换编辑过的
    /// `xl/worksheets/sheetN.xml` → 重新封包。其余 zip 部件（未编辑的表、
    /// 公式、样式、共享字符串）原样保留；任何一步失败返回 false 且**不碰原文件**。
    /// 调用方负责 .bak 快照。`originalRows` 用于保留未编辑格的公式/样式。
    @discardableResult
    static func update(file: URL,
                       sheets: [(index: Int, rows: [[String]], originalRows: [[String]]?,
                                 rowNumbers: [Int]?)]) -> Bool {
        guard !sheets.isEmpty else { return true }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xlsx-update-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else {
            return false
        }
        guard let unzip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", file.path, "-d", dir.path],
            timeout: 30), unzip.status == 0 else { return false }
        let wbPath = dir.appendingPathComponent("xl/workbook.xml")
        let wbRelsPath = dir.appendingPathComponent("xl/_rels/workbook.xml.rels")
        let wbText = try? String(contentsOf: wbPath, encoding: .utf8)
        let wbRels = try? String(contentsOf: wbRelsPath, encoding: .utf8)
        for sheet in sheets {
            let partPath = XLSXSheetStructureCore.partPath(
                workbookXML: wbText, relsXML: wbRels, ordinal: sheet.index)
            let part = dir.appendingPathComponent(partPath)
            // 未知布局（部件名不是 sheetN.xml）→ 拒绝，绝不写坏。
            guard fm.fileExists(atPath: part.path) else { return false }
            do {
                let original = (try? String(contentsOf: part, encoding: .utf8)) ?? ""
                if XLSXSheetProtectionCore.isSheetProtected(sheetXML: original) {
                    // O-24：保护表任何单元格改动都拒绝（调用方应先预检给出 sheet-protected）。
                    guard let originalRows = sheet.originalRows else { return false }
                    let changed = changedRefs(rows: sheet.rows, originalRows: originalRows,
                                              rowNumbers: sheet.rowNumbers)
                    if !changed.isEmpty { return false }
                }
                if let originalRows = sheet.originalRows {
                    let locked = lockedFormulaCells(in: original)
                    if !locked.isDisjoint(with: changedRefs(rows: sheet.rows,
                                                            originalRows: originalRows,
                                                            rowNumbers: sheet.rowNumbers)) {
                        return false
                    }
                }
                guard let patched = patchSheetXML(original: original, rows: sheet.rows,
                                                  originalRows: sheet.originalRows,
                                                  rowNumbers: sheet.rowNumbers) else {
                    return false
                }
                try patched.write(to: part, atomically: true, encoding: .utf8)
            } catch {
                return false
            }
        }
        // 让打开方重算公式缓存值（编辑格是字面值）。
        let workbook = dir.appendingPathComponent("xl/workbook.xml")
        if let xml = try? String(contentsOf: workbook, encoding: .utf8) {
            try? workbookXMLWithRecalc(xml).write(to: workbook, atomically: true, encoding: .utf8)
        }
        let out = fm.temporaryDirectory.appendingPathComponent("xlsx-out-\(UUID().uuidString).xlsx")
        defer { try? fm.removeItem(at: out) }
        let entries = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty,
              let zip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/zip"),
                arguments: ["-q", "-r", out.path] + entries,
                timeout: 30, workingDirectory: dir), zip.status == 0,
              let test = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-t", "-q", out.path],
                timeout: 30, discardStdout: true), test.status == 0 else { return false }
        do {
            if fm.fileExists(atPath: file.path) {
                _ = try fm.replaceItemAt(file, withItemAt: out)
            } else {
                try fm.copyItem(at: out, to: file)
            }
        } catch {
            do {
                if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
                try fm.copyItem(at: out, to: file)
            } catch {
                return false
            }
        }
        return true
    }

    // MARK: - 结构写回（v0.9.19 ⑦-1）

    struct StructureOutcome {
        var outputURL: URL
        var structure: SpreadsheetStructureCore.Structure
    }

    enum StructureError: LocalizedError, Equatable {
        case message(String)
        case sheetProtected
        case workbookStructureProtected
        var errorDescription: String? {
            switch self {
            case .message(let text): return text
            case .sheetProtected: return "sheet-protected: this worksheet is protected — changes are read-only here."
            case .workbookStructureProtected: return "sheet-protected: the workbook structure is protected — changes are read-only here."
            }
        }
        var code: String? {
            switch self {
            case .sheetProtected, .workbookStructureProtected: return "sheet-protected"
            case .message: return nil
            }
        }
    }

    /// 结构写回：解包 → 只改目标表的 sheetN.xml / rels → 重打包 → `unzip -t`
    /// → 输出。`output == nil` 表示原地写，先留 `<file>.bak`。其余 zip 部件
    /// （未编辑的表、公式、样式）逐字节保留。
    @discardableResult
    static func updateStructure(file: URL, sheetIndex: Int,
                                edits: [SpreadsheetStructureCore.Edit],
                                output: URL? = nil) throws -> StructureOutcome {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("xlsx-structure-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        guard let unzip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", file.path, "-d", dir.path],
            timeout: 30), unzip.status == 0 else {
            throw StructureError.message("could not unzip the workbook")
        }
        let index = max(1, sheetIndex)
        let wbText = try? String(contentsOf: dir.appendingPathComponent("xl/workbook.xml"), encoding: .utf8)
        let wbRels = try? String(contentsOf: dir.appendingPathComponent("xl/_rels/workbook.xml.rels"), encoding: .utf8)
        let partPath = XLSXSheetStructureCore.partPath(
            workbookXML: wbText, relsXML: wbRels, ordinal: index)
        let sheetPart = dir.appendingPathComponent(partPath)
        guard fm.fileExists(atPath: sheetPart.path),
              let sheetXML = try? String(contentsOf: sheetPart, encoding: .utf8) else {
            throw StructureError.message(
                "worksheet part \(partPath) not found")
        }
        if !edits.isEmpty, XLSXSheetProtectionCore.isSheetProtected(sheetXML: sheetXML) {
            throw StructureError.sheetProtected
        }
        let partURL = URL(fileURLWithPath: partPath)
        let relsPart = dir.appendingPathComponent(
            "xl/worksheets/_rels/\(partURL.lastPathComponent).rels")
        let relsXML = try? String(contentsOf: relsPart, encoding: .utf8)
        let applied: SpreadsheetStructureCore.ApplyResult
        switch SpreadsheetStructureCore.apply(edits, sheetXML: sheetXML, relsXML: relsXML) {
        case .failure(let error):
            throw StructureError.message(error.message)
        case .success(let result):
            applied = result
        }
        try applied.sheetXML.write(to: sheetPart, atomically: true, encoding: .utf8)
        if let newRels = applied.relsXML {
            try fm.createDirectory(at: relsPart.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            try newRels.write(to: relsPart, atomically: true, encoding: .utf8)
        }
        let tempOut = fm.temporaryDirectory
            .appendingPathComponent("xlsx-structure-out-\(UUID().uuidString).xlsx")
        defer { try? fm.removeItem(at: tempOut) }
        let entries = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty,
              let zip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/zip"),
                arguments: ["-q", "-r", tempOut.path] + entries,
                timeout: 30, workingDirectory: dir), zip.status == 0,
              let test = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-t", "-q", tempOut.path],
                timeout: 30, discardStdout: true), test.status == 0 else {
            throw StructureError.message("could not rebuild the workbook")
        }
        let destination = output ?? file
        if destination.standardizedFileURL == file.standardizedFileURL {
            let receipt: OfficeBackupHistoryService.BackupReceipt
            switch OfficeBackupHistoryService.beginBackup(for: file) {
            case .failure(let error):
                throw StructureError.message(error.rawValue)
            case .success(let value):
                receipt = value
            }
            do {
                if fm.fileExists(atPath: destination.path) {
                    _ = try fm.replaceItemAt(destination, withItemAt: tempOut)
                } else {
                    try fm.copyItem(at: tempOut, to: destination)
                }
            } catch {
                OfficeBackupHistoryService.rollbackBackup(receipt)
                throw StructureError.message("could not write the workbook: \(error.localizedDescription)")
            }
            OfficeBackupHistoryService.commitBackup(receipt)
        } else {
            try? fm.removeItem(at: destination)
            try fm.copyItem(at: tempOut, to: destination)
        }
        return StructureOutcome(outputURL: destination, structure: applied.structure)
    }

    // MARK: - 条件格式写回（v0.9.23 ⑦-1）

    struct ConditionalOutcome {
        var outputURL: URL
        var applied: XlsxConditionalCore.Applied
    }

    /// 条件格式写回：解包 → 改目标表 `<conditionalFormatting>` 与 `xl/styles.xml`
    /// 的 `<dxfs>` → 重打包 → `unzip -t` → 输出。`output == nil` 原地写先留
    /// `<file>.bak`；其余 zip 部件逐字节保留。
    @discardableResult
    static func patchConditional(file: URL, sheetIndex: Int,
                                 adding rules: [XlsxConditionalCore.Rule] = [],
                                 removing: [Int] = [],
                                 output: URL? = nil) throws -> ConditionalOutcome {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("xlsx-cond-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        guard let unzip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", file.path, "-d", dir.path],
            timeout: 30), unzip.status == 0 else {
            throw StructureError.message("could not unzip the workbook")
        }
        let index = max(1, sheetIndex)
        let wbText = try? String(contentsOf: dir.appendingPathComponent("xl/workbook.xml"), encoding: .utf8)
        let wbRels = try? String(contentsOf: dir.appendingPathComponent("xl/_rels/workbook.xml.rels"), encoding: .utf8)
        let partPath = XLSXSheetStructureCore.partPath(
            workbookXML: wbText, relsXML: wbRels, ordinal: index)
        let sheetPart = dir.appendingPathComponent(partPath)
        guard fm.fileExists(atPath: sheetPart.path),
              let sheetXML = try? String(contentsOf: sheetPart, encoding: .utf8) else {
            throw StructureError.message(
                "worksheet part \(partPath) not found")
        }
        if (!rules.isEmpty || !removing.isEmpty),
           XLSXSheetProtectionCore.isSheetProtected(sheetXML: sheetXML) {
            throw StructureError.sheetProtected
        }
        let stylesPart = dir.appendingPathComponent("xl/styles.xml")
        let stylesXML = try? String(contentsOf: stylesPart, encoding: .utf8)
        guard let applied = XlsxConditionalCore.apply(to: sheetXML, stylesXML: stylesXML,
                                                      adding: rules, removing: removing) else {
            throw StructureError.message(
                "conditional-formatting write rejected (unsupported rule type or malformed sheet)")
        }
        try applied.sheetXML.write(to: sheetPart, atomically: true, encoding: .utf8)
        if let newStyles = applied.stylesXML, newStyles != stylesXML {
            try newStyles.write(to: stylesPart, atomically: true, encoding: .utf8)
        }
        let tempOut = fm.temporaryDirectory
            .appendingPathComponent("xlsx-cond-out-\(UUID().uuidString).xlsx")
        defer { try? fm.removeItem(at: tempOut) }
        let entries = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
            .sorted()
        guard !entries.isEmpty,
              let zip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/zip"),
                arguments: ["-q", "-r", tempOut.path] + entries,
                timeout: 30, workingDirectory: dir), zip.status == 0,
              let test = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-t", "-q", tempOut.path],
                timeout: 30, discardStdout: true), test.status == 0 else {
            throw StructureError.message("could not rebuild the workbook")
        }
        let destination = output ?? file
        if destination.standardizedFileURL == file.standardizedFileURL {
            let receipt: OfficeBackupHistoryService.BackupReceipt
            switch OfficeBackupHistoryService.beginBackup(for: file) {
            case .failure(let error):
                throw StructureError.message(error.rawValue)
            case .success(let value):
                receipt = value
            }
            do {
                if fm.fileExists(atPath: destination.path) {
                    _ = try fm.replaceItemAt(destination, withItemAt: tempOut)
                } else {
                    try fm.copyItem(at: tempOut, to: destination)
                }
            } catch {
                OfficeBackupHistoryService.rollbackBackup(receipt)
                throw StructureError.message("could not write the workbook: \(error.localizedDescription)")
            }
            OfficeBackupHistoryService.commitBackup(receipt)
        } else {
            try? fm.removeItem(at: destination)
            try fm.copyItem(at: tempOut, to: destination)
        }
        return ConditionalOutcome(outputURL: destination, applied: applied)
    }
}
