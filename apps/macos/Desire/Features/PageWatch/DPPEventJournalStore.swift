import Combine
import Foundation

/// DPP 事件日志持久化（v0.9.13 ③-1）。
///
/// 活页面事件由 `PageEventHub` 写入（已交付）；离屏 PageWatch 事件写为待交付，
/// 由隐藏实例 drain。只存事件名/摘要/指纹，不存页面正文。
@MainActor
final class DPPEventJournalStore: ObservableObject {
    static let shared = DPPEventJournalStore()
    static let liveWatchID = UUID(uuidString: "00000000-0000-0000-0000-00000000E7E7")!

    @Published private(set) var records: [DPPEventJournalRecord]
    private static let key = "dpp.eventJournal"

    private init() {
        records = DiskStore.load([DPPEventJournalRecord].self, key: Self.key) ?? []
        records = DPPEventJournalCore.prune(records)
    }

    @discardableResult
    func append(watchID: UUID, host: String, event: String, detail: String,
                delivered: Bool = false, source: String = "offscreen",
                now: Date = Date()) -> UUID {
        let record = DPPEventJournalRecord(
            watchID: watchID, host: host, event: event,
            detail: detail, observedAt: now,
            deliveredAt: delivered ? now : nil, source: source)
        records = DPPEventJournalCore.append(record, to: records)
        records = DPPEventJournalCore.prune(records, now: now)
        persist()
        return record.id
    }

    func pending() -> [DPPEventJournalRecord] {
        DPPEventJournalCore.pending(records)
    }

    func markDelivered(_ ids: Set<UUID>, now: Date = Date()) {
        records = DPPEventJournalCore.markDelivered(ids, in: records, now: now)
        persist()
    }

    func markAttempt(_ ids: Set<UUID>, now: Date = Date()) {
        records = DPPEventJournalCore.markAttempt(ids, in: records, now: now)
        persist()
    }

    /// 手动重试死信：清零 attempts/deadLetter，重新进入 pending。
    func retry(ids: Set<UUID>) {
        records = records.map { record in
            guard ids.contains(record.id) else { return record }
            var next = record
            next.attempts = 0
            next.lastAttemptAt = nil
            next.deadLetter = false
            next.deliveredAt = nil
            return next
        }
        persist()
    }

    func deadLetters(host: String? = nil) -> [DPPEventJournalRecord] {
        DPPEventJournalCore.deadLetters(records)
            .filter { host == nil || $0.host == host }
    }

    func prune(now: Date = Date()) {
        records = DPPEventJournalCore.prune(records, now: now)
        persist()
    }

    func bridgeState(host: String? = nil, limit: Int = 100) -> [String: Any] {
        let filtered = records.filter { host == nil || $0.host == host }
            .suffix(max(1, min(limit, 500)))
        return [
            "count": filtered.count,
            "pending": filtered.filter { $0.deliveredAt == nil && $0.deadLetter != true }.count,
            "dead": filtered.filter { $0.deadLetter == true }.count,
            "events": filtered.map { record in
                [
                    "id": record.id.uuidString,
                    "watchID": record.watchID.uuidString,
                    "host": record.host,
                    "event": record.event,
                    "detail": record.detail,
                    "observedAt": record.observedAt.timeIntervalSince1970,
                    "delivered": record.deliveredAt != nil,
                    "attempts": record.attempts ?? 0,
                    "lastAttemptAt": record.lastAttemptAt?.timeIntervalSince1970 ?? NSNull(),
                    "source": record.source ?? "",
                    "deadLetter": record.deadLetter == true,
                ] as [String: Any]
            },
        ]
    }

    private func persist() {
        DiskStore.save(records, key: Self.key)
    }
}
