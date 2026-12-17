import Foundation

/// 工作流步骤编辑（v0.9.21 ③-1）的纯逻辑：改 / 移 / 删 / 插，四种操作各自守边界。
///
/// 编辑比录制严：录制器在页面上看到什么记什么；编辑器允许手改，所以每个值都要过
/// `WorkflowLogic` 的同一套校验（选择器合法性、navigate 必须有 URL、敏感步骤的值恒为
/// nil、手工只能加不点页面的步骤）。非法一律返回失败、不动原数组——由 Store / 桥把
/// 原因原样交给调用方。
/// 进 tests/run.sh。
nonisolated enum WorkflowEditCore {
    enum Failure: String, Error, Equatable {
        case indexOutOfRange = "index out of range"
        case invalidSelector = "invalid selector"
        case missingURL = "navigate step needs a url"
        case invalidURL = "navigate step needs an http(s) url"
        case invalidOpenURL = "open tab step needs an http(s) url"
        case invalidTab = "switch tab needs main or a valid handle name"
        case invalidExtract = "extract step needs a valid variable name, mode and selector"
        case sensitiveValue = "sensitive steps never store a value"
        case kindNotInsertable = "only navigate / wait / key / assert / extract / tab or control-flow marker steps can be inserted by hand"
        case invalidAssertion = "assert step needs a complete assertion"
        case invalidRepeatCount = "repeat count must be between 1 and 50"
        case invalidFlow = "control-flow blocks are unbalanced or invalid"
        case tooManySteps = "step cap reached"
        case lastStep = "a workflow needs at least one step"
        // v0.9.28 ③-1：输入参数与步骤时序
        case tooManyInputs = "too many workflow inputs (max 16)"
        case invalidInputName = "invalid input name"
        case duplicateInputName = "duplicate input name"
        case sensitiveInputDefault = "sensitive input cannot store a default value"
        case invalidInputValue = "input value is too long"
        case invalidInputDescription = "input description is too long"
        case unsupportedInputType = "unsupported input type"
        case invalidInputDefault = "invalid input default value"
        case invalidInputChoices = "invalid input choices"
        case invalidInputRange = "invalid input range"
        case inputVariableConflict = "input name conflicts with a step variable"
        case invalidRetryCount = "retry count must be between 0 and 3"
        case invalidTimeout = "timeout must be between 1 and 60 seconds"
        case timeoutNotAllowed = "timeout is only supported for navigate, openTab and waitFor steps"
        case controlFlowTiming = "control-flow steps cannot have retry or timeout"
    }

    /// 和录制同一上限：步骤不是越多越好，回放失败面跟着涨。
    static let maxSteps = 200

    /// 只留合法的选择器（去空白、去重、保序）。
    static func validSelectors(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        return raw
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { WorkflowLogic.isValidSelector($0) && seen.insert($0).inserted }
    }

    /// 改一步。参数传 nil = 这一项不动；`value` 传空串 = 清空；`sensitive` 传 true 会把值
    /// 一并清掉（敏感值绝不落盘的既有规矩）。
    static func updated(
        _ step: Workflow.Step,
        selectors: [String]? = nil,
        value: String? = nil,
        url: String? = nil,
        note: String? = nil,
        sensitive: Bool? = nil,
        assertion: Workflow.Assertion? = nil,
        repeatCount: Int? = nil,
        variableName: String? = nil,
        extractMode: String? = nil,
        extractAttribute: String? = nil,
        retryCount: Int? = nil,
        clearRetryCount: Bool = false,
        timeoutSeconds: Int? = nil,
        clearTimeoutSeconds: Bool = false
    ) -> Result<Workflow.Step, Failure> {
        var copy = step
        if let selectors {
            let cleaned = validSelectors(selectors)
            if cleaned.isEmpty, step.kind != .key {
                return .failure(.invalidSelector)
            }
            copy.selectors = cleaned
        }
        if let url {
            let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
            if step.kind == .navigate {
                guard !trimmed.isEmpty else { return .failure(.missingURL) }
                guard let parsed = URL(string: trimmed),
                      let scheme = parsed.scheme?.lowercased(),
                      scheme == "http" || scheme == "https",
                      parsed.host?.isEmpty == false else {
                    return .failure(.invalidURL)
                }
            } else if step.kind == .openTab {
                guard !trimmed.isEmpty else { return .failure(.missingURL) }
                guard WorkflowVarsCore.isValidOpenURL(trimmed) else {
                    return .failure(.invalidOpenURL)
                }
            }
            // 非导航步骤没有 URL 概念：编辑器只有 navigate 行给 URL 框，这里照存不校验。
            copy.url = trimmed.isEmpty ? nil : trimmed
        }
        if let note {
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            copy.note = trimmed.isEmpty ? nil : String(trimmed.prefix(200))
        }
        if let assertion {
            copy.assertion = assertion
        }
        if let repeatCount {
            copy.repeatCount = repeatCount
        }
        if let variableName {
            copy.variableName = variableName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let extractMode {
            copy.extractMode = extractMode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        if let extractAttribute {
            copy.extractAttribute = extractAttribute.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if clearRetryCount {
            copy.retryCount = nil
        } else if let retryCount {
            copy.retryCount = retryCount
        }
        if clearTimeoutSeconds {
            copy.timeoutSeconds = nil
        } else if let timeoutSeconds {
            copy.timeoutSeconds = timeoutSeconds
        }
        if let sensitive {
            copy.sensitive = sensitive
            if sensitive { copy.value = nil }
        }
        if let value {
            if copy.sensitive {
                return .failure(.sensitiveValue)
            }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            copy.value = trimmed.isEmpty ? nil : String(value.prefix(2_000))
        }
        return validate(copy)
    }

    private static func validate(_ step: Workflow.Step) -> Result<Workflow.Step, Failure> {
        if let timing = WorkflowInputsCore.timingFailure(for: step) {
            return .failure(mapInputsFailure(timing))
        }
        guard WorkflowLogic.isValid(step) else {
            switch step.kind {
            case .navigate: return .failure(.missingURL)
            case .openTab: return .failure(.invalidOpenURL)
            case .switchTab: return .failure(.invalidTab)
            case .extract: return .failure(.invalidExtract)
            case .assert, .ifCondition: return .failure(.invalidAssertion)
            case .repeatBlock: return .failure(.invalidRepeatCount)
            default: return .failure(.invalidSelector)
            }
        }
        return .success(step)
    }

    /// 移动一步：下标越界拒绝；原位不动。
    static func moved(_ steps: [Workflow.Step], from: Int, to: Int) -> Result<[Workflow.Step], Failure> {
        guard steps.indices.contains(from), steps.indices.contains(to) else {
            return .failure(.indexOutOfRange)
        }
        guard from != to else { return .success(steps) }
        var copy = steps
        let step = copy.remove(at: from)
        copy.insert(step, at: to)
        return .success(copy)
    }

    /// 删一步：删到 0 步非法（工作流至少要能回放一步）。
    static func deleted(_ steps: [Workflow.Step], at index: Int) -> Result<[Workflow.Step], Failure> {
        guard steps.indices.contains(index) else { return .failure(.indexOutOfRange) }
        guard steps.count > 1 else { return .failure(.lastStep) }
        var copy = steps
        copy.remove(at: index)
        return .success(copy)
    }

    /// 插一步：只能插不碰页面的类型（点 / 填 / 选仍靠录制——手写的选择器没人验证过），
    /// 位置 0…count 合法，插进去的步骤本身要过同一套校验。
    static func inserted(
        _ steps: [Workflow.Step],
        at index: Int,
        step: Workflow.Step
    ) -> Result<[Workflow.Step], Failure> {
        guard index >= 0, index <= steps.count else { return .failure(.indexOutOfRange) }
        guard steps.count < maxSteps else { return .failure(.tooManySteps) }
        let insertable: [Workflow.Step.Kind] = [
            .navigate, .waitFor, .key, .assert,
            .ifCondition, .elseBranch, .endIf, .repeatBlock, .endRepeat,
            .openTab, .switchTab, .closeTab, .extract,
        ]
        guard insertable.contains(step.kind) else {
            return .failure(.kindNotInsertable)
        }
        switch validate(step) {
        case .failure(let failure): return .failure(failure)
        case .success(let valid):
            var copy = steps
            copy.insert(valid, at: index)
            return .success(copy)
        }
    }

    /// 输入声明校验（v0.9.28 ③-1）：编辑器保存与桥 op=inputs 共用。
    static func inputsValidation(_ inputs: [Workflow.Input]?,
                                 steps: [Workflow.Step]) -> Failure? {
        if let failure = WorkflowInputsCore.validationFailure(inputs: inputs, steps: steps) {
            return mapInputsFailure(failure)
        }
        return timingValidation(steps)
    }

    static func timingValidation(_ steps: [Workflow.Step]) -> Failure? {
        if let failure = WorkflowInputsCore.stepsTimingFailure(steps) {
            return mapInputsFailure(failure)
        }
        return nil
    }

    static func mapInputsFailure(_ failure: WorkflowInputsCore.Failure) -> Failure {
        switch failure {
        case .tooManyInputs: return .tooManyInputs
        case .invalidInputName: return .invalidInputName
        case .duplicateInputName: return .duplicateInputName
        case .sensitiveDefaultForbidden: return .sensitiveInputDefault
        case .inputValueTooLong, .unknownInput, .missingRequiredInput: return .invalidInputValue
        case .inputDescriptionTooLong: return .invalidInputDescription
        case .unsupportedInputType: return .unsupportedInputType
        case .invalidDefaultValue: return .invalidInputDefault
        case .invalidChoices: return .invalidInputChoices
        case .invalidRange: return .invalidInputRange
        case .inputNameConflict: return .inputVariableConflict
        case .invalidRetryCount: return .invalidRetryCount
        case .invalidTimeout: return .invalidTimeout
        case .timeoutNotAllowed: return .timeoutNotAllowed
        case .controlFlowTiming: return .controlFlowTiming
        case .invalidNumber, .outOfRange, .invalidBoolean, .invalidEnum, .invalidURL:
            return .invalidInputValue
        }
    }

    /// 编译级校验（块配对/嵌套/控制流标记）：保存整份步骤和桥编辑前都过这里。
    static func flowValidation(_ steps: [Workflow.Step]) -> Failure? {
        switch WorkflowFlowCore.compile(steps: steps) {
        case .success: return nil
        case .failure(let failure): return mapFlowFailure(failure)
        }
    }

    static func mapFlowFailure(_ failure: WorkflowFlowCore.Failure) -> Failure {
        switch failure {
        case .orphanMarker, .unmatchedIf, .unmatchedRepeat, .duplicateElse,
             .tooDeep, .executionLimit:
            return .invalidFlow
        case .invalidAssertion: return .invalidAssertion
        case .invalidRepeatCount: return .invalidRepeatCount
        case .tooManySteps: return .tooManySteps
        }
    }
}
