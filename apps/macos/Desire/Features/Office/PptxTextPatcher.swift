import Foundation

/// pptx 文字就地编辑的 IO 层（v0.9.5 件 7-1）：解包 → 只改被编辑的
/// `ppt/slides/slideN.xml` / `ppt/notesSlides/notesSlideN.xml` → 重打包 →
/// `unzip -t` → 原子替换。其余部件（主题/版式/图片/媒体/图表）逐字节保留。
/// .bak 由调用方在写前创建（工具/查看器同一约定）。
nonisolated enum PptxTextPatcher {
    struct Part: Equatable, Hashable, Sendable {
        var slide: Int
        var notes: Bool
    }

    struct PartParagraphs: Equatable, Sendable {
        var slide: Int
        var notes: Bool
        var paragraphs: [PptxTextCore.Paragraph]
    }

    struct PartTables: Equatable, Sendable {
        var slide: Int
        var notes: Bool
        var tables: [PptxTableCore.Table]
    }

    struct Edit: Equatable, Sendable {
        var slide: Int
        var notes: Bool
        var paragraph: Int
        var text: String
    }

    struct TableEdit: Equatable, Sendable {
        var slide: Int
        var notes: Bool
        var table: Int
        var row: Int
        var col: Int
        var text: String
    }

    /// 列出全部幻灯片/备注页的可编辑段落（按 slide 1..N，备注紧跟其幻灯片）。
    static func paragraphs(in file: URL) -> [PartParagraphs]? {
        guard let entries = zipEntries(file) else { return nil }
        var out: [PartParagraphs] = []
        // 按放映顺序（v0.9.19 F10）：slide 字段 = 观众看到的第几页。
        for (position, part) in orderedSlideParts(file: file, entries: entries).enumerated() {
            let slide = position + 1
            if let xml = partXML(file, path: "ppt/slides/slide\(part).xml") {
                let paragraphs = PptxTextCore.paragraphs(inPartXML: xml)
                if !paragraphs.isEmpty {
                    out.append(PartParagraphs(slide: slide, notes: false, paragraphs: paragraphs))
                }
            }
            if let notesPath = notesPath(
                slide: part, entries: entries,
                relsXML: partXML(file,
                                 path: "ppt/slides/_rels/slide\(part).xml.rels")),
               let xml = partXML(file, path: notesPath) {
                let paragraphs = PptxTextCore.paragraphs(inPartXML: xml)
                if !paragraphs.isEmpty {
                    out.append(PartParagraphs(slide: slide, notes: true, paragraphs: paragraphs))
                }
            }
        }
        return out
    }

    /// 列出全部幻灯片/备注页的表格（按 slide 1..N，备注紧跟其幻灯片）。
    static func tables(in file: URL) -> [PartTables]? {
        guard let entries = zipEntries(file) else { return nil }
        var out: [PartTables] = []
        for (position, part) in orderedSlideParts(file: file, entries: entries).enumerated() {
            let slide = position + 1
            if let xml = partXML(file, path: "ppt/slides/slide\(part).xml") {
                let tables = PptxTableCore.tables(inPartXML: xml)
                if !tables.isEmpty {
                    out.append(PartTables(slide: slide, notes: false, tables: tables))
                }
            }
            if let notesPath = notesPath(
                slide: part, entries: entries,
                relsXML: partXML(file,
                                 path: "ppt/slides/_rels/slide\(part).xml.rels")),
               let xml = partXML(file, path: notesPath) {
                let tables = PptxTableCore.tables(inPartXML: xml)
                if !tables.isEmpty {
                    out.append(PartTables(slide: slide, notes: true, tables: tables))
                }
            }
        }
        return out
    }

    /// 应用编辑；返回成功应用的条数。不可编辑（组合形状/合并格）/越界的段落跳过。
    static func update(file: URL, edits: [Edit], tableEdits: [TableEdit] = []) -> Int? {
        guard !edits.isEmpty || !tableEdits.isEmpty else { return 0 }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("pptx-edit-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else {
            return nil
        }
        guard let unzip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", file.path, "-d", dir.path], timeout: 60),
            unzip.status == 0 else { return nil }
        let entries = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }

        var grouped: [Part: [Edit]] = [:]
        for edit in edits {
            grouped[Part(slide: edit.slide, notes: edit.notes), default: []].append(edit)
        }
        var groupedTables: [Part: [TableEdit]] = [:]
        for edit in tableEdits {
            groupedTables[Part(slide: edit.slide, notes: edit.notes), default: []].append(edit)
        }
        let ordered = orderedSlideParts(in: dir)
        var applied = 0
        for part in Set(grouped.keys).union(groupedTables.keys) {
            // 放映位置 → 部件号（v0.9.19 F10）。
            guard part.slide >= 1, ordered.indices.contains(part.slide - 1) else { continue }
            let slidePart = ordered[part.slide - 1]
            let path: String
            if part.notes {
                guard let notes = notesPath(slide: slidePart, in: dir) else { continue }
                path = notes
            } else {
                path = "ppt/slides/slide\(slidePart).xml"
            }
            let url = dir.appendingPathComponent(path)
            guard let data = try? Data(contentsOf: url),
                  let original = String(data: data, encoding: .utf8) else { continue }
            var xml = original
            for edit in (grouped[part] ?? []).sorted(by: { $0.paragraph > $1.paragraph }) {
                let paragraphs = PptxTextCore.paragraphs(inPartXML: xml)
                guard let paragraph = paragraphs.first(where: { $0.index == edit.paragraph }),
                      paragraph.editable else { continue }
                let updated = PptxTextCore.replacing(paragraphXML: paragraph.xml,
                                                     with: edit.text)
                let result = NSMutableString(string: xml)
                result.replaceCharacters(in: NSRange(location: paragraph.location,
                                                     length: paragraph.length),
                                         with: updated)
                xml = result as String
                applied += 1
            }
            for edit in groupedTables[part] ?? [] {
                let tables = PptxTableCore.tables(inPartXML: xml)
                guard let table = tables.first(where: { $0.index == edit.table }),
                      let cell = PptxTableCore.cell(in: table,
                                                    row: edit.row, col: edit.col),
                      cell.editable else { continue }
                let updated = PptxTableCore.replacing(cellXML: cell.xml, with: edit.text)
                let result = NSMutableString(string: xml)
                result.replaceCharacters(in: NSRange(location: cell.location,
                                                     length: cell.length),
                                         with: updated)
                xml = result as String
                applied += 1
            }
            if xml != original {
                do {
                    try xml.write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    return nil
                }
            }
        }
        guard applied > 0 else { return 0 }

        let fm2 = FileManager.default
        let out = fm2.temporaryDirectory.appendingPathComponent("pptx-out-\(UUID().uuidString).pptx")
        defer { try? fm2.removeItem(at: out) }
        guard !entries.isEmpty,
              let zip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/zip"),
                arguments: ["-q", "-r", out.path] + entries,
                timeout: 60, workingDirectory: dir), zip.status == 0,
              let test = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-t", "-q", out.path], timeout: 60, discardStdout: true),
              test.status == 0 else { return nil }
        do {
            if fm2.fileExists(atPath: file.path) {
                _ = try fm2.replaceItemAt(file, withItemAt: out)
            } else {
                try fm2.copyItem(at: out, to: file)
            }
        } catch {
            return nil
        }
        return applied
    }

    // MARK: - zip 读取

    private static func zipEntries(_ file: URL) -> [String]? {
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-Z1", file.path], timeout: 30, captureStdout: true),
            result.status == 0 else { return nil }
        return String(data: result.stdout, encoding: .utf8)?
            .split(separator: "\n").map(String.init)
    }

    private static func partXML(_ file: URL, path: String) -> String? {
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-p", file.path, path], timeout: 30, captureStdout: true),
            result.status == 0 else { return nil }
        return String(data: result.stdout, encoding: .utf8)
    }

    /// 放映顺序的部件号（v0.9.19 F10）；缺 presentation.xml/rels 时退回
    /// 文件名顺序。
    private static func orderedSlideParts(file: URL, entries: [String]) -> [Int] {
        let presentation = partXML(file, path: "ppt/presentation.xml") ?? ""
        let rels = partXML(file, path: "ppt/_rels/presentation.xml.rels") ?? ""
        return PPTXSlideOrderCore.orderedSlideParts(
            presentationXML: presentation,
            relationships: PPTXSlideOrderCore.slideRelationships(rels),
            fallback: slideNumbers(in: entries))
    }

    /// 解包目录里的放映顺序（图片替换也用它，v0.9.19 F10）。
    static func orderedSlideParts(in dir: URL) -> [Int] {
        let presentation = (try? String(contentsOf: dir.appendingPathComponent("ppt/presentation.xml"),
                                        encoding: .utf8)) ?? ""
        let rels = (try? String(contentsOf: dir.appendingPathComponent("ppt/_rels/presentation.xml.rels"),
                                encoding: .utf8)) ?? ""
        let entries = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }
        return PPTXSlideOrderCore.orderedSlideParts(
            presentationXML: presentation,
            relationships: PPTXSlideOrderCore.slideRelationships(rels),
            fallback: slideNumbers(in: entries))
    }

    private static func slideNumbers(in entries: [String]) -> [Int] {
        entries.compactMap { entry -> Int? in
            guard entry.hasPrefix("ppt/slides/slide"),
                  entry.hasSuffix(".xml"),
                  !entry.contains("/_rels/") else { return nil }
            return Int(entry.dropFirst("ppt/slides/slide".count).dropLast(4))
        }.sorted()
    }

    /// 给 Agent/查看器的可编辑段落清单（index 按部件内文档顺序）。
    static func listing(_ parts: [PartParagraphs]) -> String {
        var lines: [String] = []
        for part in parts {
            lines.append(part.notes ? "Slide \(part.slide) notes" : "Slide \(part.slide)")
            for paragraph in part.paragraphs {
                let name = paragraph.shapeName.isEmpty ? "-" : paragraph.shapeName
                var line = "  [\(paragraph.index)] \(paragraph.role.rawValue) · \(name): \(paragraph.text)"
                if !paragraph.editable {
                    line += "  (read-only: \(paragraph.reason ?? "unsupported"))"
                }
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 给 Agent/查看器的表格单元格清单（slide/table/row/col 与只读原因）。
    static func listing(_ parts: [PartTables]) -> String {
        var lines: [String] = []
        for part in parts {
            for table in part.tables {
                let whereText = part.notes
                    ? "Slide \(part.slide) notes table \(table.index)"
                    : "Slide \(part.slide) table \(table.index)"
                lines.append("\(whereText) (\(table.rows)x\(table.cols))")
                for cell in table.cells {
                    var line = "  [row \(cell.row), col \(cell.col)] \(cell.text)"
                    if !cell.editable {
                        line += "  (read-only: \(cell.reason ?? "unsupported"))"
                    }
                    lines.append(line)
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 通过 `ppt/slides/_rels/slideN.xml.rels` 找该幻灯片的备注页（备注页编号
    /// 不保证与幻灯片同号）。
    private static func notesPath(slide: Int, entries: [String], relsXML: String?) -> String? {
        guard entries.contains("ppt/slides/_rels/slide\(slide).xml.rels"),
              let xml = relsXML else { return nil }
        return notesPath(fromRelsXML: xml)
    }

    private static func notesPath(slide: Int, in dir: URL) -> String? {
        let relsURL = dir.appendingPathComponent("ppt/slides/_rels/slide\(slide).xml.rels")
        guard let xml = try? String(contentsOf: relsURL, encoding: .utf8) else { return nil }
        return notesPath(fromRelsXML: xml)
    }

    private static func notesPath(fromRelsXML xml: String) -> String? {
        let ns = xml as NSString
        guard let regex = try? NSRegularExpression(
            pattern: #"<Relationship\b[^>]*>"#) else { return nil }
        for match in regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            guard let type = attribute("Type", in: tag), type.hasSuffix("/notesSlide"),
                  let target = attribute("Target", in: tag) else { continue }
            return normalize(relativeTo: "ppt/slides", target: target)
        }
        return nil
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let ns = tag as NSString
        guard let regex = try? NSRegularExpression(
            pattern: #"\b\#(name)="([^"]*)""#),
            let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)),
            match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    private static func normalize(relativeTo base: String, target: String) -> String {
        var parts = base.split(separator: "/").map(String.init)
        for component in target.split(separator: "/").map(String.init) {
            if component == ".." {
                if !parts.isEmpty { parts.removeLast() }
            } else if component != "." {
                parts.append(component)
            }
        }
        return parts.joined(separator: "/")
    }
}
