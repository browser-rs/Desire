import Foundation

/// 计划模式（v0.9.20 ②-1，纯逻辑进 harness）：先给用户看计划，批准后再动手。
///
/// 分档直接复用 `ToolRisk`（只读档放行、sideEffect/dangerous 拦截），
/// 唯一的例外是 `proposePlan` 本身——它就是计划模式里唯一要能调用的"写"。
/// 计划卡在会话里由 `AgentSessionStore` 持有；本类型只管文案、状态与校验。
nonisolated enum PlanModeCore {
    struct Step: Codable, Equatable, Sendable {
        var summary: String
        var detail: String? = nil
    }

    enum Decision: String, Equatable {
        case approve
        case edit
        case reject
    }

    /// 计划卡的状态（桥/UI 共用；off 之外都表示"计划模式开着"）。
    enum Status: Equatable {
        case off
        case awaitingPlan      // 开着、还没有计划
        case pending           // 计划已提出、等用户
        case approvedExecution // 已批准、正在执行（本回合 sideEffect 放行）
        case rejected
        case expired
    }

    /// 单份计划最多多少步（超过截断并提示精简）。
    static let maxSteps = 20
    /// 卡无人处理多久自动按拒绝收尾（与 askUser 的 600s 同口径）。
    static let cardTimeout: TimeInterval = 600

    /// 计划模式下会被拦下的工具：非只读，且不是 proposePlan 本身。
    static func isBlocked(_ toolName: String) -> Bool {
        if toolName == "proposePlan" { return false }
        return ToolRisk.classify(toolName) != .readonly
    }

    static func status(planMode: Bool, approvedExecution: Bool, hasPending: Bool,
                       lastOutcome: Decision? = nil) -> Status {
        guard planMode || approvedExecution else {
            switch lastOutcome {
            case .some(.reject): return .rejected
            default: return .off
            }
        }
        if approvedExecution { return .approvedExecution }
        return hasPending ? .pending : .awaitingPlan
    }

    /// 计划模式注入系统提示的一节（英文：与工具描述/提示词其余部分同语言）。
    static let promptSection = """
    <plan_mode>
    Plan mode is ON for this conversation. You may use read-only tools freely to investigate.
    Before ANY action that changes the page, files, apps, purchases or the outside world, call
    proposePlan with a short title, an ordered step list (summary + optional detail) and optional
    notes, then END your turn and wait. Side-effect tools are blocked until the user approves the
    plan — do not retry them. Keep plans small and concrete (at most 10 steps).
    </plan_mode>
    """

    /// 校验模型/用户编辑后的步骤：去空白、丢空行、封顶；空计划视为非法。
    static func sanitizedSteps(_ raw: [Step]) -> [Step]? {
        let cleaned = raw.compactMap { step -> Step? in
            let summary = step.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !summary.isEmpty else { return nil }
            let detail = step.detail?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Step(summary: String(summary.prefix(300)),
                        detail: (detail?.isEmpty ?? true) ? nil : String(detail!.prefix(1200)))
        }
        guard !cleaned.isEmpty else { return nil }
        return Array(cleaned.prefix(maxSteps))
    }

    /// 批准后执行回合的用户消息：计划原文 + 执行要求（模型据此 updatePlan 并逐步做）。
    static func approvedMessage(title: String, steps: [Step], notes: String?) -> String {
        var lines = ["The user approved this plan. Execute it now, step by step, and keep updatePlan in sync.",
                     "", "Plan: " + title]
        for (index, step) in steps.enumerated() {
            var line = "\(index + 1). \(step.summary)"
            if let detail = step.detail, !detail.isEmpty { line += " — \(detail)" }
            lines.append(line)
        }
        if let notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("")
            lines.append("User notes: \(notes)")
        }
        lines.append("")
        lines.append("Report what changed when done.")
        return lines.joined(separator: "\n")
    }

    /// 从工具参数解析步骤：接受字符串数组或 {summary, detail} 对象数组。
    static func steps(from raw: Any?) -> [Step] {
        guard let items = raw as? [Any] else { return [] }
        var out: [Step] = []
        for item in items {
            if let text = item as? String {
                out.append(Step(summary: text))
            } else if let dict = item as? [String: Any],
                      let summary = dict["summary"] as? String {
                out.append(Step(summary: summary, detail: dict["detail"] as? String))
            }
        }
        return out
    }
}
