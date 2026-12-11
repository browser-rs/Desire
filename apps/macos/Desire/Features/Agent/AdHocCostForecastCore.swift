import Foundation

/// 临时多步任务的成本区间（v0.9.16 ②-1，Foundation-only）。
///
/// 不预测具体计划，只按“当前上下文 + 草稿 + 预估步数”给区间；用于输入框
/// 的 chip，不写账本、不阻塞发送。没有价目时只返回 token 区间。
nonisolated enum AdHocCostForecastCore {
    struct Forecast: Equatable, Sendable {
        var steps: Int
        var promptTokensLow: Int
        var promptTokensHigh: Int
        var completionTokensLow: Int
        var completionTokensHigh: Int
        var usdLow: Double?
        var usdHigh: Double?
        var basis: String

        var dictionary: [String: Any] {
            ["steps": steps,
             "promptTokensLow": promptTokensLow,
             "promptTokensHigh": promptTokensHigh,
             "completionTokensLow": completionTokensLow,
             "completionTokensHigh": completionTokensHigh,
             "usdLow": usdLow ?? NSNull(),
             "usdHigh": usdHigh ?? NSNull(),
             "basis": basis]
        }
    }

    /// 每步输出预算（保守，不读模型的 max_tokens 配置）。
    static let outputTokensPerStep = 900

    static func forecast(promptChars: Int,
                         historyChars: Int,
                         toolSchemaChars: Int,
                         calibrationRatio: Double,
                         price: ModelPrice?,
                         expectedSteps: Int = 3) -> Forecast? {
        guard promptChars > 0 else { return nil }
        let steps = min(20, max(1, expectedSteps))
        let ratio = max(1.2, min(6.0, calibrationRatio))
        let baseline = max(0, historyChars) + max(0, toolSchemaChars)
        let first = Double(baseline + promptChars) / ratio
        // 后续每步重发历史 + 工具结果，按首步的 1.15x 粗估；上限防爆。
        let perStep = min(first * 1.15, 400_000)
        let promptLow = Int((first + perStep * Double(steps - 1) * 0.8).rounded(.up))
        let promptHigh = Int((first + perStep * Double(steps - 1) * 1.35).rounded(.up))
        let completionLow = steps * outputTokensPerStep / 2
        let completionHigh = steps * outputTokensPerStep * 2
        var usdLow: Double?
        var usdHigh: Double?
        if let price, price.isKnown {
            usdLow = cost(price, prompt: promptLow, completion: completionLow)
            usdHigh = cost(price, prompt: promptHigh, completion: completionHigh)
        }
        return Forecast(
            steps: steps,
            promptTokensLow: max(1, promptLow),
            promptTokensHigh: max(promptLow, promptHigh),
            completionTokensLow: max(1, completionLow),
            completionTokensHigh: max(completionLow, completionHigh),
            usdLow: usdLow, usdHigh: usdHigh,
            basis: "ad-hoc-rough")
    }

    private static func cost(_ price: ModelPrice,
                             prompt: Int, completion: Int) -> Double? {
        let input = Double(prompt) / 1_000_000 * price.inputPerMTok
        let output = Double(completion) / 1_000_000 * price.outputPerMTok
        let total = input + output
        return total > 0 ? total : nil
    }
}
