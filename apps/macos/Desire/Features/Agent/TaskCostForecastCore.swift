import Foundation

/// 定时任务单次成本预报（v0.9.10 ④-1，Foundation-only）。
///
/// 只读历史 `RunRecord`：取最近最多 10 次**有 token 的成功/交付运行**，用
/// prompt/completion token 的中位数；金额按每笔自己的模型单价算中位数，
/// 任何一笔缺价 → 金额 nil（不显示 $0）。今日预算剩余/下一次是否越界用
/// 与 scheduler 相同的 token 口径，不自动改预算。
nonisolated enum TaskCostForecastCore {
    struct Sample: Equatable {
        var promptTokens: Int
        var completionTokens: Int
        var model: String?
        var firedAt: Date

        var totalTokens: Int { promptTokens + completionTokens }
    }

    struct Forecast: Equatable {
        var samples: Int
        var medianPromptTokens: Int
        var medianCompletionTokens: Int
        var medianTokens: Int
        var estimatedUSDPerRun: Double?
        var hasUnpriced: Bool
        var todayTokens: Int
        var dailyBudget: Int?
        var remainingTokens: Int?
        var willExceedDailyBudget: Bool
    }

    static let maxSamples = 10

    static func forecast(samples: [Sample],
                         todayTokens: Int,
                         budget: Int?,
                         prices: [String: ModelPrice]) -> Forecast? {
        let usable = samples
            .filter { $0.totalTokens > 0 }
            .sorted { $0.firedAt > $1.firedAt }
            .prefix(maxSamples)
        guard !usable.isEmpty else { return nil }

        let promptMedian = median(usable.map(\.promptTokens))
        let completionMedian = median(usable.map(\.completionTokens))
        let tokensMedian = median(usable.map(\.totalTokens))
        var costs: [Double] = []
        var hasUnpriced = false
        for sample in usable {
            guard let model = sample.model,
                  let price = prices[model], price.isKnown,
                  let cost = price.cost(promptTokens: sample.promptTokens,
                                        completionTokens: sample.completionTokens) else {
                hasUnpriced = true
                continue
            }
            costs.append(cost)
        }
        let usd = hasUnpriced || costs.isEmpty ? nil : medianDouble(costs)
        let remaining = budget.map { max(0, $0 - max(0, todayTokens)) }
        let willExceed = (budget ?? 0) > 0
            && todayTokens + tokensMedian > (budget ?? 0)
        return Forecast(samples: usable.count,
                        medianPromptTokens: promptMedian,
                        medianCompletionTokens: completionMedian,
                        medianTokens: tokensMedian,
                        estimatedUSDPerRun: usd,
                        hasUnpriced: hasUnpriced,
                        todayTokens: max(0, todayTokens),
                        dailyBudget: budget,
                        remainingTokens: remaining,
                        willExceedDailyBudget: willExceed)
    }

    static func median(_ values: [Int]) -> Int {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[middle] }
        return (sorted[middle - 1] + sorted[middle]) / 2
    }

    private static func medianDouble(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[middle] }
        return (sorted[middle - 1] + sorted[middle]) / 2
    }
}
