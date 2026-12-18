import Foundation

/// 运营账号发布节奏护栏纯逻辑（v0.9.41 P-13，Foundation-only）。
///
/// 只做本地判定：给定账号策略、公开尝试事实和当前时间，算出已用 24h/7d 配额、
/// 是否被拦、下一次可发时间。不读写盘、不判断平台配额、不自动发布。
nonisolated enum PromotionCadenceCore {
    static let maxPer24Range = 1...50
    static let maxPer7Range = 1...200
    static let minIntervalRange = 0...1440
    static let dayWindow: TimeInterval = 24 * 3600
    static let weekWindow: TimeInterval = 7 * 24 * 3600

    struct Policy: Codable, Equatable, Sendable {
        var maxPer24Hours: Int
        var maxPer7Days: Int
        var minIntervalMinutes: Int
        var updatedAt: Date? = nil
    }

    struct AttemptFact: Equatable, Sendable {
        var accountID: UUID
        var state: String
        var submittedAt: Date?
        var createdAt: Date
        var updatedAt: Date?

        init(accountID: UUID, state: String, submittedAt: Date? = nil,
             createdAt: Date, updatedAt: Date? = nil) {
            self.accountID = accountID
            self.state = state
            self.submittedAt = submittedAt
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    struct Evaluation: Equatable, Sendable {
        var allowed: Bool
        var blockedBy: [String]
        var used24h: Int
        var used7d: Int
        var remaining24h: Int?
        var remaining7d: Int?
        var lastSubmittedAt: Date?
        var nextAllowedAt: Date?
    }

    /// 返回稳定原因码（nil = 合法）；文案由 Service 层映射。
    static func validate(_ policy: Policy) -> String? {
        guard maxPer24Range.contains(policy.maxPer24Hours) else { return "max-per-24-out-of-range" }
        guard maxPer7Range.contains(policy.maxPer7Days) else { return "max-per-7-out-of-range" }
        guard policy.maxPer7Days >= policy.maxPer24Hours else { return "max-per-7-below-max-24" }
        guard minIntervalRange.contains(policy.minIntervalMinutes) else { return "min-interval-out-of-range" }
        return nil
    }

    /// 只有已经进入公开提交链路/结果未知的状态占配额；未批/已拒/失效不占。
    static func isCountedState(_ state: String) -> Bool {
        switch state.lowercased() {
        case "submitting", "pendingmoderation", "outcomeunknown", "verified":
            return true
        default:
            return false
        }
    }

    /// 旧 journal 没有 submittedAt：按 updatedAt/createdAt 保守归时；未来时间归到 now。
    static func effectiveSubmittedAt(_ fact: AttemptFact, now: Date) -> Date? {
        guard isCountedState(fact.state) else { return nil }
        let raw = fact.submittedAt ?? fact.updatedAt ?? fact.createdAt
        return raw > now ? now : raw
    }

    static func evaluate(policy: Policy?, facts: [AttemptFact], accountID: UUID,
                         now: Date) -> Evaluation {
        let timestamps = facts.compactMap { fact -> Date? in
            guard fact.accountID == accountID,
                  let at = effectiveSubmittedAt(fact, now: now) else { return nil }
            return at
        }
        let dayCut = now.addingTimeInterval(-dayWindow)
        let weekCut = now.addingTimeInterval(-weekWindow)
        let in24 = timestamps.filter { $0 > dayCut && $0 <= now }.sorted()
        let in7 = timestamps.filter { $0 > weekCut && $0 <= now }.sorted()
        let last = timestamps.max()

        guard let policy else {
            return Evaluation(allowed: true, blockedBy: [], used24h: in24.count,
                              used7d: in7.count, remaining24h: nil, remaining7d: nil,
                              lastSubmittedAt: last, nextAllowedAt: nil)
        }

        var blocked: [String] = []
        var releaseTimes: [Date] = []

        if in24.count >= policy.maxPer24Hours {
            blocked.append("cadence-daily-limit")
            let index = in24.count - policy.maxPer24Hours
            if in24.indices.contains(index) {
                releaseTimes.append(in24[index].addingTimeInterval(dayWindow))
            }
        }
        if in7.count >= policy.maxPer7Days {
            blocked.append("cadence-weekly-limit")
            let index = in7.count - policy.maxPer7Days
            if in7.indices.contains(index) {
                releaseTimes.append(in7[index].addingTimeInterval(weekWindow))
            }
        }
        if policy.minIntervalMinutes > 0, let last {
            let interval = Double(policy.minIntervalMinutes) * 60
            let release = last.addingTimeInterval(interval)
            if now < release {
                blocked.append("cadence-interval")
                releaseTimes.append(release)
            }
        }

        return Evaluation(
            allowed: blocked.isEmpty, blockedBy: blocked,
            used24h: in24.count, used7d: in7.count,
            remaining24h: max(0, policy.maxPer24Hours - in24.count),
            remaining7d: max(0, policy.maxPer7Days - in7.count),
            lastSubmittedAt: last,
            nextAllowedAt: releaseTimes.max())
    }
}
