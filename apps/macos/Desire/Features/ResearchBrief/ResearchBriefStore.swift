import Combine
import Foundation

/// 研究简报的落盘（v0.8.50）：`Application Support/Desire/ResearchBriefs/<id>/`，
/// 每条三个文件：`meta.json`（整份文档，含来源与分节）、`brief.md`（渲染结果，
/// 用户可直接打开）、`sources.json`（来源速查，便于外部脚本消费）。
@MainActor
final class ResearchBriefStore: ObservableObject {
    static let shared = ResearchBriefStore()

    @Published private(set) var briefs: [ResearchBriefDocument] = []

    nonisolated static var directory: URL {
        let base = StorageRoot.directory
            .appendingPathComponent("ResearchBriefs", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private nonisolated static func folder(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    init() {
        reload()
    }

    func reload() {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: Self.directory,
                                                        includingPropertiesForKeys: nil) else {
            briefs = []
            return
        }
        var loaded: [ResearchBriefDocument] = []
        for entry in entries where entry.hasDirectoryPath {
            let meta = entry.appendingPathComponent("meta.json")
            guard let data = try? Data(contentsOf: meta),
                  let document = try? JSONDecoder().decode(ResearchBriefDocument.self, from: data) else {
                continue
            }
            loaded.append(document)
        }
        briefs = loaded.sorted { $0.createdAt > $1.createdAt }
    }

    func document(id: UUID) -> ResearchBriefDocument? {
        briefs.first { $0.id == id }
    }

    /// 写三件套（meta/brief.md/sources.json）并做写后回读（v0.9.34 W-05）。
    /// 回读失配不伪报 ready：记录 `readback.ok=false`（调用方把状态置 failed）。
    @discardableResult
    func save(_ document: ResearchBriefDocument) -> ResearchReadback {
        let folder = Self.folder(document.id)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let markdown = ResearchBriefCore.render(document)
        var issues: [String] = []
        let metaURL = folder.appendingPathComponent("meta.json")
        let briefURL = folder.appendingPathComponent("brief.md")
        let sourcesURL = folder.appendingPathComponent("sources.json")
        let metaData = try? JSONEncoder().encode(document)
        let sourceData = try? JSONEncoder().encode(document.sources)
        do {
            if let metaData { try metaData.write(to: metaURL, options: .atomic) }
            else { issues.append("meta-encode-failed") }
            try markdown.write(to: briefURL, atomically: true, encoding: .utf8)
            if let sourceData { try sourceData.write(to: sourcesURL, options: .atomic) }
            else { issues.append("sources-encode-failed") }
        } catch {
            issues.append("write-failed")
        }
        // 回读比对
        if let readMeta = try? Data(contentsOf: metaURL),
           let decoded = try? JSONDecoder().decode(ResearchBriefDocument.self, from: readMeta) {
            if decoded.id != document.id { issues.append("id-mismatch") }
            if decoded.sources.count != document.sources.count { issues.append("source-count-mismatch") }
            if decoded.sections.count != document.sections.count { issues.append("section-count-mismatch") }
            if decoded.points.count != document.points.count { issues.append("point-count-mismatch") }
        } else {
            issues.append("meta-readback-failed")
        }
        if (try? String(contentsOf: briefURL, encoding: .utf8)) != markdown {
            issues.append("brief-readback-mismatch")
        }
        if let data = try? Data(contentsOf: sourcesURL),
           let decoded = try? JSONDecoder().decode([ResearchBriefSource].self, from: data) {
            if decoded != document.sources { issues.append("sources-readback-mismatch") }
        } else {
            issues.append("sources-readback-failed")
        }
        var final = document
        var readback = ResearchReadback(at: Date(), ok: issues.isEmpty, issues: issues)
        final.readback = readback
        if let data = try? JSONEncoder().encode(final) {
            try? data.write(to: metaURL, options: .atomic)
        }
        // 回读带 readback 标记的 meta，确认标记落盘。
        if let data = try? Data(contentsOf: metaURL),
           let decoded = try? JSONDecoder().decode(ResearchBriefDocument.self, from: data),
           decoded.readback?.ok == readback.ok {
            // 一致；保留 readback
        } else {
            readback.ok = false
            readback.issues.append("readback-marker-failed")
            final.readback = readback
            if let data = try? JSONEncoder().encode(final) {
                try? data.write(to: metaURL, options: .atomic)
            }
        }
        if let index = briefs.firstIndex(where: { $0.id == document.id }) {
            briefs[index] = final
        } else {
            briefs.insert(final, at: 0)
        }
        briefs.sort { $0.createdAt > $1.createdAt }
        return readback
    }

    @discardableResult
    func delete(id: UUID) -> Bool {
        try? FileManager.default.removeItem(at: Self.folder(id))
        briefs.removeAll { $0.id == id }
        return true
    }

    func markdownURL(id: UUID) -> URL {
        Self.folder(id).appendingPathComponent("brief.md")
    }

    /// 交付：复制渲染结果到 `~/Downloads/Research/<slug>.md`（冲突顺延）。
    @discardableResult
    func exportToDownloads(_ document: ResearchBriefDocument) -> URL? {
        let folder = StorageRoot.requiredDownloadsDirectory
            .appendingPathComponent("Research", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let markdown = ResearchBriefCore.render(document)
        var base = document.topic
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = "research" }
        var destination = folder.appendingPathComponent("\(base).md")
        var counter = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent("\(base)-\(counter).md")
            counter += 1
        }
        guard (try? markdown.write(to: destination, atomically: true, encoding: .utf8)) != nil else {
            return nil
        }
        return destination
    }
}
