import Foundation

/// DPP 事件声明的纯逻辑（v0.9.0 件 7）：对象形态归一、数值阈值跨线、
/// 去抖参数收敛。Foundation-only，进 tests/run.sh。
///
/// 语义（与 DPP-PROTOCOL v1.2 一致）：
/// - `on: "appear"`（默认，旧语义）：选择器匹配数 **0→正** 的跳变；
/// - `on: "text-change"`：被匹配元素的文本变化（每次变化发一条，细节带
///   value/previous；空文本不触发）；
/// - `compare`（可选）：数值跨线条件，只在**穿越**时命中（首测只记基线，
///   与 PageWatch 的"穿越才告警"口径一致）；解析不出数值时降级为普通
///   text-change（不静默丢事件）。
nonisolated enum DPPEventCore {
    static let onAppear = "appear"
    static let onTextChange = "text-change"
    static let debounceFloor: Double = 0.5
    static let debounceCeiling: Double = 60

    /// 数值跨线条件（v1 恰好一条：gt / lt / eq）。
    struct Compare: Codable, Equatable {
        var gt: Double?
        var lt: Double?
        var eq: Double?

        var conditionCount: Int {
            (gt != nil ? 1 : 0) + (lt != nil ? 1 : 0) + (eq != nil ? 1 : 0)
        }
        var threshold: Double? { gt ?? lt ?? eq }
    }

    /// on 归一：空/未知值按 appear 处理并给出 warning（不拒载）。
    static func normalizedOn(_ raw: String?) -> (on: String, warning: String?) {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.isEmpty || value == onAppear { return (onAppear, nil) }
        if value == onTextChange { return (onTextChange, nil) }
        return (onAppear, "on '\(raw ?? "")' is unknown — treated as 'appear'")
    }

    /// compare 归一：只认 gt/lt/eq 且恰好一条；其余丢弃并给 warning。
    static func normalizedCompare(_ raw: [String: Double]?) -> (compare: Compare?, warning: String?) {
        guard let raw, !raw.isEmpty else { return (nil, nil) }
        let compare = Compare(gt: raw["gt"], lt: raw["lt"], eq: raw["eq"])
        guard compare.conditionCount == 1 else {
            return (nil, "compare must contain exactly one of gt/lt/eq — dropped")
        }
        return (compare, nil)
    }

    /// debounce 收敛到 0.5–60s；nil 原样返回（宿主用默认 3s）。
    static func clampedDebounce(_ value: Double?) -> Double? {
        guard let value else { return nil }
        return min(max(value, debounceFloor), debounceCeiling)
    }

    /// 从文本取首个数值（容忍货币符、千分位、百分号、空白）。
    static func number(in text: String) -> Double? {
        let cleaned = text
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "，", with: "")
        guard let range = cleaned.range(of: #"-?\d+(?:\.\d+)?"#, options: .regularExpression) else {
            return nil
        }
        return Double(cleaned[range])
    }

    /// 跨线判定：previous nil = 首测基线，不触发。
    static func crossing(previous: Double?, current: Double,
                         compare: Compare) -> (hit: Bool, direction: String?) {
        guard let previous else { return (false, nil) }
        if let gt = compare.gt {
            return (previous <= gt && current > gt, "above")
        }
        if let lt = compare.lt {
            return (previous >= lt && current < lt, "below")
        }
        if let eq = compare.eq {
            return (previous != eq && current == eq, "equal")
        }
        return (false, nil)
    }
}
