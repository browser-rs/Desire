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

    private init() {
        self.store = AgentMemoryStore.shared
        self.nowProvider = { Date() }
    }

    func activePlanCount() -> Int {
        plans.count
    }

    func discardPlan(_ planID: UUID) {
        plans.removeAll { $0.planID == planID }
    }

    func clearPlans() {
        plans.removeAll()
    }

    /// 测试/夹具注入时钟（仅内部使用；生产走 `shared`）。
    init(store: AgentMemoryStore, nowProvider: @escaping () -> Date) {
        self.store = store
        self.nowProvider = nowProvider
    }

    private func prunePlans(now: Date) {
        plans.removeAll { MemoryImportPlanCore.isExpired($0, now: now) }
    }

    private func insertPlan(_ plan: MemoryImportPlanCore.Plan, now: Date) {
        prunePlans(now: now)
        while plans.count >= MemoryImportPlanCore.maxPlans {
            plans.removeFirst()
        }
        plans.append(plan)
    }

    // MARK: - Preview (read-only)

    func preview(markdown: String?,
                 path: String?,
                 profileID: UUID?) -> Result<MemoryImportPlanCore.Plan,
                                              MemoryImportPlanCore.Failure> {
        guard (markdown == nil) != (path == nil) else { return .failure(.invalidInput) }

        let parsed: [MemoryImport.ParsedFact]
        let sourceName: String?
        let sourceBytes: Int

        if let markdown {
            let bytes = markdown.utf8.count
            guard bytes <= MemoryImportPlanCore.maxMarkdownBytes else {
                return .failure(.tooLarge)
            }
            let facts = MemoryImport.parse(markdown)
            guard !facts.isEmpty else { return .failure(.emptyFacts) }
            guard facts.count <= MemoryImportPlanCore.maxParsedFacts else {
                return .failure(.tooLarge)
            }
            parsed = facts
            sourceName = nil
            sourceBytes = bytes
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
            let facts = MemoryImport.parse(text)
            guard !facts.isEmpty else { return .failure(.emptyFacts) }
            guard facts.count <= MemoryImportPlanCore.maxParsedFacts else {
                return .failure(.tooLarge)
            }
            parsed = facts
            sourceName = url.lastPathComponent
            sourceBytes = data.count
        } else {
            return .failure(.invalidInput)
        }

        let now = nowProvider()
        let context = store.pendingImportContext(profileID: profileID)
        let plan = MemoryImportPlanCore.makePlan(
            now: now, profileID: profileID,
            existingFacts: context.existing, candidates: parsed,
            sourceName: sourceName, sourceBytes: sourceBytes)
        insertPlan(plan, now: now)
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
