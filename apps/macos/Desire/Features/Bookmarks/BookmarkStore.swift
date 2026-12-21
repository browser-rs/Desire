import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

@MainActor
class BookmarkStore: ObservableObject {
    @Published var bookmarks: [Bookmark] = []
    private let saveKey = "bookmarks"
    /// Profile 作用域（0.3.5）：nil = 默认桶；切换时保存当前 → 加载新桶
    /// （种子/legacy 迁移只属于默认桶，作用域桶为空即空）。
    private var scopeID: UUID?
    private var scopedKey: String {
        guard let scopeID else { return saveKey }
        return saveKey + "." + scopeID.uuidString
    }
    /// Legacy UserDefaults key — read once during migration, then deleted.
    private let legacySaveKey = "desire.bookmarks"

    /// 云同步待删清单（tombstone）：本地 remove 时记录，push 成功后被服务端
    /// 持久化即清除。删除必须显式推 tombstone——否则全量 push 不含该节点，
    /// 其他设备 pull 不到删除痕迹，会把本地已删的节点"救活"。
    @Published private(set) var pendingDeletions: [UUID: Date] = [:]
    private let deletionsKey = "bookmarks.deletions"
    private var scopedDeletionsKey: String {
        guard let scopeID else { return deletionsKey }
        return deletionsKey + "." + scopeID.uuidString
    }

    /// URL index of all leaf bookmarks, maintained incrementally so
    /// `contains(url:)` is O(1) instead of flattening the whole tree on every
    /// call (it ran 3× per Toolbar render, per keystroke in the address bar).
    private var leafURLs: Set<String> = []

    /// Flattened, pre-lowercased leaf entries for cheap address-bar matching.
    /// Rebuilt alongside `leafURLs`. Lets `AddressSuggestionsModel.build` scan
    /// bookmarks per keystroke without flattening the tree or calling
    /// `.lowercased()` on each item each time.
    private(set) var leafEntries: [LeafEntry] = []

    /// A lowercase-indexed bookmark leaf for suggestion matching.
    struct LeafEntry {
        let title: String
        let url: String
        let titleLower: String
        let urlLower: String
    }

    init() {
        load()
        if bookmarks.isEmpty { seedDefaults() }
    }

    var allBookmarks: [Bookmark] {
        bookmarks.flatMap { $0.flattened() }.filter { $0.0.isLeaf }.map(\.0)
    }

    func add(title: String, url: String, parentID: UUID? = nil) {
        let bookmark = Bookmark.leaf(title: title, url: url)
        if let parentID {
            _ = bookmarks.update(id: parentID) { $0.children.append(bookmark) }
        } else {
            bookmarks.append(bookmark)
        }
        _ = bookmarks.update(id: bookmark.id) { $0.updatedAt = Date() }
        // Rebuild (not just leafURLs.insert): leafEntries feeds address-bar
        // suggestion matching — without this, a freshly added bookmark only
        // started suggesting after a relaunch.
        rebuildURLIndex()
        save()
    }

    func addFolder(title: String, parentID: UUID? = nil) {
        let folder = Bookmark.folder(title: title)
        if let parentID {
            _ = bookmarks.update(id: parentID) { $0.children.append(folder) }
        } else {
            bookmarks.append(folder)
        }
        _ = bookmarks.update(id: folder.id) { $0.updatedAt = Date() }
        save()
    }

    func remove(_ bookmark: Bookmark) {
        // **子树墓碑**：删文件夹若只记文件夹一条墓碑，子项 id 从不上报——
        // 其他设备收不到子项删除，会用自己的子项把文件夹"救活"（跨设备
        // 删除竞态、根部复活）。删除前先取**树上当前节点**（含最新子树），
        // 整棵子树的 id 全部记墓碑。
        let node = bookmarks.find { $0.id == bookmark.id } ?? bookmark
        for id in Self.subtreeIDs(node) { pendingDeletions[id] = Date() }
        _ = bookmarks.remove(id: bookmark.id)
        saveDeletions()
        rebuildURLIndex()
        save()
    }

    /// 按 id 删除（含文件夹子树；桥的测试清理/导入回滚用）。
    @discardableResult
    func remove(id: UUID) -> Bool {
        guard let node = bookmarks.find(where: { $0.id == id }) else { return false }
        remove(node)
        return true
    }

    private static func subtreeIDs(_ root: Bookmark) -> [UUID] {
        var ids = [root.id]
        for child in root.children { ids.append(contentsOf: subtreeIDs(child)) }
        return ids
    }

    // MARK: - 书签库内去重（v0.9.5）

    /// 最近一次合并前的树快照（仅本次会话；撤销一次后清空）。
    private var dedupeSnapshot: [Bookmark]?
    private var dedupeDeletedIDs: Set<UUID> = []
    @Published private(set) var canUndoDedupe = false

    /// 应用一份重复计划：保留项合并标签并集，重复项按子树记墓碑后删除。
    /// 返回实际删除的条目数（同一操作前的树可经 undoDedupe 恢复一次）。
    @discardableResult
    func applyDedupe(_ plan: BookmarkDedupeCore.Plan) -> Int {
        guard plan.hasDuplicates else { return 0 }
        dedupeSnapshot = bookmarks
        dedupeDeletedIDs = []
        for group in plan.groups {
            let existingTags = bookmarks.find(where: { $0.id == group.keep.id })?.tags ?? []
            if !group.mergedTags.isEmpty, group.mergedTags != existingTags {
                _ = bookmarks.update(id: group.keep.id) {
                    $0.tags = group.mergedTags
                    $0.updatedAt = Date()
                }
            }
            for duplicate in group.duplicates {
                guard let node = bookmarks.find(where: { $0.id == duplicate.id }) else { continue }
                for id in Self.subtreeIDs(node) { pendingDeletions[id] = Date() }
                if bookmarks.remove(id: duplicate.id) != nil {
                    dedupeDeletedIDs.insert(duplicate.id)
                }
            }
        }
        saveDeletions()
        rebuildURLIndex()
        save()
        canUndoDedupe = !dedupeDeletedIDs.isEmpty
        return dedupeDeletedIDs.count
    }

    /// 撤销最近一次去重合并（只保留一次；恢复树并清掉本次产生的墓碑）。
    @discardableResult
    func undoDedupe() -> Bool {
        guard let snapshot = dedupeSnapshot else { return false }
        bookmarks = snapshot
        for id in dedupeDeletedIDs { pendingDeletions.removeValue(forKey: id) }
        dedupeSnapshot = nil
        dedupeDeletedIDs = []
        canUndoDedupe = false
        saveDeletions()
        rebuildURLIndex()
        save()
        return true
    }

    /// 全部不重复标签（排序）。面板的标签过滤条用它。
    var allTags: [String] {
        var seen = Set<String>()
        for (node, _) in bookmarks.flatMap({ $0.flattened() }) {
            if let tags = node.tags { seen.formUnion(tags) }
        }
        return seen.sorted()
    }

    /// 同步冲突“采用本地”（v0.8.82）：把该条目的 LWW 戳提到现在，下一次 push 胜出。
    @discardableResult
    func touchForSync(id: UUID) -> Bool {
        guard let node = find(id: id) else { return false }
        update(node)
        return true
    }

    func update(_ bookmark: Bookmark) {
        _ = bookmarks.update(id: bookmark.id) {
            $0 = bookmark
            $0.updatedAt = Date()
        }
        rebuildURLIndex()
        save()
    }

    // MARK: - 重定向批量更新与一步撤销（v0.9.48 B-18）

    private struct RedirectUndoUpdate {
        var id: UUID
        var oldURL: String
        var newURL: String
    }

    private var redirectUndoUpdates: [RedirectUndoUpdate]?
    @Published private(set) var canUndoRedirectUpdate = false

    private var redirectLeaves: [BookmarkRedirectPlanCore.Leaf] {
        allBookmarks.compactMap { b in
            guard let url = b.url else { return nil }
            return BookmarkRedirectPlanCore.Leaf(id: b.id, title: b.title, url: url)
        }
    }

    func makeRedirectPlan(entries: [BookmarkRedirectPlanCore.Entry]) -> Result<BookmarkRedirectPlanCore.Plan, BookmarkRedirectPlanCore.ApplyError> {
        BookmarkRedirectPlanCore.makePlan(bookmarks: redirectLeaves, entries: entries)
    }

    /// 应用已确认的重定向计划：整批校验通过后一次重建索引/保存；不改标题/文件夹/标签。
    func applyRedirectPlan(_ plan: BookmarkRedirectPlanCore.Plan,
                           planID: String, selected: Set<UUID>,
                           confirm: Bool) -> Result<Int, BookmarkRedirectPlanCore.ApplyError> {
        let updates: [(id: UUID, oldURL: String, newURL: String)]
        switch BookmarkRedirectPlanCore.validatedUpdates(
            plan: plan, planID: planID, selected: selected, confirm: confirm,
            current: redirectLeaves) {
        case .failure(let error): return .failure(error)
        case .success(let value): updates = value
        }
        let now = Date()
        for update in updates {
            _ = bookmarks.update(id: update.id) { node in
                node.url = update.newURL
                node.updatedAt = now
            }
        }
        rebuildURLIndex()
        save()
        redirectUndoUpdates = updates.map { RedirectUndoUpdate(id: $0.id, oldURL: $0.oldURL, newURL: $0.newURL) }
        canUndoRedirectUpdate = true
        return .success(updates.count)
    }

    func undoLastRedirectUpdate() -> Result<Int, BookmarkRedirectPlanCore.UndoError> {
        guard let undo = redirectUndoUpdates else { return .failure(.noUndo) }
        let tuple = undo.map { (id: $0.id, oldURL: $0.oldURL, newURL: $0.newURL) }
        let validated: [(id: UUID, oldURL: String, newURL: String)]
        switch BookmarkRedirectPlanCore.validatedUndo(updates: tuple, current: redirectLeaves) {
        case .failure(let error): return .failure(error)
        case .success(let value): validated = value
        }
        let now = Date()
        for update in validated {
            _ = bookmarks.update(id: update.id) { node in
                node.url = update.oldURL
                node.updatedAt = now
            }
        }
        rebuildURLIndex()
        save()
        redirectUndoUpdates = nil
        canUndoRedirectUpdate = false
        return .success(validated.count)
    }

    func clearRedirectUndo() {
        redirectUndoUpdates = nil
        canUndoRedirectUpdate = false
    }

    // MARK: - 批量编辑（v0.8.25）

    /// 把选中节点移到目标文件夹（nil = 根）。移进自己/子孙、目标不是文件夹、
    /// 节点不存在都跳过。返回实际移动数。移动与新旧父节点都盖 LWW 戳。
    @discardableResult
    func move(ids: Set<UUID>, toFolder folderID: UUID?) -> Int {
        guard !ids.isEmpty else { return 0 }
        let target: Bookmark? = folderID.flatMap { find(id: $0) }
        if folderID != nil, target?.isFolder != true { return 0 }
        var moved = 0
        for id in ids {
            guard let node = find(id: id),
                  BookmarkBatchEdit.canMove(node, into: target) else { continue }
            let oldParentID = parentID(of: id)
            guard let removed = bookmarks.remove(id: id) else { continue }
            var stamped = removed
            stamped.updatedAt = Date()
            if let target {
                _ = bookmarks.update(id: target.id) { parent in
                    parent.children.append(stamped)
                    parent.updatedAt = Date()
                }
            } else {
                bookmarks.append(stamped)
            }
            if let oldParentID {
                _ = bookmarks.update(id: oldParentID) { $0.updatedAt = Date() }
            }
            moved += 1
        }
        if moved > 0 {
            rebuildURLIndex()
            save()
        }
        return moved
    }

    /// 同层重排（v0.8.53 书签 2.0）：栏上拖拽排序用。成功后盖父层时间戳 +
    /// 落盘（URL 索引不受影响，无需重建）。
    @discardableResult
    func reorder(id: UUID, toIndex: Int) -> Bool {
        let oldParentID = parentID(of: id)
        guard bookmarks.reorder(id: id, toIndex: toIndex) else { return false }
        if let oldParentID {
            _ = bookmarks.update(id: oldParentID) { $0.updatedAt = Date() }
        }
        save()
        return true
    }

    /// 整表替换标签（空 = 清掉标签）。
    func setTags(_ tags: [String], forIDs ids: Set<UUID>) {
        let normalized = BookmarkBatchEdit.normalizeTags(tags)
        mutateTags(ids: ids) { _ in normalized.isEmpty ? nil : normalized }
    }

    /// 批量加标签（保留原有）。
    func addTags(_ tags: [String], toIDs ids: Set<UUID>) {
        let adding = BookmarkBatchEdit.normalizeTags(tags)
        guard !adding.isEmpty else { return }
        mutateTags(ids: ids) { BookmarkBatchEdit.merged(existing: $0, adding: adding) }
    }

    /// 批量删标签。
    func removeTags(_ tags: [String], fromIDs ids: Set<UUID>) {
        let removing = BookmarkBatchEdit.normalizeTags(tags)
        guard !removing.isEmpty else { return }
        mutateTags(ids: ids) { BookmarkBatchEdit.removed(existing: $0, removing: removing) }
    }

    private func mutateTags(ids: Set<UUID>, transform: ([String]?) -> [String]?) {
        var changed = false
        for id in ids {
            _ = bookmarks.update(id: id) { node in
                let next = transform(node.tags)
                guard next != node.tags else { return }
                node.tags = next
                node.updatedAt = Date()
                changed = true
            }
        }
        if changed {
            rebuildURLIndex()
            save()
        }
    }

    /// 节点的父文件夹 id（根部返回 nil）。
    func parentID(of id: UUID) -> UUID? {
        func search(_ nodes: [Bookmark], parent: UUID?) -> UUID? {
            for node in nodes {
                if node.id == id { return parent }
                if let hit = search(node.children, parent: node.id) { return hit }
            }
            return nil
        }
        return search(bookmarks, parent: nil)
    }

    func contains(url: String) -> Bool {
        leafURLs.contains(url)
    }

    /// 现有叶子 URL 全集——导入去重向导/桥的判定输入（归一化在
    /// BookmarkImportDedupe 里做）。
    func importedURLSet() -> Set<String> {
        leafURLs
    }

    /// 按 id 查找（Agent 写入回滚用）。
    func find(id: UUID) -> Bookmark? {
        bookmarks.flatMap { $0.flattened() }.first(where: { $0.0.id == id })?.0
    }

    /// 回滚还原：整条按快照重插（保留原 id/时间戳；已存在同 id 则跳过）。
    func restoreForUndo(_ bookmark: Bookmark) {
        guard find(id: bookmark.id) == nil else { return }
        bookmarks.insert(bookmark, at: 0)
        rebuildURLIndex()
        save()
    }

    func find(url: String) -> Bookmark? {
        bookmarks.find { $0.url == url }
    }

    private func load() {
        // Primary: DiskStore (debounced, off-main).
        if let decoded = DiskStore.load([Bookmark].self, key: saveKey) {
            bookmarks = normalizeTimestamps(decoded)
            pendingDeletions = SyncRetention.prune(
                DiskStore.load([UUID: Date].self, key: deletionsKey) ?? [:], domain: SyncDomain.bookmarks.rawValue).kept
            rebuildURLIndex()
            return
        }
        // One-time migration from the legacy UserDefaults blob.
        if let data = AppPrefs.defaults.data(forKey: legacySaveKey),
           let decoded = try? JSONDecoder().decode([Bookmark].self, from: data) {
            bookmarks = normalizeTimestamps(decoded)
            pendingDeletions = [:]
            rebuildURLIndex()
            save()
            AppPrefs.defaults.removeObject(forKey: legacySaveKey)
        }
    }

    func save() {
        DiskStore.save(bookmarks, key: scopedKey)
    }

    /// AppState.applyProfile 驱动（0.3.5）。
    func applyScope(profileID: UUID?) {
        guard scopeID != profileID else { return }
        save()
        scopeID = profileID
        bookmarks = normalizeTimestamps(DiskStore.load([Bookmark].self, key: scopedKey) ?? [])
        pendingDeletions = SyncRetention.prune(
            DiskStore.load([UUID: Date].self, key: scopedDeletionsKey) ?? [:], domain: SyncDomain.bookmarks.rawValue).kept
        rebuildURLIndex()
    }

    func saveImported(_ newBookmarks: [Bookmark]) {
        bookmarks.append(contentsOf: normalizeTimestamps(newBookmarks))
        rebuildURLIndex()
        save()
    }

    // MARK: - 云同步（SyncStore 驱动）

    /// 同步合并结果整树替换（LWW 仲裁已在 BookmarkSync.merge 完成）。
    /// 合并进来的节点自带服务端认可的时间戳，不再二次盖戳。
    func replaceForSync(_ tree: [Bookmark]) {
        bookmarks = tree
        rebuildURLIndex()
        save()
    }

    /// 浏览器导入（v0.8.0）：保留来源的文件夹结构，按 URL 去重后整棵挂到
    /// 一个来源根目录下（非破坏式）。返回 (导入叶子数, 跳过重复数)。
    @discardableResult
    func mergeImportedTree(_ incoming: [Bookmark], rootTitle: String) -> (imported: Int, skipped: Int) {
        let plan = BookmarkImportDedupe.plan(incoming: incoming,
                                             existingURLs: importedURLSet())
        guard !plan.filtered.isEmpty else { return (0, plan.duplicateCount) }
        let now = Date()
        func stamp(_ nodes: [Bookmark]) -> [Bookmark] {
            nodes.map { node in
                Bookmark(id: UUID(), title: node.title, url: node.url,
                         children: stamp(node.children), updatedAt: now)
            }
        }
        let root = Bookmark(id: UUID(), title: rootTitle, url: nil,
                            children: stamp(plan.filtered), updatedAt: now)
        bookmarks.append(root)
        rebuildURLIndex()
        save()
        return (plan.fresh, plan.duplicateCount)
    }

    /// 备份合并（v0.7.28）：按 URL 去重，把缺失的书签放进一个 "Imported …"
    /// 文件夹（非破坏式；用户可自行整理/删除）。
    @discardableResult
    func mergeImported(_ incoming: [Bookmark], folderTitle: String) -> Int {
        var seen = Set(flatBookmarks(bookmarks).compactMap(\.url))
        let leaves = flatBookmarks(incoming).filter { node in
            guard let url = node.url, !seen.contains(url) else { return false }
            seen.insert(url)
            return true
        }
        guard !leaves.isEmpty else { return 0 }
        let now = Date()
        let folder = Bookmark(
            id: UUID(), title: folderTitle, url: nil,
            children: leaves.map {
                Bookmark(id: UUID(), title: $0.title, url: $0.url,
                         children: [], updatedAt: now)
            },
            updatedAt: now)
        bookmarks.append(folder)
        rebuildURLIndex()
        save()
        return leaves.count
    }

    private func flatBookmarks(_ nodes: [Bookmark]) -> [Bookmark] {
        nodes.flatMap { [$0] + flatBookmarks($0.children) }
    }

    /// push 成功后从待删清单移除（clientIDs = 服务端已 applied 的条目）。
    func clearPendingDeletions(_ clientIDs: Set<String>) {        guard !clientIDs.isEmpty, !pendingDeletions.isEmpty else { return }
        let ids = Set(clientIDs.compactMap(UUID.init(uuidString:)))
        let hits = pendingDeletions.keys.filter { ids.contains($0) }
        guard !hits.isEmpty else { return }
        for id in hits { pendingDeletions.removeValue(forKey: id) }
        saveDeletions()
    }

    private func saveDeletions() {
        DiskStore.save(pendingDeletions, key: scopedDeletionsKey)
    }

    /// 旧数据/导入内容补盖同步戳（nil → now），维持"树内节点恒有时间戳"不变式。
    private func normalizeTimestamps(_ tree: [Bookmark]) -> [Bookmark] {
        let now = Date()
        func stamp(_ nodes: [Bookmark]) -> [Bookmark] {
            nodes.map { node in
                var out = node
                if out.updatedAt == nil { out.updatedAt = now }
                out.children = stamp(out.children)
                return out
            }
        }
        return stamp(tree)
    }

    /// Rebuilds `leafURLs` and `leafEntries` from the current tree. Called
    /// after load and after mutations that can change many URLs at once
    /// (remove, update, import).
    private func rebuildURLIndex() {
        let leaves = allBookmarks.compactMap { $0.url }
        leafURLs = Set(leaves)
        leafEntries = allBookmarks.map {
            LeafEntry(
                title: $0.title,
                url: $0.url ?? "",
                titleLower: $0.title.lowercased(),
                urlLower: ($0.url ?? "").lowercased()
            )
        }
    }

    private func seedDefaults() {
        bookmarks = normalizeTimestamps([
            .folder(title: String(localized: "Common Sites"), children: [
                .leaf(title: "GitHub", url: "https://github.com"),
                .leaf(title: "Stack Overflow", url: "https://stackoverflow.com"),
            ]),
            .leaf(title: "Hacker News", url: "https://news.ycombinator.com"),
        ])
        rebuildURLIndex()
        save()
    }

    // MARK: - Import / Export

    /// 轻量导出（v0.8.16 基础件 7）：JSON（全字段）/ CSV（title,url,folder,added）。
    func exportJSON() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "bookmarks.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var rows: [[String: Any]] = []
        func walk(_ nodes: [Bookmark], folder: String) {
            for b in nodes {
                if b.isLeaf, let link = b.url {
                    rows.append(["title": b.title, "url": link,
                                 "folder": folder, "added": b.updatedAt.map { ISO8601DateFormatter().string(from: $0) } ?? ""])
                }
                walk(b.children, folder: folder.isEmpty ? b.title : folder + "/" + b.title)
            }
        }
        walk(bookmarks, folder: "")
        guard let data = try? JSONSerialization.data(withJSONObject: ["bookmarks": rows], options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: url)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func exportCSV() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "bookmarks.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var lines = ["title,url,folder,added"]
        func walk(_ nodes: [Bookmark], folder: String) {
            for b in nodes {
                if b.isLeaf, let link = b.url {
                    lines.append([
                        SpreadsheetBuffer.csvLine([b.title]),
                        SpreadsheetBuffer.csvLine([link]),
                        SpreadsheetBuffer.csvLine([folder]),
                        SpreadsheetBuffer.csvLine([b.updatedAt.map { ISO8601DateFormatter().string(from: $0) } ?? ""]),
                    ].joined(separator: ","))
                }
                walk(b.children, folder: folder.isEmpty ? b.title : folder + "/" + b.title)
            }
        }
        walk(bookmarks, folder: "")
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func exportToHTML() {
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Bookmarks")
        panel.nameFieldStringValue = "bookmarks.html"
        panel.allowedContentTypes = [.html]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let html = generateBookmarksHTML(bookmarks)
        try? html.write(to: url, atomically: true, encoding: .utf8)
    }

    private func generateBookmarksHTML(_ items: [Bookmark], indent: Int = 0) -> String {
        let ind = String(repeating: "    ", count: indent)
        var html = "\(ind)<DL><p>\n"
        for item in items {
            if item.isLeaf, let url = item.url {
                let title = item.title.htmlEscaped
                let href = url.htmlEscaped
                // TAGS 属性（v0.8.6）：书签标签随导出往返——不写的话
                // 导出→导入一轮 tags 全丢。
                let tagsAttr = item.tags.map { $0.filter { !$0.isEmpty } }
                    .flatMap { $0.isEmpty ? nil : $0.joined(separator: ",").htmlEscaped }
                    .map { " TAGS=\"\($0)\"" } ?? ""
                html += "\(ind)    <DT><A HREF=\"\(href)\"\(tagsAttr)>\(title)</A>\n"
            } else {
                html += "\(ind)    <DT><H3>\(item.title.htmlEscaped)</H3>\n"
                html += generateBookmarksHTML(item.children, indent: indent + 1)
            }
        }
        html += "\(ind)</DL><p>\n"
        return html
    }

}

private extension String {
    var htmlEscaped: String {
        self.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
