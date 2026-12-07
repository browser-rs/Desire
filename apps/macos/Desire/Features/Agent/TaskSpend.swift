import Foundation

/// 定时任务用量账本（v0.9.1 件 2）：按任务聚合 run 记录里的 token 与费用。
///
/// Foundation-only（进 tests/run.sh）。费用口径与面板/统计一致：只用消息上
/// 真实记录的 `model` + 用户填的 `modelPrices`，**精确匹配**；任何一笔
/// 有 token 但模型没定价 → 总额返回 nil（不显示 `$0`，也不假装知道）。
nonisolated enum TaskSpend {
    struct Row: Equatable {
        let taskName: String
        let firedAt: Date
        let promptTokens: Int
        let completionTokens: Int
        let model: String?

        var totalTokens: Int { promptTokens + completionTokens }
    }

    struct Totals: Equatable {
        var promptTokens: Int = 0
        var completionTokens: Int = 0
        var runs: Int = 0

        var totalTokens: Int { promptTokens + completionTokens }
    }

    /// 某任务在 `[since, now]` 内的汇总。
    static func totals(rows: [Row], taskName: String, since: Date) -> Totals {
        var out = Totals()
        for row in rows where row.taskName == taskName && row.firedAt >= since {
            guard row.totalTokens > 0 else { continue }
            out.promptTokens += row.promptTokens
            out.completionTokens += row.completionTokens
            out.runs += 1
        }
        return out
    }

    /// 费用（美元）。没有任何用量 → 0；有一笔模型未定价 → nil。
    static func cost(rows: [Row], taskName: String, since: Date,
                     prices: [String: ModelPrice]) -> Double? {
        var total = 0.0
        var sawPricedCall = false
        for row in rows where row.taskName == taskName && row.firedAt >= since {
            guard row.totalTokens > 0 else { continue }
            guard let model = row.model, let price = prices[model], price.isKnown else {
                return nil
            }
            total += price.cost(promptTokens: row.promptTokens,
                                completionTokens: row.completionTokens) ?? 0
            sawPricedCall = true
        }
        return sawPricedCall ? total : 0
    }

    /// 预算提示去重键（本地日历日）。
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 今日用量是否已到预算（budget nil/0 = 不限）。
    static func overBudget(rows: [Row], taskName: String, now: Date = Date(),
                           budget: Int?, calendar: Calendar = .current) -> Bool {
        guard let budget, budget > 0 else { return false }
        let start = calendar.startOfDay(for: now)
        return totals(rows: rows, taskName: taskName, since: start).totalTokens >= budget
    }
}
