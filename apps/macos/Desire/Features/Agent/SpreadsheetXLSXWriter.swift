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
                if let number = numericValue(field) {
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

    /// 在既有 .xlsx 上写回若干工作表的**值**：解包 → 只替换编辑过的
    /// `xl/worksheets/sheetN.xml` → 重新封包。其余 zip 部件（未编辑的表、
    /// 公式、样式、共享字符串）原样保留；任何一步失败返回 false 且**不碰原文件**。
    /// 调用方负责 .bak 快照。
    @discardableResult
    static func update(file: URL, sheets: [(index: Int, rows: [[String]])]) -> Bool {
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
        for sheet in sheets {
            let part = dir.appendingPathComponent("xl/worksheets/sheet\(sheet.index).xml")
            // 未知布局（部件名不是 sheetN.xml）→ 拒绝，绝不写坏。
            guard fm.fileExists(atPath: part.path) else { return false }
            do {
                try sheetXML(rows: sheet.rows).write(to: part, atomically: true, encoding: .utf8)
            } catch {
                return false
            }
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
}
