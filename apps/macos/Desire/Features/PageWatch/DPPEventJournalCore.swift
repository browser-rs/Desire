import CryptoKit
import Foundation

/// DPP 事件日志（v0.9.13 ③-1，Foundation-only）。
///
/// 事件来自活页面或 PageWatch 离屏观察窗；日志只存事件名/摘要/指纹，
/// 不存页面正文。指纹用于跨检查去重，`deliveredAt` 用于交付幂等。
nonisolated struct DPPEventJournalRecord: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var watchID: UUID
    var host: String
    var event: String
    var detail: String
    var observedAt: Date
    var fingerprint: String
    var deliveredAt: Date?
    /// N5：投递失败次数、最近一次尝试、来源（live/offscreen）与死信标记。
    var attempts: Int? = nil
    var lastAttemptAt: Date? = nil
    var source: String? = nil
    var deadLetter: Bool? = nil

    init(id: UUID = UUID(), watchID: UUID, host: String, event: String,
         detail: String, observedAt: Date = Date(),
         fingerprint: String? = nil, deliveredAt: Date? = nil,
         attempts: Int? = nil, lastAttemptAt: Date? = nil,
         source: String? = nil, deadLetter: Bool? = nil) {
        self.id = id
        self.watchID = watchID
        self.host = host
        self.event = event
        self.detail = String(detail.prefix(2048))
        self.observedAt = observedAt
        self.fingerprint = fingerprint ?? DPPEventJournalCore.fingerprint(
            host: host, event: event, detail: detail)
        self.deliveredAt = deliveredAt
        self.attempts = attempts
        self.lastAttemptAt = lastAttemptAt
        self.source = source
        self.deadLetter = deadLetter
    }
}

nonisolated enum DPPEventJournalCore {
    static let defaultCap = 1000
    static let defaultRetention: TimeInterval = 7 * 24 * 3600
    static let defaultDedupeWindow: TimeInterval = 300
    static let maxAttempts = 3

    static func fingerprint(host: String, event: String, detail: String) -> String {
        let normalized = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = host.lowercased() + "\u{1F}" + event + "\u{1F}" + normalized
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func append(_ record: DPPEventJournalRecord,
                       to records: [DPPEventJournalRecord],
                       dedupeWindow: TimeInterval = defaultDedupeWindow,
                       cap: Int = defaultCap) -> [DPPEventJournalRecord] {
        // N5：跨 watch 去重（live 与 offscreen 对同一事件只记一次）。
        let duplicate = records.contains { existing in
            existing.fingerprint == record.fingerprint
                && abs(existing.observedAt.timeIntervalSince(record.observedAt)) <= dedupeWindow
        }
        guard !duplicate else { return records }
        var next = records
        next.append(record)
        if next.count > cap { next.removeFirst(next.count - cap) }
        return next
    }

    static func pending(_ records: [DPPEventJournalRecord]) -> [DPPEventJournalRecord] {
        records.filter { $0.deliveredAt == nil && $0.deadLetter != true }
            .sorted { $0.observedAt < $1.observedAt }
    }

    /// 记录一次投递失败；达到上限标 deadLetter（不再自动重试）。
    static func markAttempt(_ ids: Set<UUID>,
                            in records: [DPPEventJournalRecord],
                            now: Date = Date(),
                            maxAttempts: Int = maxAttempts) -> [DPPEventJournalRecord] {
        records.map { record in
            guard ids.contains(record.id) else { return record }
            var next = record
            let attempts = (record.attempts ?? 0) + 1
            next.attempts = attempts
            next.lastAttemptAt = now
            if attempts >= maxAttempts {
                next.deadLetter = true
                next.deliveredAt = now
            }
            return next
        }
    }

    static func deadLetters(_ records: [DPPEventJournalRecord]) -> [DPPEventJournalRecord] {
        records.filter { $0.deadLetter == true }
    }

    static func markDelivered(_ ids: Set<UUID>,
                              in records: [DPPEventJournalRecord],
                              now: Date = Date()) -> [DPPEventJournalRecord] {
        records.map { record in
            guard ids.contains(record.id) else { return record }
            var next = record
            next.deliveredAt = now
            return next
        }
    }

    static func prune(_ records: [DPPEventJournalRecord],
                      now: Date = Date(),
                      retention: TimeInterval = defaultRetention,
                      cap: Int = defaultCap) -> [DPPEventJournalRecord] {
        var next = records.filter {
            now.timeIntervalSince($0.observedAt) <= retention
        }
        if next.count > cap { next.removeFirst(next.count - cap) }
        return next
    }

    static func contains(_ fingerprint: String,
                         watchID: UUID,
                         in records: [DPPEventJournalRecord],
                         within window: TimeInterval,
                         now: Date = Date()) -> Bool {
        records.contains {
            $0.watchID == watchID && $0.fingerprint == fingerprint
                && abs(now.timeIntervalSince($0.observedAt)) <= window
        }
    }
}
