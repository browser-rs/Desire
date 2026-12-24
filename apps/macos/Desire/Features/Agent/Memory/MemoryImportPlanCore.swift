import CryptoKit
import Foundation

/// **记忆知识库导入预览 / 容量门禁 / 最近一次撤销**的纯逻辑半边（v0.9.45 A-16）。
///
/// Foundation-only（进 `tests/run.sh`）：复用既有 `MemoryImport.parse`、
/// `MemoryModels.normalizeFact`/`areNearDuplicates`、`MemoryConflict.candidates`
/// 与 `MemoryProvenanceCore.normalizedScope`，不改 Markdown 格式、不改冲突算法、
/// 不改 200 条容量上限。
///
/// 口径：
/// - 同一档案既有事实先判 `duplicate(exact|near)`（pinned 不绕过）→ 无效 scope
///   标 `invalidScope`（绝不自动升级 global）→ 与既有事实相关标 `needsReview`
///   （只给相关 ID，不合并/删除）→ 其余 `new`。只有 `new` 可导入。
/// - 预览行 ≤200（`truncated` 标记）；容量 = 200 条/档案，可用槽位
///   `max(0, 200 - current)`；默认全选 `new`，超出槽位拒绝 `cap-exceeded`，
///   支持显式 `selectedIndices` 子集；绝不淘汰既有事实。
/// - `planHash` 覆盖 profileID、既有事实指纹（ID + 内容 hash + pinned）、
///   行内容/分类与容量上限；既有档案变化即 `stale-plan`。
/// - 最近一次导入的 undo 记录（profileID / importID / 事实 ID + 内容 hash +
///   pinned）用本地键 `memory.importUndo` 保存（不新增同步域）；undo 前校验
///   所有事实仍存在且内容/pinned 未变，否则 `undo-conflict` 零删改。
nonisolated enum MemoryImportPlanCore {

    // MARK: - Limits

    static let capacityLimit = 200
    static let maxMarkdownBytes = 1_048_576
    static let maxParsedFacts = 500
    static let maxRows = 200
    static let maxContentCharacters = 2_000
    static let previewContentCharacters = 160
    static let maxRelatedIDs = 5
    static let maxUndoItems = 200
    static let planTTL: TimeInterval = 600
    static let maxPlans = 8
    static let undoDefaultsKey = "memory.importUndo"

    // MARK: - Errors

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case notFound = "not-found"
        case tooLarge = "too-large"
        case emptyFacts = "empty-facts"
        case invalidPlan = "invalid-plan"
        case stalePlan = "stale-plan"
        case planExpired = "plan-expired"
        case confirmRequired = "confirm-required"
        case capExceeded = "cap-exceeded"
        case notImportable = "not-importable"
        case emptySelection = "empty-selection"
        case undoUnavailable = "undo-unavailable"
        case undoConflict = "undo-conflict"
        case writeFailed = "write-failed"
        // v0.9.53 A-24：JSON 备份预览失败码
        case invalidJSON = "invalid-json"
        case unsupportedSchema = "unsupported-schema"
        case invalidPack = "invalid-pack"
    }

    // MARK: - Classification

    enum DuplicateKind: String, Codable, Equatable, Sendable {
        case exact
        case near
    }

    enum Classification: Equatable, Sendable {
        case new
        case duplicate(kind: DuplicateKind, existingID: UUID)
        case needsReview(relatedIDs: [UUID])
        case invalidScope(raw: String)

        var kind: String {
            switch self {
            case .new: return "new"
            case .duplicate: return "duplicate"
            case .needsReview: return "needsReview"
            case .invalidScope: return "invalidScope"
            }
        }

        var isNew: Bool {
            if case .new = self { return true }
            return false
        }

        var existingID: UUID? {
            if case .duplicate(_, let existingID) = self { return existingID }
            return nil
        }

        var duplicateKind: DuplicateKind? {
            if case .duplicate(let kind, _) = self { return kind }
            return nil
        }

        var relatedIDs: [UUID] {
            if case .needsReview(let relatedIDs) = self { return relatedIDs }
            return []
        }

        var rawScope: String? {
            if case .invalidScope(let raw) = self { return raw }
            return nil
        }

        /// 稳定原因码（桥/预览展示用，不含正文）。
        var reason: String {
            switch self {
            case .new:
                return "new"
            case .duplicate(let kind, _):
                return kind == .exact ? "duplicate-exact" : "duplicate-near"
            case .needsReview:
                return "needs-review"
            case .invalidScope:
                return "invalid-scope"
            }
        }
    }

    struct Row: Equatable, Sendable {
        var index: Int
        var content: String
        var category: String
        var scopeRaw: String
        var normalizedScope: String?
        var source: String?
        var pinned: Bool
        var classification: Classification
        var relatedCount: Int

        var contentPreview: String {
            MemoryImportPlanCore.contentPreview(content)
        }
    }

    struct Counts: Equatable, Sendable {
        var new: Int
        var duplicate: Int
        var needsReview: Int
        var invalidScope: Int
        var pinnedNew: Int
    }

    struct Capacity: Equatable, Sendable {
        var limit: Int
        var current: Int
        var available: Int
        var selectedNewDefault: Int
        var overflow: Int
    }

    struct Plan: Equatable, Sendable {
        var planID: UUID
        var createdAt: Date
        var expiresAt: Date
        var profileID: UUID?
        var planHash: String
        var existingFingerprint: String
        var rows: [Row]
        var counts: Counts
        var capacity: Capacity
        var warnings: [String]
        var truncated: Bool
        var parsedCount: Int
        var sourceName: String?
        var sourceBytes: Int
    }

    struct ApplyFact: Equatable, Sendable {
        var content: String
        var category: String
        var scope: String
        var source: String?
        var pinned: Bool
    }

    struct ImportContext {
        var profileID: UUID?
        var existing: [MemoryFact]
        var fingerprint: String
    }

    // MARK: - Undo record

    struct UndoItem: Codable, Equatable, Sendable {
        var id: UUID
        var contentHash: String
        var pinned: Bool
    }

    /// 最近一次导入的一层撤销记录（本地键 `memory.importUndo`，不进同步域）。
    struct ImportedUndoRecord: Codable, Equatable, Sendable {
        var importID: UUID
        var profileID: UUID?
        var createdAt: Date
        var items: [UndoItem]

        enum CodingKeys: String, CodingKey {
            case importID
            case profileID
            case createdAt
            case items
        }

        init(importID: UUID, profileID: UUID?, createdAt: Date, items: [UndoItem]) {
            self.importID = importID
            self.profileID = profileID
            self.createdAt = createdAt
            self.items = items
        }

        /// 新增持久化字段按约定 Optional + `decodeIfPresent`：旧记录/缺键不整份解不开。
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            importID = try container.decode(UUID.self, forKey: .importID)
            profileID = try container.decodeIfPresent(UUID.self, forKey: .profileID)
            createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
                ?? Date(timeIntervalSince1970: 0)
            items = try container.decodeIfPresent([UndoItem].self, forKey: .items) ?? []
        }
    }

    struct UndoOutcome: Equatable, Sendable {
        var removed: Int
        var importID: UUID
    }

    enum UndoEligibility: String, Equatable, Sendable {
        case eligible
        case unavailable
        case conflict
    }

    // MARK: - Canonical / hashing helpers

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 事实内容 hash（trim 后内容；导入写入与 undo 校验同一口径）。
    static func contentHash(_ content: String) -> String {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return sha256Hex(Data(trimmed.utf8))
    }

    static func collapsedWhitespace(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// 预览用单行摘要，严格 ≤ limit 字符（超出时保留省略号）。
    static func contentPreview(_ content: String, limit: Int = previewContentCharacters) -> String {
        let collapsed = collapsedWhitespace(content)
        let safeLimit = max(1, limit)
        guard collapsed.count > safeLimit else { return collapsed }
        return String(collapsed.prefix(safeLimit - 1)) + "…"
    }

    private static func profileToken(_ profileID: UUID?) -> String {
        profileID?.uuidString.lowercased() ?? "default"
    }

    static func maxCapacityAvailable(current: Int) -> Int {
        max(0, capacityLimit - current)
    }

    /// 同一档案既有事实指纹：sorted(id:contentHash:pinned)。既有事实内容/固定态/
    /// 增删变化都会改变指纹；其它档案与无关字段不参与。
    static func existingFingerprint(_ existingFacts: [MemoryFact],
                                    profileID: UUID?) -> String {
        let sameProfile = MemoryProfileCore.visibleFacts(existingFacts, profileID: profileID)
        let entries = sameProfile.map { fact in
            "\(fact.id.uuidString.lowercased()):\(contentHash(fact.content)):\(fact.pinned ? "1" : "0")"
        }.sorted()
        return sha256Hex(Data(entries.joined(separator: "\n").utf8))
    }

    // MARK: - Classification

    /// 对同一档案既有事实快照分类（返回 classification + relatedCount）。
    /// 顺序：duplicate（exact → near）→ invalidScope → needsReview → new。
    static func classify(_ candidate: MemoryImport.ParsedFact,
                         sameProfileFacts: [MemoryFact])
        -> (classification: Classification, relatedCount: Int) {
        let content = candidate.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = MemoryModels.normalizeFact(content)

        let exactMatches = sameProfileFacts.filter {
            MemoryModels.normalizeFact($0.content) == normalized
        }
        if let first = exactMatches.first {
            return (.duplicate(kind: .exact, existingID: first.id), max(1, exactMatches.count))
        }
        let nearMatches = sameProfileFacts.filter {
            MemoryModels.areNearDuplicates(MemoryModels.normalizeFact($0.content), normalized)
        }
        if let first = nearMatches.first {
            return (.duplicate(kind: .near, existingID: first.id), max(1, nearMatches.count))
        }

        guard let scope = MemoryProvenanceCore.normalizedScope(candidate.scope) else {
            return (.invalidScope(raw: candidate.scope.trimmingCharacters(in: .whitespacesAndNewlines)), 0)
        }

        let category = candidate.category.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedCategory = category.isEmpty ? "fact" : category
        let related = MemoryConflict.candidates(
            for: content, category: resolvedCategory, scope: scope,
            facts: sameProfileFacts)
            .filter { $0.kind == .related }
        if !related.isEmpty {
            let ids = Array(related.prefix(maxRelatedIDs).map(\.factID))
            return (.needsReview(relatedIDs: ids), related.count)
        }
        return (.new, 0)
    }

    static func classify(_ candidate: MemoryImport.ParsedFact,
                         existingFacts: [MemoryFact],
                         profileID: UUID?) -> Classification {
        let sameProfile = MemoryProfileCore.visibleFacts(existingFacts, profileID: profileID)
        return classify(candidate, sameProfileFacts: sameProfile).classification
    }

    static func makeRows(candidates: [MemoryImport.ParsedFact],
                         existingFacts: [MemoryFact],
                         profileID: UUID?) -> (rows: [Row], parsedCount: Int, truncated: Bool) {
        let sameProfile = MemoryProfileCore.visibleFacts(existingFacts, profileID: profileID)
        let limited = Array(candidates.prefix(maxRows))
        var rows: [Row] = []
        rows.reserveCapacity(limited.count)
        for (index, candidate) in limited.enumerated() {
            let content = candidate.content.trimmingCharacters(in: .whitespacesAndNewlines)
            let category = candidate.category.trimmingCharacters(in: .whitespacesAndNewlines)
            let sourceTrimmed = candidate.source?.trimmingCharacters(in: .whitespacesAndNewlines)
            let source = (sourceTrimmed?.isEmpty ?? true) ? nil : sourceTrimmed
            let scopeRaw = candidate.scope.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedScope = MemoryProvenanceCore.normalizedScope(scopeRaw)
            let result = classify(candidate, sameProfileFacts: sameProfile)
            rows.append(Row(
                index: index,
                content: content,
                category: category.isEmpty ? "fact" : category,
                scopeRaw: scopeRaw,
                normalizedScope: normalizedScope,
                source: source,
                pinned: candidate.pinned,
                classification: result.classification,
                relatedCount: result.relatedCount))
        }
        return (rows, candidates.count, candidates.count > maxRows)
    }

    static func counts(rows: [Row]) -> Counts {
        var result = Counts(new: 0, duplicate: 0, needsReview: 0, invalidScope: 0, pinnedNew: 0)
        for row in rows {
            switch row.classification {
            case .new:
                result.new += 1
                if row.pinned { result.pinnedNew += 1 }
            case .duplicate:
                result.duplicate += 1
            case .needsReview:
                result.needsReview += 1
            case .invalidScope:
                result.invalidScope += 1
            }
        }
        return result
    }

    static func makeCapacity(rows: [Row], existingCount: Int) -> Capacity {
        let counts = counts(rows: rows)
        let available = maxCapacityAvailable(current: existingCount)
        return Capacity(
            limit: capacityLimit,
            current: existingCount,
            available: available,
            selectedNewDefault: counts.new,
            overflow: max(0, counts.new - available))
    }

    static func warnings(rows: [Row], capacity: Capacity, truncated: Bool) -> [String] {
        let counts = counts(rows: rows)
        var out: [String] = []
        if truncated { out.append("rows-truncated") }
        if counts.duplicate > 0 { out.append("duplicates-skipped") }
        if counts.needsReview > 0 { out.append("needs-review-skipped") }
        if counts.invalidScope > 0 { out.append("invalid-scope-skipped") }
        if capacity.overflow > 0 { out.append("capacity-overflow") }
        return out
    }

    // MARK: - Plan hash

    private struct HashRow: Codable {
        var index: Int
        var content: String
        var category: String
        var scopeRaw: String
        var normalizedScope: String?
        var source: String?
        var pinned: Bool
        var classification: String
        var duplicateKind: String?
        var existingID: String?
        var relatedIDs: [String]
        var relatedCount: Int
    }

    private struct HashInput: Codable {
        var profileID: String
        var existingFingerprint: String
        var limit: Int
        var rows: [HashRow]
    }

    static func planHash(profileID: UUID?,
                         existingFingerprint: String,
                         rows: [Row]) -> String {
        let hashRows = rows.map { row -> HashRow in
            HashRow(
                index: row.index,
                content: row.content,
                category: row.category,
                scopeRaw: row.scopeRaw,
                normalizedScope: row.normalizedScope,
                source: row.source,
                pinned: row.pinned,
                classification: row.classification.kind,
                duplicateKind: row.classification.duplicateKind?.rawValue,
                existingID: row.classification.existingID?.uuidString.lowercased(),
                relatedIDs: row.classification.relatedIDs.map { $0.uuidString.lowercased() },
                relatedCount: row.relatedCount)
        }
        let input = HashInput(
            profileID: profileToken(profileID),
            existingFingerprint: existingFingerprint,
            limit: capacityLimit,
            rows: hashRows)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(input) else { return "" }
        return sha256Hex(data)
    }

    // MARK: - Plan construction / expiry

    static func makePlan(planID: UUID = UUID(),
                         now: Date,
                         profileID: UUID?,
                         existingFacts: [MemoryFact],
                         candidates: [MemoryImport.ParsedFact],
                         sourceName: String? = nil,
                         sourceBytes: Int = 0) -> Plan {
        let sameProfile = MemoryProfileCore.visibleFacts(existingFacts, profileID: profileID)
        let built = makeRows(candidates: candidates, existingFacts: existingFacts,
                             profileID: profileID)
        let rowCounts = counts(rows: built.rows)
        let capacity = makeCapacity(rows: built.rows, existingCount: sameProfile.count)
        let fingerprint = existingFingerprint(existingFacts, profileID: profileID)
        let hash = planHash(profileID: profileID, existingFingerprint: fingerprint,
                            rows: built.rows)
        return Plan(
            planID: planID,
            createdAt: now,
            expiresAt: now.addingTimeInterval(planTTL),
            profileID: profileID,
            planHash: hash,
            existingFingerprint: fingerprint,
            rows: built.rows,
            counts: rowCounts,
            capacity: capacity,
            warnings: warnings(rows: built.rows, capacity: capacity, truncated: built.truncated),
            truncated: built.truncated,
            parsedCount: built.parsedCount,
            sourceName: sourceName,
            sourceBytes: max(0, sourceBytes))
    }

    static func isExpired(_ plan: Plan, now: Date) -> Bool {
        now >= plan.expiresAt
    }

    // MARK: - Selection

    /// 缺省（nil）= 全选所有 `new` 行；显式数组只接受 `new` 行索引。
    /// 空选择 → `empty-selection`；非 new/越界 → `not-importable`；
    /// 选中数 > 可用槽位 → `cap-exceeded`。
    static func validateSelection(plan: Plan,
                                  selectedIndices: [Int]?) -> Result<[Int], Failure> {
        let chosen: [Int]
        if let selectedIndices {
            chosen = Array(Set(selectedIndices)).sorted()
        } else {
            chosen = plan.rows.filter { $0.classification.isNew }.map(\.index)
        }
        guard !chosen.isEmpty else { return .failure(.emptySelection) }
        let newIndices = Set(plan.rows.filter { $0.classification.isNew }.map(\.index))
        guard chosen.allSatisfy({ newIndices.contains($0) }) else {
            return .failure(.notImportable)
        }
        guard chosen.count <= plan.capacity.available else {
            return .failure(.capExceeded)
        }
        return .success(chosen)
    }

    static func applyFacts(rows: [Row], selectedIndices: [Int]) -> [ApplyFact] {
        let wanted = Set(selectedIndices)
        return rows
            .filter { $0.classification.isNew && wanted.contains($0.index) }
            .sorted { $0.index < $1.index }
            .compactMap { row in
                guard let scope = row.normalizedScope else { return nil }
                return ApplyFact(content: row.content, category: row.category,
                                 scope: scope, source: row.source, pinned: row.pinned)
            }
    }

    // MARK: - Undo record codec / eligibility

    static func makeUndoRecord(importID: UUID,
                               profileID: UUID?,
                               insertedFacts: [MemoryFact],
                               createdAt: Date = Date()) -> ImportedUndoRecord {
        ImportedUndoRecord(
            importID: importID,
            profileID: profileID,
            createdAt: createdAt,
            items: insertedFacts.map { fact in
                UndoItem(id: fact.id, contentHash: contentHash(fact.content),
                         pinned: fact.pinned)
            })
    }

    static func encodeUndoRecord(_ record: ImportedUndoRecord) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(record)
    }

    static func decodeUndoRecord(_ data: Data) -> ImportedUndoRecord? {
        try? JSONDecoder().decode(ImportedUndoRecord.self, from: data)
    }

    static func validateUndoRecord(_ record: ImportedUndoRecord) -> Bool {
        guard !record.items.isEmpty, record.items.count <= maxUndoItems else { return false }
        let ids = Set(record.items.map(\.id))
        guard ids.count == record.items.count else { return false }
        return record.items.allSatisfy { $0.contentHash.count == 64 }
    }

    /// nil/坏记录或指定 importID 不是最新一层 → unavailable；档案不匹配或
    /// 任一事实缺失/内容变化/pinned 变化 → conflict；全部通过 → eligible。
    static func undoEligibility(record: ImportedUndoRecord?,
                                requestedImportID: UUID?,
                                profileID: UUID?,
                                currentFacts: [MemoryFact]) -> UndoEligibility {
        guard let record, validateUndoRecord(record) else { return .unavailable }
        if let requestedImportID, requestedImportID != record.importID {
            return .unavailable
        }
        guard record.profileID == profileID else { return .conflict }
        var factsByID: [UUID: MemoryFact] = [:]
        for fact in MemoryProfileCore.visibleFacts(currentFacts, profileID: profileID) {
            factsByID[fact.id] = fact
        }
        for item in record.items {
            guard let fact = factsByID[item.id] else { return .conflict }
            guard contentHash(fact.content) == item.contentHash,
                  fact.pinned == item.pinned else { return .conflict }
        }
        return .eligible
    }
}
