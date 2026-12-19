import Combine
import Foundation
import os

/// 运营帖文案修订历史本地存储（v0.9.43 P-15）。
///
/// 只落本地 `DiskStore` 文件 `promotion.postRevisions`（不参与同步域）。
/// 损坏/未知版本回退空列表并给出 `loadWarning`，不阻断帖子编辑/发布主流程。
@MainActor
final class PromotionPostRevisionStore: ObservableObject {
    static let shared = PromotionPostRevisionStore()
    static let key = "promotion.postRevisions"

    @Published private(set) var entries: [PromotionPostRevisionCore.Snapshot] = []
    @Published private(set) var loadWarning: String?

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
        category: "promotion-post-revisions")

    private init() {
        load()
    }

    private var fileURL: URL {
        DiskStore.directory.appendingPathComponent("\(Self.key).json")
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            entries = []
            loadWarning = nil
            return
        }
        if let file = DiskStore.load(PromotionPostRevisionCore.HistoryFile.self, key: Self.key),
           file.version == PromotionPostRevisionCore.historyVersion,
           file.entries.allSatisfy({ PromotionPostRevisionCore.validate($0) == nil }) {
            entries = PromotionPostRevisionCore.prune(file.entries)
            loadWarning = nil
        } else {
            Self.log.warning("post revision history unreadable; starting empty")
            entries = []
            loadWarning = PromotionPostRevisionCore.Failure.corruptHistory.rawValue
        }
    }

    @discardableResult
    func capture(_ post: PromotionPost, reason: PromotionPostRevisionCore.Reason,
                 now: Date = Date()) -> PromotionPostRevisionCore.Snapshot? {
        switch PromotionPostRevisionCore.snapshot(of: post, reason: reason, now: now) {
        case .failure(let failure):
            Self.log.notice("post revision capture skipped: \(failure.rawValue, privacy: .public)")
            return nil
        case .success(let snapshot):
            let before = entries
            let recorded: [PromotionPostRevisionCore.Snapshot]
            if reason == .beforeRestore {
                // 恢复前当前版本即使与最新历史同内容也保留 before-restore 标记。
                var next = before
                next.insert(snapshot, at: 0)
                recorded = next
            } else {
                recorded = PromotionPostRevisionCore.record(snapshot, into: before)
            }
            guard recorded.count > before.count else { return nil }
            let pruned = PromotionPostRevisionCore.prune(recorded)
            entries = pruned
            persist()
            return pruned.first { $0.id == snapshot.id }
        }
    }

    func entries(for postID: UUID,
                 limit: Int = PromotionPostRevisionCore.maxPerPost) -> [PromotionPostRevisionCore.Snapshot] {
        PromotionPostRevisionCore.entries(for: postID, in: entries, limit: limit)
    }

    func snapshot(id: UUID) -> PromotionPostRevisionCore.Snapshot? {
        entries.first { $0.id == id }
    }

    @discardableResult
    func removeAll(for postID: UUID) -> Int {
        let before = entries.count
        entries.removeAll { $0.postID == postID }
        let removed = before - entries.count
        if removed > 0 { persist() }
        return removed
    }

    func reload() {
        load()
    }

    private func persist() {
        DiskStore.save(
            PromotionPostRevisionCore.HistoryFile(
                version: PromotionPostRevisionCore.historyVersion, entries: entries),
            key: Self.key)
        if loadWarning != nil { loadWarning = nil }
    }
}
