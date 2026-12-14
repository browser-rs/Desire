import Foundation

/// 后台作业时限的纯逻辑（v0.9.24 ④-2，Foundation-only，进 harness）：
/// 三个时限（无进展/总墙钟/审批等待）的范围、默认值、校验与旧异常值钳制。
nonisolated enum BackgroundLimitsCore {
    struct Limits: Equatable, Sendable {
        var inactivitySeconds: Int
        var hardMaxSeconds: Int
        var approvalSeconds: Int
    }

    struct LimitError: Error, Equatable {
        var message: String
        init(_ message: String) { self.message = message }
    }

    static let defaults = Limits(inactivitySeconds: 300, hardMaxSeconds: 7200, approvalSeconds: 120)
    static let inactivityRange = 60...3600
    static let hardMaxRange = 300...28_800
    static let approvalRange = 30...600

    static func clamped(_ raw: Limits) -> Limits {
        var out = raw
        out.inactivitySeconds = min(max(raw.inactivitySeconds, inactivityRange.lowerBound),
                                    inactivityRange.upperBound)
        out.hardMaxSeconds = min(max(raw.hardMaxSeconds, hardMaxRange.lowerBound),
                                 hardMaxRange.upperBound)
        out.approvalSeconds = min(max(raw.approvalSeconds, approvalRange.lowerBound),
                                  approvalRange.upperBound)
        if out.hardMaxSeconds < out.inactivitySeconds {
            out.hardMaxSeconds = min(hardMaxRange.upperBound, out.inactivitySeconds)
        }
        return out
    }

    /// 写入校验：三项都必须在范围内，且总墙钟 ≥ 无进展超时。
    static func validate(_ limits: Limits) -> Result<Limits, LimitError> {
        guard inactivityRange.contains(limits.inactivitySeconds) else {
            return .failure(LimitError("inactivitySeconds must be \(inactivityRange.lowerBound)–\(inactivityRange.upperBound)"))
        }
        guard hardMaxRange.contains(limits.hardMaxSeconds) else {
            return .failure(LimitError("hardMaxSeconds must be \(hardMaxRange.lowerBound)–\(hardMaxRange.upperBound)"))
        }
        guard approvalRange.contains(limits.approvalSeconds) else {
            return .failure(LimitError("approvalSeconds must be \(approvalRange.lowerBound)–\(approvalRange.upperBound)"))
        }
        guard limits.hardMaxSeconds >= limits.inactivitySeconds else {
            return .failure(LimitError("hardMaxSeconds must be >= inactivitySeconds"))
        }
        return .success(limits)
    }

    static func minutesText(_ seconds: Int) -> String {
        if seconds % 60 == 0 { return "\(seconds / 60) min" }
        return String(format: "%.1f min", Double(seconds) / 60)
    }
}
