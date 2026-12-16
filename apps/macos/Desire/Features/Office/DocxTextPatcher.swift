import Foundation

/// docx 段落读写的 IO 层（v0.9.4 件 7-1；v0.9.10 ⑦-1 扩页眉页脚）：
/// 解包 → 按 part 只替换目标段落 → 重打包；其余部件（样式/图片/表格）原样保留。
/// 调用方负责 `.bak`。支持正文 + `word/headerN.xml` / `word/footerN.xml`；
/// 只改已有 part 的文字，不新增/删除页眉页脚、不改 section 关系。
nonisolated enum DocxTextPatcher {
    /// 稳定 part id（Agent/桥/UI 共用）：body | header1 | footer1…
    struct PartParagraphs: Equatable {
        var part: String
        var paragraphs: [DocxParagraphCore.Paragraph]

        var label: String { DocxTextPatcher.label(for: part) }
    }

    struct PartEdit: Equatable {
        var part: String
        var paragraph: Int
        var text: String
    }

    struct CellEdit: Equatable {
        var table: Int
        var row: Int
        var column: Int
        var text: String
    }

    static func parts(in file: URL) -> [PartParagraphs]? {
        guard let entries = zipEntries(file) else { return nil }
        var ids: [String] = ["body"]
        ids += partIDs(in: entries, prefix: "header")
        ids += partIDs(in: entries, prefix: "footer")
        var out: [PartParagraphs] = []
        for id in ids {
            guard let xml = partXML(file, path: path(for: id)) else { continue }
            let paragraphs = DocxParagraphCore.paragraphs(in: xml)
            out.append(PartParagraphs(part: id, paragraphs: paragraphs))
        }
        return out
    }

    /// 正文表格结构（v0.9.11 ⑦-1）：只读解析；编辑走 `update(cellEdits:)`。
    static func tables(in file: URL) -> [DocxTableCore.Table] {
        guard let xml = partXML(file, path: path(for: "body")) else { return [] }
        return DocxTableCore.tables(in: xml)
    }

    /// 应用正文单元格 + 段落编辑（一次解包/重打包；调用方负责 `.bak`）。
    static func update(file: URL, partEdits: [PartEdit],
                       cellEdits: [CellEdit],
                       trackChanges: Bool = false,
                       author: String = "Desire") -> Int? {
        var all = partEdits
        if !cellEdits.isEmpty, !trackChanges,
           let xml = partXML(file, path: path(for: "body")) {
            let tables = DocxTableCore.tables(in: xml)
            for edit in cellEdits {
                guard tables.indices.contains(edit.table),
                      tables[edit.table].rows.indices.contains(edit.row),
                      tables[edit.table].rows[edit.row].cells.indices.contains(edit.column) else {
                    continue
                }
                let cell = tables[edit.table].rows[edit.row].cells[edit.column]
                guard cell.editable, let paragraph = cell.paragraphIndex else { continue }
                all.append(PartEdit(part: "body", paragraph: paragraph, text: edit.text))
            }
        }
        guard !all.isEmpty else { return 0 }
        return update(file: file, partEdits: all,
                      trackChanges: trackChanges, author: author)
    }

    /// 应用正文表格单元格编辑；单元格必须可编辑且有段落索引。
    static func update(file: URL, cellEdits: [CellEdit]) -> Int? {
        update(file: file, partEdits: [], cellEdits: cellEdits)
    }

    /// 正文兼容入口（旧 UI/工具）：只改 `word/document.xml`。
    static func paragraphs(in file: URL) -> [DocxParagraphCore.Paragraph]? {
        guard let xml = partXML(file, path: path(for: "body")) else { return nil }
        return DocxParagraphCore.paragraphs(in: xml)
    }

    static func update(file: URL, edits: [(paragraph: Int, text: String)]) -> Int? {
        update(file: file, partEdits: edits.map {
            PartEdit(part: "body", paragraph: $0.paragraph, text: $0.text)
        })
    }

    /// 应用跨 part 的编辑；返回成功应用的条数。不可编辑/越界跳过。
    static func update(file: URL, partEdits: [PartEdit],
                       trackChanges: Bool = false,
                       author: String = "Desire") -> Int? {
        guard !partEdits.isEmpty else { return 0 }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("docx-edit-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else {
            return nil
        }
        guard let unzip = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", "-o", file.path, "-d", dir.path], timeout: 30),
            unzip.status == 0 else { return nil }

        var grouped: [String: [PartEdit]] = [:]
        for edit in partEdits {
            grouped[edit.part, default: []].append(edit)
        }
        var applied = 0
        for (part, edits) in grouped {
            let url = dir.appendingPathComponent(path(for: part))
            guard let data = try? Data(contentsOf: url),
                  let original = String(data: data, encoding: .utf8) else { continue }
            var xml = original
            // 从后往前替换：前面的段落偏移不受后面编辑影响。
            if trackChanges {
                var nextID = DocxTrackChangesCore.nextRevisionID(in: xml)
                for edit in edits.sorted(by: { $0.paragraph > $1.paragraph }) {
                    if let result = DocxTrackChangesCore.trackedReplacement(
                        xml: xml, index: edit.paragraph, text: edit.text,
                        author: author, startID: nextID) {
                        xml = result.xml
                        nextID = max(nextID,
                                     (result.insertedID ?? nextID - 1) + 1)
                        applied += 1
                    }
                }
            } else {
                for edit in edits.sorted(by: { $0.paragraph > $1.paragraph }) {
                    if let updated = DocxParagraphCore.replacing(
                        xml: xml, index: edit.paragraph, text: edit.text) {
                        xml = updated
                        applied += 1
                    }
                }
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

        let out = fm.temporaryDirectory.appendingPathComponent("docx-out-\(UUID().uuidString).docx")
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
                arguments: ["-t", "-q", out.path], timeout: 30, discardStdout: true),
              test.status == 0 else { return nil }
        do {
            if fm.fileExists(atPath: file.path) {
                _ = try fm.replaceItemAt(file, withItemAt: out)
            } else {
                try fm.copyItem(at: out, to: file)
            }
        } catch {
            return nil
        }
        return applied
    }

    /// 词句级格式（v0.9.21 ⑦-2）：在第 N 段的第 occurrence 次出现的 text 上拆 run、
    /// 加/去粗体 / 斜体 / 下划线。返回改写的 run 数（0 = 幂等、文件没动）。调用方负责
    /// `.bak`；重打包后 `unzip -t` 校验。
    static func formatRuns(file: URL, part: String = "body", paragraph: Int,
                           text: String, occurrence: Int = 1,
                           format: DocxRunFormatCore.RunFormat, on: Bool) -> Int? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("docx-format-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let unzip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-q", "-o", file.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else { return nil }
        let url = dir.appendingPathComponent(path(for: part))
        guard let data = try? Data(contentsOf: url),
              let original = String(data: data, encoding: .utf8),
              let outcome = DocxRunFormatCore.applying(
                xml: original, paragraphIndex: paragraph, text: text,
                occurrence: occurrence, format: format, on: on) else { return nil }
        guard outcome.changedRuns > 0 else { return 0 }
        guard (try? outcome.xml.write(to: url, atomically: true, encoding: .utf8)) != nil else {
            return nil
        }
        let out = fm.temporaryDirectory.appendingPathComponent("docx-out-\(UUID().uuidString).docx")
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
                arguments: ["-t", "-q", out.path], timeout: 30, discardStdout: true),
              test.status == 0 else { return nil }
        do {
            _ = try fm.replaceItemAt(file, withItemAt: out)
        } catch {
            return nil
        }
        return outcome.changedRuns
    }

    // MARK: - 批注写入（v0.9.14 ⑦-1）

    struct CommentWriteResult: Equatable {
        var id: Int
        var paragraphIndex: Int
    }

    /// 在指定段落上新增批注：正文锚点 + `comments.xml` + rels/Content-Types。
    /// 调用方负责 `.bak`；复杂修订/嵌套内容不拦（只插锚点）。
    static func addComment(file: URL, paragraphIndex: Int,
                           author: String, text: String) -> Result<CommentWriteResult, TableIOError> {
        guard paragraphIndex >= 0, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.editFailure("paragraph and comment text are required"))
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("docx-comment-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let unzip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-q", "-o", file.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else { return .failure(.ioFailure) }

        let documentURL = dir.appendingPathComponent("word/document.xml")
        let commentsURL = dir.appendingPathComponent("word/comments.xml")
        guard let documentData = try? Data(contentsOf: documentURL),
              let documentXML = String(data: documentData, encoding: .utf8) else {
            return .failure(.ioFailure)
        }
        let existingComments = (try? String(contentsOf: commentsURL, encoding: .utf8))
        let id = DocxCommentCore.nextID(inCommentsXML: existingComments)
        guard let updatedDocument = DocxCommentCore.insertAnchors(
            documentXML: documentXML, paragraphIndex: paragraphIndex, commentID: id) else {
            return .failure(.editFailure("paragraph \(paragraphIndex) was not found or already has this comment"))
        }
        let draft = DocxCommentDraft(author: author, date: DocxCommentCore.dateString(),
                                     text: text)
        guard let updatedComments = DocxCommentCore.appending(
            [(id: id, draft: draft)], toCommentsXML: existingComments) else {
            return .failure(.editFailure("comments.xml is not a readable comments part"))
        }
        do {
            try updatedDocument.write(to: documentURL, atomically: true, encoding: .utf8)
            try updatedComments.write(to: commentsURL, atomically: true, encoding: .utf8)
            try ensureCommentsRelationship(in: dir)
            try ensureCommentsContentType(in: dir)
        } catch {
            return .failure(.ioFailure)
        }
        guard repack(dir: dir, to: file) else { return .failure(.ioFailure) }
        return .success(CommentWriteResult(id: id, paragraphIndex: paragraphIndex))
    }

    /// 删除自己新增的批注（id 来自 `addComment`）。返回是否删掉了内容。
    static func deleteComment(file: URL, id: Int) -> Result<Bool, TableIOError> {
        guard id >= 0 else { return .failure(.editFailure("invalid comment id")) }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("docx-comment-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let unzip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-q", "-o", file.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else { return .failure(.ioFailure) }

        let documentURL = dir.appendingPathComponent("word/document.xml")
        let commentsURL = dir.appendingPathComponent("word/comments.xml")
        var changed = false
        if let data = try? Data(contentsOf: documentURL),
           let xml = String(data: data, encoding: .utf8) {
            var updated = xml
            for pattern in [
                #"<w:commentRangeStart w:id="\#(id)"/>"#,
                #"<w:commentRangeEnd w:id="\#(id)"/>"#,
                #"<w:r>\s*<w:commentReference w:id="\#(id)"/>\s*</w:r>"#,
                #"<w:commentReference w:id="\#(id)"/>"#,
            ] {
                updated = updated.replacingOccurrences(
                    of: pattern, with: "", options: .regularExpression)
            }
            if updated != xml {
                try? updated.write(to: documentURL, atomically: true, encoding: .utf8)
                changed = true
            }
        }
        var removedParaID: String?
        if let data = try? Data(contentsOf: commentsURL),
           let xml = String(data: data, encoding: .utf8) {
            removedParaID = DocxCommentThreadCore.paraID(inCommentsXML: xml, commentID: id)
            let pattern = #"(?s)<w:comment\b[^>]*w:id="\#(id)"[^>]*>.*?</w:comment>"#
            let updated = xml.replacingOccurrences(
                of: pattern, with: "", options: .regularExpression)
            if updated != xml {
                try? updated.write(to: commentsURL, atomically: true, encoding: .utf8)
                changed = true
            }
        }
        if let paraID = removedParaID {
            let extendedURL = dir.appendingPathComponent("word/commentsExtended.xml")
            if let data = try? Data(contentsOf: extendedURL),
               let xml = String(data: data, encoding: .utf8) {
                let result = DocxCommentThreadCore.removing(
                    paraID: paraID, fromExtendedXML: xml)
                if result.1, let updated = result.0 {
                    try? updated.write(to: extendedURL, atomically: true, encoding: .utf8)
                    changed = true
                }
            }
        }
        guard changed else { return .success(false) }
        guard repack(dir: dir, to: file) else { return .failure(.ioFailure) }
        return .success(true)
    }

    struct ReplyResult: Equatable {
        var id: Int
        var paraID: String
        var parentCommentID: Int
    }

    /// 回复已有批注：父批注补 paraId，回复写 comments.xml + commentsExtended。
    static func addReply(file: URL, commentID: Int, author: String,
                         text: String) -> Result<ReplyResult, TableIOError> {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.editFailure("comment text is required"))
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("docx-reply-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let unzip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-q", "-o", file.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else { return .failure(.ioFailure) }

        let commentsURL = dir.appendingPathComponent("word/comments.xml")
        let extendedURL = dir.appendingPathComponent("word/commentsExtended.xml")
        guard let data = try? Data(contentsOf: commentsURL),
              var comments = String(data: data, encoding: .utf8) else {
            return .failure(.ioFailure)
        }
        let existingExtended = (try? String(contentsOf: extendedURL, encoding: .utf8))
        var existingParas = Set(DocxCommentThreadCore.parseExtended(existingExtended).keys)
        let parentPara: String
        if let existing = DocxCommentThreadCore.paraID(inCommentsXML: comments,
                                                       commentID: commentID) {
            parentPara = existing.uppercased()
            existingParas.insert(parentPara)
        } else {
            parentPara = DocxCommentThreadCore.nextParaID(existing: existingParas)
            guard let updated = DocxCommentThreadCore.ensureParaID(
                inCommentsXML: comments, commentID: commentID, paraID: parentPara) else {
                return .failure(.editFailure("parent comment \(commentID) was not found"))
            }
            comments = updated
        }
        let replyID = DocxCommentCore.nextID(inCommentsXML: comments)
        let replyPara = DocxCommentThreadCore.nextParaID(existing: existingParas)
        let draft = DocxCommentDraft(author: author, date: DocxCommentCore.dateString(),
                                     text: text)
        let reply = DocxCommentCore.commentXML(id: replyID, draft: draft,
                                               paraID: replyPara)
        guard let close = comments.range(of: "</w:comments>") else {
            return .failure(.editFailure("comments.xml has no root"))
        }
        comments.insert(contentsOf: reply, at: close.lowerBound)
        guard let extended = DocxCommentThreadCore.appending(
            [.init(paraID: replyPara, parentID: parentPara)],
            toExtendedXML: existingExtended) else {
            return .failure(.editFailure("commentsExtended.xml is not readable"))
        }
        do {
            try comments.write(to: commentsURL, atomically: true, encoding: .utf8)
            try extended.write(to: extendedURL, atomically: true, encoding: .utf8)
            try ensureCommentsExtendedRelationship(in: dir)
            try ensureCommentsExtendedContentType(in: dir)
        } catch {
            return .failure(.ioFailure)
        }
        guard repack(dir: dir, to: file) else { return .failure(.ioFailure) }
        return .success(ReplyResult(id: replyID, paraID: replyPara,
                                    parentCommentID: commentID))
    }

    private static func ensureCommentsExtendedRelationship(in dir: URL) throws {
        let relsURL = dir.appendingPathComponent("word/_rels/document.xml.rels")
        var xml = (try? String(contentsOf: relsURL, encoding: .utf8)) ?? """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"></Relationships>
            """
        guard !xml.contains("relationships/commentsExtended") else { return }
        let existing = try NSRegularExpression(pattern: #"Id="rId([0-9]+)""#)
        let ns = xml as NSString
        let maxID = existing.matches(in: xml, range: NSRange(location: 0, length: ns.length))
            .compactMap { match -> Int? in
                guard let range = Range(match.range(at: 1), in: xml) else { return nil }
                return Int(xml[range])
            }.max() ?? 0
        let relationship = #"<Relationship Id="rId\#(maxID + 1)" Type="http://schemas.microsoft.com/office/2011/relationships/commentsExtended" Target="commentsExtended.xml"/>"#
        guard let close = xml.range(of: "</Relationships>") else {
            throw TableIOError.ioFailure
        }
        xml.insert(contentsOf: relationship, at: close.lowerBound)
        // 极简 docx（夹具/导出器产物）可能整份缺 `word/_rels/`——写前补目录。
        try FileManager.default.createDirectory(
            at: relsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try xml.write(to: relsURL, atomically: true, encoding: .utf8)
    }

    private static func ensureCommentsExtendedContentType(in dir: URL) throws {
        let typesURL = dir.appendingPathComponent("[Content_Types].xml")
        guard var xml = try? String(contentsOf: typesURL, encoding: .utf8) else {
            throw TableIOError.ioFailure
        }
        guard !xml.contains("/word/commentsExtended.xml") else { return }
        let override = #"<Override PartName="/word/commentsExtended.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.commentsExtended+xml"/>"#
        guard let close = xml.range(of: "</Types>") else {
            throw TableIOError.ioFailure
        }
        xml.insert(contentsOf: override, at: close.lowerBound)
        try xml.write(to: typesURL, atomically: true, encoding: .utf8)
    }

    private static func ensureCommentsRelationship(in dir: URL) throws {
        let relsURL = dir.appendingPathComponent("word/_rels/document.xml.rels")
        var xml = (try? String(contentsOf: relsURL, encoding: .utf8)) ?? """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"></Relationships>
            """
        // 精确匹配 comments 关系：`"relationships/comments"` 也会命中
        // commentsExtended（v0.9.19 F12）。
        guard !xml.contains("/relationships/comments\"") else { return }
        let existing = try NSRegularExpression(pattern: #"Id="rId([0-9]+)""#)
        let ns = xml as NSString
        let maxID = existing.matches(in: xml, range: NSRange(location: 0, length: ns.length))
            .compactMap { match -> Int? in
                guard let range = Range(match.range(at: 1), in: xml) else { return nil }
                return Int(xml[range])
            }.max() ?? 0
        let relationship = #"<Relationship Id="rId\#(maxID + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments" Target="comments.xml"/>"#
        guard let close = xml.range(of: "</Relationships>") else {
            throw TableIOError.ioFailure
        }
        xml.insert(contentsOf: relationship, at: close.lowerBound)
        // 极简 docx（夹具/导出器产物）可能整份缺 `word/_rels/`——写前补目录。
        try FileManager.default.createDirectory(
            at: relsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try xml.write(to: relsURL, atomically: true, encoding: .utf8)
    }

    private static func ensureCommentsContentType(in dir: URL) throws {
        let typesURL = dir.appendingPathComponent("[Content_Types].xml")
        guard var xml = try? String(contentsOf: typesURL, encoding: .utf8) else {
            throw TableIOError.ioFailure
        }
        guard !xml.contains("/word/comments.xml") else { return }
        let override = #"<Override PartName="/word/comments.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"/>"#
        guard let close = xml.range(of: "</Types>") else {
            throw TableIOError.ioFailure
        }
        xml.insert(contentsOf: override, at: close.lowerBound)
        try xml.write(to: typesURL, atomically: true, encoding: .utf8)
    }

    private static func repack(dir: URL, to file: URL) -> Bool {
        let fm = FileManager.default
        let out = fm.temporaryDirectory.appendingPathComponent("docx-out-\(UUID().uuidString).docx")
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
                arguments: ["-t", "-q", out.path], timeout: 30, discardStdout: true),
              test.status == 0 else { return false }
        do {
            if fm.fileExists(atPath: file.path) {
                _ = try fm.replaceItemAt(file, withItemAt: out)
            } else {
                try fm.copyItem(at: out, to: file)
            }
            return true
        } catch {
            return false
        }
    }

    static func listing(_ parts: [PartParagraphs]) -> String {
        var lines: [String] = []
        for part in parts {
            lines.append(part.label)
            for paragraph in part.paragraphs {
                var line = "  [\(paragraph.index)] \(paragraph.text)"
                if paragraph.isTextBox {
                    line += "  (text box)"
                }
                if !paragraph.editable {
                    line += "  (read-only: \(paragraph.reason ?? "unsupported"))"
                }
                if let instruction = paragraph.fieldInstruction {
                    line += "  (field: \(instruction))"
                }
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n")
    }

    static func label(for part: String) -> String {
        switch part {
        case "body": return "Body"
        case let value where value.hasPrefix("header"):
            return "Header \(value.dropFirst("header".count))"
        case let value where value.hasPrefix("footer"):
            return "Footer \(value.dropFirst("footer".count))"
        default: return part
        }
    }

    static func path(for part: String) -> String {
        switch part {
        case "body": return "word/document.xml"
        case let value where value.hasPrefix("header"),
             let value where value.hasPrefix("footer"):
            return "word/\(value).xml"
        default: return part
        }
    }

    // MARK: - zip 读取

    private static func partIDs(in entries: [String], prefix: String) -> [String] {
        entries.compactMap { entry -> (Int, String)? in
            let name = "word/\(prefix)"
            guard entry.hasPrefix(name), entry.hasSuffix(".xml"),
                  !entry.contains("/_rels/") else { return nil }
            let suffix = entry.dropFirst(name.count).dropLast(4)
            guard let number = Int(suffix), number > 0 else { return nil }
            return (number, "\(prefix)\(number)")
        }
        .sorted { $0.0 < $1.0 }
        .map(\.1)
    }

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
}

extension DocxTextPatcher {
    enum TableIOError: Error, LocalizedError {
        case ioFailure
        case editFailure(String)
        var errorDescription: String? {
            switch self {
            case .ioFailure: return "Could not read/write this .docx."
            case .editFailure(let reason): return reason
            }
        }
    }

    /// 对一个表连续应用结构操作；一次解包/重打包。调用方负责 `.bak`。
    static func editTables(file: URL, tableIndex: Int,
                           operations: [DocxTableEditCore.Operation]) -> Result<Int, TableIOError> {
        guard !operations.isEmpty else { return .success(0) }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("docx-table-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let unzip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-q", "-o", file.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else { return .failure(.ioFailure) }
        let bodyURL = dir.appendingPathComponent(path(for: "body"))
        guard let data = try? Data(contentsOf: bodyURL),
              let original = String(data: data, encoding: .utf8) else {
            return .failure(.ioFailure)
        }
        var xml = original
        var applied = 0
        for operation in operations {
            switch DocxTableEditCore.apply(xml: xml, tableIndex: tableIndex,
                                           operation: operation) {
            case .success(let updated):
                xml = updated
                applied += 1
            case .failure(let error):
                return .failure(.editFailure(error.localizedDescription))
            }
        }
        guard applied > 0 else { return .success(0) }
        do {
            try xml.write(to: bodyURL, atomically: true, encoding: .utf8)
        } catch {
            return .failure(.ioFailure)
        }
        let out = fm.temporaryDirectory.appendingPathComponent("docx-table-out-\(UUID().uuidString).docx")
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
                arguments: ["-t", "-q", out.path], timeout: 30, discardStdout: true),
              test.status == 0 else { return .failure(.ioFailure) }
        do {
            if fm.fileExists(atPath: file.path) {
                _ = try fm.replaceItemAt(file, withItemAt: out)
            } else {
                try fm.copyItem(at: out, to: file)
            }
        } catch {
            return .failure(.ioFailure)
        }
        return .success(applied)
    }
}

extension DocxTextPatcher {
    enum RevisionAction: String {
        case accept
        case reject
    }

    static func revisions(in file: URL) -> [DocxRevision] {
        guard let xml = partXML(file, path: path(for: "body")) else { return [] }
        return DocxRevisionCore.parseRevisions(xml)
    }

    static func comments(in file: URL) -> [DocxComment] {
        guard let document = partXML(file, path: path(for: "body")) else { return [] }
        let comments = partXML(file, path: "word/comments.xml") ?? ""
        let extended = partXML(file, path: "word/commentsExtended.xml")
        return DocxRevisionCore.parseComments(commentsXML: comments,
                                              documentXML: document,
                                              commentsExtendedXML: extended)
    }

    /// 接受/拒绝简单修订；调用方负责 `.bak`。一次解包/重打包，未编辑部件保留。
    static func editRevisions(file: URL, action: RevisionAction,
                              ids: [String]? = nil) -> Result<DocxRevisionCore.ApplyResult, TableIOError> {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("docx-rev-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let unzip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-q", "-o", file.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else { return .failure(.ioFailure) }
        let bodyURL = dir.appendingPathComponent(path(for: "body"))
        guard let data = try? Data(contentsOf: bodyURL),
              let original = String(data: data, encoding: .utf8) else {
            return .failure(.ioFailure)
        }
        let idSet = ids.map(Set.init)
        let result = action == .accept
            ? DocxRevisionCore.accept(original, ids: idSet)
            : DocxRevisionCore.reject(original, ids: idSet)
        guard result.applied > 0 else { return .success(result) }
        do {
            try result.xml.write(to: bodyURL, atomically: true, encoding: .utf8)
        } catch {
            return .failure(.ioFailure)
        }
        let out = fm.temporaryDirectory.appendingPathComponent("docx-rev-out-\(UUID().uuidString).docx")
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
                arguments: ["-t", "-q", out.path], timeout: 30, discardStdout: true),
              test.status == 0 else { return .failure(.ioFailure) }
        do {
            if fm.fileExists(atPath: file.path) {
                _ = try fm.replaceItemAt(file, withItemAt: out)
            } else {
                try fm.copyItem(at: out, to: file)
            }
        } catch {
            return .failure(.ioFailure)
        }
        return .success(result)
    }
}

extension DocxTextPatcher {
    /// 正文段落插入/删除（v0.9.24 ⑦-2）：一次解包/重打包，索引按调用前原文；
    /// 任一操作不可行整批拒绝（不半改）。调用方负责 `.bak`。
    static func editParagraphs(file: URL, ops: [DocxParagraphCore.ParagraphOp])
        -> Result<Int, TableIOError> {
        guard !ops.isEmpty else { return .success(0) }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("docx-para-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              let unzip = try? ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/unzip"),
                arguments: ["-q", "-o", file.path, "-d", dir.path], timeout: 30),
              unzip.status == 0 else { return .failure(.ioFailure) }
        let bodyURL = dir.appendingPathComponent(path(for: "body"))
        guard let data = try? Data(contentsOf: bodyURL),
              let original = String(data: data, encoding: .utf8) else {
            return .failure(.ioFailure)
        }
        let outcome: DocxParagraphCore.ApplyOutcome
        switch DocxParagraphCore.applying(xml: original, ops: ops) {
        case .success(let value): outcome = value
        case .failure(let error): return .failure(.editFailure(error.message))
        }
        guard outcome.applied > 0 else { return .success(0) }
        do {
            try outcome.xml.write(to: bodyURL, atomically: true, encoding: .utf8)
        } catch {
            return .failure(.ioFailure)
        }
        let out = fm.temporaryDirectory.appendingPathComponent("docx-para-out-\(UUID().uuidString).docx")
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
                arguments: ["-t", "-q", out.path], timeout: 30, discardStdout: true),
              test.status == 0 else { return .failure(.ioFailure) }
        do {
            if fm.fileExists(atPath: file.path) {
                _ = try fm.replaceItemAt(file, withItemAt: out)
            } else {
                try fm.copyItem(at: out, to: file)
            }
        } catch {
            return .failure(.ioFailure)
        }
        return .success(outcome.applied)
    }
}
