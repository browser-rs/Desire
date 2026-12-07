import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

@MainActor
class HistoryStore: ObservableObject {
    @Published var entries: [HistoryEntry] = []
    /// 云同步待删清单（tombstone），模式同 BookmarkStore.pendingDeletions。
    /// 只记**用户显式删除**（单删/清空/按域删/按时间删）；滚动裁剪与合并溢出
    /// 不产生墓碑——历史是日志型数据，服务端 90 天 TTL 兜底收敛。
    @Published private(set) var pendingDeletions: [UUID: Date] = [:]
    /// DiskStore key (file: App Support/Desire/storage/history.json).
    private let storageKey = "history"
    private let deletionsKey = "history.deletions"
    /// Profile 作用域（0.3.5），模式同 BookmarkStore。
    private var scopeID: UUID?
    private var scopedKey: String {
        guard let scopeID else { return storageKey }
        return storageKey + "." + scopeID.uuidString
    }
    private var scopedDeletionsKey: String {
        guard let scopeID else { return deletionsKey }
        return deletionsKey + "." + scopeID.uuidString
    }
    /// Legacy UserDefaults key — read once during migration, then deleted.
    private let legacyKey = "desire.history"
    private let maxEntries = 500
    /// 云同步墓碑上限（0.6.8）：超限淘汰最旧的，见 pruneDeletions。
    private static let maxDeletions = 5000

    init() {
        load()
    }

    func addEntry(url: String, title: String) {
        // **重复访问就地累计**：同一 URL 提到最前 + visitCount+1 + 标题校正，
        // 不再每访一条（同 URL 十条把建议列表挤满的根源；历史语义 = 每站
        // 一行带次数，与 Chrome 一致）。id 不变 → 云同步 LWW 按行更新。
        if let idx = entries.firstIndex(where: { $0.url == url }) {
            entries[idx].visitCount += 1
            entries[idx].timestamp = Date()
            entries[idx].updatedAt = Date()
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, entries[idx].title != trimmed {
                entries[idx].title = trimmed
            }
            if idx != 0 {
                let entry = entries.remove(at: idx)
                entries.insert(entry, at: 0)
            }
            save()
            return
        }
        let entry = HistoryEntry(id: UUID(), url: url, title: title,
                                 timestamp: Date(), updatedAt: Date())
        entries.insert(entry, at: 0)
        // 滚动裁剪：被挤出最旧的条目**不**记墓碑（日志型数据，见 pendingDeletions 注释）
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        save()
    }

    /// 浏览器导入（v0.8.0）：按 URL 合并（次数相加、时间取较新），不产生
    /// 云端墓碑；最后按时间倒序裁剪到既有 500 条上限。
    @discardableResult
    func mergeImported(_ imported: [ImportedHistoryEntry]) -> (added: Int, skipped: Int) {
        let result = HistoryImportMerge.merge(
            existing: entries, imported: imported, cap: maxEntries)
        guard result.added > 0 || result.skipped > 0 else { return (0, 0) }
        entries = result.entries
        save()
        return (result.added, result.skipped)
    }

    /// Corrects the title of the most recent entry for `url`. WebKit's
    /// title KVO lands AFTER didFinish, so entries were being recorded with
    /// the stale placeholder title ("Desire") for fast-titling pages.
    func updateEntryTitle(url: String, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = entries.firstIndex(where: { $0.url == url }) else { return }
        // 标题校正是一次真实编辑：盖新戳（否则远端/本地同戳不更新）
        entries[idx].title = trimmed
        entries[idx].updatedAt = Date()
        save()
    }

    /// 去重向导执行（v0.8.10）：保留每组最新行，吸收次数/标题，删除其余。
    func applyDedupe(plan: HistoryDedupePlan.MergePlan, dropIDs: [UUID]) {
        guard let idx = entries.firstIndex(where: { $0.id == plan.keepID }) else { return }
        entries[idx].visitCount = plan.mergedVisitCount
        if !plan.mergedTitle.isEmpty { entries[idx].title = plan.mergedTitle }
        entries.removeAll { dropIDs.contains($0.id) }
        save()
    }

    func removeEntry(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else {
            // 已不在列表（可能先被裁剪）：仍要补记墓碑，服务器上的行才能删掉
            pendingDeletions[id] = Date()
            saveDeletions()
            return
        }
        entries.remove(at: idx)
        pendingDeletions[id] = Date()
        save()
    }

    func recentEntries(count: Int) -> [HistoryEntry] {
        Array(entries.prefix(count))
    }

    /// 轻量导入（v0.8.17 基础件 2）：0.8.16 导出格式的 JSON/CSV →
    /// ImportedHistoryEntry → 既有 mergeImported（URL 合并/次数相加）。
    static func parseImportedJSON(_ data: Data) -> [ImportedHistoryEntry]? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = obj["history"] as? [[String: Any]] else { return nil }
        let iso = ISO8601DateFormatter()
        var out: [ImportedHistoryEntry] = []
        for row in rows {
            guard let url = row["url"] as? String, !url.isEmpty else { continue }
            let visited = (row["visited"] as? String).flatMap { iso.date(from: $0) } ?? Date()
            out.append(ImportedHistoryEntry(
                url: url,
                title: row["title"] as? String ?? "",
                timestamp: visited,
                visitCount: row["visits"] as? Int ?? 1))
        }
        return out.isEmpty ? nil : out
    }

    static func parseImportedCSV(_ text: String) -> [ImportedHistoryEntry]? {
        let rows = SpreadsheetReader.parseDelimited(text, delimiter: ",")
        guard let header = rows.first, header.count >= 4 else { return nil }
        let iso = ISO8601DateFormatter()
        var out: [ImportedHistoryEntry] = []
        for row in rows.dropFirst() where row.count >= 4 {
            guard !row[1].isEmpty else { continue }
            out.append(ImportedHistoryEntry(
                url: row[1],
                title: row[0],
                timestamp: iso.date(from: row[3]) ?? Date(),
                visitCount: Int(row[2]) ?? 1))
        }
        return out.isEmpty ? nil : out
    }

    /// 面板入口：选 JSON/CSV 文件 → 合并导入，返回 (added, skipped)。
    func importLightFormat() -> (added: Int, skipped: Int)? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .commaSeparatedText]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let imported: [ImportedHistoryEntry]?
        if url.pathExtension.lowercased() == "json" {
            imported = (try? Data(contentsOf: url)).flatMap(Self.parseImportedJSON)
        } else {
            imported = (try? String(contentsOf: url, encoding: .utf8)).flatMap(Self.parseImportedCSV)
        }
        guard let imported else { return nil }
        return mergeImported(imported)
    }

    /// 轻量导出（v0.8.16 基础件 7）：JSON（全字段）/ CSV（title,url,visits,visited）。
    func exportJSON() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "history.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let rows: [[String: Any]] = entries.map { e in
            ["title": e.title, "url": e.url, "visits": e.visitCount,
             "visited": ISO8601DateFormatter().string(from: e.timestamp)]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["history": rows], options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: url)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func exportCSV() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "history.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var lines = ["title,url,visits,visited"]
        for e in entries {
            lines.append([
                SpreadsheetBuffer.csvLine([e.title]),
                SpreadsheetBuffer.csvLine([e.url]),
                String(e.visitCount),
                SpreadsheetBuffer.csvLine([ISO8601DateFormatter().string(from: e.timestamp)]),
            ].joined(separator: ","))
        }
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func clearAll() {
        let now = Date()
        for entry in entries { pendingDeletions[entry.id] = now }
        entries.removeAll()
        save()
    }

    func removeAll(from domain: String) {
        let now = Date()
        var removed = false
        entries.removeAll { entry in
            guard let url = URL(string: entry.url), let host = url.host else { return false }
            let hit = host == domain || host.hasSuffix(".\(domain)")
            if hit { pendingDeletions[entry.id] = now; removed = true }
            return hit
        }
        if removed { save() }
    }

    func removeAll(before date: Date) {
        let now = Date()
        var removed = false
        entries.removeAll { entry in
            if entry.timestamp < date { pendingDeletions[entry.id] = now; removed = true; return true }
            return false
        }
        if removed { save() }
    }

    /// 删除 `[start, end)` 内的条目（end=nil = 从 start 到现在）。
    /// 面板的"清除今天/昨天/本周/本月"走这里——此前误用 `removeAll(before:)`，
    /// 把"清除今天"做成了"删除今天以前的全部"（v0.9.1 件 9）。
    func removeAll(from start: Date, to end: Date? = nil) {
        let now = Date()
        var removed = false
        entries.removeAll { entry in
            guard entry.timestamp >= start else { return false }
            if let end, entry.timestamp >= end { return false }
            pendingDeletions[entry.id] = now
            removed = true
            return true
        }
        if removed { save() }
    }

    func removeAll(after date: Date) {
        let now = Date()
        var removed = false
        entries.removeAll { entry in
            if entry.timestamp >= date { pendingDeletions[entry.id] = now; removed = true; return true }
            return false
        }
        if removed { save() }
    }

    // MARK: - 云同步（SyncStore 调用；合并逻辑在 SyncMerge.HistorySync，纯逻辑可测）

    /// 远端合并结果落地：整表替换、**不盖戳、不裁剪**（合并可能短暂超出
    /// maxEntries，由下一次本地写入自然收敛；这里的行都已在服务器有 LWW 戳）。
    func replaceForSync(_ merged: [HistoryEntry]) {
        entries = merged
        save()
    }

    /// push 裁决（applied/conflict 都算服务端权威）后清已裁决的墓碑。
    func clearPendingDeletions(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for id in ids { pendingDeletions.removeValue(forKey: id) }
        saveDeletions()
    }

    // MARK: - 持久化

    private func load() {
        // Migrated store: read from DiskStore first.
        if let decoded = DiskStore.load([HistoryEntry].self, key: storageKey) {
            entries = Self.normalize(decoded)
        } else if let data = AppPrefs.defaults.data(forKey: legacyKey),
                  let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            // One-time migration from legacy UserDefaults blob.
            entries = Self.normalize(decoded)
            DiskStore.save(entries, key: storageKey)
            AppPrefs.defaults.removeObject(forKey: legacyKey)
        }
        pendingDeletions = DiskStore.load([UUID: Date].self, key: deletionsKey) ?? [:]
    }

    /// 旧文件的 updatedAt 缺键（nil）→ 用 timestamp 兜底归一，避免 LWW 退化为 .distantPast。
    private static func normalize(_ list: [HistoryEntry]) -> [HistoryEntry] {
        list.map { $0.updatedAt == nil ? HistoryEntry(id: $0.id, url: $0.url, title: $0.title,
                                                      timestamp: $0.timestamp, updatedAt: $0.timestamp)
                       : $0 }
    }

    private func save() {
        DiskStore.save(entries, key: scopedKey)
        saveDeletions()
    }

    private func saveDeletions() {
        pruneDeletions()
        DiskStore.save(pendingDeletions, key: scopedDeletionsKey)
    }

    /// 墓碑上限（0.6.8）：同步裁决会及时清空，但反复"清空历史→同步失败"的
    /// 异常链路可能无限累积——超限淘汰**最旧**的墓碑。被淘汰的删除交给服务端
    /// 90 天 TTL 收敛（丢墓碑 ≠ 数据复活：行随 TTL 过期消失）。
    private func pruneDeletions() {
        guard pendingDeletions.count > Self.maxDeletions else { return }
        let keep = pendingDeletions
            .sorted { $0.value > $1.value }
            .prefix(Self.maxDeletions)
            .map { ($0.key, $0.value) }
        pendingDeletions = Dictionary(uniqueKeysWithValues: keep)
    }

    /// AppState.applyProfile 驱动（0.3.5）。
    func applyScope(profileID: UUID?) {
        guard scopeID != profileID else { return }
        save()
        scopeID = profileID
        entries = Self.normalize(DiskStore.load([HistoryEntry].self, key: scopedKey) ?? [])
        pendingDeletions = DiskStore.load([UUID: Date].self, key: scopedDeletionsKey) ?? [:]
    }
}
