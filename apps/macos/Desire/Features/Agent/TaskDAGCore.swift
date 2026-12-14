import Foundation

/// 定时任务 DAG / 多前驱依赖的纯逻辑（v0.9.23 ④-2）：校验（上限/自指/未知/
/// 成环）、就绪判定（本次周期内前驱全成功才投递；失败即跳过；超时跳过）、
/// `{{prev.<task>.output}}` 渲染。Foundation-only——harness 可单测。
nonisolated enum TaskDAGCore {
    static let maxDependencies = 5
    static let outputLimit = 12_000

    struct Node: Equatable, Sendable {
        let name: String
        let dependsOn: [String]
        let chainTo: String?

        init(name: String, dependsOn: [String] = [], chainTo: String? = nil) {
            self.name = name
            self.dependsOn = dependsOn
            self.chainTo = chainTo
        }
    }

    /// 调度器喂进来的运行摘要（与持久化的 RunRecord 解耦，方便单测）。
    struct RunSummary: Equatable, Sendable {
        let task: String
        let at: Date
        let success: Bool?

        init(task: String, at: Date, success: Bool?) {
            self.task = task
            self.at = at
            self.success = success
        }
    }

    enum Verdict: Equatable, Sendable {
        case satisfied
        /// 还缺这些前驱（没跑，或已投递但还没结束）。
        case waiting([String])
        /// 某个前驱在本次周期里失败了。
        case failed(String)
        /// 等过本任务的整个周期还没齐。
        case timedOut
    }

    /// dependsOn 校验；nil = 合法。错误文案不带 "Error: " 前缀（调用方加）。
    static func validationError(task name: String, dependencies raw: [String],
                                nodes: [Node]) -> String? {
        var deps: [String] = []
        for item in raw {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !deps.contains(trimmed) else { continue }
            deps.append(trimmed)
        }
        guard !deps.isEmpty else { return nil }
        guard deps.count <= maxDependencies else {
            return "too many dependencies (max \(maxDependencies))"
        }
        guard !deps.contains(name) else { return "a task cannot depend on itself" }
        for dep in deps where !nodes.contains(where: { $0.name == dep }) {
            return "no task named \(dep)"
        }
        let updated = nodes.map { node -> Node in
            node.name == name ? Node(name: name, dependsOn: deps, chainTo: node.chainTo) : node
        }
        if hasCycle(nodes: updated) {
            return "dependencies would form a loop through \(name)"
        }
        return nil
    }

    /// 是否存在环：`dependsOn` 与 `chainTo` 都算边（两者混用也能成环）。
    static func hasCycle(nodes: [Node]) -> Bool {
        var edges: [String: [String]] = [:]
        for node in nodes {
            var out = node.dependsOn
            if let next = node.chainTo, !next.isEmpty { out.append(next) }
            edges[node.name] = out
        }
        enum Color { case white, gray, black }
        var color: [String: Color] = [:]

        func visit(_ name: String) -> Bool {
            switch color[name] ?? .white {
            case .gray: return true
            case .black: return false
            case .white:
                color[name] = .gray
                for next in edges[name] ?? [] where visit(next) { return true }
                color[name] = .black
                return false
            }
        }
        for node in nodes where visit(node.name) { return true }
        return false
    }

    /// 就绪判定。`since` = 本任务本周期开始前的边界（上次实际触发或创建时刻）；
    /// 只看 `at >= since` 的运行。每个前驱取最新一条：成功 → 满足；失败 → 失败；
    /// 其余（delivered/queued/skipped）→ 还在等。`deadline` = 本周期结束时刻。
    static func verdict(dependencies: [String], runs: [RunSummary], since: Date,
                        now: Date, deadline: Date?) -> Verdict {
        if let deadline, now >= deadline { return .timedOut }
        var missing: [String] = []
        for dep in dependencies {
            let latest = runs
                .filter { $0.task == dep && $0.at >= since }
                .max { $0.at < $1.at }
            guard let latest else {
                missing.append(dep)
                continue
            }
            if latest.success == false { return .failed(dep) }
            if latest.success == true { continue }
            missing.append(dep)
        }
        return missing.isEmpty ? .satisfied : .waiting(missing)
    }

    /// 依赖输出合并：把 `{{prev.<task>.output}}` 按各自任务的最新成功输出替换
    /// （超长截断到 `outputLimit`）；未出现的占位符原样保留。
    static func render(prompt: String, outputs: [(task: String, output: String)]) -> String {
        var rendered = prompt
        for item in outputs {
            let token = "{{prev.\(item.task).output}}"
            guard rendered.contains(token) else { continue }
            let clipped = String(item.output.prefix(outputLimit))
            rendered = rendered.replacingOccurrences(of: token, with: clipped)
        }
        return rendered
    }

    /// 等待超时 = 本任务的下一应跑时刻（周期结束）；算不出来退回 1 小时后。
    static func deadline(rule: ScheduleDue.Rule, pendingSince: Date,
                         calendar: Calendar) -> Date? {
        TaskCalendar.upcoming(rule: rule, after: pendingSince, count: 1,
                              calendar: calendar).first
            ?? pendingSince.addingTimeInterval(3_600)
    }
}
