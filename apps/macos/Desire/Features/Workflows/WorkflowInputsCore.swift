import Foundation

/// 工作流 2.3 输入参数与步骤时序纯逻辑（v0.9.28 ③-1，Foundation-only，进 harness）：
/// 输入声明校验、运行时解析（敏感值只在内存）、步骤 retry/timeout 边界、
/// 定时/离屏预检。任何值都不进历史/日志——调用方只用摘要与失败原因。
nonisolated enum WorkflowInputsCore {
    static let maxInputs = 16
    static let maxValueLength = 4_000
    static let maxDescriptionLength = 500
    static let maxRetryCount = 3
    static let maxTimeoutSeconds = 60
    static let maxTotalAttempts = 1_000

    enum Failure: Error, Equatable, Sendable {
        case tooManyInputs
        case invalidInputName(String)
        case duplicateInputName(String)
        case sensitiveDefaultForbidden(String)
        case inputValueTooLong(String)
        case inputDescriptionTooLong(String)
        case inputNameConflict(String)
        case unknownInput(String)
        case missingRequiredInput(String)
        case invalidRetryCount
        case invalidTimeout
        case timeoutNotAllowed
        case controlFlowTiming

        var message: String {
            switch self {
            case .tooManyInputs: return "too many workflow inputs (max \(WorkflowInputsCore.maxInputs))"
            case .invalidInputName(let name): return "invalid input name '\(name)'"
            case .duplicateInputName(let name): return "duplicate input name '\(name)'"
            case .sensitiveDefaultForbidden(let name):
                return "sensitive input cannot store a default value: \(name)"
            case .inputValueTooLong(let name): return "input value is too long: \(name)"
            case .inputDescriptionTooLong(let name):
                return "input description is too long: \(name)"
            case .inputNameConflict(let name):
                return "input name conflicts with a step variable: \(name)"
            case .unknownInput(let name): return "unknown input: \(name)"
            case .missingRequiredInput(let name): return "missing required input: \(name)"
            case .invalidRetryCount:
                return "retry count must be between 0 and \(WorkflowInputsCore.maxRetryCount)"
            case .invalidTimeout:
                return "timeout must be between 1 and \(WorkflowInputsCore.maxTimeoutSeconds) seconds"
            case .timeoutNotAllowed:
                return "timeout is only supported for navigate, openTab and waitFor steps"
            case .controlFlowTiming:
                return "control-flow steps cannot have retry or timeout"
            }
        }
    }

    static func isControlFlowMarker(_ kind: Workflow.Step.Kind) -> Bool {
        switch kind {
        case .ifCondition, .elseBranch, .endIf, .repeatBlock, .endRepeat: return true
        default: return false
        }
    }

    static func timeoutAllowed(_ kind: Workflow.Step.Kind) -> Bool {
        switch kind {
        case .navigate, .openTab, .waitFor: return true
        default: return false
        }
    }

    /// 声明校验：数量/名字/重复/敏感默认值/长度/与步骤变量名冲突。
    static func validationFailure(inputs: [Workflow.Input]?,
                                  steps: [Workflow.Step]) -> Failure? {
        let list = inputs ?? []
        guard list.count <= maxInputs else { return .tooManyInputs }
        var seen = Set<String>()
        let stepVariables = Set(steps.compactMap { step -> String? in
            switch step.kind {
            case .extract, .openTab:
                guard let name = step.variableName?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
                return name
            default:
                return nil
            }
        })
        for input in list {
            let trimmed = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard input.name == trimmed, WorkflowVarsCore.isValidName(input.name) else {
                return .invalidInputName(input.name)
            }
            guard seen.insert(input.name).inserted else {
                return .duplicateInputName(input.name)
            }
            if input.sensitive, let defaultValue = input.defaultValue, !defaultValue.isEmpty {
                return .sensitiveDefaultForbidden(input.name)
            }
            if (input.defaultValue?.count ?? 0) > maxValueLength {
                return .inputValueTooLong(input.name)
            }
            if (input.description?.count ?? 0) > maxDescriptionLength {
                return .inputDescriptionTooLong(input.name)
            }
            if stepVariables.contains(input.name) {
                return .inputNameConflict(input.name)
            }
        }
        return nil
    }

    /// 运行时解析：未知名拒绝；声明值优先于默认值；required 缺/空拒绝；长度上限。
    /// 返回全部声明输入名对应的值（可为空串），敏感值只在调用方内存中使用。
    static func resolveInputs(inputs: [Workflow.Input]?,
                              provided: [String: String]) -> Result<[String: String], Failure> {
        let list = inputs ?? []
        let declared = Set(list.map(\.name))
        for name in provided.keys.sorted() where !declared.contains(name) {
            return .failure(.unknownInput(name))
        }
        var out: [String: String] = [:]
        for input in list {
            let value: String
            if let raw = provided[input.name] {
                guard raw.count <= maxValueLength else {
                    return .failure(.inputValueTooLong(input.name))
                }
                value = raw
            } else {
                let fallback = input.defaultValue ?? ""
                guard fallback.count <= maxValueLength else {
                    return .failure(.inputValueTooLong(input.name))
                }
                value = fallback
            }
            if input.required, value.isEmpty {
                return .failure(.missingRequiredInput(input.name))
            }
            out[input.name] = value
        }
        return .success(out)
    }

    /// 单步时序校验（v0.9.28 ③-1）。
    static func timingFailure(for step: Workflow.Step) -> Failure? {
        if isControlFlowMarker(step.kind),
           step.retryCount != nil || step.timeoutSeconds != nil {
            return .controlFlowTiming
        }
        if let retry = step.retryCount, !(0...maxRetryCount).contains(retry) {
            return .invalidRetryCount
        }
        if let timeout = step.timeoutSeconds {
            guard (1...maxTimeoutSeconds).contains(timeout) else { return .invalidTimeout }
            guard timeoutAllowed(step.kind) else { return .timeoutNotAllowed }
        }
        return nil
    }

    static func stepsTimingFailure(_ steps: [Workflow.Step]) -> Failure? {
        for step in steps {
            if let failure = timingFailure(for: step) { return failure }
        }
        return nil
    }

    /// 定时/离屏预检：任何敏感输入都不允许无人值守；required 输入必须有非空默认值。
    /// 返回可直接展示/写入失败历史的提示（nil = 通过）。
    static func preflightFailure(inputs: [Workflow.Input]?) -> String? {
        let list = inputs ?? []
        if !list.filter(\.sensitive).isEmpty {
            return "scheduled/offscreen runs cannot fill sensitive inputs — run it manually"
        }
        for input in list where input.required {
            if (input.defaultValue ?? "").isEmpty {
                return "required input needs a default value: \(input.name)"
            }
        }
        return nil
    }
}
