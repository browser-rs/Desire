import Foundation

/// 成本预算哨兵（v0.8.19，v0.9.6 件 ②-1 补硬停）：日/月预算线（美元，0 = 关），
/// 回合收尾时对账——≥80% 提醒一次、≥100% 例行/紧急通知一次（每天/每月各至多
/// 一次，偏好键记已提醒档位）。可选 `costBudget.enforce`：命中 100% 后，下一回合
/// 在步骤边界停住，`armOverride()` 可放行一次。成本口径与统计页同源
/// （UsageStats.derive × 用户单价），未定价日/月不硬停，只提示补单价。
@MainActor
enum CostBudgetMonitor {

    struct Budget {
        var daily: Double
        var monthly: Double
        var enforce: Bool

        static let zero = Budget(daily: 0, monthly: 0, enforce: false)
        var isConfigured: Bool { daily > 0 || monthly > 0 }
    }

    struct Costs {
        var day: Double?
        var month: Double?
        var hasToday: Bool
        var hasMonth: Bool
    }

    static func budget() -> Budget {
        Budget(
            daily: AppPrefs.defaults.double(forKey: "costBudget.daily"),
            monthly: AppPrefs.defaults.double(forKey: "costBudget.monthly"),
            enforce: AppPrefs.defaults.bool(forKey: "costBudget.enforce"))
    }

    static func setBudget(daily: Double? = nil, monthly: Double? = nil,
                          enforce: Bool? = nil) {
        if let daily { AppPrefs.defaults.set(max(0, daily), forKey: "costBudget.daily") }
        if let monthly { AppPrefs.defaults.set(max(0, monthly), forKey: "costBudget.monthly") }
        if let enforce { AppPrefs.defaults.set(enforce, forKey: "costBudget.enforce") }
        cached = nil
        overrideArmed = false
    }

    /// 当日/当月成本（从已存盘会话派生；与统计页同一来源）。
    static func refreshCosts() -> Costs? {
        guard let app = AppState.live else { return nil }
        let stats = UsageStats.derive(
            from: app.conversationStore.conversations,
            price: { model in app.aiPreference.usagePrice(for: model) })
        let today = Calendar.current.startOfDay(for: Date())
        let todayEntry = stats.days.first { Calendar.current.isDate($0.id, inSameDayAs: today) }
        let day = todayEntry?.cost
        let monthPrefix = CostBudgetCore.monthKey(Date())
        let monthDays = stats.days.filter { CostBudgetCore.dayKey($0.id).hasPrefix(monthPrefix) }
        // 当月任一日无单价 → 月度成本不可知（nil）。
        let month: Double? = monthDays.contains { $0.cost == nil }
            ? nil
            : monthDays.reduce(0) { $0 + ($1.cost ?? 0) }
        let costs = Costs(day: day, month: month, hasToday: todayEntry != nil,
                          hasMonth: !monthDays.isEmpty)
        cached = (costs, Date())
        return costs
    }

    /// 30 秒缓存：Gate 在每次步骤边界调用，不能每步都扫全部会话；
    /// 回合收尾的 `checkAfterTurn` 强制刷新。
    private static var cached: (costs: Costs, at: Date)?
    private static let cacheTTL: TimeInterval = 30

    static func currentCosts(force: Bool = false) -> Costs? {
        if !force, let cached, Date().timeIntervalSince(cached.at) < cacheTTL {
            return cached.costs
        }
        return refreshCosts()
    }

    /// 一次性放行（“仅本次继续”）。只在真正命中预算时被消费，最多放行一个回合。
    private static var overrideArmed = false

    static func armOverride() {
        overrideArmed = true
    }

    static var overrideIsArmed: Bool { overrideArmed }

    /// 步骤边界硬停：返回命中线（nil = 放行）。关闭 enforce / 未定价一律放行。
    static func gate() -> CostBudgetCore.Hit? {
        let budget = budget()
        guard budget.enforce, budget.isConfigured else { return nil }
        guard let costs = currentCosts() else { return nil }
        guard let hit = CostBudgetCore.blockedScope(
            daySpent: costs.day, monthSpent: costs.month,
            dailyLimit: budget.daily, monthlyLimit: budget.monthly) else { return nil }
        if overrideArmed {
            overrideArmed = false
            return nil
        }
        return hit
    }

    /// 只读判定（页面监视动作等旁路用）：到线且开了 enforce 时为 true，
    /// **不消费**一次性放行。
    static func budgetBlocked() -> Bool {
        let budget = budget()
        guard budget.enforce, budget.isConfigured else { return false }
        guard let costs = currentCosts() else { return false }
        return CostBudgetCore.blockedScope(
            daySpent: costs.day, monthSpent: costs.month,
            dailyLimit: budget.daily, monthlyLimit: budget.monthly) != nil
    }

    static func stoppedText(_ hit: CostBudgetCore.Hit) -> String {
        let scope = hit.scope == .daily
            ? String(localized: "Daily") : String(localized: "Monthly")
        return String(
            format: String(localized: "⚠️ %@ cost budget reached ($%.2f of $%.2f). The agent stopped before the next step. Raise the budget in Settings → Agent, turn off “Stop at budget”, or use “Continue one turn” to allow this turn only."),
            scope, hit.spent, hit.limit)
    }

    /// 回合收尾对账（`AgentSessionStore.processLoop` 保存后调用）。
    static func checkAfterTurn() {
        let budget = budget()
        guard budget.isConfigured else { return }
        guard let costs = currentCosts(force: true) else { return }
        let now = Date()
        let dayKey = CostBudgetCore.dayKey(now)
        if budget.daily > 0 {
            if costs.hasToday, costs.day == nil {
                notifyCostUnknown(scope: "daily-\(dayKey)",
                                  title: String(localized: "Daily cost budget"))
            } else if let spent = costs.day {
                let evaluation = CostBudgetCore.evaluate(spent: spent, limit: budget.daily)
                notifyIfNeeded(level: evaluation.level, spent: spent, budget: budget.daily,
                               scope: "daily-\(dayKey)",
                               title: String(localized: "Daily cost budget"))
            }
        }
        if budget.monthly > 0 {
            if costs.hasMonth, costs.month == nil {
                notifyCostUnknown(scope: "monthly-\(CostBudgetCore.monthKey(now))",
                                  title: String(localized: "Monthly cost budget"))
            } else if let spent = costs.month {
                let evaluation = CostBudgetCore.evaluate(spent: spent, limit: budget.monthly)
                notifyIfNeeded(level: evaluation.level, spent: spent, budget: budget.monthly,
                               scope: "monthly-\(CostBudgetCore.monthKey(now))",
                               title: String(localized: "Monthly cost budget"))
            }
        }
    }

    /// 有调用但成本不可知：提示一次（每天/每月各一次），别让护栏静默失效。
    private static func notifyCostUnknown(scope: String, title: String) {
        let key = "costAlert.\(scope).unknown"
        guard !AppPrefs.defaults.bool(forKey: key) else { return }
        AppPrefs.defaults.set(true, forKey: key)
        ProactiveNotificationStore.shared.deliver(
            title: title,
            body: String(localized: "Cost is unknown — add a price for this model in AI settings to enable the budget."),
            tier: .routine)
    }

    private static func notifyIfNeeded(level: CostBudgetCore.Level, spent: Double,
                                       budget: Double, scope: String, title: String) {
        guard level != .ok else { return }
        let key = "costAlert.\(scope).\(level == .reached ? "full" : "80")"
        guard !AppPrefs.defaults.bool(forKey: key) else { return }
        AppPrefs.defaults.set(true, forKey: key)
        let percent = Int((spent / budget * 100).rounded())
        ProactiveNotificationStore.shared.deliver(
            title: title,
            body: String(localized: "\(percent)% used ($\(String(format: "%.2f", spent)) of $\(String(format: "%.2f", budget)))"),
            tier: level == .reached ? .urgent : .routine)
    }

    /// 桥/设置页快照：预算、已花、阈值状态、是否会被硬停、已提醒档位。
    static func snapshot() -> [String: Any] {
        let budget = budget()
        let costs = currentCosts(force: true)
        let now = Date()
        let dayEvaluation = budget.daily > 0 ? costs?.day.map {
            CostBudgetCore.evaluate(spent: $0, limit: budget.daily)
        } : nil
        let monthEvaluation = budget.monthly > 0 ? costs?.month.map {
            CostBudgetCore.evaluate(spent: $0, limit: budget.monthly)
        } : nil
        // 只读快照：不能借用 gate()（那会消费一次性放行）。
        let blockedHit: CostBudgetCore.Hit? = (budget.enforce && budget.isConfigured)
            ? costs.flatMap {
                CostBudgetCore.blockedScope(daySpent: $0.day, monthSpent: $0.month,
                                            dailyLimit: budget.daily,
                                            monthlyLimit: budget.monthly)
            }
            : nil
        var alerts: [String] = []
        for key in AppPrefs.defaults.dictionaryRepresentation().keys
        where key.hasPrefix("costAlert.") && AppPrefs.defaults.bool(forKey: key) {
            alerts.append(String(key.dropFirst("costAlert.".count)))
        }
        func evaluationJSON(_ evaluation: CostBudgetCore.Evaluation?,
                            unknown: Bool) -> Any {
            guard let evaluation else {
                return unknown ? ["unknown": true] : ["unknown": false]
            }
            return ["level": evaluation.level.rawValue,
                    "spent": evaluation.spent,
                    "limit": evaluation.limit,
                    "percent": evaluation.percent]
        }
        let sessionSummary = AgentScheduler.shared.deliveryTarget?.conversationCostSummary
        let currentModelUnpriced = sessionSummary?.state != .known
            || sessionSummary == nil
        let state = AgentCostPresentationCore.budgetState(
            dailyLimit: budget.daily, monthlyLimit: budget.monthly,
            day: costs?.day, month: costs?.month,
            hasToday: costs?.hasToday ?? false, hasMonth: costs?.hasMonth ?? false,
            currentModelUnpriced: currentModelUnpriced && budget.isConfigured)
        let unpricedModels = sessionSummary?.unpricedModels ?? []
        return [
            "dailyLimit": budget.daily,
            "monthlyLimit": budget.monthly,
            "enforce": budget.enforce,
            "overrideArmed": overrideArmed,
            "daily": evaluationJSON(dayEvaluation,
                                    unknown: (costs?.hasToday ?? false) && dayEvaluation == nil),
            "monthly": evaluationJSON(monthEvaluation,
                                      unknown: (costs?.hasMonth ?? false) && monthEvaluation == nil),
            "blocked": blockedHit.map { ["scope": $0.scope.rawValue,
                                         "spent": $0.spent, "limit": $0.limit] } ?? NSNull(),
            "state": state.rawValue,
            "unknown": state == .unknownUnenforced,
            "unpricedModels": unpricedModels,
            "unpricedTokens": sessionSummary?.unpricedTokens ?? 0,
            "costState": (sessionSummary?.state ?? .unknown).rawValue,
            "dayKey": CostBudgetCore.dayKey(now),
            "monthKey": CostBudgetCore.monthKey(now),
            "alerts": alerts.sorted(),
        ]
    }
}
