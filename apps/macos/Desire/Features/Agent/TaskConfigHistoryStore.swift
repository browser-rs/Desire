import Combine
import Foundation
import os

/// 定时任务配置版本历史本地存储（v0.9.43 W-15）。
///
/// 只落本地 `DiskStore` 文件 `agent.taskConfigHistory`（不进同步域）。
/// 损坏/未知版本回退空列表并给出 `loadWarning`，不阻断任务保存或调度。
@MainActor
final class TaskConfigHistoryStore: ObservableObject {
    static let shared = TaskConfigHistoryStore()
    static let key = "agent.taskConfigHistory"
    static let corruptWarning = "corrupt-history"

    enum CaptureOutcome: Equatable {
        case recorded(TaskConfigHistoryCore.Snapshot)
        case skipped
        case failed(TaskConfigHistoryCore.Failure)
    }

    @Published private(set) var entries: [TaskConfigHistoryCore.Snapshot] = []
    @Published private(set) var loadWarning: String?

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
        category: "task-config-history")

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
        if let file = DiskStore.load(TaskConfigHistoryCore.HistoryFile.self, key: Self.key),
           file.version == TaskConfigHistoryCore.historyVersion,
           file.entries.allSatisfy({ TaskConfigHistoryCore.validate($0) == nil }) {
            entries = TaskConfigHistoryCore.prune(file.entries)
            loadWarning = nil
        } else {
            Self.log.warning("task config history unreadable; starting empty")
            entries = []
            loadWarning = Self.corruptWarning
        }
    }

    // MARK: - Capture

    /// 单任务快照（Service 用于 before-restore / restore）。
    @discardableResult
    func captureOutcome(_ task: AgentScheduler.ScheduledTask,
                        reason: TaskConfigHistoryCore.Reason,
                        now: Date = Date()) -> CaptureOutcome {
        switch TaskConfigHistoryCore.snapshot(of: task, reason: reason, now: now) {
        case .failure(let failure):
            Self.log.notice("task config capture skipped: \(failure.rawValue, privacy: .public)")
            return .failed(failure)
        case .success(let snapshot):
            let before = entries
            let recorded = TaskConfigHistoryCore.record(snapshot, into: before)
            guard recorded.count > before.count else { return .skipped }
            let pruned = TaskConfigHistoryCore.prune(recorded)
            entries = pruned
            guard persist() else {
                entries = before
                return .failed(.historyWriteFailed)
            }
            return .recorded(pruned.first { $0.id == snapshot.id } ?? snapshot)
        }
    }

    @discardableResult
    func capture(_ task: AgentScheduler.ScheduledTask,
                 reason: TaskConfigHistoryCore.Reason,
                 now: Date = Date()) -> TaskConfigHistoryCore.Snapshot? {
        if case .recorded(let snapshot) = captureOutcome(task, reason: reason, now: now) {
            return snapshot
        }
        return nil
    }

    /// `AgentScheduler.save()` 的统一捕获入口：同 hash 跳过、超限跳过不阻塞；
    /// 同步清理已删除任务的历史，一次写盘。
    @discardableResult
    func capture(tasks: [AgentScheduler.ScheduledTask], now: Date = Date()) -> Bool {
        var next = entries
        let taskIDs = Set(tasks.map(\.id))
        let beforeRemoval = next.count
        next.removeAll { !taskIDs.contains($0.taskID) }
        var changed = next.count != beforeRemoval
        for task in tasks {
            let hasExisting = next.contains(where: { $0.taskID == task.id })
            let latest = TaskConfigHistoryCore.entries(for: task.id, in: next, limit: 1).first
            let config = TaskConfigHistoryCore.config(from: task)
            if latest?.configHash == TaskConfigHistoryCore.contentHash(config) {
                continue
            }
            let reason: TaskConfigHistoryCore.Reason = hasExisting ? .change : .create
            switch TaskConfigHistoryCore.snapshot(of: task, reason: reason, now: now) {
            case .failure(let failure):
                Self.log.notice("task config capture skipped for '\(task.name, privacy: .public)': \(failure.rawValue, privacy: .public)")
            case .success(let snapshot):
                let recorded = TaskConfigHistoryCore.record(snapshot, into: next)
                if recorded.count > next.count {
                    next = recorded
                    changed = true
                }
            }
        }
        let pruned = TaskConfigHistoryCore.prune(next)
        if pruned != next {
            next = pruned
            changed = true
        }
        guard changed else { return true }
        let before = entries
        entries = next
        guard persist() else {
            entries = before
            return false
        }
        return true
    }

    // MARK: - Queries / maintenance

    func entries(for taskID: UUID,
                 limit: Int = TaskConfigHistoryCore.maxPerTask)
        -> [TaskConfigHistoryCore.Snapshot] {
        TaskConfigHistoryCore.entries(for: taskID, in: entries, limit: limit)
    }

    func entry(id: UUID) -> TaskConfigHistoryCore.Snapshot? {
        entries.first { $0.id == id }
    }

    func snapshot(id: UUID) -> TaskConfigHistoryCore.Snapshot? {
        entry(id: id)
    }

    @discardableResult
    func removeAll(for taskID: UUID) -> Int {
        let before = entries.count
        entries.removeAll { $0.taskID == taskID }
        let removed = before - entries.count
        if removed > 0 { _ = persist() }
        return removed
    }

    /// 恢复失败回滚：把条目恢复为调用前集合（尽力写盘）。
    func replaceEntriesForRollback(_ previous: [TaskConfigHistoryCore.Snapshot]) {
        let before = entries
        entries = TaskConfigHistoryCore.prune(previous)
        if !persist() { entries = before }
    }

    private func persist() -> Bool {
        let file = TaskConfigHistoryCore.HistoryFile(
            version: TaskConfigHistoryCore.historyVersion, entries: entries)
        guard (try? JSONEncoder().encode(file)) != nil else {
            Self.log.error("task config history encode failed")
            return false
        }
        DiskStore.save(file, key: Self.key)
        if loadWarning != nil { loadWarning = nil }
        return true
    }
}
