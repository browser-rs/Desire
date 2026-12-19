import CryptoKit
import Foundation

/// 运营帖文案修订历史纯逻辑（v0.9.43 P-15，Foundation-only 进 harness）。
///
/// 只记录 5 个编辑字段（title/body/plannedFor/variantLabel/evidenceRefs）的快照；
/// 不包含发布状态/URL/发布时间/指标/目标/战役，不联网、不触碰发布尝试或审批。
nonisolated enum PromotionPostRevisionCore {
    static let schema = "promotion-post-revisions/1"
    static let historyVersion = 1
    static let maxPerPost = 10
    static let maxTotal = 200
    static let maxBodyBytes = 256_000
    static let maxTitleCharacters = 300
    static let maxEvidenceRefs = 32

    enum Reason: String, Codable, Equatable, Sendable {
        case create
        case edit
        case publish
        case beforeRestore = "before-restore"
        case restore
    }

    struct Snapshot: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var postID: UUID
        var capturedAt: Date
        var reason: Reason
        var title: String
        var body: String
        var plannedFor: Date?
        var variantLabel: String?
        var evidenceRefs: [String]?
        /// SHA-256(规范化 JSON of 编辑字段)。
        var contentHash: String
        var bodyBytes: Int

        init(id: UUID = UUID(), postID: UUID, capturedAt: Date, reason: Reason,
             title: String, body: String, plannedFor: Date? = nil,
             variantLabel: String? = nil, evidenceRefs: [String]? = nil,
             contentHash: String, bodyBytes: Int) {
            self.id = id
            self.postID = postID
            self.capturedAt = capturedAt
            self.reason = reason
            self.title = title
            self.body = body
            self.plannedFor = plannedFor
            self.variantLabel = variantLabel
            self.evidenceRefs = evidenceRefs
            self.contentHash = contentHash
            self.bodyBytes = bodyBytes
        }

        private enum CodingKeys: String, CodingKey {
            case id, postID, capturedAt, reason, title, body, plannedFor,
                 variantLabel, evidenceRefs, contentHash, bodyBytes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            postID = try c.decode(UUID.self, forKey: .postID)
            capturedAt = try c.decode(Date.self, forKey: .capturedAt)
            reason = try c.decode(Reason.self, forKey: .reason)
            title = try c.decode(String.self, forKey: .title)
            body = try c.decode(String.self, forKey: .body)
            plannedFor = try c.decodeIfPresent(Date.self, forKey: .plannedFor)
            variantLabel = try c.decodeIfPresent(String.self, forKey: .variantLabel)
            evidenceRefs = try c.decodeIfPresent([String].self, forKey: .evidenceRefs)
            contentHash = try c.decode(String.self, forKey: .contentHash)
            bodyBytes = try c.decode(Int.self, forKey: .bodyBytes)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(postID, forKey: .postID)
            try c.encode(capturedAt, forKey: .capturedAt)
            try c.encode(reason, forKey: .reason)
            try c.encode(title, forKey: .title)
            try c.encode(body, forKey: .body)
            try c.encodeIfPresent(plannedFor, forKey: .plannedFor)
            try c.encodeIfPresent(variantLabel, forKey: .variantLabel)
            try c.encodeIfPresent(evidenceRefs, forKey: .evidenceRefs)
            try c.encode(contentHash, forKey: .contentHash)
            try c.encode(bodyBytes, forKey: .bodyBytes)
        }
    }

    struct HistoryFile: Codable, Equatable, Sendable {
        var version: Int
        var entries: [Snapshot]

        init(version: Int = PromotionPostRevisionCore.historyVersion,
             entries: [Snapshot] = []) {
            self.version = version
            self.entries = entries
        }

        private enum CodingKeys: String, CodingKey {
            case version, entries
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
            entries = try c.decode([Snapshot].self, forKey: .entries)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(version, forKey: .version)
            try c.encode(entries, forKey: .entries)
        }
    }

    struct Diff: Equatable, Sendable {
        /// 固定顺序：title/body/plannedFor/variantLabel/evidenceRefs。
        var changedFields: [String]
        var titleChanged: Bool
        var bodyChanged: Bool
        var plannedForChanged: Bool
        var variantLabelChanged: Bool
        var evidenceChanged: Bool
        var bodyCharDelta: Int
        var evidenceAdded: Int
        var evidenceRemoved: Int
        var identical: Bool
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case postNotFound = "post-not-found"
        case revisionNotFound = "revision-not-found"
        case invalidRevision = "invalid-revision"
        case confirmRequired = "confirm-required"
        case publishedReadOnly = "published-read-only"
        case bodyTooLarge = "body-too-large"
        case writeFailed = "write-failed"
        case restoreFailed = "restore-failed"
        case corruptHistory = "corrupt-history"
    }

    // MARK: - Capture

    static func snapshot(of post: PromotionPost, reason: Reason,
                         now: Date = Date()) -> Result<Snapshot, Failure> {
        if let failure = validateFields(title: post.title, body: post.body,
                                        evidenceRefs: post.evidenceRefs) {
            return .failure(failure)
        }
        let bodyBytes = post.body.utf8.count
        let hash = contentHash(title: post.title, body: post.body,
                               plannedFor: post.plannedFor,
                               variantLabel: post.variantLabel,
                               evidenceRefs: post.evidenceRefs)
        let snapshot = Snapshot(
            postID: post.id, capturedAt: now, reason: reason,
            title: post.title, body: post.body,
            plannedFor: post.plannedFor, variantLabel: post.variantLabel,
            evidenceRefs: post.evidenceRefs,
            contentHash: hash, bodyBytes: bodyBytes)
        return .success(snapshot)
    }

    static func record(_ snapshot: Snapshot, into entries: [Snapshot]) -> [Snapshot] {
        if let latest = latestEntry(for: snapshot.postID, in: entries),
           latest.contentHash == snapshot.contentHash {
            return entries
        }
        var next = entries
        next.insert(snapshot, at: 0)
        return sortedNewestFirst(next)
    }

    static func prune(_ entries: [Snapshot]) -> [Snapshot] {
        let sorted = sortedNewestFirst(entries)
        var perPost: [UUID: Int] = [:]
        var kept: [Snapshot] = []
        for entry in sorted {
            guard kept.count < maxTotal else { break }
            let count = perPost[entry.postID, default: 0]
            guard count < maxPerPost else { continue }
            perPost[entry.postID] = count + 1
            kept.append(entry)
        }
        return kept
    }

    static func entries(for postID: UUID, in entries: [Snapshot],
                        limit: Int = maxPerPost) -> [Snapshot] {
        guard limit > 0 else { return [] }
        let bounded = min(limit, maxPerPost)
        let matching = sortedNewestFirst(entries.filter { $0.postID == postID })
        return Array(matching.prefix(bounded))
    }

    // MARK: - Diff / restore

    static func diff(post: PromotionPost, snapshot: Snapshot) -> Diff {
        let titleChanged = post.title != snapshot.title
        let bodyChanged = post.body != snapshot.body
        let plannedForChanged = post.plannedFor != snapshot.plannedFor
        let variantLabelChanged = post.variantLabel != snapshot.variantLabel
        let currentEvidence = evidenceMultiset(post.evidenceRefs)
        let oldEvidence = evidenceMultiset(snapshot.evidenceRefs)
        var evidenceAdded = 0
        var evidenceRemoved = 0
        for (key, count) in currentEvidence where count > (oldEvidence[key] ?? 0) {
            evidenceAdded += count - (oldEvidence[key] ?? 0)
        }
        for (key, count) in oldEvidence where count > (currentEvidence[key] ?? 0) {
            evidenceRemoved += count - (currentEvidence[key] ?? 0)
        }
        let evidenceChanged = evidenceAdded > 0 || evidenceRemoved > 0
        var changedFields: [String] = []
        if titleChanged { changedFields.append("title") }
        if bodyChanged { changedFields.append("body") }
        if plannedForChanged { changedFields.append("plannedFor") }
        if variantLabelChanged { changedFields.append("variantLabel") }
        if evidenceChanged { changedFields.append("evidenceRefs") }
        return Diff(
            changedFields: changedFields,
            titleChanged: titleChanged,
            bodyChanged: bodyChanged,
            plannedForChanged: plannedForChanged,
            variantLabelChanged: variantLabelChanged,
            evidenceChanged: evidenceChanged,
            bodyCharDelta: post.body.count - snapshot.body.count,
            evidenceAdded: evidenceAdded,
            evidenceRemoved: evidenceRemoved,
            identical: changedFields.isEmpty)
    }

    static func canRestore(post: PromotionPost) -> Failure? {
        post.status == .published ? .publishedReadOnly : nil
    }

    static func apply(_ snapshot: Snapshot, to post: PromotionPost,
                      now: Date = Date()) -> Result<PromotionPost, Failure> {
        guard snapshot.postID == post.id else { return .failure(.invalidRevision) }
        if let failure = canRestore(post: post) { return .failure(failure) }
        if let failure = validateFields(title: snapshot.title, body: snapshot.body,
                                        evidenceRefs: snapshot.evidenceRefs) {
            return .failure(failure)
        }
        var updated = post
        updated.title = snapshot.title
        updated.body = snapshot.body
        updated.plannedFor = snapshot.plannedFor
        updated.variantLabel = snapshot.variantLabel
        updated.evidenceRefs = snapshot.evidenceRefs
        updated.updatedAt = now
        return .success(updated)
    }

    /// 历史条目完整性校验（Store/Service 用于识别坏条目；apply 本身只校验长度白名单）。
    static func validate(_ snapshot: Snapshot) -> Failure? {
        if let failure = validateFields(title: snapshot.title, body: snapshot.body,
                                        evidenceRefs: snapshot.evidenceRefs) {
            return failure
        }
        if snapshot.bodyBytes != snapshot.body.utf8.count {
            return .invalidRevision
        }
        let expected = contentHash(title: snapshot.title, body: snapshot.body,
                                   plannedFor: snapshot.plannedFor,
                                   variantLabel: snapshot.variantLabel,
                                   evidenceRefs: snapshot.evidenceRefs)
        if snapshot.contentHash != expected {
            return .invalidRevision
        }
        return nil
    }

    static func contentHash(title: String, body: String, plannedFor: Date?,
                            variantLabel: String?, evidenceRefs: [String]?) -> String {
        // 日期规范化为毫秒精度的 epoch 秒；证据顺序规范化（排序）后再哈希。
        let normalizedDate = plannedFor.map { date -> Double in
            let millis = (date.timeIntervalSince1970 * 1000).rounded()
            return millis / 1000
        }
        let canonical = Canonical(
            title: title, body: body, plannedFor: normalizedDate,
            variantLabel: variantLabel,
            evidenceRefs: evidenceRefs.map { $0.sorted() })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(canonical) else { return "" }
        return sha256Hex(data)
    }

    // MARK: - Helpers

    private struct Canonical: Encodable {
        let title: String
        let body: String
        let plannedFor: Double?
        let variantLabel: String?
        let evidenceRefs: [String]?
    }

    private static func validateFields(title: String, body: String,
                                       evidenceRefs: [String]?) -> Failure? {
        if title.count > maxTitleCharacters { return .invalidInput }
        if (evidenceRefs?.count ?? 0) > maxEvidenceRefs { return .invalidInput }
        if body.utf8.count > maxBodyBytes { return .bodyTooLarge }
        return nil
    }

    private static func latestEntry(for postID: UUID, in entries: [Snapshot]) -> Snapshot? {
        var latest: Snapshot?
        for entry in entries where entry.postID == postID {
            if let current = latest {
                if entry.capturedAt > current.capturedAt { latest = entry }
            } else {
                latest = entry
            }
        }
        return latest
    }

    private static func sortedNewestFirst(_ entries: [Snapshot]) -> [Snapshot] {
        entries.enumerated().sorted { a, b in
            if a.element.capturedAt != b.element.capturedAt {
                return a.element.capturedAt > b.element.capturedAt
            }
            return a.offset < b.offset
        }.map(\.element)
    }

    private static func evidenceMultiset(_ refs: [String]?) -> [String: Int] {
        var counts: [String: Int] = [:]
        for raw in refs ?? [] {
            let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            counts[normalized, default: 0] += 1
        }
        return counts
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
