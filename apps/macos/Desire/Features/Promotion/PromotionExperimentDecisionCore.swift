import CryptoKit
import Foundation

/// 实验决策证据快照/本地历史纯逻辑（v0.9.47 P-18，Foundation-only 进 harness）。
nonisolated enum PromotionExperimentDecisionCore {
    static let schema = "desire-experiment-decision/1"
    static let historyVersion = 1
    static let maxEntries = 50
    static let maxSamples = 200
    static let maxFileBytes = 2 * 1024 * 1024

    struct FrozenVariant: Codable, Equatable, Sendable {
        var variant: String
        var samples: Int
        var average: Double?
        var missing: Int
    }

    struct FrozenReport: Codable, Equatable, Sendable {
        var metric: String
        var plannedSamples: Int
        var variants: [FrozenVariant]
        var isReady: Bool
        var leader: String?
        var detail: String
        var missingSamples: Int
        var comparable: Bool
        var warnings: [String]
        var sources: [String]
        var windowedSamples: Int
    }

    struct Sample: Codable, Equatable, Sendable {
        var postID: UUID
        var title: String
        var platform: String
        var variant: String
        var value: Int?
        var source: String
        var windowStart: Date?
        var windowEnd: Date?
        var publishedAt: Date?
    }

    struct Snapshot: Codable, Equatable, Sendable, Identifiable {
        var schema: String = PromotionExperimentDecisionCore.schema
        var id: UUID
        var experimentID: UUID
        var capturedAt: Date
        var decision: String
        var previousDecision: String?
        var note: String?
        var experimentTitle: String
        var hypothesis: String
        var campaignID: UUID?
        var metric: String
        var plannedSamples: Int
        var variants: [String]
        var startedAt: Date
        var report: FrozenReport
        var samples: [Sample]
        var samplesTruncated: Bool
        var contentSHA256: String = ""
    }

    struct HistoryFile: Codable, Equatable, Sendable {
        var version: Int = PromotionExperimentDecisionCore.historyVersion
        var experimentID: UUID
        var entries: [Snapshot]
    }

    struct LoadResult: Equatable, Sendable {
        var entries: [Snapshot]
        var invalidCount: Int
        var warning: String?
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case experimentNotFound = "experiment-not-found"
        case confirmRequired = "confirm-required"
        case historyWriteFailed = "history-write-failed"
        case applyFailed = "apply-failed"
        case entryNotFound = "entry-not-found"
        case invalidEntry = "invalid-entry"
    }

    private static func canonicalEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(MonthlyUsageReportCore.iso(date))
        }
        return encoder
    }

    static func contentHash(_ snapshot: Snapshot) -> String {
        var copy = snapshot
        copy.contentSHA256 = ""
        guard let data = try? canonicalEncoder().encode(copy) else { return "" }
        return MonthlyUsageReportCore.sha256Hex(data)
    }

    static func validate(_ snapshot: Snapshot, experimentID: UUID? = nil) -> Bool {
        guard snapshot.schema == schema, !snapshot.contentSHA256.isEmpty else { return false }
        if let experimentID, snapshot.experimentID != experimentID { return false }
        return contentHash(snapshot) == snapshot.contentSHA256
    }

    static func metricValue(_ post: PromotionPost, metric: PromotionExperiment.Metric) -> Int? {
        switch metric {
        case .views: return post.latestMetrics?.views
        case .likes: return post.latestMetrics?.likes
        case .comments: return post.latestMetrics?.comments
        }
    }

    static func makeSnapshot(experiment: PromotionExperiment, posts: [PromotionPost],
                             decision: PromotionExperiment.Decision,
                             previousDecision: PromotionExperiment.Decision?,
                             note: String?, now: Date = Date()) -> Snapshot {
        let report = PromotionExperimentAnalysis.report(experiment: experiment, posts: posts)
        let frozen = FrozenReport(
            metric: report.metric.rawValue,
            plannedSamples: report.plannedSamples,
            variants: report.variants.map {
                FrozenVariant(variant: $0.variant, samples: $0.samples,
                              average: $0.average, missing: $0.missing)
            },
            isReady: report.isReady,
            leader: report.leader,
            detail: report.detail,
            missingSamples: report.missingSamples,
            comparable: report.comparable,
            warnings: report.warnings,
            sources: report.sources,
            windowedSamples: report.windowedSamples)
        var samples: [Sample] = []
        var truncated = false
        for variant in experiment.variants {
            for post in posts {
                guard post.status == .published, post.variantLabel == variant else { continue }
                if let campaignID = experiment.campaignID, post.campaignID != campaignID { continue }
                if samples.count >= maxSamples {
                    truncated = true
                    break
                }
                let provenance = post.latestProvenance
                samples.append(Sample(
                    postID: post.id, title: post.title, platform: post.platform,
                    variant: variant, value: metricValue(post, metric: experiment.metric),
                    source: MetricProvenanceCore.sourceDisplay(provenance),
                    windowStart: provenance?.windowStart,
                    windowEnd: provenance?.windowEnd,
                    publishedAt: post.publishedAt))
            }
            if truncated { break }
        }
        var snapshot = Snapshot(
            id: UUID(), experimentID: experiment.id, capturedAt: now,
            decision: decision.rawValue, previousDecision: previousDecision?.rawValue,
            note: note,
            experimentTitle: experiment.title, hypothesis: experiment.hypothesis,
            campaignID: experiment.campaignID, metric: experiment.metric.rawValue,
            plannedSamples: experiment.plannedSamples, variants: experiment.variants,
            startedAt: experiment.startedAt, report: frozen, samples: samples,
            samplesTruncated: truncated, contentSHA256: "")
        snapshot.contentSHA256 = contentHash(snapshot)
        return snapshot
    }

    static func prune(_ entries: [Snapshot]) -> [Snapshot] {
        // 同一秒内多次决策时 capturedAt 可能相等（编码精度到秒），保留原顺序
        // 作为次级排序：调用方按 newest-first 传入/前插，不能按随机 UUID 重排。
        let indexed = Array(entries.enumerated())
        let sorted = indexed.sorted { lhs, rhs in
            if lhs.element.capturedAt != rhs.element.capturedAt {
                return lhs.element.capturedAt > rhs.element.capturedAt
            }
            return lhs.offset < rhs.offset
        }
        return sorted.prefix(maxEntries).map(\.element)
    }

    static func encodeHistory(experimentID: UUID, entries: [Snapshot]) -> Data? {
        let file = HistoryFile(experimentID: experimentID, entries: prune(entries))
        return try? canonicalEncoder().encode(file)
    }

    static func loadHistory(_ data: Data, experimentID: UUID) -> LoadResult {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return LoadResult(entries: [], invalidCount: 0, warning: "history-unreadable")
        }
        let rawEntries = obj["entries"] as? [Any] ?? []
        var valid: [Snapshot] = []
        var invalid = 0
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let raw = try c.decode(String.self)
            guard let date = MonthlyUsageReportCore.parseISO(raw) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid ISO8601 date")
            }
            return date
        }
        for raw in rawEntries {
            guard JSONSerialization.isValidJSONObject(raw),
                  let entryData = try? JSONSerialization.data(withJSONObject: raw),
                  let snapshot = try? decoder.decode(Snapshot.self, from: entryData),
                  snapshot.experimentID == experimentID,
                  validate(snapshot, experimentID: experimentID) else {
                invalid += 1
                continue
            }
            valid.append(snapshot)
        }
        let warning = invalid > 0 ? "invalid-entries-skipped:\(invalid)" : nil
        return LoadResult(entries: prune(valid), invalidCount: invalid, warning: warning)
    }

    static func metadataJSON(_ snapshot: Snapshot) -> [String: Any] {
        var row: [String: Any] = [
            "id": snapshot.id.uuidString,
            "capturedAt": MonthlyUsageReportCore.iso(snapshot.capturedAt),
            "decision": snapshot.decision,
            "title": snapshot.experimentTitle,
            "metric": snapshot.metric,
            "isReady": snapshot.report.isReady,
            "comparable": snapshot.report.comparable,
            "samplesTruncated": snapshot.samplesTruncated,
            "contentSHA256": snapshot.contentSHA256,
        ]
        if let prev = snapshot.previousDecision { row["previousDecision"] = prev }
        if let leader = snapshot.report.leader { row["leader"] = leader }
        if let note = snapshot.note, !note.isEmpty { row["note"] = note }
        return row
    }

    static func snapshotJSON(_ snapshot: Snapshot) -> [String: Any] {
        var out = metadataJSON(snapshot)
        out["schema"] = snapshot.schema
        out["experimentID"] = snapshot.experimentID.uuidString
        out["hypothesis"] = snapshot.hypothesis
        out["plannedSamples"] = snapshot.plannedSamples
        out["variants"] = snapshot.variants
        out["detail"] = snapshot.report.detail
        out["missingSamples"] = snapshot.report.missingSamples
        out["sources"] = snapshot.report.sources
        out["windowedSamples"] = snapshot.report.windowedSamples
        out["warnings"] = snapshot.report.warnings
        out["variantsReport"] = snapshot.report.variants.map { variant -> [String: Any] in
            var row: [String: Any] = ["variant": variant.variant, "samples": variant.samples,
                                      "missing": variant.missing]
            if let avg = variant.average { row["average"] = avg }
            return row
        }
        out["samples"] = snapshot.samples.map { sample -> [String: Any] in
            var row: [String: Any] = [
                "postID": sample.postID.uuidString, "title": sample.title,
                "platform": sample.platform, "variant": sample.variant,
                "source": sample.source,
            ]
            if let value = sample.value { row["value"] = value }
            if let start = sample.windowStart { row["windowStart"] = MonthlyUsageReportCore.iso(start) }
            if let end = sample.windowEnd { row["windowEnd"] = MonthlyUsageReportCore.iso(end) }
            if let published = sample.publishedAt { row["publishedAt"] = MonthlyUsageReportCore.iso(published) }
            return row
        }
        return out
    }
}
