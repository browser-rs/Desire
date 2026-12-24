import Foundation

/// 运营指标导入 diff 预览 / 计划应用 / 一步撤销服务（v0.9.53 P-25，`@MainActor`）。
///
/// - `preview(text:)`：解析 CSV/TSV → 与现有帖子匹配 → 按 `PromotionMetricsImportPlanCore`
///   分类 unchanged/replace/append/invalid + before/after；零写入；生成 planID/planHash（TTL 600s）。
/// - `apply(planID:planHash:confirm:)`：confirm + planHash + TTL + 帖子指纹重验（变化 `stale-plan`）
///   → 一次 `PromotionStore.applyImportedMetrics` → 写一层 undo 记录（≤1MB，`.bak` 持久化）。
/// - `applyLegacy(text:)`：兼容旧 `/promotion/metrics/import {apply:true}` 直接应用（同样写 undo）。
/// - `undo(confirm:)`：恢复受影响帖 metrics/metricHistory；当前指标又被改/删 → `undo-conflict` 零写。
@MainActor
final class PromotionMetricsImportService {
    static let shared = PromotionMetricsImportService()

    struct ApplyReceipt: Equatable, Sendable {
        var importID: UUID
        var imported: Int
        var replaced: Int
        var appended: Int
        var unchanged: Int
        var skipped: Int
        var unmatched: Int
        var failed: Int
        var undoAvailable: Bool
        var planID: UUID?
        var planHash: String?
        var expiresAt: Date?
    }

    struct UndoReceipt: Equatable, Sendable {
        var importID: UUID
        var restoredPosts: Int
        var restoredRows: Int
    }

    private struct StoredPlan {
        var plan: PromotionMetricsImportPlanCore.Plan
        var parsed: PromotionMetricsImport.ParseResult
    }

    private let store: PromotionStore
    private let nowProvider: () -> Date
    private var plans: [UUID: StoredPlan] = [:]
    private var order: [UUID] = []
    private var memoryUndo: PromotionMetricsImportPlanCore.UndoRecord?
    private var undoLoaded = false

    private init() {
        self.store = PromotionStore.shared
        self.nowProvider = { Date() }
    }

    /// 测试/夹具注入（生产走 `shared`）。
    init(store: PromotionStore, nowProvider: @escaping () -> Date) {
        self.store = store
        self.nowProvider = nowProvider
    }

    // MARK: - Undo storage

    private func loadUndoIfNeeded() {
        guard !undoLoaded else { return }
        undoLoaded = true
        var data = DiskStore.loadRawData(key: PromotionMetricsImportPlanCore.undoStorageKey)
        if data == nil || PromotionMetricsImportPlanCore.decodeUndo(data!) == nil {
            data = DiskStore.loadRawDataBackup(key: PromotionMetricsImportPlanCore.undoStorageKey)
        }
        guard let data else {
            memoryUndo = nil
            return
        }
        memoryUndo = PromotionMetricsImportPlanCore.decodeUndo(data)
    }

    private func persistUndo(_ record: PromotionMetricsImportPlanCore.UndoRecord?) {
        memoryUndo = record
        undoLoaded = true
        if let record, let data = PromotionMetricsImportPlanCore.encodeUndo(record),
           data.count <= PromotionMetricsImportPlanCore.maxUndoBytes {
            DiskStore.saveRawDataWithBackup(data, key: PromotionMetricsImportPlanCore.undoStorageKey)
        } else {
            DiskStore.remove(key: PromotionMetricsImportPlanCore.undoStorageKey)
        }
    }

    var undoAvailable: Bool {
        loadUndoIfNeeded()
        guard let record = memoryUndo else { return false }
        return PromotionMetricsImportPlanCore.undoEligibility(record: record, posts: store.posts) != .unavailable
    }

    func currentUndoRecord() -> PromotionMetricsImportPlanCore.UndoRecord? {
        loadUndoIfNeeded()
        return memoryUndo
    }

    func resetForTesting() {
        plans.removeAll()
        order.removeAll()
        memoryUndo = nil
        undoLoaded = true
        DiskStore.remove(key: PromotionMetricsImportPlanCore.undoStorageKey)
    }

    // MARK: - Preview

    func preview(text: String) -> Result<PromotionMetricsImportPlanCore.Plan,
                                        PromotionMetricsImportPlanCore.Failure> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.invalidInput) }
        let parsed = PromotionMetricsImport.parse(text: text)
        let now = nowProvider()
        let plan = PromotionMetricsImportPlanCore.makePlan(
            parsed: parsed, posts: store.posts,
            sourceSHA256: PromotionMetricsImportPlanCore.sha256Hex(Data(text.utf8)),
            now: now)
        plans[plan.planID] = StoredPlan(plan: plan, parsed: parsed)
        order.append(plan.planID)
        while order.count > PromotionMetricsImportPlanCore.maxPlans, let first = order.first {
            order.removeFirst()
            plans.removeValue(forKey: first)
        }
        return .success(plan)
    }

    // MARK: - Apply

    private func performApply(plan: PromotionMetricsImportPlanCore.Plan,
                              now: Date) -> Result<ApplyReceipt, PromotionMetricsImportPlanCore.Failure> {
        let applicable = plan.entries.filter { $0.action.isApplicable }
        guard !applicable.isEmpty else { return .failure(.nothingToApply) }
        let importID = UUID()
        let beforePosts = store.posts
        let outcome: PromotionMetricsImportPlanCore.ApplyOutcome
        switch store.applyImportedMetrics(entries: plan.entries, now: now) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let value):
            outcome = value
        }
        guard outcome.replaced + outcome.appended > 0 else {
            return .failure(.nothingToApply)
        }
        // Build undo record: before snapshot from pre-apply posts, after hashes from current posts.
        let undoRecord = PromotionMetricsImportPlanCore.makeUndoRecord(
            importID: importID, createdAt: now,
            posts: beforePosts, affected: outcome.affected)
        var undoAvailable = false
        if let afterPosts = Optional(store.posts),
           let data = PromotionMetricsImportPlanCore.encodeUndo(undoRecord),
           data.count <= PromotionMetricsImportPlanCore.maxUndoBytes {
            // Recompute after hashes using post-apply state for eligibility checks.
            var items: [PromotionMetricsImportPlanCore.PostUndo] = []
            for item in undoRecord.posts {
                guard let after = afterPosts.first(where: { $0.id == item.postID }) else { continue }
                var updated = item
                updated.metricsAfterHash = PromotionMetricsImportPlanCore.hashMetrics(after.metrics)
                updated.historyAfterHash = PromotionMetricsImportPlanCore.hashHistory(after.metricHistory)
                items.append(updated)
            }
            let finalRecord = PromotionMetricsImportPlanCore.UndoRecord(
                importID: importID, createdAt: now, posts: items)
            persistUndo(finalRecord)
            undoAvailable = true
        } else {
            persistUndo(nil)
        }
        let receipt = ApplyReceipt(
            importID: importID,
            imported: outcome.replaced + outcome.appended,
            replaced: outcome.replaced, appended: outcome.appended,
            unchanged: outcome.unchanged + plan.counts.unchanged,
            skipped: plan.skipped + plan.counts.invalid,
            unmatched: plan.counts.unmatched,
            failed: 0,
            undoAvailable: undoAvailable,
            planID: plan.planID, planHash: plan.planHash, expiresAt: plan.expiresAt)
        return .success(receipt)
    }

    /// 计划应用：preview → apply（confirm/planID/planHash/TTL/stale 校验）。
    func apply(planID: UUID, planHash: String, confirm: Bool,
               now: Date? = nil) -> Result<ApplyReceipt, PromotionMetricsImportPlanCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        let current = now ?? nowProvider()
        guard let stored = plans[planID] else {
            return .failure(.planNotFound)
        }
        let plan = stored.plan
        if current >= plan.expiresAt {
            plans.removeValue(forKey: planID)
            order.removeAll { $0 == planID }
            return .failure(.planExpired)
        }
        // 校验失败不消耗计划（stale hash 后可带着正确 hash 重试；过期才清理）。
        guard plan.planHash == planHash else { return .failure(.stalePlan) }
        if let failure = PromotionMetricsImportPlanCore.validate(
            plan: plan, planHash: planHash, currentPosts: store.posts, now: current) {
            return .failure(failure)
        }
        // Recompute entries against current posts to catch hidden drift; use the original
        // preview clock so date-less rows classify identically (only post drift matters).
        let rebuilt = PromotionMetricsImportPlanCore.makePlan(
            parsed: stored.parsed, posts: store.posts,
            sourceSHA256: plan.sourceSHA256, now: plan.createdAt)
        guard rebuilt.planHash == plan.planHash else { return .failure(.stalePlan) }
        plans.removeValue(forKey: planID)
        order.removeAll { $0 == planID }
        return performApply(plan: plan, now: current)
    }

    /// 旧 `/promotion/metrics/import {apply:true}` 兼容路径：解析 → 分类 → 直接应用（写 undo）。
    func applyLegacy(text: String, now: Date? = nil) -> Result<ApplyReceipt, PromotionMetricsImportPlanCore.Failure> {
        let current = now ?? nowProvider()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.invalidInput)
        }
        let parsed = PromotionMetricsImport.parse(text: text)
        let plan = PromotionMetricsImportPlanCore.makePlan(
            parsed: parsed, posts: store.posts,
            sourceSHA256: PromotionMetricsImportPlanCore.sha256Hex(Data(text.utf8)),
            now: current)
        // Legacy path ignores expiry/planID checks and applies whatever is applicable.
        return performApply(plan: plan, now: current)
    }

    // MARK: - Undo

    func undo(confirm: Bool, now: Date? = nil) -> Result<UndoReceipt, PromotionMetricsImportPlanCore.Failure> {
        guard confirm else { return .failure(.confirmRequired) }
        loadUndoIfNeeded()
        guard let record = memoryUndo else { return .failure(.undoUnavailable) }
        let current = now ?? nowProvider()
        switch store.undoImportedMetrics(record, now: current) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let restored):
            persistUndo(nil)
            return .success(UndoReceipt(importID: record.importID,
                                        restoredPosts: restored,
                                        restoredRows: record.posts.count))
        }
    }
}
