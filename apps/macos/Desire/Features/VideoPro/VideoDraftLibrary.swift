import Combine
import Foundation

/// VideoPro 本地草稿清单/索引服务（v0.9.52 V-24）。
///
/// 草稿文件仍是 `StorageRoot/VideoProDrafts/<hash>.dtl`；索引只是旁路元数据
/// （keyHash → sourceKey/title/projectPath/modified，损坏可忽略/重建）。
/// 只读写本地草稿目录，不含工程正文对外（桥只返回元数据）。
@MainActor
final class VideoDraftLibrary: ObservableObject {
    static let shared = VideoDraftLibrary()

    @Published private(set) var items: [VideoDraftIndexCore.DraftItem] = []

    private static let indexFileName = "index.json"
    private static var indexURL: URL {
        VideoEditorDraft.directory.appendingPathComponent(indexFileName)
    }

    private var indexEntries: [VideoDraftIndexCore.Entry] = []

    private init() {
        indexEntries = loadIndex()
    }

    // MARK: - Index

    private static func loadIndexAtInit() -> [VideoDraftIndexCore.Entry] {
        guard let data = try? Data(contentsOf: indexURL),
              let file = VideoDraftIndexCore.decode(data) else { return [] }
        return file.entries
    }

    private func loadIndex() -> [VideoDraftIndexCore.Entry] {
        Self.loadIndexAtInit()
    }

    private func persistIndex() {
        guard let data = VideoDraftIndexCore.encode(
            VideoDraftIndexCore.IndexFile(entries: indexEntries)) else { return }
        try? data.write(to: Self.indexURL, options: .atomic)
    }

    /// 记录/更新一条草稿的元数据（保存草稿时调用，best-effort）。
    static func note(sourceKey: String, title: String, projectPath: String?) {
        let library = VideoDraftLibrary.shared
        guard let modified = VideoEditorDraft.modified(for: sourceKey),
              let bytes = try? FileManager.default.attributesOfItem(
                atPath: VideoEditorDraft.url(for: sourceKey).path)[.size] as? NSNumber else {
            return
        }
        let entry = VideoDraftIndexCore.makeEntry(
            sourceKey: sourceKey, title: title, projectPath: projectPath,
            modified: modified, bytes: bytes.intValue)
        library.indexEntries = VideoDraftIndexCore.merged(library.indexEntries, adding: entry)
        library.persistIndex()
    }

    static func forget(sourceKey: String) {
        let library = VideoDraftLibrary.shared
        let hash = VideoDraftIndexCore.keyHash(for: sourceKey)
        let before = library.indexEntries.count
        library.indexEntries.removeAll { $0.keyHash == hash }
        if library.indexEntries.count != before { library.persistIndex() }
    }

    // MARK: - Scan / list

    static func currentDraftKey() -> String {
        VideoEditorStore.active?.draftSourceKey ?? "untitled"
    }

    static func scanFiles() -> [(keyHash: String, modified: Date?, bytes: Int, corrupt: Bool)] {
        let dir = VideoEditorDraft.directory
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        var out: [(keyHash: String, modified: Date?, bytes: Int, corrupt: Bool)] = []
        for name in names where name.hasSuffix(".dtl") && !name.hasPrefix(".") {
            let keyHash = String(name.dropLast(4))
            guard VideoDraftIndexCore.validKeyHash(keyHash) else { continue }
            let url = dir.appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { continue }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let modified = values?.contentModificationDate
            let bytes = values?.fileSize ?? 0
            var corrupt = false
            if let data = try? Data(contentsOf: url),
               (try? JSONDecoder().decode(TimelineCore.Project.self, from: data)) != nil {
                corrupt = false
            } else {
                corrupt = true
            }
            out.append((keyHash, modified, bytes, corrupt))
        }
        return out
    }

    static func items(currentDraftKey: String?) -> [VideoDraftIndexCore.DraftItem] {
        let index = loadIndexAtInit()
        let currentHash = currentDraftKey.map { VideoDraftIndexCore.keyHash(for: $0) }
        return VideoDraftIndexCore.buildList(scanned: scanFiles(), index: index, currentKeyHash: currentHash)
    }

    @discardableResult
    func refresh(currentDraftKey: String? = nil) -> [VideoDraftIndexCore.DraftItem] {
        let key = currentDraftKey ?? Self.currentDraftKey()
        let next = Self.items(currentDraftKey: key)
        items = next
        return next
    }

    // MARK: - Mutations

    /// 删除一条草稿（按 keyHash 定位文件）；返回是否删除。
    @discardableResult
    static func remove(keyHash: String) -> Bool {
        guard VideoDraftIndexCore.validKeyHash(keyHash) else { return false }
        let url = VideoEditorDraft.directory.appendingPathComponent("\(keyHash).dtl")
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return false }
        do {
            try fm.removeItem(at: url)
        } catch {
            return false
        }
        let library = VideoDraftLibrary.shared
        library.indexEntries.removeAll { $0.keyHash == keyHash }
        library.persistIndex()
        return true
    }

    /// 只删除无法解码的 `.dtl` 文件；返回删除数量。有效草稿不动。
    @discardableResult
    static func cleanCorrupt() -> Int {
        var removed = 0
        for file in scanFiles() where file.corrupt {
            if remove(keyHash: file.keyHash) { removed += 1 }
        }
        return removed
    }

    /// 按 keyHash 读取工程正文（只供本例加载草稿；桥 list 不返回正文）。
    static func loadProject(keyHash: String) -> TimelineCore.Project? {
        guard VideoDraftIndexCore.validKeyHash(keyHash) else { return nil }
        let url = VideoEditorDraft.directory.appendingPathComponent("\(keyHash).dtl")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TimelineCore.Project.self, from: data)
    }

    /// 草稿对应的索引元数据（工程路径/来源键），供 Open 后决定 `projectFileURL`。
    static func indexEntry(keyHash: String) -> VideoDraftIndexCore.Entry? {
        loadIndexAtInit().first { $0.keyHash == keyHash }
    }
}
