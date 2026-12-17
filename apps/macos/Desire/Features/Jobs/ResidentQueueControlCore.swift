import Foundation

/// 待跑队列可见/可取消/容量规则（v0.9.37 W-09，Foundation-only 进 harness）。
/// 与 W-04 claim 语义兼容：running 永不取消；活跃异主 claimed 拒绝；stale claim 可清理；
/// 满队列拒绝新入队，不再静默丢弃最旧条目。
nonisolated enum ResidentQueueControlCore {
    static let cap = 50

    enum CancelDecision: Equatable, Sendable {
        case allowed(clearStaleClaim: Bool)
        case denied(code: String)

        var allowed: Bool {
            if case .allowed = self { return true }
            return false
        }

        var code: String? {
            if case .denied(let code) = self { return code }
            return nil
        }
    }

    static func canEnqueue(currentCount: Int) -> Bool {
        currentCount < cap
    }

    static func cancelDecision(claim: ResidentQueueTakeoverCore.Claim?,
                               now: Date = Date(), bootID: String,
                               timeout: TimeInterval = ResidentQueueTakeoverCore.defaultTimeout)
        -> CancelDecision {
        guard let claim else { return .allowed(clearStaleClaim: false) }
        if claim.state == .running { return .denied(code: "entry-running") }
        let stale = ResidentQueueTakeoverCore.isStale(claim, now: now,
                                                       bootID: bootID, timeout: timeout)
        if stale { return .allowed(clearStaleClaim: true) }
        return .denied(code: "claim-active")
    }
}
