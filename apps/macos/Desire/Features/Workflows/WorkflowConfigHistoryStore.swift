import Combine
import Foundation
import os

/// 工作流配置版本历史本地存储（v0.9.44 W-16）。
///
/// 只落本地 `DiskStore` 目录下的 `agent.workflowConfigHistory.json`（schema
/// version 1；不进同步域）。损坏/未知版本回退空列表并给出 `loadWarning`，
/// 不阻断工作流加载、保存或运行。写入为原子文件写；失败回滚内存并返回失败。
@MainActor
final class WorkflowConfigHistoryStore: ObservableObject {
    static let shared = WorkflowConfigHistoryStore()
    static let key = "agent.workflowConfigHistory"
    static let corruptWarning = "corrupt-history"

    enum CaptureOutcome: Equatable {
        case recorded(WorkflowConfigHistoryCore.Snapshot)
        case skipped(String)
        case failed(WorkflowConfigHistoryCore.Failure)
    }

    @Published private(set) var entries: [WorkflowConfigHistoryCore.Snapshot] = []
    @Published private(set) var loadWarning: String?

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
        category: "workflow-config-history")

    private init() {
        load()
    }

    private var fileURL: URL {
        DiskStore.directory.appendingPathComponent("\(Self.key).json")
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            entries = []
            loadWarning = nil
            return
        }
        if let data = try? Data(contentsOf: fileURL),
           let file = try? JSONDecoder().decode(
               WorkflowConfigHistoryCore.HistoryFile.self, from: data),
           file.version == WorkflowConfigHistoryCore.historyVersion,
           file.entries.allSatisfy({
               WorkflowConfigHistoryCore.validateSnapshot($0) == nil
           }) {
            entries = WorkflowConfigHistoryCore.prune(file.entries)
            loadWarning = nil
        } else {
            Self.log.warning("workflow config history unreadable; starting empty")
            entries = []
            loadWarning = Self.corruptWarning
        }
    }

    // MARK: - Capture

    /// 单工作流快照（也用于 before-restore / restore）。写盘失败回滚内存。
    @discardableResult
    func captureOutcome(_ workflow: Workflow,
                        reason: WorkflowConfigHistoryCore.Reason,
                        now: Date = Date()) -> CaptureOutcome {
        switch WorkflowConfigHistoryCore.snapshot(of: workflow, reason: reason, now: now) {
        case .failure(let failure):
            switch failure {
            case .snapshotTooLarge, .invalidSteps, .invalidInputs, .invalidWebhook:
                Self.log.notice("workflow config capture skipped: \(failure.rawValue, privacy: .public)")
                return .skipped(failure.rawValue)
            default:
                Self.log.notice("workflow config capture failed: \(failure.rawValue, privacy: .public)")
                return .failed(failure)
            }
        case .success(let snapshot):
            let before = entries
            let recorded = WorkflowConfigHistoryCore.record(snapshot, into: before)
            guard recorded.count > before.count else { return .skipped("duplicate") }
            let pruned = WorkflowConfigHistoryCore.prune(recorded)
            entries = pruned
            guard persist() else {
                entries = before
                return .failed(.historyWriteFailed)
            }
            return .recorded(pruned.first { $0.id == snapshot.id } ?? snapshot)
        }
    }

    @discardableResult
    func capture(_ workflow: Workflow,
                 reason: WorkflowConfigHistoryCore.Reason,
                 now: Date = Date()) -> WorkflowConfigHistoryCore.Snapshot? {
        if case .recorded(let snapshot) = captureOutcome(workflow, reason: reason, now: now) {
            return snapshot
        }
        return nil
    }

    /// 单条变更前捕获：同 hash 去重、超限跳过，不改变工作流。
    @discardableResult
    func captureBeforeChange(_ workflow: Workflow,
                             now: Date = Date()) -> CaptureOutcome {
        captureOutcome(workflow, reason: .change, now: now)
    }

    /// 批量变更前/创建捕获：逐条去重后一次写盘，避免批量导入产生 N 次写与重复版本。
    @discardableResult
    func captureBatch(workflows: [Workflow],
                      reason: WorkflowConfigHistoryCore.Reason,
                      now: Date = Date()) -> Bool {
        guard !workflows.isEmpty else { return true }
        let before = entries
        var next = entries
        var changed = false
        for (offset, workflow) in workflows.enumerated() {
            let stamp = now.addingTimeInterval(Double(offset) * 0.001)
            switch WorkflowConfigHistoryCore.snapshot(of: workflow, reason: reason, now: stamp) {
            case .failure(let failure):
                Self.log.notice("workflow config batch capture skipped: \(failure.rawValue, privacy: .public)")
            case .success(let snapshot):
                let recorded = WorkflowConfigHistoryCore.record(snapshot, into: next)
                if recorded.count > next.count {
                    next = recorded
                    changed = true
                }
            }
        }
        let pruned = WorkflowConfigHistoryCore.prune(next)
        if pruned != next {
            next = pruned
            changed = true
        }
        guard changed else { return true }
        entries = next
        guard persist() else {
            entries = before
            return false
        }
        return true
    }

    @discardableResult
    func captureBeforeMutation(workflows: [Workflow], now: Date = Date()) -> Bool {
        captureBatch(workflows: workflows, reason: .change, now: now)
    }

    @discardableResult
    func captureCreation(workflows: [Workflow], now: Date = Date()) -> Bool {
        captureBatch(workflows: workflows, reason: .create, now: now)
    }

    // MARK: - Queries / maintenance

    func entries(for workflowID: UUID,
                 limit: Int = WorkflowConfigHistoryCore.maxPerWorkflow)
        -> [WorkflowConfigHistoryCore.Snapshot] {
        WorkflowConfigHistoryCore.entries(for: workflowID, in: entries, limit: limit)
    }

    func entry(id: UUID) -> WorkflowConfigHistoryCore.Snapshot? {
        entries.first { $0.id == id }
    }

    /// 删除工作流/替换全部时清掉该工作流历史；写盘失败回滚并返回 0。
    @discardableResult
    func clear(for workflowID: UUID) -> Int {
        let before = entries
        entries.removeAll { $0.workflowID == workflowID }
        let removed = before.count - entries.count
        guard removed > 0 else { return 0 }
        guard persist() else {
            entries = before
            return 0
        }
        return removed
    }

    /// 清理已不存在的工作流 ID 的历史（replaceAll/merge/delete 后收口）。
    @discardableResult
    func pruneMissingWorkflowIDs(_ workflowIDs: Set<UUID>) -> Int {
        let before = entries
        entries.removeAll { !workflowIDs.contains($0.workflowID) }
        let removed = before.count - entries.count
        guard removed > 0 else { return 0 }
        guard persist() else {
            entries = before
            return 0
        }
        return removed
    }

    /// 恢复失败回滚：把条目恢复为调用前集合（尽力写盘）。
    func replaceEntriesForRollback(_ previous: [WorkflowConfigHistoryCore.Snapshot]) {
        let before = entries
        entries = WorkflowConfigHistoryCore.prune(previous)
        if !persist() { entries = before }
    }

    private func persist() -> Bool {
        let file = WorkflowConfigHistoryCore.HistoryFile(
            version: WorkflowConfigHistoryCore.historyVersion, entries: entries)
        guard let data = try? JSONEncoder().encode(file) else {
            Self.log.error("workflow config history encode failed")
            return false
        }
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Self.log.error("workflow config history write failed")
            return false
        }
        if loadWarning != nil { loadWarning = nil }
        return true
    }
}
