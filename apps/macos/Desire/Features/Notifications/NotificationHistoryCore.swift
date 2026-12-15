import Foundation

/// 通知历史纯逻辑（v0.9.26 ④-2，Foundation-only，进 harness）：
/// 新→旧追加/封顶 200、去重、搜索/筛选、脱敏与按天清理。历史正文是按
/// 实际发送内容（previewsRedacted 时已脱敏）落盘的。
nonisolated enum NotificationHistoryCore {
    static let cap = 200
    static let maxTitle = 200
    static let maxBody = 2_000
    static let defaultLimit = 50
    static let redactedBody = "Open Desire for details."

    struct Record: Codable, Identifiable, Equatable, Sendable {
        var id: UUID = UUID()
        var title: String
        var body: String
        var tier: String
        var outcome: String
        var createdAt: Date
        var source: String? = nil
    }

    enum Outcome: String, CaseIterable, Equatable, Sendable {
        case delivered, held, digest
    }

    static func sanitized(_ record: Record) -> Record {
        var copy = record
        copy.title = String(record.title.prefix(maxTitle))
        copy.body = String(record.body.prefix(maxBody))
        return copy
    }

    /// 新记录放最前；同 id 去重；只留最新 cap 条。
    static func append(_ records: [Record], new record: Record,
                       cap limit: Int = cap) -> [Record] {
        let cleaned = sanitized(record)
        var next = records.filter { $0.id != cleaned.id }
        next.insert(cleaned, at: 0)
        if next.count > limit { next = Array(next.prefix(limit)) }
        return next
    }

    static func filter(_ records: [Record], query: String = "",
                       tier: String? = nil, outcome: String? = nil,
                       limit: Int = defaultLimit) -> [Record] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let maxCount = min(max(limit, 1), cap)
        var result: [Record] = []
        for record in records {
            if let tier, !tier.isEmpty, record.tier != tier { continue }
            if let outcome, !outcome.isEmpty, record.outcome != outcome { continue }
            if !needle.isEmpty {
                let hay = [record.title, record.body, record.source ?? ""]
                    .joined(separator: " ").lowercased()
                if !hay.contains(needle) { continue }
            }
            result.append(record)
            if result.count >= maxCount { break }
        }
        return result
    }

    /// 二次保护：开启预览脱敏时确保正文不含原文。
    static func redacted(_ record: Record, previewsRedacted: Bool) -> Record {
        guard previewsRedacted else { return record }
        var copy = record
        copy.body = redactedBody
        return copy
    }

    /// nil = 全部清空；olderThanDays = 只保留最近这些天内的记录。
    static func clear(_ records: [Record], olderThanDays: Double? = nil,
                      now: Date = Date()) -> [Record] {
        guard let days = olderThanDays, days > 0, days.isFinite else { return [] }
        let cutoff = now.addingTimeInterval(-days * 86_400)
        return records.filter { $0.createdAt >= cutoff }
    }

    static func decode(_ data: Data?) -> [Record] {
        guard let data, let records = try? JSONDecoder().decode([Record].self, from: data) else {
            return []
        }
        return Array(records.prefix(cap))
    }

    static func encode(_ records: [Record]) -> Data? {
        try? JSONEncoder().encode(Array(records.prefix(cap)))
    }
}
