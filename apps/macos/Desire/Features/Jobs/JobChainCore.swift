import Foundation

/// 作业链（v0.8.57 批 2）：steps 数组按序推进——上一步终态 `done` 后替换
/// 占位符启动下一步；`failed/cancelled` 停链（已成功步不回滚）。
/// 占位符：`{prev.artifact}` = 上一步产物路径；`{prev.artifactDir}` =
/// 产物所在目录（目录产物即其自身）。推进状态机与替换是**纯逻辑**，
/// 进 tests/run.sh；启动器（command/officeBatch/imageBatch）在 Runner。
/// v0.9.21 ④-1：每一步的状态、续跑点、停因、补丁校验、保留策略也在这里。
nonisolated enum JobChainCore {

    nonisolated enum StepKind: String, Codable, Sendable, CaseIterable {
        case command, officeBatch, imageBatch
        /// 让 Agent 跑一条提示词（v0.9.22 ④-2）：产物在回复里，不落文件。
        case prompt
        /// 本地通知（v0.9.22 ④-2）：title / body，可引用 {prev.artifact}。
        case notify

        /// 大小写不敏感解析（桥/模型常给 officebatch）。
        static func parse(_ raw: String) -> StepKind? {
            if let exact = StepKind(rawValue: raw) { return exact }
            return allCases.first { $0.rawValue.lowercased() == raw.lowercased() }
        }

        /// 界面上的名字。
        var label: String {
            switch self {
            case .command: String(localized: "Command")
            case .officeBatch: String(localized: "Office batch")
            case .imageBatch: String(localized: "Image batch")
            case .prompt: String(localized: "Agent prompt")
            case .notify: String(localized: "Notification")
            }
        }
    }

    nonisolated struct Step: Codable, Equatable, Sendable {
        var kind: StepKind
        /// JSON 对象模板（值里可含占位符；command 的键为 tool/args/cwd）。
        var params: [String: String]

        enum CodingKeys: String, CodingKey { case kind, params }
    }

    /// 占位符标记。
    static let artifactToken = "{prev.artifact}"
    static let artifactDirToken = "{prev.artifactDir}"

    /// 上一步的产物视角：目录产物（路径以 / 结尾或无扩展名）= 自身
    /// （**规范去尾斜杠**——模板自己拼 `/`）；文件产物 = 所在目录。
    static func artifactDir(of path: String) -> String {
        let kind = ArtifactIndex.classify(path: path)
        if kind == .folder {
            return path.hasSuffix("/") ? String(path.dropLast()) : path
        }
        return (path as NSString).deletingLastPathComponent
    }

    /// 对一个字符串值做占位符替换（未知占位符原样保留——校验层报错）。
    static func substituteValue(_ value: String, artifactPath: String) -> String {
        value
            .replacingOccurrences(of: artifactToken, with: artifactPath)
            .replacingOccurrences(of: artifactDirToken, with: artifactDir(of: artifactPath))
    }

    /// 对步骤 params 全量替换。返回还残留占位符的键（校验用）。
    static func substitute(_ params: [String: String],
                           artifactPath: String) -> (resolved: [String: String], unresolved: [String]) {
        var out: [String: String] = [:]
        var unresolved: [String] = []
        for (key, value) in params {
            let replaced = substituteValue(value, artifactPath: artifactPath)
            out[key] = replaced
            if replaced.contains(artifactToken) || replaced.contains(artifactDirToken) {
                unresolved.append(key)
            }
        }
        return (out, unresolved)
    }

    /// 校验：第一步不得含占位符（没有"上一步"可解析）；后续步骤允许但
    /// 必须至少引用一个已知占位符的步骤在前。返回错误描述（nil = 合法）。
    static func validationError(steps: [Step]) -> String? {
        guard !steps.isEmpty else { return String(localized: "A chain needs at least one step.") }
        for (index, step) in steps.enumerated() {
            if index == 0 {
                let raw = (step.params.values.joined(separator: " "))
                if raw.contains(artifactToken) || raw.contains(artifactDirToken) {
                    return String(localized: "Step 1 cannot reference a previous artifact — there is none yet.")
                }
            }
            switch step.kind {
            case .prompt:
                if (step.params["prompt"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return String(localized: "Step \(index + 1) needs a prompt.")
                }
            case .notify:
                let title = step.params["title"] ?? ""
                let body = step.params["body"] ?? ""
                if title.isEmpty && body.isEmpty {
                    return String(localized: "Step \(index + 1) needs a title or body.")
                }
            default:
                break
            }
        }
        return nil
    }

    /// 推进决策（纯函数）：给定刚结束的步骤与终态，返回链的下一动作。
    /// 参数替换由 Runner 用 `substitute` 在启动前完成（这里只定下标）。
    nonisolated enum Advance: Equatable {
        /// 上一步成功 → 启动下一步（下标）。
        case start(index: Int)
        /// 最后一步成功 → 链完成。
        case finished
        /// 停链（某步失败/取消；已成功步不回滚）。
        case stopped(reason: String)
    }

    static func advance(stepCount: Int, finishedStepIndex: Int, state: String) -> Advance {
        let lowered = state.lowercased()
        if lowered != "done" {
            return .stopped(reason: "step \(finishedStepIndex + 1) ended \(state)")
        }
        if finishedStepIndex + 1 >= stepCount {
            return .finished
        }
        return .start(index: finishedStepIndex + 1)
    }

    // MARK: - 看得见：每一步的状态（v0.9.21 ④-1）

    nonisolated enum StepStatus: String, Codable, Sendable, Equatable {
        /// 还没启动（或启动失败、没留下 jobID）。
        case pending
        case running
        case done
        case failed
        case cancelled
        /// 记过 jobID，但台账里已经查不到那条作业（被"清理已完成"或容量淘汰）。
        case unknown

        /// 界面上的名字。
        var label: String {
            switch self {
            case .pending: String(localized: "Pending")
            case .running: String(localized: "Running")
            case .done: String(localized: "Done")
            case .failed: String(localized: "Failed")
            case .cancelled: String(localized: "Cancelled")
            case .unknown: String(localized: "Unknown")
            }
        }
    }

    /// 每一步的状态，由已启动的 jobID 与它们在台账里的状态派生。
    /// `jobStates` 与 `startedJobIDs` 同位（nil = 台账里没有那条作业）。
    static func stepStates(stepCount: Int, startedJobIDs: [UUID?],
                           jobStates: [String?]) -> [StepStatus] {
        (0..<max(0, stepCount)).map { index in
            guard index < startedJobIDs.count, startedJobIDs[index] != nil else { return .pending }
            switch (index < jobStates.count ? jobStates[index] : nil)?.lowercased() {
            case "done": return .done
            case "failed": return .failed
            case "cancelled": return .cancelled
            case "running", "queued", "paused", "needsreview", "needsapproval": return .running
            default: return .unknown
            }
        }
    }

    /// 起不来的那一步没留 jobID，`stepStates` 只能给它 pending；停住的链上把它显示成
    /// 失败——续跑点不变（failed 与 pending 都算没完成）。
    static func markingLaunchFailure(_ states: [StepStatus], at step: Int?) -> [StepStatus] {
        guard let step, states.indices.contains(step), states[step] == .pending else { return states }
        var out = states
        out[step] = .failed
        return out
    }

    // MARK: - 断了能续：续跑点、停因、补丁（v0.9.21 ④-1）

    nonisolated enum ResumeDecision: Equatable, Sendable {
        /// 从这一步（下标）继续。
        case at(index: Int)
        /// 还有步骤在跑。
        case busy
        /// 全部完成。
        case finished
    }

    /// 续跑点：第一个没完成的步骤；`unknown` 也算没完成（作业查不到了，但链记录里
    /// 留着上一步的产物路径，照样能接着跑）。
    static func resumePoint(_ states: [StepStatus]) -> ResumeDecision {
        if states.contains(.running) { return .busy }
        guard let index = states.firstIndex(where: { $0 != .done }) else { return .finished }
        return .at(index: index)
    }

    /// 停因：给界面与模型看的一句话（"Step 2 failed: Unsupported target format: x"）。
    static func stopReason(stepIndex: Int, state: String, error: String?) -> String {
        let word = state.lowercased() == "cancelled"
            ? String(localized: "cancelled") : String(localized: "failed")
        let base = String(localized: "Step \(stepIndex + 1) \(word)")
        guard let error, !error.isEmpty else { return base }
        return base + ": " + error
    }

    /// 补丁：键 = 步骤下标（0 起），值 = 要改的参数。
    typealias Patch = [Int: [String: String]]

    /// 工具 / 桥给的补丁键是 1 起的步号。
    static func parsePatch(_ raw: [String: [String: String]]) -> (patch: Patch, error: String?) {
        var patch: Patch = [:]
        for (key, params) in raw {
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let number = Int(trimmed), number >= 1 else {
                return ([:], String(localized: "Patch keys are step numbers starting at 1 — got “\(key)”"))
            }
            patch[number - 1] = params
        }
        return (patch, nil)
    }

    /// 补丁能不能套在从 `from` 续跑的链上：只动 `from` 及之后的步骤（前面的已经成功，
    /// 不重跑）；键必须是那一步已有的参数（不给步骤塞新键——`kind` 因此也改不了）。
    static func patchError(steps: [Step], from index: Int, patch: Patch) -> String? {
        for (stepIndex, params) in patch.sorted(by: { $0.key < $1.key }) {
            guard stepIndex >= index else {
                return String(localized: "Step \(stepIndex + 1) already finished — earlier steps are not re-run.")
            }
            guard steps.indices.contains(stepIndex) else {
                return String(localized: "Step \(stepIndex + 1) does not exist.")
            }
            let known = Set(steps[stepIndex].params.keys)
            if let unknown = params.keys.sorted().first(where: { !known.contains($0) }) {
                return String(localized: "Step \(stepIndex + 1) has no parameter “\(unknown)”.")
            }
        }
        return nil
    }

    /// 套上补丁后的步骤（不改原数组）。
    static func applying(patch: Patch, to steps: [Step]) -> [Step] {
        var out = steps
        for (stepIndex, params) in patch where out.indices.contains(stepIndex) {
            for (key, value) in params { out[stepIndex].params[key] = value }
        }
        return out
    }

    /// 这一步的参数里有没有占位符。
    static func referencesPreviousArtifact(_ step: Step) -> Bool {
        step.params.values.contains {
            $0.contains(artifactToken) || $0.contains(artifactDirToken)
        }
    }

    /// 只留最近 `limit` 条、`days` 天之内的；运行中的永远保留。
    static func pruned(_ runs: [JobChainRun], now: Date, limit: Int = 20, days: Int = 7) -> [JobChainRun] {
        let cutoff = now.addingTimeInterval(-Double(max(0, days)) * 86_400)
        var kept = runs.filter { $0.state == .running || $0.stamp > cutoff }
        let overflow = kept.count - limit
        if overflow > 0 {
            let oldest = Set(kept.filter { $0.state != .running }
                .sorted { $0.stamp < $1.stamp }
                .prefix(overflow)
                .map(\.id))
            kept.removeAll { oldest.contains($0.id) }
        }
        return kept
    }
}
