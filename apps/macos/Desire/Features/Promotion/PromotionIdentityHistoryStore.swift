import Combine
import Foundation

/// 运营账号身份观测历史本地存储（v0.9.39 P-11）。
///
/// 仅保存脱敏观测元数据（无 Cookie/HTML/密钥）；历史只读展示，绝不参与
/// 准备/发布授权。损坏文件回退空列表并给出 loadWarning。
@MainActor
final class PromotionIdentityHistoryStore: ObservableObject {
    static let shared = PromotionIdentityHistoryStore()
    static let key = "promotion.identityHistory"

    @Published private(set) var entries: [PromotionIdentityHistoryCore.Entry] = []
    @Published private(set) var loadWarning: String?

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
        if let file = DiskStore.load(PromotionIdentityHistoryCore.HistoryFile.self, key: Self.key) {
            entries = PromotionIdentityHistoryCore.prune(file.entries)
            loadWarning = nil
        } else {
            entries = []
            loadWarning = "corrupt-history"
        }
    }

    @discardableResult
    func record(_ observation: PromotionIdentityObservation) -> PromotionIdentityHistoryCore.Entry? {
        entries = PromotionIdentityHistoryCore.record(
            entries: entries, accountID: observation.accountID,
            bindingHash: observation.bindingHash, origin: observation.origin,
            checkedAt: observation.checkedAt,
            identityMatched: observation.identityMatched,
            source: observation.source, stableID: observation.stableID,
            code: observation.code)
        persist()
        return entries.first {
            $0.accountID == observation.accountID && $0.checkedAt == observation.checkedAt
        } ?? entries.first { $0.accountID == observation.accountID }
    }

    func entries(for accountID: UUID, limit: Int = 50) -> [PromotionIdentityHistoryCore.Entry] {
        let bounded = max(1, min(limit, PromotionIdentityHistoryCore.maxTotalEntries))
        return Array(entries.filter { $0.accountID == accountID }.prefix(bounded))
    }

    func count(for accountID: UUID) -> Int {
        entries.filter { $0.accountID == accountID }.count
    }

    func latest(for accountID: UUID) -> PromotionIdentityHistoryCore.Entry? {
        entries.first { $0.accountID == accountID }
    }

    @discardableResult
    func clear(accountID: UUID?) -> Int {
        let before = entries.count
        entries = PromotionIdentityHistoryCore.clear(entries, accountID: accountID)
        persist()
        return before - entries.count
    }

    private func persist() {
        DiskStore.save(PromotionIdentityHistoryCore.HistoryFile(entries: entries), key: Self.key)
        if loadWarning == "corrupt-history" { loadWarning = nil }
    }
}
