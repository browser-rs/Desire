import CryptoKit
import Foundation

/// 竞品变化历史核心（v0.9.37 P-08，Foundation-only 进 harness）。
///
/// 历史单独存本机文件，不写回 `PromotionCompetitorSource`（不进同步），
/// 每条只保留摘要与受限摘录，不复制整页快照。
nonisolated enum CompetitorHistoryCore {
    enum Kind: String, Codable, Equatable, Sendable {
        case baseline, unchanged, changed
    }

    struct ChangeRecord: Codable, Equatable, Identifiable, Sendable {
        var id: UUID
        var checkedAt: Date
        var url: String
        var contentHash: String
        var kind: Kind
        var addedCount: Int
        var removedCount: Int
        var totalLines: Int
        var summary: String
        var added: [String]
        var removed: [String]
        var truncated: Bool
        var usedView: Bool
        var legacy: Bool?

        private enum CodingKeys: String, CodingKey {
            case id, checkedAt, url, contentHash, kind, addedCount, removedCount,
                 totalLines, summary, added, removed, truncated, usedView, legacy
        }

        init(id: UUID, checkedAt: Date, url: String, contentHash: String,
             kind: Kind, addedCount: Int, removedCount: Int, totalLines: Int,
             summary: String, added: [String], removed: [String],
             truncated: Bool, usedView: Bool, legacy: Bool? = nil) {
            self.id = id
            self.checkedAt = checkedAt
            self.url = url
            self.contentHash = contentHash
            self.kind = kind
            self.addedCount = addedCount
            self.removedCount = removedCount
            self.totalLines = totalLines
            self.summary = summary
            self.added = added
            self.removed = removed
            self.truncated = truncated
            self.usedView = usedView
            self.legacy = legacy
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? nil ?? UUID()
            checkedAt = (try? c.decodeIfPresent(Date.self, forKey: .checkedAt)) ?? nil ?? Date()
            url = (try? c.decodeIfPresent(String.self, forKey: .url)) ?? nil ?? ""
            contentHash = (try? c.decodeIfPresent(String.self, forKey: .contentHash)) ?? nil ?? ""
            let rawKind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil ?? "baseline"
            kind = Kind(rawValue: rawKind) ?? .baseline
            addedCount = (try? c.decodeIfPresent(Int.self, forKey: .addedCount)) ?? nil ?? 0
            removedCount = (try? c.decodeIfPresent(Int.self, forKey: .removedCount)) ?? nil ?? 0
            totalLines = (try? c.decodeIfPresent(Int.self, forKey: .totalLines)) ?? nil ?? 0
            summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? nil ?? ""
            added = (try? c.decodeIfPresent([String].self, forKey: .added)) ?? nil ?? []
            removed = (try? c.decodeIfPresent([String].self, forKey: .removed)) ?? nil ?? []
            truncated = (try? c.decodeIfPresent(Bool.self, forKey: .truncated)) ?? nil ?? false
            usedView = (try? c.decodeIfPresent(Bool.self, forKey: .usedView)) ?? nil ?? false
            legacy = (try? c.decodeIfPresent(Bool.self, forKey: .legacy)) ?? nil
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(checkedAt, forKey: .checkedAt)
            try c.encode(url, forKey: .url)
            try c.encode(contentHash, forKey: .contentHash)
            try c.encode(kind.rawValue, forKey: .kind)
            try c.encode(addedCount, forKey: .addedCount)
            try c.encode(removedCount, forKey: .removedCount)
            try c.encode(totalLines, forKey: .totalLines)
            try c.encode(summary, forKey: .summary)
            try c.encode(added, forKey: .added)
            try c.encode(removed, forKey: .removed)
            try c.encode(truncated, forKey: .truncated)
            try c.encode(usedView, forKey: .usedView)
            try c.encodeIfPresent(legacy, forKey: .legacy)
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "id": id.uuidString,
                "checkedAt": CompetitorHistoryCore.isoString(checkedAt),
                "url": url,
                "contentHash": contentHash,
                "kind": kind.rawValue,
                "addedCount": addedCount,
                "removedCount": removedCount,
                "totalLines": totalLines,
                "summary": summary,
                "added": added,
                "removed": removed,
                "truncated": truncated,
                "usedView": usedView,
            ]
            if let legacy { out["legacy"] = legacy }
            return out
        }
    }

    struct StoredFile: Codable, Equatable, Sendable {
        var schemaVersion: Int
        var entries: [String: [ChangeRecord]]

        init(schemaVersion: Int = 1, entries: [String: [ChangeRecord]] = [:]) {
            self.schemaVersion = schemaVersion
            self.entries = entries
        }
    }

    static let maxEntriesPerSource = 40
    static let maxExcerptLines = 20
    static let maxLineChars = 160
    static let maxExcerptBytes = 6_000
    static let maxSummaryChars = 600
    static let maxURLChars = 500

    static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func boundedLines(_ raw: [String], remainingBytes: inout Int) -> (lines: [String], truncated: Bool) {
        var out: [String] = []
        var seen = Set<String>()
        var truncated = false
        for line in raw {
            let cleaned = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n" })
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            guard seen.insert(cleaned).inserted else { continue }
            let clipped = String(cleaned.prefix(maxLineChars))
            if cleaned.count > maxLineChars { truncated = true }
            guard out.count < maxExcerptLines else { truncated = true; continue }
            let cost = clipped.utf8.count + 3
            guard cost <= remainingBytes else { truncated = true; continue }
            remainingBytes -= cost
            out.append(clipped)
        }
        if raw.count > out.count { truncated = true }
        return (out, truncated)
    }

    static func record(kind: Kind, url: String, contentHash: String,
                       totalLines: Int, summary: String,
                       added: [String], removed: [String],
                       usedView: Bool, checkedAt: Date = Date(),
                       legacy: Bool = false, id: UUID = UUID()) -> ChangeRecord {
        var budget = maxExcerptBytes
        let boundedAdded = boundedLines(added, remainingBytes: &budget)
        let boundedRemoved = boundedLines(removed, remainingBytes: &budget)
        return ChangeRecord(
            id: id, checkedAt: checkedAt,
            url: String(url.prefix(maxURLChars)),
            contentHash: contentHash, kind: kind,
            addedCount: added.count, removedCount: removed.count,
            totalLines: max(0, totalLines),
            summary: String(summary.prefix(maxSummaryChars)),
            added: boundedAdded.lines, removed: boundedRemoved.lines,
            truncated: boundedAdded.truncated || boundedRemoved.truncated,
            usedView: usedView, legacy: legacy ? true : nil)
    }

    static func append(_ record: ChangeRecord, to history: [ChangeRecord]) -> [ChangeRecord] {
        var out = history.filter { $0.id != record.id }
        out.insert(record, at: 0)
        if out.count > maxEntriesPerSource {
            out.removeLast(out.count - maxEntriesPerSource)
        }
        return out
    }

    /// 旧数据迁移：只从既有 last 字段种子一条 legacy 记录，不伪造 hash/摘录/增删数。
    static func migrated(from source: PromotionCompetitorSource) -> [ChangeRecord] {
        let summary = source.lastChangeSummary ?? ""
        guard source.lastCheckedAt != nil || source.lastChangeAt != nil || !summary.isEmpty else {
            return []
        }
        let checked = source.lastCheckedAt ?? source.lastChangeAt ?? source.createdAt
        let kind: Kind = summary.isEmpty ? .baseline : .changed
        return [record(kind: kind, url: source.url, contentHash: "",
                       totalLines: 0, summary: summary,
                       added: [], removed: [], usedView: false,
                       checkedAt: checked, legacy: true)]
    }

    static func encode(_ entries: [UUID: [ChangeRecord]]) -> Data? {
        let mapped = Dictionary(uniqueKeysWithValues: entries.map { ($0.key.uuidString, $0.value) })
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(StoredFile(entries: mapped))
    }

    static func decode(_ data: Data) -> [UUID: [ChangeRecord]]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let file = try? decoder.decode(StoredFile.self, from: data) else { return nil }
        var out: [UUID: [ChangeRecord]] = [:]
        for (key, value) in file.entries {
            guard let id = UUID(uuidString: key) else { continue }
            out[id] = Array(value.prefix(maxEntriesPerSource))
        }
        return out
    }
}
