import CryptoKit
import Foundation

/// 运营指标导入旧→新 diff / 计划 / 一步撤销纯逻辑（v0.9.53 P-25，Foundation-only 进 harness）。
///
/// 分类规则与 `PromotionStore.recordImportedMetrics` 严格同构：同日（`Calendar.current`）且
/// `MetricProvenanceCore.sameProvenance` 相同 → replace（值/provenance 全等则 unchanged），
/// 否则 append。planHash 覆盖受影响帖指纹 + 条目；undo 记录仅含受影响帖的
/// metrics/metricHistory 快照（当前 hash 不等于 afterHash 时 `undo-conflict` 零写）。
nonisolated enum PromotionMetricsImportPlanCore {
    static let planTTL: TimeInterval = 600
    static let maxPlans = 8
    static let maxPreviewEntries = 200
    static let maxUndoBytes = 1_000_000
    static let undoStorageKey = "promotion.metricsImportUndo"

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case planNotFound = "plan-not-found"
        case planExpired = "plan-expired"
        case stalePlan = "stale-plan"
        case confirmRequired = "confirm-required"
        case nothingToApply = "nothing-to-apply"
        case undoUnavailable = "undo-unavailable"
        case undoConflict = "undo-conflict"
        case writeFailed = "write-failed"
        case invalidUndo = "invalid-undo"

        var code: String { rawValue }

        var message: String {
            switch self {
            case .invalidInput: return String(localized: "The metrics import input is invalid.")
            case .planNotFound: return String(localized: "Preview the import again before applying.")
            case .planExpired: return String(localized: "The import preview expired. Preview again.")
            case .stalePlan: return String(localized: "Metrics changed after the preview. Preview again.")
            case .confirmRequired: return String(localized: "Confirmation is required.")
            case .nothingToApply: return String(localized: "No metric changes to import.")
            case .undoUnavailable: return String(localized: "There is no metrics import to undo.")
            case .undoConflict: return String(localized: "Metrics changed after the import; undo is no longer safe.")
            case .writeFailed: return String(localized: "Could not save the metrics import.")
            case .invalidUndo: return String(localized: "The saved undo record is invalid.")
            }
        }
    }

    enum Action: String, Codable, Equatable, Sendable {
        case unchanged
        case replace
        case append
        case invalid

        var isApplicable: Bool { self == .replace || self == .append }
    }

    struct Snapshot: Codable, Equatable, Sendable {
        var views: Int? = nil
        var likes: Int? = nil
        var comments: Int? = nil
        var sourceKind: String? = nil
        var sourceLabel: String? = nil
        var observedAt: Date? = nil
        var windowStart: Date? = nil
        var windowEnd: Date? = nil
        var note: String? = nil
        var at: Date? = nil
    }

    struct Entry: Codable, Equatable, Sendable {
        var rowIndex: Int
        var postID: UUID?
        var postTitle: String
        var action: Action
        var before: Snapshot?
        var after: Snapshot
        var notes: [String] = []
    }

    struct Counts: Codable, Equatable, Sendable {
        var replace: Int = 0
        var append: Int = 0
        var unchanged: Int = 0
        var invalid: Int = 0
        var unmatched: Int = 0
    }

    struct Plan: Equatable, Sendable {
        var planID: UUID
        var createdAt: Date
        var expiresAt: Date
        var planHash: String
        var postsFingerprint: String
        var sourceSHA256: String
        var counts: Counts
        var entries: [Entry]
        var affectedPostIDs: [UUID]
        var truncated: Bool
        var parsedRows: Int
        var matched: Int
        var skipped: Int
        var errors: [String]
        var delimiter: String
    }

    struct PostUndo: Codable, Equatable, Sendable {
        var postID: UUID
        var metricsBefore: PromotionPost.Metrics? = nil
        var historyBefore: [PromotionPost.MetricSnapshot] = []
        var metricsAfterHash: String
        var historyAfterHash: String
    }

    struct UndoRecord: Codable, Equatable, Sendable {
        var importID: UUID
        var createdAt: Date
        var posts: [PostUndo]

        private enum CodingKeys: String, CodingKey {
            case importID, createdAt, posts
        }

        init(importID: UUID, createdAt: Date, posts: [PostUndo]) {
            self.importID = importID
            self.createdAt = createdAt
            self.posts = posts
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            importID = (try? c.decodeIfPresent(UUID.self, forKey: .importID)) ?? UUID()
            createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt))
                ?? Date(timeIntervalSince1970: 0)
            posts = (try? c.decodeIfPresent([PostUndo].self, forKey: .posts)) ?? []
        }
    }

    enum UndoEligibility: String, Equatable, Sendable {
        case eligible
        case unavailable
        case conflict
    }

    // MARK: - Hashing

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func canonicalData<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(value)
    }

    static func hashMetrics(_ metrics: PromotionPost.Metrics?) -> String {
        guard let metrics else { return "nil" }
        guard let data = canonicalData(MetricsHashPayload(metrics)) else { return "encode-failed" }
        return sha256Hex(data)
    }

    static func hashHistory(_ history: [PromotionPost.MetricSnapshot]) -> String {
        guard let data = canonicalData(history) else { return "encode-failed" }
        return sha256Hex(data)
    }

    private struct MetricsHashPayload: Encodable {
        var views: Int?
        var likes: Int?
        var comments: Int?
        var collectedAt: Date?
        var sourceKind: String?
        var sourceLabel: String?
        var observedAt: Date?
        var windowStart: Date?
        var windowEnd: Date?
        var note: String?

        init(_ m: PromotionPost.Metrics) {
            views = m.views
            likes = m.likes
            comments = m.comments
            collectedAt = m.collectedAt
            sourceKind = m.provenance?.sourceKind
            sourceLabel = m.provenance?.sourceLabel
            observedAt = m.provenance?.observedAt
            windowStart = m.provenance?.windowStart
            windowEnd = m.provenance?.windowEnd
            note = m.provenance?.note
        }
    }

    static func postsFingerprint(_ posts: [PromotionPost], affected: Set<UUID>) -> String {
        let rows = posts.filter { affected.contains($0.id) }.sorted { $0.id.uuidString < $1.id.uuidString }
        let parts = rows.map { post -> String in
            "\(post.id.uuidString)|\(hashMetrics(post.metrics))|\(hashHistory(post.metricHistory))|\(ISO8601DateFormatter().string(from: post.updatedAt))"
        }
        return sha256Hex(Data(parts.joined(separator: "\n").utf8))
    }

    static func allPostsFingerprint(_ posts: [PromotionPost]) -> String {
        postsFingerprint(posts, affected: Set(posts.map(\.id)))
    }

    // MARK: - Classification

    private static func snapshot(metrics: PromotionPost.Metrics?, snapshot: PromotionPost.MetricSnapshot?) -> Snapshot? {
        if let snapshot {
            return Snapshot(views: snapshot.views, likes: snapshot.likes, comments: snapshot.comments,
                            sourceKind: snapshot.provenance?.sourceKind,
                            sourceLabel: snapshot.provenance?.sourceLabel,
                            observedAt: snapshot.provenance?.observedAt,
                            windowStart: snapshot.provenance?.windowStart,
                            windowEnd: snapshot.provenance?.windowEnd,
                            note: snapshot.provenance?.note,
                            at: snapshot.at)
        }
        guard let metrics else { return nil }
        return Snapshot(views: metrics.views, likes: metrics.likes, comments: metrics.comments,
                        sourceKind: metrics.provenance?.sourceKind,
                        sourceLabel: metrics.provenance?.sourceLabel,
                        observedAt: metrics.provenance?.observedAt,
                        windowStart: metrics.provenance?.windowStart,
                        windowEnd: metrics.provenance?.windowEnd,
                        note: metrics.provenance?.note,
                        at: metrics.collectedAt)
    }

    /// 与 `PromotionStore.recordImportedMetrics` 同为：prov = provenance ?? csv；observedAt nil → date；
    /// window 倒置 → invalid；同日 && sameProvenance → replace（全等则 unchanged）；否则 append。
    static func classify(row: PromotionMetricsImport.Row, post: PromotionPost,
                         now: Date = Date()) -> Entry {
        let date = row.date ?? now
        var prov = row.provenance
        if prov.observedAt == nil { prov.observedAt = date }
        let postID = post.id
        if let start = prov.windowStart, let end = prov.windowEnd, start > end {
            return Entry(rowIndex: 0, postID: postID, postTitle: post.title, action: .invalid,
                         before: snapshot(metrics: post.metrics, snapshot: post.metricHistory.last),
                         after: Snapshot(views: row.views, likes: row.likes, comments: row.comments,
                                         sourceKind: prov.sourceKind, sourceLabel: prov.sourceLabel,
                                         observedAt: prov.observedAt, windowStart: prov.windowStart,
                                         windowEnd: prov.windowEnd, at: date),
                         notes: ["window-inverted"])
        }
        let calendar = Calendar.current
        let matchIndex = post.metricHistory.firstIndex(where: {
            calendar.isDate($0.at, inSameDayAs: date)
                && MetricProvenanceCore.sameProvenance($0.provenance, prov)
        })
        var notes: [String] = []
        let before: Snapshot?
        if let matchIndex {
            before = snapshot(metrics: nil, snapshot: post.metricHistory[matchIndex])
        } else {
            before = snapshot(metrics: post.metrics, snapshot: post.metricHistory.last)
            // 同日有快照但来源/窗口不同 → append（不覆盖）
            if post.metricHistory.contains(where: { calendar.isDate($0.at, inSameDayAs: date) }) {
                notes.append("source-mismatch")
            }
        }
        // 计算 after（与 recordImportedMetrics 完全同构）
        var afterSnap: PromotionPost.MetricSnapshot
        let action: Action
        if let matchIndex {
            let existing = post.metricHistory[matchIndex]
            afterSnap = existing
            if let v = row.views { afterSnap.views = v }
            if let l = row.likes { afterSnap.likes = l }
            if let c = row.comments { afterSnap.comments = c }
            afterSnap.provenance = prov
            let unchanged = existing.views == afterSnap.views && existing.likes == afterSnap.likes
                && existing.comments == afterSnap.comments
                && MetricProvenanceCore.sameProvenance(existing.provenance, prov)
                && existing.provenance?.observedAt == afterSnap.provenance?.observedAt
                && existing.provenance?.sourceLabel == afterSnap.provenance?.sourceLabel
                && existing.provenance?.note == afterSnap.provenance?.note
            action = unchanged ? .unchanged : .replace
            if unchanged { notes.append("no-changes") }
        } else {
            afterSnap = PromotionPost.MetricSnapshot(at: date, views: row.views, likes: row.likes,
                                                     comments: row.comments, provenance: prov)
            action = .append
        }
        if row.views == nil && row.likes == nil && row.comments == nil { notes.append("missing-value") }
        if MetricProvenanceCore.sourceClass(prov) == .legacy { notes.append("legacy-source") }
        let after = Snapshot(views: afterSnap.views, likes: afterSnap.likes, comments: afterSnap.comments,
                             sourceKind: prov.sourceKind, sourceLabel: prov.sourceLabel,
                             observedAt: prov.observedAt, windowStart: prov.windowStart,
                             windowEnd: prov.windowEnd, at: date)
        return Entry(rowIndex: 0, postID: postID, postTitle: post.title, action: action,
                     before: before, after: after, notes: notes)
    }

    /// 当前帖子是否与 undo 记录冲突（hash 相等才 eligible）。
    static func undoEligibility(record: UndoRecord?, posts: [PromotionPost]) -> UndoEligibility {
        guard let record, !record.posts.isEmpty else { return .unavailable }
        for item in record.posts {
            guard let post = posts.first(where: { $0.id == item.postID }) else { return .conflict }
            guard hashMetrics(post.metrics) == item.metricsAfterHash,
                  hashHistory(post.metricHistory) == item.historyAfterHash else {
                return .conflict
            }
        }
        return .eligible
    }

    // MARK: - Plan

    private static func planHash(postsFingerprint: String, sourceSHA256: String,
                                 entries: [Entry], counts: Counts,
                                 affectedPostIDs: [UUID]) -> String {
        struct HashInput: Codable {
            var postsFingerprint: String
            var sourceSHA256: String
            var entries: [Entry]
            var counts: Counts
            var affected: [String]
        }
        let input = HashInput(postsFingerprint: postsFingerprint, sourceSHA256: sourceSHA256,
                              entries: entries, counts: counts,
                              affected: affectedPostIDs.map(\.uuidString).sorted())
        guard let data = canonicalData(input) else { return "" }
        return sha256Hex(data)
    }

    /// 仅构建条目（不产出 planID/planHash，供 makePlan 与测试）。
    struct BuiltEntries: Equatable, Sendable {
        var entries: [Entry]
        var counts: Counts
        var affected: Set<UUID>
        var matched: Int
        var unmatched: Int
    }

    static func buildEntries(parsed: PromotionMetricsImport.ParseResult,
                             posts: [PromotionPost], now: Date = Date()) -> BuiltEntries {
        var entries: [Entry] = []
        var counts = Counts()
        var affected = Set<UUID>()
        var matched = 0
        var unmatched = 0
        for (rowIndex, row) in parsed.rows.enumerated() {
            guard let post = PromotionMetricsImport.match(row: row, posts: posts) else {
                unmatched += 1
                counts.unmatched = unmatched
                continue
            }
            matched += 1
            var entry = classify(row: row, post: post, now: now)
            entry.rowIndex = rowIndex
            if entry.action.isApplicable {
                affected.insert(post.id)
            }
            switch entry.action {
            case .replace: counts.replace += 1
            case .append: counts.append += 1
            case .unchanged: counts.unchanged += 1
            case .invalid: counts.invalid += 1
            }
            entries.append(entry)
        }
        return BuiltEntries(entries: entries, counts: counts, affected: affected,
                            matched: matched, unmatched: unmatched)
    }

    static func makePlan(parsed: PromotionMetricsImport.ParseResult, posts: [PromotionPost],
                         sourceSHA256: String, now: Date = Date()) -> Plan {
        let built = buildEntries(parsed: parsed, posts: posts, now: now)
        let fp = postsFingerprint(posts, affected: built.affected)
        let affectedIDs = Array(built.affected).sorted { $0.uuidString < $1.uuidString }
        let truncated = built.entries.count > maxPreviewEntries
        let shown = Array(built.entries.prefix(maxPreviewEntries))
        let hash = planHash(postsFingerprint: fp, sourceSHA256: sourceSHA256,
                            entries: built.entries, counts: built.counts,
                            affectedPostIDs: affectedIDs)
        return Plan(planID: UUID(), createdAt: now, expiresAt: now.addingTimeInterval(planTTL),
                    planHash: hash, postsFingerprint: fp, sourceSHA256: sourceSHA256,
                    counts: built.counts, entries: shown, affectedPostIDs: affectedIDs,
                    truncated: truncated,
                    parsedRows: parsed.rows.count, matched: built.matched,
                    skipped: parsed.skippedRows, errors: parsed.errors,
                    delimiter: parsed.delimiter)
    }

    /// 应用前校验：plan 未过期、hash 一致、当前帖子指纹与 preview 时一致。
    static func validate(plan: Plan, planHash provided: String, currentPosts: [PromotionPost],
                         now: Date = Date()) -> Failure? {
        if now >= plan.expiresAt { return .planExpired }
        if plan.planHash != provided { return .stalePlan }
        let affected = Set(plan.affectedPostIDs)
        if !affected.isEmpty,
           postsFingerprint(currentPosts, affected: affected) != plan.postsFingerprint {
            return .stalePlan
        }
        return nil
    }

    // MARK: - Undo record codec

    static func encodeUndo(_ record: UndoRecord) -> Data? {
        canonicalData(record)
    }

    static func decodeUndo(_ data: Data) -> UndoRecord? {
        guard data.count <= maxUndoBytes else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(UndoRecord.self, from: data)
    }

    static func makeUndoRecord(importID: UUID, createdAt: Date, posts: [PromotionPost],
                               affected: Set<UUID>) -> UndoRecord {
        let items: [PostUndo] = posts.filter { affected.contains($0.id) }.map { post in
            PostUndo(postID: post.id, metricsBefore: post.metrics,
                     historyBefore: post.metricHistory,
                     metricsAfterHash: hashMetrics(post.metrics),
                     historyAfterHash: hashHistory(post.metricHistory))
        }
        return UndoRecord(importID: importID, createdAt: createdAt, posts: items)
    }

    /// 纯应用：返回更新后的 posts（不改入参）与受影响帖子快照（before）。
    struct ApplyOutcome: Equatable, Sendable {
        var posts: [PromotionPost]
        var replaced: Int
        var appended: Int
        var unchanged: Int
        var affected: Set<UUID>
    }

    static func apply(entries: [Entry], posts: [PromotionPost], now: Date = Date()) -> ApplyOutcome {
        var next = posts
        var replaced = 0, appended = 0, unchanged = 0
        var affected = Set<UUID>()
        // 单帖多行合并：按 postID 分组、保持 entry 顺序；逐条都从最新 post 状态计算。
        for entry in entries {
            guard entry.action.isApplicable, let postID = entry.postID,
                  let idx = next.firstIndex(where: { $0.id == postID }) else { continue }
            var post = next[idx]
            let calendar = Calendar.current
            let date = entry.after.at ?? now
            var prov = PromotionPost.MetricProvenance(
                sourceKind: entry.after.sourceKind, sourceLabel: entry.after.sourceLabel,
                observedAt: entry.after.observedAt, windowStart: entry.after.windowStart,
                windowEnd: entry.after.windowEnd, note: entry.after.note)
            if prov.observedAt == nil { prov.observedAt = date }
            let matchIdx = post.metricHistory.firstIndex(where: {
                calendar.isDate($0.at, inSameDayAs: date)
                    && MetricProvenanceCore.sameProvenance($0.provenance, prov)
            })
            var didChange = false
            switch entry.action {
            case .replace:
                guard let snapIdx = matchIdx else {
                    unchanged += 1
                    continue
                }
                let beforeSnap = post.metricHistory[snapIdx]
                var updated = beforeSnap
                if let v = entry.after.views { updated.views = v }
                if let l = entry.after.likes { updated.likes = l }
                if let c = entry.after.comments { updated.comments = c }
                updated.provenance = prov
                let same = beforeSnap.views == updated.views
                    && beforeSnap.likes == updated.likes
                    && beforeSnap.comments == updated.comments
                    && beforeSnap.provenance == updated.provenance
                if same {
                    unchanged += 1
                    continue
                }
                post.metricHistory[snapIdx] = updated
                replaced += 1
                didChange = true
            case .append:
                if let snapIdx = matchIdx {
                    // 同批前一条已为同日同来源创建快照：就地覆盖（不重复追加）
                    let beforeSnap = post.metricHistory[snapIdx]
                    var updated = beforeSnap
                    if let v = entry.after.views { updated.views = v }
                    if let l = entry.after.likes { updated.likes = l }
                    if let c = entry.after.comments { updated.comments = c }
                    updated.provenance = prov
                    let same = beforeSnap.views == updated.views
                        && beforeSnap.likes == updated.likes
                        && beforeSnap.comments == updated.comments
                        && beforeSnap.provenance == updated.provenance
                    if same {
                        unchanged += 1
                        continue
                    }
                    post.metricHistory[snapIdx] = updated
                } else {
                    post.metricHistory.append(.init(at: date, views: entry.after.views,
                                                    likes: entry.after.likes,
                                                    comments: entry.after.comments,
                                                    provenance: prov))
                }
                appended += 1
                didChange = true
            case .unchanged, .invalid:
                unchanged += 1
                continue
            }
            guard didChange else { continue }
            var metrics = post.metrics ?? .init()
            if let v = entry.after.views { metrics.views = v }
            if let l = entry.after.likes { metrics.likes = l }
            if let c = entry.after.comments { metrics.comments = c }
            metrics.collectedAt = date
            metrics.provenance = prov
            post.metrics = metrics
            post.updatedAt = now
            next[idx] = post
            affected.insert(postID)
        }
        return ApplyOutcome(posts: next, replaced: replaced, appended: appended,
                            unchanged: unchanged, affected: affected)
    }

    /// 纯撤销：返回恢复后的 posts；冲突时返回 `.failure(.undoConflict)` 零写语义（调用方不落盘）。
    static func undo(_ record: UndoRecord, posts: [PromotionPost],
                     now: Date = Date()) -> Result<(posts: [PromotionPost], restored: Int), Failure> {
        switch undoEligibility(record: record, posts: posts) {
        case .unavailable: return .failure(.undoUnavailable)
        case .conflict: return .failure(.undoConflict)
        case .eligible: break
        }
        var next = posts
        var restored = 0
        for item in record.posts {
            guard let idx = next.firstIndex(where: { $0.id == item.postID }) else {
                return .failure(.undoConflict)
            }
            next[idx].metrics = item.metricsBefore
            next[idx].metricHistory = item.historyBefore
            restored += 1
        }
        _ = now
        return .success((next, restored))
    }
}
