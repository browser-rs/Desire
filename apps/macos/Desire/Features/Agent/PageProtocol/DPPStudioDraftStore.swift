import Foundation

/// DPP Studio 本地草稿存储（v0.9.45 F-16）。
///
/// 目录：`StorageRoot/dpp-studio-drafts/<draftKey>.json`（key 已是 64 位 SHA-256，
/// 无路径注入面）。写入先写同目录临时文件 → 回读字节/解析/校验/hash 一致 →
/// 原子替换；损坏/超大文件跳过并给 `partial-draft-store` 警告，绝不阻塞 Studio
/// 打开、也不删除坏文件；有效草稿超过 20 条按 `updatedAt` 裁最旧。
@MainActor
enum DPPStudioDraftStore {
    enum StoreError: Error, Equatable {
        case invalidKey
        case draftNotFound
        case draftInvalid
        case draftTooLarge
        case tooManyDrafts
        case storeFailed

        var code: String {
            switch self {
            case .invalidKey: "invalid-key"
            case .draftNotFound: "draft-not-found"
            case .draftInvalid: "draft-invalid"
            case .draftTooLarge: "draft-too-large"
            case .tooManyDrafts: "too-many-drafts"
            case .storeFailed: "store-failed"
            }
        }
    }

    struct LoadedDraft: Equatable {
        var draft: DPPStudioDraftCore.Draft
        var bytes: Int
    }

    struct LoadOutcome {
        var entries: [LoadedDraft]
        var skipped: Int
        var pruned: Int
        var warning: String?

        var drafts: [DPPStudioDraftCore.Draft] { entries.map(\.draft) }
    }

    static var root: URL {
        let dir = StorageRoot.directory.appendingPathComponent(
            "dpp-studio-drafts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func fileURL(for key: String) -> URL? {
        guard DPPStudioDraftCore.validKey(key) else { return nil }
        return root.appendingPathComponent("\(key).json")
    }

    private static func sortEntries(_ entries: [LoadedDraft]) -> [LoadedDraft] {
        entries.sorted { lhs, rhs in
            if lhs.draft.updatedAt != rhs.draft.updatedAt {
                return lhs.draft.updatedAt > rhs.draft.updatedAt
            }
            return lhs.draft.key < rhs.draft.key
        }
    }

    /// 扫描有效草稿（不删任何文件）。损坏/超大/文件名不合法/哈希不符均计 skipped。
    private static func scan() -> (entries: [LoadedDraft], skipped: Int) {
        let fm = FileManager.default
        let dir = root
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else {
            return ([], 0)
        }
        var entries: [LoadedDraft] = []
        var skipped = 0
        for name in names.sorted() {
            guard name.hasSuffix(".json") else { continue }
            let key = String(name.dropLast(5))
            guard DPPStudioDraftCore.validKey(key) else {
                skipped += 1
                continue
            }
            let url = dir.appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
                skipped += 1
                continue
            }
            if let attrs = try? fm.attributesOfItem(atPath: url.path),
               let size = (attrs[.size] as? NSNumber)?.intValue,
               size > DPPStudioDraftCore.maxDraftBytes {
                skipped += 1
                continue
            }
            guard let data = try? Data(contentsOf: url),
                  data.count > 0,
                  data.count <= DPPStudioDraftCore.maxDraftBytes,
                  let draft = DPPStudioDraftCore.decode(data),
                  draft.key == key,
                  DPPStudioDraftCore.validationFailure(draft) == nil else {
                skipped += 1
                continue
            }
            entries.append(LoadedDraft(draft: draft, bytes: data.count))
        }
        return (sortEntries(entries), skipped)
    }

    @discardableResult
    private static func prune(_ sorted: [LoadedDraft], keep: Int,
                              keeping targetKey: String? = nil) -> (kept: [LoadedDraft], removed: Int) {
        let fm = FileManager.default
        var kept: [LoadedDraft] = []
        var removed = 0
        if let targetKey, let target = sorted.first(where: { $0.draft.key == targetKey }) {
            kept.append(target)
        }
        for entry in sorted {
            if entry.draft.key == targetKey, targetKey != nil { continue }
            if kept.count < keep {
                kept.append(entry)
                continue
            }
            if let url = fileURL(for: entry.draft.key) {
                do {
                    try fm.removeItem(at: url)
                    removed += 1
                } catch {
                    // 删不掉的旧文件留在盘上；调用方据结果决定是否报 too-many-drafts。
                }
            }
        }
        return (kept, removed)
    }

    /// 读取全部有效草稿：跳过损坏/超大（给 warning）并按 `updatedAt` 裁至 20。
    static func loadAll() -> LoadOutcome {
        let scanned = scan()
        guard scanned.entries.count > DPPStudioDraftCore.maxDrafts else {
            return LoadOutcome(
                entries: scanned.entries, skipped: scanned.skipped, pruned: 0,
                warning: scanned.skipped > 0 ? DPPStudioDraftCore.loadWarning : nil)
        }
        let result = prune(scanned.entries, keep: DPPStudioDraftCore.maxDrafts)
        let prunedCount = max(0, scanned.entries.count - result.kept.count)
        return LoadOutcome(
            entries: result.kept, skipped: scanned.skipped, pruned: prunedCount,
            warning: scanned.skipped > 0 ? DPPStudioDraftCore.loadWarning : nil)
    }

    static func list() -> (metas: [DPPStudioDraftCore.DraftMeta], skipped: Int, warning: String?) {
        let outcome = loadAll()
        let metas = outcome.entries.map {
            DPPStudioDraftCore.meta(for: $0.draft, bytes: $0.bytes)
        }
        return (metas, outcome.skipped, outcome.warning)
    }

    static func detail(key: String) -> Result<LoadedDraft, StoreError> {
        guard DPPStudioDraftCore.validKey(key), let url = fileURL(for: key) else {
            return .failure(.invalidKey)
        }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return .failure(.draftNotFound)
        }
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let size = (attrs[.size] as? NSNumber)?.intValue,
           size > DPPStudioDraftCore.maxDraftBytes {
            return .failure(.draftTooLarge)
        }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(.storeFailed)
        }
        if data.count > DPPStudioDraftCore.maxDraftBytes {
            return .failure(.draftTooLarge)
        }
        guard let draft = DPPStudioDraftCore.decode(data) else {
            return .failure(.draftInvalid)
        }
        guard draft.key == key else { return .failure(.draftInvalid) }
        if let failure = DPPStudioDraftCore.validationFailure(draft) {
            return .failure(failure == "draft-too-large" ? .draftTooLarge : .draftInvalid)
        }
        return .success(LoadedDraft(draft: draft, bytes: data.count))
    }

    static func save(_ input: DPPStudioDraftCore.Draft) -> Result<DPPStudioDraftCore.DraftMeta, StoreError> {
        var draft = input
        draft.updatedAt = DPPStudioDraftCore.normalizeDate(draft.updatedAt)
        guard DPPStudioDraftCore.validKey(draft.key) else {
            return .failure(.invalidKey)
        }
        if let failure = DPPStudioDraftCore.validationFailure(draft) {
            return .failure(failure == "draft-too-large" ? .draftTooLarge : .draftInvalid)
        }
        guard let data = DPPStudioDraftCore.encode(draft) else {
            return .failure(.draftInvalid)
        }
        if data.count > DPPStudioDraftCore.maxDraftBytes {
            return .failure(.draftTooLarge)
        }
        let fm = FileManager.default
        let dir = root
        let target = dir.appendingPathComponent("\(draft.key).json")
        let temp = dir.appendingPathComponent(
            "\(draft.key).json.tmp-\(UUID().uuidString.lowercased())")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: temp, options: [])
            let readback = try Data(contentsOf: temp)
            guard readback == data,
                  let decoded = DPPStudioDraftCore.decode(readback),
                  decoded == draft,
                  DPPStudioDraftCore.validationFailure(decoded) == nil else {
                try? fm.removeItem(at: temp)
                return .failure(.storeFailed)
            }
            if fm.fileExists(atPath: target.path) {
                _ = try fm.replaceItemAt(target, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: target)
            }
        } catch {
            try? fm.removeItem(at: temp)
            return .failure(.storeFailed)
        }

        let scanned = scan()
        let sorted = scanned.entries
        var savedBytes = data.count
        if let entry = sorted.first(where: { $0.draft.key == draft.key }) {
            savedBytes = entry.bytes
        } else if let attrs = try? fm.attributesOfItem(atPath: target.path),
                  let size = (attrs[.size] as? NSNumber)?.intValue {
            savedBytes = size
        }
        if sorted.count > DPPStudioDraftCore.maxDrafts {
            let capped = prune(sorted, keep: DPPStudioDraftCore.maxDrafts,
                               keeping: draft.key)
            if capped.kept.count > DPPStudioDraftCore.maxDrafts {
                return .failure(.tooManyDrafts)
            }
            // 若其余旧文件删不掉，盘上仍可能超过 20；下一次 loadAll 继续裁，
            // 本次返回 too-many-drafts 避免静默超限。
            let remaining = scan()
            if remaining.entries.count > DPPStudioDraftCore.maxDrafts {
                return .failure(.tooManyDrafts)
            }
        }
        return .success(DPPStudioDraftCore.meta(for: draft, bytes: savedBytes))
    }

    static func remove(key: String) -> Result<Bool, StoreError> {
        guard DPPStudioDraftCore.validKey(key), let url = fileURL(for: key) else {
            return .failure(.invalidKey)
        }
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            return .failure(.draftNotFound)
        }
        do {
            try fm.removeItem(at: url)
            return .success(true)
        } catch {
            return .failure(.storeFailed)
        }
    }

    /// 清理临时文件（仅用于测试/维护；正常写入后临时文件已 rename 走）。
    static func cleanupTempFiles() {
        let fm = FileManager.default
        let dir = root
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names where name.contains(".json.tmp-") {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
    }
}
