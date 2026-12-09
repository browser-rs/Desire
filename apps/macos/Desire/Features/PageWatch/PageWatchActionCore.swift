import Foundation

/// 页面监视 → Agent 动作的触发判定（v0.9.6 件 ④-1，Foundation-only）。
///
/// 口径：首检只建基线；只有内容变化或数值跨线才考虑触发；同一内容指纹只触发
/// 一次；每 watch 冷却 5 分钟、每日上限 10 次；免打扰与（开启硬停的）成本预算
/// 优先拦截。`suggest` 与 `run` 走同一套时机，只是投递方式不同。
nonisolated enum PageWatchActionCore {
    static let cooldown: TimeInterval = 5 * 60
    static let dailyCap = 10

    enum SkipReason: String, Equatable {
        case noAction
        case baseline
        case unchanged
        case duplicateContent
        case quietHours
        case budget
        case cooldown
        case dailyCap
    }

    struct Decision: Equatable {
        enum Outcome: Equatable {
            case skip(SkipReason)
            case suggest
            case run
        }

        var outcome: Outcome

        var shouldFire: Bool { outcome != .skip(.noAction) && !isSkip }

        var isSkip: Bool {
            if case .skip = outcome { return true }
            return false
        }
    }

    struct Input: Equatable {
        var hasBaseline: Bool
        var changed: Bool
        var numericAlert: Bool
        var action: PageWatchAction?
        var lastActionAt: Date?
        var actionCountToday: Int
        var lastActionHash: String?
        var currentHash: String
        var now: Date
        var quietHours: Bool
        var budgetBlocked: Bool
    }

    static func evaluate(_ input: Input) -> Decision {
        guard let action = input.action, !action.value.isEmpty else {
            return Decision(outcome: .skip(.noAction))
        }
        guard input.hasBaseline else { return Decision(outcome: .skip(.baseline)) }
        guard input.changed || input.numericAlert else {
            return Decision(outcome: .skip(.unchanged))
        }
        if let last = input.lastActionHash, !last.isEmpty,
           last == input.currentHash {
            return Decision(outcome: .skip(.duplicateContent))
        }
        if input.quietHours { return Decision(outcome: .skip(.quietHours)) }
        if input.budgetBlocked { return Decision(outcome: .skip(.budget)) }
        if let last = input.lastActionAt,
           input.now.timeIntervalSince(last) < cooldown {
            return Decision(outcome: .skip(.cooldown))
        }
        guard input.actionCountToday < dailyCap else {
            return Decision(outcome: .skip(.dailyCap))
        }
        return Decision(outcome: action.mode == .run ? .run : .suggest)
    }

    /// 内容指纹（FNV-1a 64；只用于“同一内容不重复触发”，不是安全哈希）。
    /// 只看前 20k 字符，长页面尾部抖动不改变判断。
    static func contentHash(_ text: String) -> String {
        var value: UInt64 = 0xcbf29ce484222325
        for byte in text.prefix(20_000).utf8 {
            value ^= UInt64(byte)
            value = value &* 0x100000001b3
        }
        return String(value, radix: 16)
    }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d",
                      parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// 当天已触发次数（存储值的 day 不是今天 → 0）。
    static func countToday(storedDay: String?, storedCount: Int?, now: Date) -> Int {
        guard storedDay == dayKey(now) else { return 0 }
        return max(0, storedCount ?? 0)
    }

    static func skipText(_ reason: SkipReason) -> String {
        switch reason {
        case .noAction: return "no action"
        case .baseline: return "baseline"
        case .unchanged: return "unchanged"
        case .duplicateContent: return "same content"
        case .quietHours: return "quiet hours"
        case .budget: return "cost budget"
        case .cooldown: return "cooldown"
        case .dailyCap: return "daily cap"
        }
    }
}
