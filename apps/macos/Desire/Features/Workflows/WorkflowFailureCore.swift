import Foundation

/// 工作流失败分类与业务终态（v0.9.31 F-02，Foundation-only，进 harness）。
///
/// 从步骤失败消息/步骤阶段得出稳定分类；不把每个底层异常变成新顶层类型，
/// 也不改变成功路径。`pageActionAttempted` / `outcomeKnown` / `retryable`
/// 明确区分"没点中"和"可能已点但结果未知"。
nonisolated enum WorkflowFailureCore {
    enum Code: String, Codable, CaseIterable, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case preconditionUnmet = "precondition-unmet"
        case targetNotFound = "target-not-found"
        case ambiguousTarget = "ambiguous-target"
        case navigationFailed = "navigation-failed"
        case assertionFailed = "assertion-failed"
        case timedOut = "timed-out"
        case outcomeUnknown = "outcome-unknown"
        case cancelled
    }

    struct Classification: Codable, Equatable, Sendable {
        var code: Code
        /// 本次失败前/中是否已发生可能的页面动作（当前步骤或之前成功步骤）。
        var pageActionAttempted: Bool
        /// 业务结果是否可确认；可能已派发动作而后续失败时为 false。
        var outcomeKnown: Bool
        /// 是否可安全自动重试（仅未派发动作/可确认失败为 true）。
        var retryable: Bool

        init(code: Code, pageActionAttempted: Bool, outcomeKnown: Bool, retryable: Bool) {
            self.code = code
            self.pageActionAttempted = pageActionAttempted
            self.outcomeKnown = outcomeKnown
            self.retryable = retryable
        }
    }

    static let pageActionKinds: Set<String> = ["click", "input", "select", "key"]

    /// 步骤失败分类。`priorPageAction` = 在此失败步骤之前已有成功的页面动作。
    static func classify(kind: String, message: String, assertionType: String? = nil,
                         priorPageAction: Bool = false) -> Classification {
        let raw = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = raw.lowercased()
        let isActionKind = pageActionKinds.contains(kind)
        let isAssertKind = kind == "assert" || kind == "if" || kind == "ifCondition"
            || (assertionType != nil && !assertionType!.isEmpty)

        func make(_ code: Code, currentStepActed: Bool = false,
                  actedAfterFailure: Bool? = nil) -> Classification {
            let stepActed = currentStepActed && isActionKind
            let pageActed = priorPageAction || stepActed
            let unknownOutcome = code == .outcomeUnknown
                || (stepActed && (code == .timedOut || code == .navigationFailed))
                || (priorPageAction && [.timedOut, .assertionFailed, .navigationFailed, .outcomeUnknown].contains(code))
            let known = !unknownOutcome
            let canRetry = known && code != .cancelled
            return Classification(code: code, pageActionAttempted: pageActed,
                                  outcomeKnown: known, retryable: canRetry)
        }

        if lowered.contains("cancel") { return make(.cancelled) }
        if lowered.hasPrefix("input error") || lowered.contains("invalid input")
            || lowered.contains("invalid url") || lowered.contains("needs a url")
            || lowered.contains("needs an http") || lowered.contains("valid variable name")
            || lowered.contains("needs expected") || lowered.contains("unknown variable")
            || lowered.contains("variable interpolation") || lowered.contains("missing variable")
            || lowered.contains("requires an http") {
            return make(.invalidInput)
        }
        if lowered.contains("ambiguous") || lowered.contains("multiple match")
            || lowered.contains("more than one match") || lowered.contains("matches multiple") {
            return make(.ambiguousTarget)
        }
        if isAssertKind || lowered.hasPrefix("assert:") || lowered.contains("assertion needs")
            || lowered.contains("assertion is incomplete") {
            if lowered.contains("assertion needs") || lowered.contains("assertion is incomplete") {
                return make(.preconditionUnmet)
            }
            return make(.assertionFailed)
        }
        if lowered.contains("not found") || lowered.contains("element did not appear")
            || lowered.contains("no matching") || lowered.contains("missing target")
            || lowered.contains("selector missing") {
            return make(.targetNotFound)
        }
        if lowered.contains("timed out") || lowered.contains("timeout") {
            return make(.timedOut, currentStepActed: isActionKind)
        }
        if lowered.contains("could not open") || lowered.contains("could not switch")
            || lowered.contains("new tab did not load") || lowered.contains("navigation failed")
            || lowered.contains("could not close") || lowered.contains("could not open a new tab") {
            return make(.navigationFailed)
        }
        if lowered.contains("control-flow marker") || lowered.contains("flow error") {
            return make(.preconditionUnmet)
        }
        if lowered.contains("js error") || lowered.contains("click failed")
            || lowered.contains("dispatch failed") || lowered.contains("outcome unknown")
            || lowered.contains("response lost") || lowered.contains("success signal timed out") {
            return make(.outcomeUnknown, currentStepActed: true)
        }
        if isActionKind {
            // 动作类未知失败：保守当作可能已派发、结果未知，绝不自动重试。
            return make(.outcomeUnknown, currentStepActed: true)
        }
        return make(.preconditionUnmet)
    }

    /// 旧历史记录可从 message/kind 重算分类（用于缺新字段的旧 WorkflowRunStep）。
    static func classification(for step: WorkflowRunStep) -> Classification? {
        guard !step.ok else { return nil }
        if let raw = step.failureCode, let code = Code(rawValue: raw) {
            return Classification(
                code: code,
                pageActionAttempted: step.pageActionAttempted ?? false,
                outcomeKnown: step.outcomeKnown ?? (code != .outcomeUnknown),
                retryable: step.retryable ?? (code != .outcomeUnknown && code != .cancelled))
        }
        return classify(kind: step.kind, message: step.message,
                        assertionType: step.assertionType)
    }
}
