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

    /// 启动闸门（v0.9.38 W-10）：暂停只阻止尚未开始的待跑条目；
    /// 禁用等同于不可启动，槽位不足则等槽位。暂停优先于槽位判断。
    struct StartGate: Equatable, Sendable {
        var isPaused: Bool
        var isEnabled: Bool
        var runningCount: Int
        var maxConcurrent: Int
    }

    enum GateDecision: String, Equatable, Sendable {
        case start
        case waitPaused = "wait-paused"
        case waitSlots = "wait-slots"
        case disabled
    }

    static func startDecision(_ gate: StartGate) -> GateDecision {
        if !gate.isEnabled { return .disabled }
        if gate.isPaused { return .waitPaused }
        if gate.runningCount >= max(1, gate.maxConcurrent) { return .waitSlots }
        return .start
    }

    static func canStart(_ gate: StartGate) -> Bool {
        startDecision(gate) == .start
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
