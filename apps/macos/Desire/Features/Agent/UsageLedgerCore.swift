import Foundation

/// 已归档/已移出 live 消息的用量账本（v0.9.34 A-04，Foundation-only 进 harness）。
/// 按日 + 模型保存 token 口径（不存 USD），恢复消息时按同一批消息精确扣回，
/// 清空归档不回退（已发生的用量仍计入统计/预算）。
nonisolated struct UsageLedgerEntry: Codable, Equatable, Sendable {
    var dayKey: String
    var model: String
    var promptTokens: Int = 0
    var completionTokens: Int = 0
    var cachedPromptTokens: Int = 0
    var calls: Int = 0
}

nonisolated struct UsageLedger: Codable, Equatable, Sendable {
    var version: Int = 1
    var entries: [UsageLedgerEntry] = []
    var turnsByDay: [String: Int] = [:]
    var bypassTokens: Int = 0

    var isEmpty: Bool {
        entries.isEmpty && turnsByDay.values.allSatisfy { $0 == 0 } && bypassTokens == 0
    }
}

/// 用量账本的纯逻辑：与 `UsageStats`/`AgentUsage` 相同的拆账口径
/// （主回合 = 总量 − 旁路；旁路按各自模型；无模型/旧消息归 __unattributed__）。
nonisolated enum UsageLedgerCore {
    static let unattributedModelKey = "__unattributed__"

    static func modelKey(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return unattributedModelKey }
        return raw
    }

    static func contributions(from messages: [AgentMessage],
                              calendar: Calendar = .current) -> UsageLedger {
        var ledger = UsageLedger()
        var index: [String: Int] = [:]
        func add(_ day: String, _ model: String, prompt: Int, completion: Int,
                 cached: Int = 0, calls: Int? = nil) {
            guard prompt > 0 || completion > 0 || cached > 0 else { return }
            let key = "\(day)|\(model)"
            if let existing = index[key] {
                ledger.entries[existing].promptTokens += prompt
                ledger.entries[existing].completionTokens += completion
                ledger.entries[existing].cachedPromptTokens += cached
                ledger.entries[existing].calls += calls ?? 1
            } else {
                index[key] = ledger.entries.count
                ledger.entries.append(UsageLedgerEntry(
                    dayKey: day, model: model, promptTokens: prompt,
                    completionTokens: completion, cachedPromptTokens: cached,
                    calls: calls ?? 1))
            }
        }
        for message in messages {
            let day = CostBudgetCore.dayKey(message.createdAt, calendar: calendar)
            if message.role == .user {
                ledger.turnsByDay[day, default: 0] += 1
            }
            let prompt = message.promptTokens ?? 0
            let completion = message.completionTokens ?? 0
            let cached = min(prompt, message.cachedPromptTokens ?? 0)
            let bypass = message.bypassUsage ?? []
            let bypassPrompt = bypass.reduce(0) { $0 + $1.promptTokens }
            let bypassCompletion = bypass.reduce(0) { $0 + $1.completionTokens }
            ledger.bypassTokens += bypassPrompt + bypassCompletion
            let mainPrompt = max(0, prompt - bypassPrompt)
            let mainCompletion = max(0, completion - bypassCompletion)
            if mainPrompt > 0 || mainCompletion > 0 || cached > 0 {
                add(day, modelKey(message.model), prompt: mainPrompt,
                    completion: mainCompletion, cached: cached)
            }
            for record in bypass {
                // 旁路逐笔按自己的模型；没有旁路明细的旧消息只剩主回合。
                add(day, modelKey(record.model), prompt: record.promptTokens,
                    completion: record.completionTokens)
            }
        }
        ledger.entries.sort { lhs, rhs in
            if lhs.dayKey != rhs.dayKey { return lhs.dayKey < rhs.dayKey }
            return lhs.model < rhs.model
        }
        return ledger
    }

    static func adding(messages: [AgentMessage], to ledger: UsageLedger,
                       calendar: Calendar = .current) -> UsageLedger {
        adding(contributions: contributions(from: messages, calendar: calendar), to: ledger)
    }

    static func adding(contributions delta: UsageLedger, to ledger: UsageLedger) -> UsageLedger {
        var merged = ledger
        for entry in delta.entries {
            if let i = merged.entries.firstIndex(where: {
                $0.dayKey == entry.dayKey && $0.model == entry.model
            }) {
                merged.entries[i].promptTokens += entry.promptTokens
                merged.entries[i].completionTokens += entry.completionTokens
                merged.entries[i].cachedPromptTokens += entry.cachedPromptTokens
                merged.entries[i].calls += entry.calls
            } else {
                merged.entries.append(entry)
            }
        }
        for (day, turns) in delta.turnsByDay {
            merged.turnsByDay[day, default: 0] += turns
        }
        merged.bypassTokens += delta.bypassTokens
        merged.entries.sort {
            $0.dayKey == $1.dayKey ? $0.model < $1.model : $0.dayKey < $1.dayKey
        }
        return merged
    }

    static func removing(messages: [AgentMessage], from ledger: UsageLedger,
                         calendar: Calendar = .current) -> UsageLedger {
        removing(contributions: contributions(from: messages, calendar: calendar), from: ledger)
    }

    static func removing(contributions delta: UsageLedger, from ledger: UsageLedger) -> UsageLedger {
        var out = ledger
        for entry in delta.entries {
            guard let i = out.entries.firstIndex(where: {
                $0.dayKey == entry.dayKey && $0.model == entry.model
            }) else { continue }
            out.entries[i].promptTokens = max(0, out.entries[i].promptTokens - entry.promptTokens)
            out.entries[i].completionTokens = max(0, out.entries[i].completionTokens - entry.completionTokens)
            out.entries[i].cachedPromptTokens = max(0, out.entries[i].cachedPromptTokens - entry.cachedPromptTokens)
            out.entries[i].calls = max(0, out.entries[i].calls - entry.calls)
        }
        out.entries.removeAll { $0.promptTokens == 0 && $0.completionTokens == 0 && $0.cachedPromptTokens == 0 }
        for (day, turns) in delta.turnsByDay {
            let left = max(0, (out.turnsByDay[day] ?? 0) - turns)
            if left == 0 { out.turnsByDay.removeValue(forKey: day) }
            else { out.turnsByDay[day] = left }
        }
        out.bypassTokens = max(0, out.bypassTokens - delta.bypassTokens)
        return out
    }

    /// 往返幂等：加后再减回到同语义空/原账本（允许条目顺序规范化）。
    static func normalized(_ ledger: UsageLedger) -> UsageLedger {
        var out = ledger
        out.entries.removeAll { $0.promptTokens == 0 && $0.completionTokens == 0 && $0.cachedPromptTokens == 0 }
        out.entries.sort {
            $0.dayKey == $1.dayKey ? $0.model < $1.model : $0.dayKey < $1.dayKey
        }
        out.turnsByDay = out.turnsByDay.filter { $0.value > 0 }
        return out
    }
}
