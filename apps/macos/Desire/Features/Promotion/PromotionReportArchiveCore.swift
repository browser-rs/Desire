import CryptoKit
import Foundation

/// 运营周报冻结与可交付证据包核心（v0.9.37 P-09，Foundation-only 进 harness）。
///
/// 快照一旦冻结永不更新：保存当时的 Markdown、摘要、指标覆盖率和双哈希；
/// 导出包从同一份快照派生 `report.md` / `report.json` / `manifest.json`，
/// 不重新从 Store 生成，保证可复现。
nonisolated enum PromotionReportArchiveCore {
    static let schemaVersion = 1
    static let minPeriodDays = 1
    static let maxPeriodDays = 90
    static let maxMarkdownBytes = 2 * 1024 * 1024
    static let maxSnapshotBytes = 5 * 1024 * 1024

    struct ArchiveError: Error, Equatable, Sendable {
        var code: String
        var message: String
    }

    struct CoverageRow: Codable, Equatable, Sendable {
        var field: String
        var measured: Int
        var missing: Int
        var zero: Int
        var legacy: Int
        var unknownSource: Int
        var windowed: Int
        var sources: [String: Int]

        var bridgeJSON: [String: Any] {
            [
                "field": field, "measured": measured, "missing": missing,
                "zero": zero, "legacy": legacy, "unknownSource": unknownSource,
                "windowed": windowed, "sources": sources,
            ]
        }
    }

    struct Summary: Codable, Equatable, Sendable {
        var goalCount: Int
        var publishedInPeriod: Int
        var totalPublished: Int
        var accounts: Int
        var interactionsInPeriod: Int
        var experiments: Int
        var lessonsInPeriod: Int
        var measuredViews: Int
        var missingViews: Int
        var zeroViews: Int

        var bridgeJSON: [String: Any] {
            [
                "goalCount": goalCount, "publishedInPeriod": publishedInPeriod,
                "totalPublished": totalPublished, "accounts": accounts,
                "interactionsInPeriod": interactionsInPeriod,
                "experiments": experiments, "lessonsInPeriod": lessonsInPeriod,
                "measuredViews": measuredViews, "missingViews": missingViews,
                "zeroViews": zeroViews,
            ]
        }
    }

    struct Snapshot: Codable, Equatable, Identifiable, Sendable {
        var id: UUID
        var schemaVersion: Int
        var createdAt: Date
        var periodStart: Date
        var periodEnd: Date
        var periodDays: Int
        var markdown: String
        var markdownSHA256: String
        var summary: Summary
        var coverage: [CoverageRow]
        var contentSHA256: String

        private enum CodingKeys: String, CodingKey {
            case id, schemaVersion, createdAt, periodStart, periodEnd,
                 periodDays, markdown, markdownSHA256, summary, coverage,
                 contentSHA256
        }

        init(id: UUID, schemaVersion: Int, createdAt: Date, periodStart: Date,
             periodEnd: Date, periodDays: Int, markdown: String,
             markdownSHA256: String, summary: Summary,
             coverage: [CoverageRow], contentSHA256: String) {
            self.id = id
            self.schemaVersion = schemaVersion
            self.createdAt = createdAt
            self.periodStart = periodStart
            self.periodEnd = periodEnd
            self.periodDays = periodDays
            self.markdown = markdown
            self.markdownSHA256 = markdownSHA256
            self.summary = summary
            self.coverage = coverage
            self.contentSHA256 = contentSHA256
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? nil ?? UUID()
            schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? nil ?? 1
            createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? nil ?? Date()
            periodStart = (try? c.decodeIfPresent(Date.self, forKey: .periodStart)) ?? nil ?? Date()
            periodEnd = (try? c.decodeIfPresent(Date.self, forKey: .periodEnd)) ?? nil ?? Date()
            periodDays = (try? c.decodeIfPresent(Int.self, forKey: .periodDays)) ?? nil ?? 7
            markdown = (try? c.decodeIfPresent(String.self, forKey: .markdown)) ?? nil ?? ""
            markdownSHA256 = (try? c.decodeIfPresent(String.self, forKey: .markdownSHA256)) ?? nil ?? ""
            summary = (try? c.decodeIfPresent(Summary.self, forKey: .summary)) ?? nil
                ?? Summary(goalCount: 0, publishedInPeriod: 0, totalPublished: 0,
                           accounts: 0, interactionsInPeriod: 0, experiments: 0,
                           lessonsInPeriod: 0, measuredViews: 0, missingViews: 0,
                           zeroViews: 0)
            coverage = (try? c.decodeIfPresent([CoverageRow].self, forKey: .coverage)) ?? nil ?? []
            contentSHA256 = (try? c.decodeIfPresent(String.self, forKey: .contentSHA256)) ?? nil ?? ""
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(schemaVersion, forKey: .schemaVersion)
            try c.encode(createdAt, forKey: .createdAt)
            try c.encode(periodStart, forKey: .periodStart)
            try c.encode(periodEnd, forKey: .periodEnd)
            try c.encode(periodDays, forKey: .periodDays)
            try c.encode(markdown, forKey: .markdown)
            try c.encode(markdownSHA256, forKey: .markdownSHA256)
            try c.encode(summary, forKey: .summary)
            try c.encode(coverage, forKey: .coverage)
            try c.encode(contentSHA256, forKey: .contentSHA256)
        }
    }

    struct Meta: Codable, Equatable, Identifiable, Sendable {
        var id: UUID
        var createdAt: Date
        var periodStart: Date
        var periodEnd: Date
        var periodDays: Int
        var summary: Summary
        var contentSHA256: String
        var schemaVersion: Int

        var bridgeJSON: [String: Any] {
            [
                "id": id.uuidString,
                "createdAt": PromotionReportArchiveCore.isoString(createdAt),
                "periodStart": PromotionReportArchiveCore.isoString(periodStart),
                "periodEnd": PromotionReportArchiveCore.isoString(periodEnd),
                "periodDays": periodDays,
                "summary": summary.bridgeJSON,
                "contentSHA256": contentSHA256,
                "schemaVersion": schemaVersion,
            ]
        }
    }

    private struct Canonical: Codable {
        var schemaVersion: Int
        var periodStart: Date
        var periodEnd: Date
        var periodDays: Int
        var markdownSHA256: String
        var summary: Summary
        var coverage: [CoverageRow]
    }

    static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func validatePeriod(_ days: Int) -> String? {
        guard (minPeriodDays...maxPeriodDays).contains(days) else { return "invalid-period" }
        return nil
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func canonicalData(for snapshot: Snapshot) -> Data? {
        let canonical = Canonical(
            schemaVersion: snapshot.schemaVersion,
            periodStart: snapshot.periodStart,
            periodEnd: snapshot.periodEnd,
            periodDays: snapshot.periodDays,
            markdownSHA256: snapshot.markdownSHA256,
            summary: snapshot.summary,
            coverage: snapshot.coverage)
        return try? encoder().encode(canonical)
    }

    static func coverageRows(_ coverage: MetricProvenanceCore.Coverage) -> [CoverageRow] {
        MetricProvenanceCore.Field.allCases.map { field in
            let row = coverage.field(field)
            return CoverageRow(field: field.rawValue, measured: row.measured,
                               missing: row.missing, zero: row.zero,
                               legacy: row.legacy, unknownSource: row.unknownSource,
                               windowed: row.windowed, sources: row.sources)
        }
    }

    static func makeSnapshot(goals: [PromotionGoal], posts: [PromotionPost],
                             accounts: [PromotionAccount], lessons: [PromotionLesson],
                             interactions: [PromotionInteraction],
                             experiments: [PromotionExperiment],
                             now: Date = Date(), periodDays: Int = 7,
                             id: UUID = UUID()) -> Result<Snapshot, ArchiveError> {
        if let code = validatePeriod(periodDays) {
            return .failure(ArchiveError(code: code,
                                         message: "periodDays must be between \(minPeriodDays) and \(maxPeriodDays)"))
        }
        let from = now.addingTimeInterval(-Double(periodDays) * 86_400)
        let markdown = PromotionReport.markdown(
            goals: goals, posts: posts, accounts: accounts, lessons: lessons,
            interactions: interactions, experiments: experiments,
            now: now, periodDays: periodDays)
        guard markdown.utf8.count <= maxMarkdownBytes else {
            return .failure(ArchiveError(code: "snapshot-too-large",
                                         message: "markdown exceeds \(maxMarkdownBytes) bytes"))
        }
        let coverage = MetricProvenanceCore.coverage(posts: posts, from: from, to: now)
        let rows = coverageRows(coverage)
        let activeAvg = coverage.views
        let summary = Summary(
            goalCount: PromotionSummary.progress(goals: goals, posts: posts, now: now).count,
            publishedInPeriod: posts.filter {
                $0.status == .published && ($0.publishedAt ?? .distantPast) >= from
            }.count,
            totalPublished: posts.filter { $0.status == .published }.count,
            accounts: accounts.filter(\.isActive).count,
            interactionsInPeriod: interactions.filter { $0.createdAt >= from }.count,
            experiments: experiments.count,
            lessonsInPeriod: lessons.filter { $0.createdAt >= from }.count,
            measuredViews: activeAvg.measured,
            missingViews: activeAvg.missing,
            zeroViews: activeAvg.zero)
        let markdownHash = sha256Hex(Data(markdown.utf8))
        var snapshot = Snapshot(
            id: id, schemaVersion: schemaVersion, createdAt: now,
            periodStart: from, periodEnd: now, periodDays: periodDays,
            markdown: markdown, markdownSHA256: markdownHash,
            summary: summary, coverage: rows, contentSHA256: "")
        guard let data = canonicalData(for: snapshot) else {
            return .failure(ArchiveError(code: "verification-failed",
                                         message: "could not compute snapshot hash"))
        }
        snapshot.contentSHA256 = sha256Hex(data)
        guard let encoded = encode(snapshot), encoded.count <= maxSnapshotBytes else {
            return .failure(ArchiveError(code: "snapshot-too-large",
                                         message: "snapshot exceeds \(maxSnapshotBytes) bytes"))
        }
        return .success(snapshot)
    }

    static func verify(_ snapshot: Snapshot) -> Bool {
        guard snapshot.schemaVersion == schemaVersion,
              snapshot.periodDays >= minPeriodDays, snapshot.periodDays <= maxPeriodDays,
              snapshot.markdown.utf8.count <= maxMarkdownBytes else { return false }
        guard sha256Hex(Data(snapshot.markdown.utf8)) == snapshot.markdownSHA256 else { return false }
        guard let data = canonicalData(for: snapshot) else { return false }
        return sha256Hex(data) == snapshot.contentSHA256
    }

    static func encode(_ snapshot: Snapshot) -> Data? {
        try? encoder().encode(snapshot)
    }

    static func decode(_ data: Data) -> Snapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(Snapshot.self, from: data)
    }

    static func meta(_ snapshot: Snapshot) -> Meta {
        Meta(id: snapshot.id, createdAt: snapshot.createdAt,
             periodStart: snapshot.periodStart, periodEnd: snapshot.periodEnd,
             periodDays: snapshot.periodDays, summary: snapshot.summary,
             contentSHA256: snapshot.contentSHA256,
             schemaVersion: snapshot.schemaVersion)
    }

    static func bridgeJSON(_ snapshot: Snapshot, includeMarkdown: Bool = true) -> [String: Any] {
        var out: [String: Any] = [
            "id": snapshot.id.uuidString,
            "schemaVersion": snapshot.schemaVersion,
            "createdAt": isoString(snapshot.createdAt),
            "periodStart": isoString(snapshot.periodStart),
            "periodEnd": isoString(snapshot.periodEnd),
            "periodDays": snapshot.periodDays,
            "markdownSHA256": snapshot.markdownSHA256,
            "contentSHA256": snapshot.contentSHA256,
            "summary": snapshot.summary.bridgeJSON,
            "coverage": snapshot.coverage.map(\.bridgeJSON),
        ]
        if includeMarkdown { out["markdown"] = snapshot.markdown }
        return out
    }
}
