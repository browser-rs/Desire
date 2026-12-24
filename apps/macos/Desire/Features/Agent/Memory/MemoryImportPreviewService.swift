import Foundation

/// 记忆知识库导入预览 / 应用 / 撤销服务（v0.9.45 A-16，`@MainActor`）。
///
/// - `preview`：二选一输入（markdown 文本或本地普通文件路径），≤1MB / ≤500 解析事实；
///   只读分类并生成内存计划（≤8 个、10 分钟 TTL），**零写 Store/undo/文件**。
/// - `apply`：`confirm == true` + planID/planHash 匹配 + 档案一致 + 当前既有事实
///   指纹重验（变化 `stale-plan`）+ 选择校验；调用 `AgentMemoryStore.applyImport`
///   一次性插入 clean new（绝不淘汰旧事实），并记录最近一层本地 undo。
/// - `undo`：`confirm == true`；仅当最近导入属于当前档案且所有导入事实内容/pinned
///   未变才通过 Store 删除并写墓碑，否则 `undo-conflict` 零删改。
@MainActor
final class MemoryImportPreviewService {
    static let shared = MemoryImportPreviewService()

    struct SkippedCounts: Equatable, Sendable {
        var duplicate: Int
        var needsReview: Int
        var invalidScope: Int
        var unselected: Int
    }

    struct ApplyReceipt: Equatable, Sendable {
        var importID: UUID
        var addedCount: Int
        var skippedCounts: SkippedCounts
        var selectedNew: Int
        var capacityRemaining: Int
        var undoAvailable: Bool
    }

    struct UndoReceipt: Equatable, Sendable {
        var importID: UUID
        var removed: Int
    }

    private let store: AgentMemoryStore
    private let nowProvider: () -> Date

    /// 内存计划表（FIFO 淘汰 + 过期清理；不落盘）。
    private(set) var plans: [MemoryImportPlanCore.Plan] = []
    /// v0.9.53 A-24：每个 plan 的来源格式（json-v1|legacy-object|legacy-array|markdown）与画像只读摘要。
    private var planMeta: [UUID: (format: String, profile: MemoryPortableCore.Profile?)] = [:]

    private init() {
        self.store = AgentMemoryStore.shared
        self.nowProvider = { Date() }
    }

    func activePlanCount() -> Int {
        plans.count
    }

    func discardPlan(_ planID: UUID) {
        plans.removeAll { $0.planID == planID }
        planMeta.removeValue(forKey: planID)
    }

    func clearPlans() {
        plans.removeAll()
        planMeta.removeAll()
    }

    /// 预览来源格式（`json-v1`/`legacy-object`/`legacy-array`/`markdown`）；未知 plan 返回 nil。
    func sourceFormat(for planID: UUID) -> String? {
        planMeta[planID]?.format
    }

    /// 预览中的只读画像摘要（仅 JSON 备份携带；不导入）。
    func profileSummary(for planID: UUID) -> MemoryPortableCore.Profile? {
        planMeta[planID]?.profile
    }

    /// 测试/夹具注入时钟（仅内部使用；生产走 `shared`）。
    init(store: AgentMemoryStore, nowProvider: @escaping () -> Date) {
        self.store = store
        self.nowProvider = nowProvider
    }

    private func insertPlan(_ plan: MemoryImportPlanCore.Plan, now: Date,
                            format: String = "markdown",
                            profile: MemoryPortableCore.Profile? = nil) {
        prunePlans(now: now)
        while plans.count >= MemoryImportPlanCore.maxPlans {
            let removed = plans.removeFirst()
            planMeta.removeValue(forKey: removed.planID)
        }
        plans.append(plan)
        planMeta[plan.planID] = (format, profile)
    }

    private func prunePlans(now: Date) {
        let expired = plans.filter { MemoryImportPlanCore.isExpired($0, now: now) }
        plans.removeAll { MemoryImportPlanCore.isExpired($0, now: now) }
        for plan in expired { planMeta.removeValue(forKey: plan.planID) }
    }

    private static func looksLikeJSON(_ text: String) -> Bool {
        guard let first = text.unicodeScalars.first(where: { !CharacterSet.whitespacesAndNewlines.contains($0) }) else {
            return false
        }
        return first == "{" || first == "["
    }

    private static func mapPortableFailure(_ failure: MemoryPortableCore.Failure) -> MemoryImportPlanCore.Failure {
        switch failure {
        case .invalidJSON: return .invalidJSON
        case .unsupportedSchema: return .unsupportedSchema
        case .invalidPack: return .invalidPack
        case .tooLarge: return .tooLarge
        case .emptyFacts: return .emptyFacts
        case .writeFailed: return .writeFailed
        }
    }

    private struct PreparedPreview {
        var parsed: [MemoryImport.ParsedFact]
        var format: String
        var profile: MemoryPortableCore.Profile?
        var sourceName: String?
        var sourceBytes: Int
    }

    private func prepareJSON(_ data: Data, sourceName: String?) -> Result<PreparedPreview, MemoryImportPlanCore.Failure> {
        switch MemoryPortableCore.parse(data: data) {
        case .failure(let failure):
            return .failure(Self.mapPortableFailure(failure))
        case .success(let parsed):
            guard !parsed.facts.isEmpty else { return .failure(.emptyFacts) }
            guard parsed.facts.count <= MemoryImportPlanCore.maxParsedFacts else {
                return .failure(.tooLarge)
            }
            return .success(PreparedPreview(parsed: parsed.facts, format: parsed.format.rawValue,
                                            profile: parsed.profile, sourceName: sourceName,
                                            sourceBytes: data.count))
        }
    }

    // MARK: - Preview (read-only)

    func preview(markdown: String?,
                 path: String?,
                 profileID: UUID?) -> Result<MemoryImportPlanCore.Plan,
                                              MemoryImportPlanCore.Failure> {
        preview(markdown: markdown, path: path, json: nil, profileID: profileID)
    }

    /// v0.9.53 A-24：`markdown`/`path`/`json` 三选一；`path` 自动识别 `.json` 或首字符 `{`/`[`
    /// 走 JSON 备份解析（`desire-memory/1` 或 legacy 对象/数组），其余走 Markdown。
    func preview(markdown: String?,
                 path: String?,
                 json: String?,
                 profileID: UUID?) -> Result<MemoryImportPlanCore.Plan,
                                              MemoryImportPlanCore.Failure> {
        let provided = [markdown != nil, path != nil, json != nil].filter { $0 }.count
        guard provided == 1 else { return .failure(.invalidInput) }

        let prepared: PreparedPreview
        if let json {
            guard let data = json.data(using: .utf8) else { return .failure(.invalidInput) }
            guard data.count <= MemoryImportPlanCore.maxMarkdownBytes else { return .failure(.tooLarge) }
            switch prepareJSON(data, sourceName: nil) {
            case .failure(let error): return .failure(error)
            case .success(let value): prepared = value
            }
        } else if let markdown {
            let bytes = markdown.utf8.count
            guard bytes <= MemoryImportPlanCore.maxMarkdownBytes else {
                return .failure(.tooLarge)
            }
            if Self.looksLikeJSON(markdown) {
                guard let data = markdown.data(using: .utf8) else { return .failure(.invalidInput) }
                switch prepareJSON(data, sourceName: nil) {
                case .failure(let error): return .failure(error)
                case .success(let value): prepared = value
                }
            } else {
                let facts = MemoryImport.parse(markdown)
                guard !facts.isEmpty else { return .failure(.emptyFacts) }
                guard facts.count <= MemoryImportPlanCore.maxParsedFacts else {
                    return .failure(.tooLarge)
                }
                prepared = PreparedPreview(parsed: facts, format: "markdown", profile: nil,
                                           sourceName: nil, sourceBytes: bytes)
            }
        } else if let path {
            let raw = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, !raw.contains("\0") else { return .failure(.invalidInput) }
            let expanded = (raw as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded).standardizedFileURL
            let fileManager = FileManager.default
            guard fileManager.fileExists(atPath: url.path) else {
                return .failure(.notFound)
            }
            guard let values = try? url.resourceValues(
                forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]),
                  values.isSymbolicLink != true,
                  values.isRegularFile == true else {
                return .failure(.invalidInput)
            }
            if let size = values.fileSize,
               size > MemoryImportPlanCore.maxMarkdownBytes {
                return .failure(.tooLarge)
            }
            guard let data = try? Data(contentsOf: url) else {
                return .failure(.invalidInput)
            }
            guard data.count <= MemoryImportPlanCore.maxMarkdownBytes else {
                return .failure(.tooLarge)
            }
            guard let text = String(data: data, encoding: .utf8) else {
                return .failure(.invalidInput)
            }
            let isJSON = url.pathExtension.lowercased() == "json" || Self.looksLikeJSON(text)
            if isJSON {
                switch prepareJSON(data, sourceName: url.lastPathComponent) {
                case .failure(let error): return .failure(error)
                case .success(let value): prepared = value
                }
            } else {
                let facts = MemoryImport.parse(text)
                guard !facts.isEmpty else { return .failure(.emptyFacts) }
                guard facts.count <= MemoryImportPlanCore.maxParsedFacts else {
                    return .failure(.tooLarge)
                }
                prepared = PreparedPreview(parsed: facts, format: "markdown", profile: nil,
                                           sourceName: url.lastPathComponent, sourceBytes: data.count)
            }
        } else {
            return .failure(.invalidInput)
        }

        let now = nowProvider()
        let context = store.pendingImportContext(profileID: profileID)
        let plan = MemoryImportPlanCore.makePlan(
            now: now, profileID: profileID,
            existingFacts: context.existing, candidates: prepared.parsed,
            sourceName: prepared.sourceName, sourceBytes: prepared.sourceBytes)
        insertPlan(plan, now: now, format: prepared.format, profile: prepared.profile)
        return .success(plan)
    }

    // MARK: - Apply (single transaction)

    func apply(planID: UUID,
               planHash: String,
               selectedIndices: [Int]?,
               confirm: Bool,
               profileID: UUID?) -> Result<ApplyReceipt, MemoryImportPlanCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        let now = nowProvider()
        guard let index = plans.firstIndex(where: { $0.planID == planID }) else {
            return .failure(.invalidPlan)
        }
        let plan = plans[index]
        guard !MemoryImportPlanCore.isExpired(plan, now: now) else {
            plans.remove(at: index)
            return .failure(.planExpired)
        }
        guard plan.profileID == profileID else { return .failure(.stalePlan) }
        guard plan.planHash == planHash else { return .failure(.stalePlan) }

        let context = store.pendingImportContext(profileID: plan.profileID)
        guard context.fingerprint == plan.existingFingerprint else {
            return .failure(.stalePlan)
        }
        let recomputed = MemoryImportPlanCore.planHash(
            profileID: plan.profileID,
            existingFingerprint: context.fingerprint,
            rows: plan.rows)
        guard recomputed == plan.planHash else { return .failure(.stalePlan) }

        let selected: [Int]
        switch MemoryImportPlanCore.validateSelection(
            plan: plan, selectedIndices: selectedIndices) {
        case .failure(let error):
            return .failure(error)
        case .success(let indices):
            selected = indices
        }

        let facts = MemoryImportPlanCore.applyFacts(rows: plan.rows,
                                                    selectedIndices: selected)
        let importID = UUID()
        let applied = store.applyImport(facts, profileID: plan.profileID,
                                        importID: importID)
        switch applied {
        case .failure(let error):
            return .failure(error)
        case .success(let inserted):
            plans.removeAll { $0.planID == planID }
            let skipped = SkippedCounts(
                duplicate: plan.counts.duplicate + max(0, selected.count - inserted.count),
                needsReview: plan.counts.needsReview,
                invalidScope: plan.counts.invalidScope,
                unselected: max(0, plan.counts.new - selected.count))
            let currentCount = store.facts(for: plan.profileID).count
            let remaining = max(0, MemoryImportPlanCore.capacityLimit - currentCount)
            let undoAvailable = store.importUndoRecord()?.importID == importID
            return .success(ApplyReceipt(
                importID: importID,
                addedCount: inserted.count,
                skippedCounts: skipped,
                selectedNew: selected.count,
                capacityRemaining: remaining,
                undoAvailable: undoAvailable))
        }
    }

    // MARK: - Undo (single layer)

    func undo(importID: UUID?,
              confirm: Bool,
              profileID: UUID?) -> Result<UndoReceipt, MemoryImportPlanCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        switch store.undoImport(importID: importID, profileID: profileID) {
        case .failure(let error):
            return .failure(error)
        case .success(let outcome):
            return .success(UndoReceipt(importID: outcome.importID,
                                        removed: outcome.removed))
        }
    }
}
