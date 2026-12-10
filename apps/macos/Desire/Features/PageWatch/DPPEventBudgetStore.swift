import Combine
import Foundation

/// DPP 事件预算持久化（v0.9.14 ③-2）。
@MainActor
final class DPPEventBudgetStore: ObservableObject {
    static let shared = DPPEventBudgetStore()

    @Published private(set) var budgets: [String: DPPEventBudget]
    private static let key = "dpp.eventBudgets"

    private init() {
        budgets = DiskStore.load([String: DPPEventBudget].self, key: Self.key) ?? [:]
    }

    func today() -> String {
        EventBudgetCore.dayKey(for: Date())
    }

    func decision(host: String,
                  maxTurns: Int = EventBudgetCore.defaultMaxTurns,
                  maxTokens: Int = EventBudgetCore.defaultMaxTokens) -> EventBudgetCore.Decision {
        EventBudgetCore.decision(
            budgets[host] ?? DPPEventBudget(dayKey: today()),
            today: today(), maxTurns: maxTurns, maxTokens: maxTokens)
    }

    func record(host: String, prompt: Int, completion: Int,
                now: Date = Date()) {
        let today = EventBudgetCore.dayKey(for: now)
        let current = budgets[host] ?? DPPEventBudget(dayKey: today)
        budgets[host] = EventBudgetCore.applied(
            current, today: today, prompt: prompt, completion: completion)
        prune(now: now)
        persist()
    }

    func prune(now: Date = Date()) {
        let today = EventBudgetCore.dayKey(for: now)
        budgets = budgets.filter { $0.value.dayKey == today }
    }

    func bridgeState() -> [String: Any] {
        let today = today()
        return [
            "day": today,
            "hosts": budgets.map { host, budget in
                [
                    "host": host,
                    "turns": budget.dayKey == today ? budget.turns : 0,
                    "tokens": budget.dayKey == today ? budget.tokens : 0,
                ] as [String: Any]
            },
        ]
    }

    private func persist() {
        DiskStore.save(budgets, key: Self.key)
    }
}
