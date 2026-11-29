import Combine
import Foundation
import PDFKit

/// **文档翻译 Job**（v0.8.87 批 3）：txt/md/html/pdf/epub → 端上逐段翻译 →
/// Markdown 译稿。长任务不阻塞 Agent 回合：`start` 立刻返回任务 id，完成/失败
/// 由 `jobs` 发布（桥 `GET /translate/jobs` 与 `listTranslationJobs` 工具读取）。
@MainActor
final class DocumentTranslationStore: ObservableObject {
    static let shared = DocumentTranslationStore()

    struct Job: Identifiable, Equatable {
        let id: UUID
        let sourcePath: String
        var outputPath: String
        /// running | done | failed
        var status: String
        var doneChunks: Int
        var totalChunks: Int
        var error: String
        let startedAt: Date
    }

    @Published private(set) var jobs: [Job] = []

    /// 上限：400 段 × ~1200 字符；超限明确报错（分批/定时留后续）。
    nonisolated static let maxChunks = 400
    nonisolated static let chunkChars = 1200

    private init() {}

    func job(id: String) -> Job? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        return jobs.first { $0.id == uuid }
    }

    /// 启动任务，立刻返回 id（提取/翻译都在后台 Task）。
    @discardableResult
    func start(path: URL, output: URL? = nil, target: String? = nil) -> String {
        let id = UUID()
        let outputURL = output ?? Self.defaultOutput(for: path)
        jobs.insert(Job(id: id, sourcePath: path.path, outputPath: outputURL.path,
                        status: "running", doneChunks: 0, totalChunks: 0,
                        error: "", startedAt: Date()), at: 0)
        Task { @MainActor in
            do {
                let extracted = try await Self.extract(path: path)
                let chunks = Self.chunks(extracted.text)
                guard chunks.isEmpty == false else {
                    throw Failure.emptyDocument
                }
                guard chunks.count <= Self.maxChunks else {
                    throw Failure.tooLarge(chunks.count)
                }
                self.update(id) { $0.totalChunks = chunks.count }
                var pieces: [String] = ["# \(extracted.title)", ""]
                for (index, chunk) in chunks.enumerated() {
                    let translated = try await SystemTextTranslationService.shared
                        .translate(chunk, target: target)
                    pieces.append(translated)
                    pieces.append("")
                    self.update(id) { $0.doneChunks = index + 1 }
                }
                try FileManager.default.createDirectory(
                    at: outputURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                try pieces.joined(separator: "\n").write(to: outputURL,
                                                         atomically: true,
                                                         encoding: .utf8)
                self.update(id) {
                    $0.status = "done"
                    $0.outputPath = outputURL.path
                }
            } catch {
                self.update(id) {
                    $0.status = "failed"
                    $0.error = error.localizedDescription
                }
            }
        }
        return id.uuidString
    }

    enum Failure: LocalizedError {
        case unsupportedFormat(String)
        case emptyDocument
        case tooLarge(Int)

        var errorDescription: String? {
            switch self {
            case .unsupportedFormat(let ext):
                return "Unsupported document format '.\(ext)' — use txt, md, html, pdf or epub"
            case .emptyDocument:
                return "The document has no readable text"
            case .tooLarge(let chunks):
                return "Document is too large (\(chunks) chunks; limit \(DocumentTranslationStore.maxChunks))"
            }
        }
    }

    struct Extracted: Sendable {
        var title: String
        var text: String
    }

    private func update(_ id: UUID, _ change: (inout Job) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
    }

    static func defaultOutput(for source: URL) -> URL {
        let base = source.deletingPathExtension().lastPathComponent
        return source.deletingLastPathComponent()
            .appendingPathComponent("\(base).translated.md")
    }

    // MARK: - 文本提取

    nonisolated static func extract(path: URL) async throws -> Extracted {
        let ext = path.pathExtension.lowercased()
        switch ext {
        case "txt", "md", "markdown", "html", "htm":
            return try await Task.detached(priority: .userInitiated) {
                let data = try Data(contentsOf: path)
                let raw = EbookCore.decodeTXT(data) ?? ""
                let text = (ext == "html" || ext == "htm")
                    ? EbookSearchCore.plainText(fromHTML: raw) : raw
                guard text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                    throw Failure.emptyDocument
                }
                return Extracted(title: path.deletingPathExtension().lastPathComponent,
                                 text: text)
            }.value
        case "pdf":
            return try await Task.detached(priority: .userInitiated) {
                guard let document = PDFDocument(url: path) else {
                    throw Failure.unsupportedFormat(ext)
                }
                var pages: [String] = []
                for index in 0..<document.pageCount {
                    pages.append(document.page(at: index)?.string ?? "")
                }
                let text = pages.joined(separator: "\n")
                guard text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                    throw Failure.emptyDocument
                }
                return Extracted(title: document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
                                    ?? path.deletingPathExtension().lastPathComponent,
                                 text: text)
            }.value
        case "epub":
            return try await extractEPUB(path: path)
        default:
            throw Failure.unsupportedFormat(ext)
        }
    }

    private nonisolated static func extractEPUB(path: URL) async throws -> Extracted {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("desire-translate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        _ = try await ArchiveEngine.extract(archive: path, to: temp)
        let container = temp.appendingPathComponent("META-INF/container.xml")
        guard let containerData = try? Data(contentsOf: container),
              let rootfile = EbookCore.rootfilePath(container: containerData),
              let opfData = try? Data(contentsOf: temp.appendingPathComponent(rootfile)),
              let package = EbookCore.parseOPF(opfData, opfPath: rootfile) else {
            throw Failure.unsupportedFormat("epub")
        }
        var texts: [String] = []
        for chapter in package.chapters {
            let url = temp.appendingPathComponent(chapter.href)
            guard let data = try? Data(contentsOf: url) else { continue }
            let html = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1) ?? ""
            let text = EbookSearchCore.plainText(fromHTML: html)
            if text.isEmpty == false { texts.append(text) }
        }
        let joined = texts.joined(separator: "\n\n")
        guard joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw Failure.emptyDocument
        }
        return Extracted(title: path.deletingPathExtension().lastPathComponent,
                         text: joined)
    }

    /// 按空行分段，打包到 ≤ chunkChars；超长段按句末标点再切。
    nonisolated static func chunks(_ text: String) -> [String] {
        var paragraphs: [String] = []
        for block in text.components(separatedBy: "\n\n") {
            let trimmed = block.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.isEmpty == false else { continue }
            if trimmed.count <= chunkChars {
                paragraphs.append(trimmed)
                continue
            }
            var remaining = trimmed[...]
            while remaining.isEmpty == false {
                let take = remaining.prefix(chunkChars)
                let cut: Int
                if take.count < chunkChars {
                    cut = take.count
                } else if let last = take.lastIndex(where: { "。！？.!?".contains($0) }) {
                    cut = take.distance(from: take.startIndex, to: last) + 1
                } else {
                    cut = chunkChars
                }
                paragraphs.append(String(remaining.prefix(cut)))
                remaining = remaining.dropFirst(cut)
            }
        }
        var out: [String] = []
        var current = ""
        for paragraph in paragraphs {
            if current.isEmpty {
                current = paragraph
            } else if current.count + paragraph.count + 2 <= chunkChars {
                current += "\n\n" + paragraph
            } else {
                out.append(current)
                current = paragraph
            }
        }
        if current.isEmpty == false { out.append(current) }
        return out
    }
}
