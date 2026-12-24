import Foundation

/// 书签可移植导出/导入服务（v0.9.53 B-26，`@MainActor`）。
///
/// - `export(to:format:overwrite:)`：JSON（`desire-bookmarks/1`）/ CSV（5 列）/ HTML（TAGS + ADD_DATE）。
/// - `preview(path)`：只读解析（JSON/CSV/HTML 自动判定）→ new/duplicate/conflict/invalid。
/// - `apply(planID:planHash:confirm:resolutions:)`：校验后一次替换树（保留既有目录/id，
///   conflict merge 并集 tags + 覆盖非空 title），记录一层内存 undo。
/// - `undo()`：仅当树指纹未变时恢复。
@MainActor
enum BookmarkPortableService {
    struct ExportReceipt: Equatable, Sendable {
        var path: String
        var count: Int
        var bytes: Int
        var format: String
    }

    struct ApplyReceipt: Equatable, Sendable {
        var added: Int
        var merged: Int
        var skipped: Int
        var invalid: Int
        var undoAvailable: Bool
    }

    struct UndoReceipt: Equatable, Sendable {
        var restored: Int
    }

    private struct PendingPlan {
        var plan: BookmarkPortableCore.Plan
        var entries: [BookmarkPortableCore.Entry]
        var sourcePath: String
        var expiresAt: Date
    }

    private struct LastReceipt {
        var beforeTree: [Bookmark]
        var afterFingerprint: String
    }

    private static var pendingPlan: PendingPlan?
    private static var lastReceipt: LastReceipt?
    private static let planTTL: TimeInterval = BookmarkPortableCore.planTTL

    static var undoAvailable: Bool { lastReceipt != nil }

    static func resetForTesting() {
        pendingPlan = nil
        lastReceipt = nil
    }

    private static func store() -> BookmarkStore? {
        AppState.live?.bookmarkStore
    }

    private static func appVersion() -> String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.9.53"
    }

    private static func portableEntries(from tree: [Bookmark]) -> [BookmarkPortableCore.Entry] {
        var out: [BookmarkPortableCore.Entry] = []
        func walk(_ nodes: [Bookmark], path: [String]) {
            for node in nodes {
                if let url = node.url, !url.isEmpty {
                    out.append(BookmarkPortableCore.Entry(
                        title: node.title, url: url, folder: path,
                        tags: node.tags ?? [], added: node.updatedAt))
                } else {
                    let next = node.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? path : path + [node.title]
                    walk(node.children, path: next)
                }
            }
        }
        walk(tree, path: [])
        return out
    }

    private static func existingBookmarks(from store: BookmarkStore) -> [BookmarkPortableCore.ExistingBookmark] {
        var out: [BookmarkPortableCore.ExistingBookmark] = []
        func walk(_ nodes: [Bookmark], path: [String]) {
            for node in nodes {
                if let url = node.url, !url.isEmpty {
                    out.append(BookmarkPortableCore.ExistingBookmark(
                        id: node.id, title: node.title, url: url, folder: path,
                        tags: node.tags ?? []))
                } else {
                    walk(node.children, path: path + [node.title])
                }
            }
        }
        walk(store.bookmarks, path: [])
        return out
    }

    private static func treeFingerprint(_ tree: [Bookmark]) -> String {
        BookmarkPortableCore.storeFingerprint(existingBookmarksFromTree(tree))
    }

    private static func existingBookmarksFromTree(_ tree: [Bookmark]) -> [BookmarkPortableCore.ExistingBookmark] {
        var out: [BookmarkPortableCore.ExistingBookmark] = []
        func walk(_ nodes: [Bookmark], path: [String]) {
            for node in nodes {
                if let url = node.url, !url.isEmpty {
                    out.append(BookmarkPortableCore.ExistingBookmark(
                        id: node.id, title: node.title, url: url, folder: path,
                        tags: node.tags ?? []))
                } else {
                    walk(node.children, path: path + [node.title])
                }
            }
        }
        walk(tree, path: [])
        return out
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }

    // MARK: - Export

    static func export(to rawURL: URL, format: BookmarkPortableCore.Format,
                       overwrite: Bool = false) -> Result<ExportReceipt, BookmarkPortableCore.Failure> {
        guard let store = store() else { return .failure(.readFailed) }
        var target = rawURL
        if target.pathExtension.isEmpty {
            target = target.appendingPathExtension(format.fileExtension)
        }
        let ext = target.pathExtension.lowercased()
        switch format {
        case .json:
            guard ext == "json" else { return .failure(.pathInvalid) }
        case .csv:
            guard ext == "csv" else { return .failure(.pathInvalid) }
        case .html:
            guard ext == "html" || ext == "htm" else { return .failure(.pathInvalid) }
        }
        guard !isSymlink(target) else { return .failure(.pathInvalid) }
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path), !overwrite {
            return .failure(.fileExists)
        }
        let entries = portableEntries(from: store.bookmarks)
        let data: Data
        switch format {
        case .json:
            guard case .success(let pack) = BookmarkPortableCore.makePack(
                entries: entries, appVersion: appVersion()),
                  let encoded = BookmarkPortableCore.encode(pack) else {
                return .failure(.writeFailed)
            }
            data = encoded
        case .csv:
            data = Data(BookmarkPortableCore.encodeCSV(entries).utf8)
        case .html:
            data = Data(BookmarkPortableCore.encodeHTML(entries).utf8)
        }
        guard data.count <= BookmarkPortableCore.maxBytes else { return .failure(.tooLarge) }
        do {
            try fm.createDirectory(at: target.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
        } catch {
            return .failure(.writeFailed)
        }
        return .success(ExportReceipt(path: target.path, count: entries.count,
                                      bytes: data.count, format: format.rawValue))
    }

    // MARK: - Preview

    static func preview(path rawPath: String, now: Date = Date())
        -> Result<BookmarkPortableCore.Plan, BookmarkPortableCore.Failure> {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return .failure(.pathInvalid) }
        let url = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath).standardizedFileURL
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return .failure(.pathInvalid) }
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]),
              values.isSymbolicLink != true, values.isRegularFile == true else {
            return .failure(.pathInvalid)
        }
        if let size = values.fileSize, size > BookmarkPortableCore.maxBytes {
            return .failure(.tooLarge)
        }
        guard let data = try? Data(contentsOf: url) else { return .failure(.readFailed) }
        guard data.count <= BookmarkPortableCore.maxBytes else { return .failure(.tooLarge) }
        let format = BookmarkPortableCore.guessFormat(fileName: url.lastPathComponent, data: data)
        let entries: [BookmarkPortableCore.Entry]
        switch BookmarkPortableCore.parse(data: data, format: format) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): entries = value
        }
        guard let store = store() else { return .failure(.readFailed) }
        var plan = BookmarkPortableCore.makePlan(entries: entries,
                                                 existing: existingBookmarks(from: store),
                                                 sourceFormat: format.rawValue, now: now)
        plan = BookmarkPortableCore.Plan(
            planID: plan.planID, sourceFormat: plan.sourceFormat,
            packHash: BookmarkPortableCore.sha256Hex(data),
            storeFingerprint: plan.storeFingerprint, createdAt: plan.createdAt,
            expiresAt: plan.expiresAt, entries: plan.entries, counts: plan.counts,
            warnings: plan.warnings)
        pendingPlan = PendingPlan(plan: plan, entries: entries,
                                  sourcePath: url.path,
                                  expiresAt: plan.expiresAt)
        return .success(plan)
    }

    // MARK: - Apply

    static func apply(planID: UUID, planHash: String, confirm: Bool,
                      resolutions rawResolutions: [Int: String] = [:],
                      now: Date = Date()) -> Result<ApplyReceipt, BookmarkPortableCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        guard let pending = pendingPlan, pending.plan.planID == planID else {
            return .failure(.planNotFound)
        }
        if now >= pending.expiresAt {
            pendingPlan = nil
            return .failure(.stalePlan)
        }
        guard !planHash.isEmpty, pending.plan.packHash == planHash else { return .failure(.stalePlan) }
        guard let store = store() else { return .failure(.readFailed) }
        let currentFingerprint = BookmarkPortableCore.storeFingerprint(
            existingBookmarks(from: store))
        guard currentFingerprint == pending.plan.storeFingerprint else {
            return .failure(.stalePlan)
        }
        let parsedResolutions: [Int: BookmarkPortableCore.Resolution]
        switch BookmarkPortableCore.parseResolutions(rawResolutions, plan: pending.plan) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): parsedResolutions = value
        }
        let updates: [BookmarkPortableCore.Update]
        switch BookmarkPortableCore.updates(plan: pending.plan, entries: pending.entries,
                                            resolutions: parsedResolutions) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): updates = value
        }
        let beforeTree = store.bookmarks
        let applied = BookmarkPortableCore.apply(existing: beforeTree, updates: updates, now: now)
        guard applied.added + applied.merged > 0 else {
            return .failure(.nothingToApply)
        }
        let afterTree = applied.tree
        let afterFingerprint = treeFingerprint(afterTree)
        store.replaceForPortableApply(afterTree)
        pendingPlan = nil
        lastReceipt = LastReceipt(beforeTree: beforeTree, afterFingerprint: afterFingerprint)
        let skippedCount = applied.skipped + pending.plan.counts.duplicate
            + max(0, pending.plan.counts.conflict - applied.merged)
        return .success(ApplyReceipt(added: applied.added, merged: applied.merged,
                                     skipped: skippedCount, invalid: pending.plan.counts.invalid,
                                     undoAvailable: true))
    }

    // MARK: - Undo

    static func undo() -> Result<UndoReceipt, BookmarkPortableCore.Failure> {
        guard let receipt = lastReceipt, let store = store() else {
            return .failure(.undoUnavailable)
        }
        let current = treeFingerprint(store.bookmarks)
        guard current == receipt.afterFingerprint else { return .failure(.undoConflict) }
        let restoredCount = receipt.beforeTree.count
        store.replaceForPortableApply(receipt.beforeTree)
        lastReceipt = nil
        return .success(UndoReceipt(restored: restoredCount))
    }
}
