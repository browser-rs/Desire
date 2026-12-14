import Foundation

/// Crew 运行账本（v0.9.4 件 2-2）：可落盘的运行快照、中断标记与续跑选择。
/// 纯逻辑（Foundation-only，进 harness）——存储/派发/UI 在 AgentCrewStore。
nonisolated struct CrewSnapshot: Codable, Identifiable, Equatable {
    enum Mode: String, Codable {
        case tab
        case window
    }

    struct Task: Codable, Equatable {
        var index: Int
        var instruction: String
        var url: String?
        var dependsOn: Int?
        /// pending / running / interrupted / done / failed / cancelled
        var state: String
        /// 只落摘要（前 2000 字），不把整篇报告写进账本。
        var resultSummary: String?
        var startedAt: Date?
        var finishedAt: Date?
        var model: String?
        /// 角色化（v0.9.24 ②-1）：请求的人设名/语气与模型覆盖；旧快照缺键安全。
        var personaName: String? = nil
        var personaTone: String? = nil
        var modelOverride: String? = nil
        var promptTokens: Int
        var completionTokens: Int

        var totalTokens: Int { promptTokens + completionTokens }
    }

    var id: UUID
    var objective: String
    var mode: Mode
    var compare: Bool
    var createdAt: Date
    var finishedAt: Date?
    var tasks: [Task]

    var doneCount: Int { tasks.filter { $0.state == "done" }.count }
    var failedCount: Int { tasks.filter { $0.state == "failed" }.count }
    var isSettled: Bool {
        tasks.allSatisfy { ["done", "failed", "cancelled"].contains($0.state) }
    }

    /// 运行中断（进程退出/崩溃时 tasks 还是 running）的证据。
    var wasInterrupted: Bool {
        tasks.contains { $0.state == "interrupted" }
    }
}

nonisolated enum CrewLedgerCore {
    static let maxRuns = 5
    /// 结果摘要上限：账本只用于"上次跑到哪"，不承担报告存档。
    static let resultSummaryLimit = 2000

    /// 启动时把上次进程遗留的 running 标成 interrupted（不自动重跑）。
    /// 返回是否有改动（调用方据此决定要不要立即落盘）。
    @discardableResult
    static func markInterrupted(_ snapshots: inout [CrewSnapshot]) -> Bool {
        var changed = false
        for run in snapshots.indices {
            for task in snapshots[run].tasks.indices
            where snapshots[run].tasks[task].state == "running" {
                snapshots[run].tasks[task].state = "interrupted"
                changed = true
            }
        }
        return changed
    }

    /// 账本上限：按 startedAt/createdAt 新→旧、同 id 去重，只留最近 maxRuns 次。
    static func normalized(_ snapshots: [CrewSnapshot], cap: Int = maxRuns) -> [CrewSnapshot] {
        var seen = Set<UUID>()
        var rows: [CrewSnapshot] = []
        for snapshot in snapshots.sorted(by: { $0.createdAt > $1.createdAt }) {
            guard !seen.contains(snapshot.id) else { continue }
            seen.insert(snapshot.id)
            rows.append(snapshot)
        }
        return Array(rows.prefix(max(1, cap)))
    }

    struct ResumePlan: Equatable {
        /// 依赖拓扑允许、且本来就没跑完的下标（按顺序执行）。
        var runnable: [Int] = []
        /// 不重跑的下标 → 原因（已完成不在这里；这里只放无法继续的）。
        var skipped: [Int: String] = [:]
        var resumable: Bool { !runnable.isEmpty }
    }

    /// 续跑选择：只重跑 pending / interrupted（含启动时从 running 改过来的），
    /// 并且依赖的前序任务必须已完成或在本次 runnable 里；done 永不重跑，
    /// failed / cancelled 及其后继一律跳过并注明原因。依赖必须指更早下标。
    static func resumePlan(_ snapshot: CrewSnapshot) -> ResumePlan {
        var plan = ResumePlan()
        let ordered = snapshot.tasks.sorted { $0.index < $1.index }
        var done = Set<Int>()
        for task in ordered where task.state == "done" {
            done.insert(task.index)
        }
        var runnableSet = Set<Int>()
        for task in ordered {
            if done.contains(task.index) { continue }
            guard task.state == "pending" || task.state == "interrupted" else {
                plan.skipped[task.index] = "task \(task.index) is \(task.state)"
                continue
            }
            if let dependency = task.dependsOn {
                guard (0..<task.index).contains(dependency) else {
                    plan.skipped[task.index] =
                        "dependency #\(dependency) is not an earlier task"
                    continue
                }
                if plan.skipped[dependency] != nil {
                    plan.skipped[task.index] =
                        "predecessor #\(dependency) is \(snapshot.tasks.first { $0.index == dependency }?.state ?? "unknown")"
                    continue
                }
                guard done.contains(dependency) || runnableSet.contains(dependency) else {
                    plan.skipped[task.index] = "predecessor #\(dependency) is not completed"
                    continue
                }
            }
            plan.runnable.append(task.index)
            runnableSet.insert(task.index)
        }
        return plan
    }
}
