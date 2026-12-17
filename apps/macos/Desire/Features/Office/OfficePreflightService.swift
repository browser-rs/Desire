import Foundation

/// 办公文件打开前兼容预检服务（v0.9.36 O-09）：只读 ZIP 部件/关键 XML，
/// 返回稳定 feature/report；不写文件、不返回正文内容。
@MainActor
enum OfficePreflightService {
    private static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func selectedXMLParts(kind: String, entries: [ArchiveKit.Entry]) -> [String] {
        var out: [String] = []
        for entry in entries where !entry.isDirectory {
            let lower = entry.path.lowercased()
            guard lower.hasSuffix(".xml") || lower.hasSuffix(".rels") else { continue }
            guard entry.sizeBytes > 0,
                  entry.sizeBytes <= Int64(OfficePreflightCore.maxXmlBytesPerPart) else { continue }
            guard ArchiveKit.unsafeMemberPath(entry.path) == nil else { continue }
            let wanted: Bool
            switch kind {
            case "docx":
                wanted = lower.hasPrefix("word/")
                    && (lower.contains("document") || lower.contains("header")
                        || lower.contains("footer") || lower.contains("comments")
                        || lower.hasSuffix(".rels"))
                    || lower.hasPrefix("_rels/")
            case "pptx":
                wanted = lower.hasPrefix("ppt/slides/")
                    || lower.hasPrefix("ppt/comments/")
                    || lower.hasPrefix("ppt/notesSlides/")
                    || lower.hasSuffix(".rels")
                    || lower.hasPrefix("_rels/")
            case "xlsx":
                wanted = lower.hasPrefix("xl/worksheets/")
                    || lower.hasSuffix(".rels")
                    || lower.hasPrefix("_rels/")
            default:
                wanted = lower.hasSuffix(".rels")
            }
            if wanted { out.append(entry.path) }
            if out.count >= OfficePreflightCore.maxXmlParts { break }
        }
        return out
    }

    static func inspect(path: String) -> [String: Any] {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            .standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              !isDir.boolValue else {
            return failure("not-found")
        }
        let ext = url.pathExtension.lowercased()
        if ["doc", "ppt", "xls"].contains(ext) {
            return failure("encrypted-or-legacy-format")
        }
        guard let kind = OfficePreflightCore.kind(forExtension: ext) else {
            return failure("invalid-kind")
        }
        if let magic = try? FileHandle(forReadingFrom: url).read(upToCount: 8),
           magic.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) {
            return failure("encrypted-or-legacy-format")
        }
        guard let entries = ArchiveKit.listZip(archiveURL: url) else {
            return failure("invalid-package")
        }
        let files = entries.filter { !$0.isDirectory }
        guard !files.isEmpty else { return failure("invalid-package") }
        let totalBytes = files.reduce(0) { $0 + max(0, Int($1.sizeBytes)) }
        var xmlByPart: [String: String] = [:]
        for part in selectedXMLParts(kind: kind, entries: files) {
            guard let data = ArchiveKit.read(archiveURL: url, entryPath: part),
                  data.count <= OfficePreflightCore.maxXmlBytesPerPart,
                  let text = String(data: data, encoding: .utf8) else { continue }
            xmlByPart[part] = text
        }
        let report = OfficePreflightCore.assess(OfficePreflightCore.Input(
            kind: kind, partNames: files.map(\.path),
            xmlByPart: xmlByPart, totalBytes: totalBytes))
        var out = report.bridgeJSON
        out["path"] = url.path
        out["readOnly"] = true
        out["sizeBytes"] = totalBytes
        out["summary"] = report.summary
        return out
    }
}
