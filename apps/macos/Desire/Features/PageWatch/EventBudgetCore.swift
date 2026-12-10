import Foundation

/// DPP 事件自动回合的 per-site 预算（v0.9.14 ③-2，Foundation-only）。
///
/// 只做“今天还能不能跑/还能花多少 token”的判定；真正请求模型与记账在
/// `ResidentJobCoordinator` / `AgentSessionStore`。
nonisolated struct DPPEventBudget: Codable, Equatable, Sendable {
    var dayKey: String
    var turns: Int
    var promptTokens: Int
    var completionTokens: Int

    init(dayKey: String, turns: Int = 0,
         promptTokens: Int = 0, completionTokens: Int = 0) {
        self.dayKey = dayKey
        self.turns = max(0, turns)
        self.promptTokens = max(0, promptTokens)
        self.completionTokens = max(0, completionTokens)
    }

    var tokens: Int { promptTokens + completionTokens }
}

nonisolated enum EventBudgetCore {
    enum Decision: Equatable, Sendable {
        case allow
        case deny(String)
    }

    static let defaultMaxTurns = 5
    static let defaultMaxTokens = 50_000

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d",
                      comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    static func decision(_ budget: DPPEventBudget, today: String,
                         maxTurns: Int = defaultMaxTurns,
                         maxTokens: Int = defaultMaxTokens) -> Decision {
        let usage = budget.dayKey == today ? budget : DPPEventBudget(dayKey: today)
        if maxTurns > 0, usage.turns >= maxTurns {
            return .deny("daily event turn limit reached")
        }
        if maxTokens > 0, usage.tokens >= maxTokens {
            return .deny("daily event token budget reached")
        }
        return .allow
    }

    /// 记录一次自动回合；跨日自动清零。maxTokens<=0 = 不限。
    static func applied(_ budget: DPPEventBudget, today: String,
                        turnTokens: Int) -> DPPEventBudget {
        var next = budget.dayKey == today ? budget : DPPEventBudget(dayKey: today)
        next.turns += 1
        next.promptTokens += max(0, turnTokens)
        return next
    }

    /// 把 token 拆成 prompt/completion（可选：AgentSessionStore 的用量增量）。
    static func applied(_ budget: DPPEventBudget, today: String,
                        prompt: Int, completion: Int) -> DPPEventBudget {
        var next = budget.dayKey == today ? budget : DPPEventBudget(dayKey: today)
        next.turns += 1
        next.promptTokens += max(0, prompt)
        next.completionTokens += max(0, completion)
        return next
    }

    static func remainingTokens(_ budget: DPPEventBudget, today: String,
                                maxTokens: Int = defaultMaxTokens) -> Int? {
        guard maxTokens > 0 else { return nil }
        let usage = budget.dayKey == today ? budget : DPPEventBudget(dayKey: today)
        return max(0, maxTokens - usage.tokens)
    }
}
