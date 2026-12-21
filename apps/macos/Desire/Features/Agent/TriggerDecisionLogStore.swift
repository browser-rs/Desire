import Combine
import Foundation

/// 本地脱敏触发决策日志（v0.9.46 W-18）：最多 200 条，DiskStore 持久化，
/// 损坏回退为空 + loadWarning；不进同步/备份/业务包。
@MainActor
final class TriggerDecisionLogStore: ObservableObject {
    static let shared = TriggerDecisionLogStore()
    private static let storageKey = "agent-trigger-decisions"

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var loadWarning: String?

    typealias Entry = TriggerDecisionLogCore.Entry

    private init() {
        let url = DiskStore.directory.appendingPathComponent("\(Self.storageKey).json")
        guard let data = try? Data(contentsOf: url) else { return }
        if let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = Array(saved.prefix(TriggerDecisionLogCore.maxEntries))
        } else if !data.isEmpty {
            entries = []
            loadWarning = "trigger-decision-log-unreadable"
        }
    }

    @discardableResult
    func record(surface: String, targetID: UUID, targetName: String,
                source: String, outcome: String, reasonCode: String? = nil,
                detail: String? = nil, runID: UUID? = nil) -> Entry {
        let entry = Entry(surface: surface, targetID: targetID,
                          targetName: targetName, source: source,
                          outcome: outcome, reasonCode: reasonCode,
                          detail: detail, runID: runID)
        var updated = entries
        TriggerDecisionLogCore.append(entry, to: &updated)
        entries = updated
        DiskStore.save(entries, key: Self.storageKey)
        return entry
    }

    @discardableResult
    func clear(taskID: UUID? = nil, workflowID: UUID? = nil) -> (removed: Int, remaining: Int) {
        let before = entries.count
        if let taskID {
            entries.removeAll { $0.surface == TriggerDecisionLogCore.Surface.task && $0.targetID == taskID }
        }
        if let workflowID {
            entries.removeAll { $0.surface == TriggerDecisionLogCore.Surface.workflow && $0.targetID == workflowID }
        }
        if taskID == nil && workflowID == nil {
            entries.removeAll()
        }
        let removed = before - entries.count
        if removed > 0 { DiskStore.save(entries, key: Self.storageKey) }
        return (removed, entries.count)
    }

    func filtered(surface: String? = nil, targetID: UUID? = nil, limit: Int = 50) -> [Entry] {
        TriggerDecisionLogCore.filtered(entries, surface: surface,
                                        targetID: targetID, limit: limit)
    }
}
