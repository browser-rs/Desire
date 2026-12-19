import Foundation

/// 待跑队列来源级控制纯逻辑（v0.9.42 W-14，Foundation-only）。
///
/// 来源暂停 = 新入队拒绝 + 已排队等待者暂不启动；不停止运行中、不影响其它来源；
/// 来源暂停集合规范化/上限 64；批量取消复用既有 running/claim 安全规则。
nonisolated enum ResidentQueueSourceControlCore {
    static let maxPausedSources = 64

    enum StartDecision: Equatable, Sendable {
        case start
        case waitPaused
        case waitSourcePaused
        case waitSlots
        case disabled
    }

    struct Gate: Equatable, Sendable {
        var isPaused: Bool
        var isSourcePaused: Bool
        var isEnabled: Bool
        var runningCount: Int
        var maxConcurrent: Int
    }

    enum SourceError: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case tooManyPausedSources = "too-many-paused-sources"
        case sourcePaused = "source-paused"
    }

    static func normalized(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= ResidentQueueDedupeCore.sourceKeyMaxLength else { return nil }
        guard !trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else {
            return nil
        }
        return trimmed
    }

    static func validatedPauseSet(_ raw: [String]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for text in raw {
            guard let clean = normalized(text), !clean.isEmpty,
                  seen.insert(clean).inserted else { continue }
            out.append(clean)
            if out.count >= maxPausedSources { break }
        }
        return out.sorted()
    }

    /// 优先级：disabled > 全局暂停 > 来源暂停 > 槽位 > start。
    static func decision(_ gate: Gate) -> StartDecision {
        if !gate.isEnabled { return .disabled }
        if gate.isPaused { return .waitPaused }
        if gate.isSourcePaused { return .waitSourcePaused }
        if gate.runningCount >= max(1, gate.maxConcurrent) { return .waitSlots }
        return .start
    }

    static func isPaused(_ sourceKey: String?, in paused: Set<String>) -> Bool {
        guard let clean = normalized(sourceKey) else { return false }
        return paused.contains(clean)
    }
}
