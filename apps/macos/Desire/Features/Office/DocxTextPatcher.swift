import Foundation

/// docx 段落读写的 IO 层（v0.9.4 件 7-1）：解包 → 只替换 `word/document.xml`
/// → 重打包；其余部件（样式/图片/页眉/表格）原样保留。调用方负责 .bak。
nonisolated enum DocxTextPatcher {
    static func paragraphs(in file: URL) -> [DocxParagraphCore.Paragraph]? {
        guard let xml = documentXML(in: file) else { return nil }
        return DocxParagraphCore.paragraphs(in: xml)
    }

    /// 应用若干段落替换；返回成功应用的条数（不可编辑/越界的段落跳过）。
    static func update(file: URL, edits: [(paragraph: Int, text: String)]) -> Int? {
        guard !edits.isEmpty else { return 0 }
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
        let part = dir.appendingPathComponent("word/document.xml")
        guard let data = try? Data(contentsOf: part),
              let original = String(data: data, encoding: .utf8) else { return nil }
        var xml = original
        var applied = 0
        // 从后往前替换：段落在原 XML 中的偏移不受后面的编辑影响。
        for edit in edits.sorted(by: { $0.paragraph > $1.paragraph }) {
            if let updated = DocxParagraphCore.replacing(xml: xml, index: edit.paragraph,
                                                         text: edit.text) {
                xml = updated
                applied += 1
            }
        }
        guard applied > 0 else { return 0 }
        do {
            try xml.write(to: part, atomically: true, encoding: .utf8)
        } catch {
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

    private static func documentXML(in file: URL) -> String? {
        guard let result = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-p", file.path, "word/document.xml"], timeout: 30,
            captureStdout: true),
            result.status == 0 else { return nil }
        return String(data: result.stdout, encoding: .utf8)
    }
}
