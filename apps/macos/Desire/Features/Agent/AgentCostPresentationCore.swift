import Foundation

/// 费用呈现/预算状态的纯逻辑（v0.9.34 A-04，Foundation-only 进 harness）。
/// 未知成本不伪造为 $0；部分已定价只展示“已知部分”，不冒充总额。
nonisolated enum AgentCostPresentationCore {
    enum CostState: String, Codable, Equatable, Sendable {
        case known, partial, unknown
    }

    enum PriceSource: String, Codable, Equatable, Sendable {
        case custom
        case builtIn = "built-in"
        case unknown
    }

    enum BudgetState: String, Codable, Equatable, Sendable {
        case normal
        case nearLimit = "near-limit"
        case blocked
        case unknownUnenforced = "unknown-unenforced"
        case notConfigured = "not-configured"
    }

    struct CostSummary: Equatable, Sendable {
        var state: CostState
        /// 仅当所有调用都有单价时才有值（未知/部分未知为 nil）。
        var totalUSD: Double?
        /// 已定价部分之和（部分未知时也不冒充总额）。
        var knownUSD: Double?
        var unpricedTokens: Int
        var unpricedCalls: Int
        var unpricedModels: [String]
        var promptTokens: Int
        var completionTokens: Int

        var formattedTotal: String? {
            totalUSD.map { AgentUsage.formatUSD($0) }
        }

        var formattedKnown: String? {
            knownUSD.map { AgentUsage.formatUSD($0) }
        }

        var bridgeJSON: [String: Any] {
            [
                "costState": state.rawValue,
                "totalUSD": totalUSD ?? NSNull(),
                "knownUSD": knownUSD ?? NSNull(),
                "unpricedTokens": unpricedTokens,
                "unpricedCalls": unpricedCalls,
                "unpricedModels": unpricedModels,
                "promptTokens": promptTokens,
                "completionTokens": completionTokens,
            ]
        }
    }

    /// 由 `AgentUsage` 派生（AgentUsage 已记录未定价调用/模型/已知金额）。
    static func summary(for usage: AgentUsage) -> CostSummary {
        let hasUnpriced = usage.hasUnpriced || usage.unpricedTokens > 0 || usage.unpricedCalls > 0
        let state: CostState
        if !hasUnpriced {
            state = .known
        } else {
            state = usage.knownUSD == nil ? .unknown : .partial
        }
        return CostSummary(
            state: state,
            totalUSD: hasUnpriced ? nil : usage.usd,
            knownUSD: usage.knownUSD,
            unpricedTokens: usage.unpricedTokens,
            unpricedCalls: usage.unpricedCalls,
            unpricedModels: usage.unpricedModels,
            promptTokens: usage.promptTokens,
            completionTokens: usage.completionTokens)
    }

    /// 价格来源：自定义有效则 custom；否则内置有效则 built-in；否则 unknown。
    static func priceSource(custom: ModelPrice?, builtIn: ModelPrice?) -> PriceSource {
        if let custom, custom.isKnown { return .custom }
        if let builtIn, builtIn.isKnown { return .builtIn }
        return .unknown
    }

    /// 预算展示态：已知到线优先 → 未知未启用 → 80% 提醒 → 正常；未配置任何限额为 notConfigured。
    static func budgetState(dailyLimit: Double, monthlyLimit: Double,
                            day: Double?, month: Double?, hasToday: Bool,
                            hasMonth: Bool, currentModelUnpriced: Bool) -> BudgetState {
        guard dailyLimit > 0 || monthlyLimit > 0 else { return .notConfigured }
        if dailyLimit > 0, let day,
           CostBudgetCore.evaluate(spent: day, limit: dailyLimit).level == .reached {
            return .blocked
        }
        if monthlyLimit > 0, let month,
           CostBudgetCore.evaluate(spent: month, limit: monthlyLimit).level == .reached {
            return .blocked
        }
        let dayUnknown = dailyLimit > 0 && (currentModelUnpriced || (hasToday && day == nil))
        let monthUnknown = monthlyLimit > 0 && (currentModelUnpriced || (hasMonth && month == nil))
        if dayUnknown || monthUnknown { return .unknownUnenforced }
        var near = false
        if dailyLimit > 0, let day,
           CostBudgetCore.evaluate(spent: day, limit: dailyLimit).level == .warn80 {
            near = true
        }
        if monthlyLimit > 0, let month,
           CostBudgetCore.evaluate(spent: month, limit: monthlyLimit).level == .warn80 {
            near = true
        }
        return near ? .nearLimit : .normal
    }

    static func displayTitle(_ state: CostState, unpricedTokens: Int,
                             unpricedCalls: Int, knownUSD: Double?) -> String {
        switch state {
        case .known:
            if let knownUSD { return String(localized: "Cost \(AgentUsage.formatUSD(knownUSD))") }
            return String(localized: "No priced usage yet")
        case .partial:
            return String(localized: "Partial pricing · \(unpricedCalls) call(s) unpriced · \(AgentUsage.formatTokens(unpricedTokens)) tokens")
        case .unknown:
            return String(localized: "Price not set · \(AgentUsage.formatTokens(unpricedTokens)) tokens")
        }
    }
}
