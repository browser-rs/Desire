import Foundation

/// DPP 事件常驻策略（v0.9.13 ③-1，Foundation-only）。
///
/// 与 `PageEventPolicy` 的活页面防抖/限频分开：这里回答“离线事件该不该
/// 唤醒、该不该跑、哪些工具绝不能在无人值守时自动执行”。
nonisolated enum DPPEventResidentCore {
    enum Decision: Equatable, Sendable {
        case recordOnly
        case queueDraft
        case runUnattended
        case drop(String)
    }

    static let maxEventAge: TimeInterval = 300
    static let maxBatch = 5

    /// mode 用 `PageEventPolicy` 的字符串，避免把 UI 层枚举拖进纯逻辑。
    static func decide(mode: String,
                       eventAge: TimeInterval,
                       batchCount: Int = 0,
                       maxAge: TimeInterval = maxEventAge,
                       batchCap: Int = maxBatch) -> Decision {
        guard [PageEventPolicy.modeOff, PageEventPolicy.modeDraft,
               PageEventPolicy.modeAuto].contains(mode) else {
            return .recordOnly
        }
        guard batchCount < batchCap else { return .drop("batch limit") }
        guard eventAge >= 0, eventAge <= maxAge else {
            return .drop("event too old")
        }
        switch mode {
        case PageEventPolicy.modeAuto: return .runUnattended
        case PageEventPolicy.modeDraft: return .queueDraft
        default: return .recordOnly
        }
    }

    /// 无人值守工具策略：敏感动作永远不自动执行，交回用户。
    static func allowsAutomatic(tool: String,
                                isDangerous: Bool,
                                isOutbound: Bool,
                                isPurchase: Bool) -> Bool {
        !(isDangerous || isOutbound || isPurchase)
    }

    /// 有事件型 watch 且日志有未交付事件时才需要把下一次唤醒提前。
    static func shouldWake(eventWatchEnabled: Bool, pendingCount: Int) -> Bool {
        eventWatchEnabled && pendingCount > 0
    }

    /// 事件来源的回合永远按 background 处理（不是用户亲手发起）。
    static func originIsUnattended(mode: String) -> Bool {
        mode == PageEventPolicy.modeAuto
    }
}
