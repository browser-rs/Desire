import Foundation

/// 成本预算判定（v0.9.6 件 ②-1）的纯逻辑。
///
/// 与 `CostBudgetMonitor` 的分工：这里只回答“花了多少 / 到没到线 / 该拦谁”，
/// 取数、通知去重、一次性放行都在 Monitor（需要 AppState/偏好）。阈值语义与
/// 统计页一致：80% 提醒、100% 命中；未定价（cost = nil）**不参与硬停**。
nonisolated enum CostBudgetCore {
    static let warnFraction = 0.8

    enum Level: String, Equatable {
        case ok
        case warn80
        case reached
    }

    enum Scope: String, Equatable {
        case daily
        case monthly
    }

    struct Evaluation: Equatable {
        var level: Level
        var spent: Double
        var limit: Double
        var percent: Double
    }

    struct Hit: Equatable {
        var scope: Scope
        var spent: Double
        var limit: Double
    }

    /// 单条预算线的判定（limit ≤ 0 = 关，恒 .ok）。
    static func evaluate(spent: Double, limit: Double) -> Evaluation {
        guard limit > 0 else {
            return Evaluation(level: .ok, spent: spent, limit: limit, percent: 0)
        }
        let ratio = spent / limit
        let level: Level = ratio >= 1 ? .reached : (ratio >= warnFraction ? .warn80 : .ok)
        return Evaluation(level: level, spent: spent, limit: limit, percent: ratio * 100)
    }

    /// 硬停判定：日预算优先（先到先拦），其次月预算；未定价/没数据（nil）跳过。
    static func blockedScope(daySpent: Double?, monthSpent: Double?,
                             dailyLimit: Double, monthlyLimit: Double) -> Hit? {
        if dailyLimit > 0, let daySpent,
           evaluate(spent: daySpent, limit: dailyLimit).level == .reached {
            return Hit(scope: .daily, spent: daySpent, limit: dailyLimit)
        }
        if monthlyLimit > 0, let monthSpent,
           evaluate(spent: monthSpent, limit: monthlyLimit).level == .reached {
            return Hit(scope: .monthly, spent: monthSpent, limit: monthlyLimit)
        }
        return nil
    }

    /// 本地时区的日/月分界（不用 DateFormatter，避免 locale/format 影响）。
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d",
                      parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func monthKey(_ date: Date, calendar: Calendar = .current) -> String {
        String(dayKey(date, calendar: calendar).prefix(7))
    }
}
