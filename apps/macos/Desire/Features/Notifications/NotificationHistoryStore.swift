import Combine
import Foundation

/// 通知历史持久化（v0.9.26 ④-2）：DiskStore key `notifications.history`，封顶 200。
/// 只记录经 `ProactiveNotificationStore` 投递/扣留/摘要的通知。
@MainActor
final class NotificationHistoryStore: ObservableObject {
    static let shared = NotificationHistoryStore()
    static let storageKey = "notifications.history"

    @Published private(set) var records: [NotificationHistoryCore.Record] = []

    init() {
        records = Array((DiskStore.load([NotificationHistoryCore.Record].self,
                                         key: Self.storageKey) ?? []).prefix(NotificationHistoryCore.cap))
    }

    func record(title: String, body: String, tier: String, outcome: String,
                source: String? = nil) {
        let entry = NotificationHistoryCore.Record(
            title: title, body: body, tier: tier, outcome: outcome,
            createdAt: Date(), source: source)
        records = NotificationHistoryCore.append(records, new: entry)
        persist()
    }

    func append(_ entry: NotificationHistoryCore.Record) {
        records = NotificationHistoryCore.append(records, new: entry)
        persist()
    }

    func clearAll() {
        records = []
        persist()
    }

    @discardableResult
    func clear(olderThanDays: Double? = nil) -> Int {
        records = NotificationHistoryCore.clear(records, olderThanDays: olderThanDays)
        persist()
        return records.count
    }

    private func persist() {
        DiskStore.save(records, key: Self.storageKey)
    }
}
