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
    static let inputTypes = ["string", "number", "boolean", "enum", "url"]
    static let maxChoices = 32
    static let maxChoiceLength = 100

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
        // v0.9.30 ③-1：类型化参数声明/取值
        case unsupportedInputType(String)
        case invalidDefaultValue(String)
        case invalidChoices(String)
        case invalidRange(String)
        case invalidNumber(String)
        case outOfRange(String)
        case invalidBoolean(String)
        case invalidEnum(String)
        case invalidURL(String)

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
            case .unsupportedInputType(let name):
                return "unsupported input type for input: \(name)"
            case .invalidDefaultValue(let name):
                return "invalid default value for input: \(name)"
            case .invalidChoices(let name):
                return "invalid choices for input: \(name)"
            case .invalidRange(let name):
                return "invalid range for input: \(name)"
            case .invalidNumber(let name):
                return "invalid number for input: \(name)"
            case .outOfRange(let name):
                return "out of range for input: \(name)"
            case .invalidBoolean(let name):
                return "invalid boolean for input: \(name)"
            case .invalidEnum(let name):
                return "invalid option for input: \(name)"
            case .invalidURL(let name):
                return "invalid url for input: \(name)"
            }
        }

        var code: String {
            switch self {
            case .tooManyInputs: return "too-many-inputs"
            case .invalidInputName: return "invalid-input-name"
            case .duplicateInputName: return "duplicate-input-name"
            case .sensitiveDefaultForbidden: return "sensitive-default-forbidden"
            case .inputValueTooLong: return "length-exceeded"
            case .inputDescriptionTooLong: return "description-too-long"
            case .inputNameConflict: return "input-name-conflict"
            case .unknownInput: return "unknown-input"
            case .missingRequiredInput: return "required"
            case .invalidRetryCount: return "invalid-retry-count"
            case .invalidTimeout: return "invalid-timeout"
            case .timeoutNotAllowed: return "timeout-not-allowed"
            case .controlFlowTiming: return "control-flow-timing"
            case .unsupportedInputType: return "unsupported-input-type"
            case .invalidDefaultValue: return "invalid-default"
            case .invalidChoices: return "invalid-choices"
            case .invalidRange: return "invalid-range"
            case .invalidNumber: return "invalid-number"
            case .outOfRange: return "out-of-range"
            case .invalidBoolean: return "invalid-boolean"
            case .invalidEnum: return "invalid-enum"
            case .invalidURL: return "invalid-url"
            }
        }

        var inputName: String? {
            switch self {
            case .invalidInputName(let name), .duplicateInputName(let name),
                 .sensitiveDefaultForbidden(let name), .inputValueTooLong(let name),
                 .inputDescriptionTooLong(let name), .inputNameConflict(let name),
                 .unknownInput(let name), .missingRequiredInput(let name),
                 .unsupportedInputType(let name), .invalidDefaultValue(let name),
                 .invalidChoices(let name), .invalidRange(let name),
                 .invalidNumber(let name), .outOfRange(let name),
                 .invalidBoolean(let name), .invalidEnum(let name),
                 .invalidURL(let name):
                return name
            default:
                return nil
            }
        }

        var bridgeRow: [String: Any] {
            var row: [String: Any] = ["code": code, "message": message]
            if let inputName { row["inputName"] = inputName }
            return row
        }
    }

    /// 磁盘 type 归一化：nil/空 = string；其余 trim + 小写。未知值原样返回，校验时拒绝。
    static func normalizedType(_ raw: String?) -> String {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return "string" }
        return trimmed.lowercased()
    }

    static func effectiveType(of input: Workflow.Input) -> String {
        normalizedType(input.type)
    }

    static func isExplicitlyTyped(_ input: Workflow.Input) -> Bool {
        guard let raw = input.type?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return false }
        return true
    }

    /// 数值文法：有限十进制文本；禁止 +、前导零、.5、1.、指数、千分位。
    static func isValidNumberText(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 128 else { return false }
        let scalars = Array(text.unicodeScalars)
        var index = 0
        if scalars[index] == "-" {
            index += 1
            guard index < scalars.count else { return false }
        }
        if scalars[index] == "0" {
            index += 1
            if index < scalars.count, scalars[index].value >= 48, scalars[index].value <= 57 {
                return false
            }
        } else if scalars[index].value >= 49, scalars[index].value <= 57 {
            while index < scalars.count, scalars[index].value >= 48, scalars[index].value <= 57 {
                index += 1
            }
        } else {
            return false
        }
        if index < scalars.count {
            guard scalars[index] == "." else { return false }
            index += 1
            let start = index
            while index < scalars.count, scalars[index].value >= 48, scalars[index].value <= 57 {
                index += 1
            }
            guard index > start else { return false }
        }
        return index == scalars.count
    }

    /// URL 仅绝对 http/https、非空 host、无 userinfo；不自动补 scheme。
    static func isValidInputURL(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= maxValueLength,
              text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return false }
        return true
    }

    /// 单个非空值按声明类型校验/规范化。
    static func validateValue(_ raw: String, input: Workflow.Input) -> Result<String, Failure> {
        let type = effectiveType(of: input)
        switch type {
        case "string":
            return .success(raw)
        case "number":
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidNumberText(trimmed) else { return .failure(.invalidNumber(input.name)) }
            guard let decimal = Decimal(string: trimmed,
                                        locale: Locale(identifier: "en_US_POSIX")) else {
                return .failure(.invalidNumber(input.name))
            }
            if let minValue = input.minimum, decimal < Decimal(minValue) {
                return .failure(.outOfRange(input.name))
            }
            if let maxValue = input.maximum, decimal > Decimal(maxValue) {
                return .failure(.outOfRange(input.name))
            }
            return .success(trimmed)
        case "boolean":
            let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard lower == "true" || lower == "false" else {
                return .failure(.invalidBoolean(input.name))
            }
            return .success(lower)
        case "enum":
            let choices = input.choices ?? []
            guard choices.contains(raw) else { return .failure(.invalidEnum(input.name)) }
            return .success(raw)
        case "url":
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidInputURL(trimmed) else { return .failure(.invalidURL(input.name)) }
            return .success(trimmed)
        default:
            return .failure(.unsupportedInputType(input.name))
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
            let type = normalizedType(input.type)
            guard inputTypes.contains(type) else { return .unsupportedInputType(input.name) }
            if type == "enum" {
                guard let choices = input.choices, !choices.isEmpty,
                      choices.count <= maxChoices else { return .invalidChoices(input.name) }
                var seenChoices = Set<String>()
                for choice in choices {
                    guard !choice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          choice.count <= maxChoiceLength,
                          seenChoices.insert(choice).inserted else {
                        return .invalidChoices(input.name)
                    }
                }
            } else if input.choices != nil {
                return .invalidChoices(input.name)
            }
            if type == "number" {
                if let minValue = input.minimum, !minValue.isFinite {
                    return .invalidRange(input.name)
                }
                if let maxValue = input.maximum, !maxValue.isFinite {
                    return .invalidRange(input.name)
                }
                if let minValue = input.minimum, let maxValue = input.maximum,
                   minValue > maxValue {
                    return .invalidRange(input.name)
                }
            } else if input.minimum != nil || input.maximum != nil {
                return .invalidRange(input.name)
            }
            if !input.sensitive, let defaultValue = input.defaultValue {
                if defaultValue.isEmpty {
                    if type != "string" { return .invalidDefaultValue(input.name) }
                } else if case .failure = validateValue(defaultValue, input: input) {
                    return .invalidDefaultValue(input.name)
                }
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
            let rawValue: String
            if let raw = provided[input.name] {
                guard raw.count <= maxValueLength else {
                    return .failure(.inputValueTooLong(input.name))
                }
                rawValue = raw
            } else {
                let fallback = input.defaultValue ?? ""
                guard fallback.count <= maxValueLength else {
                    return .failure(.inputValueTooLong(input.name))
                }
                rawValue = fallback
            }
            if input.required, rawValue.isEmpty {
                return .failure(.missingRequiredInput(input.name))
            }
            if rawValue.isEmpty {
                out[input.name] = ""
                continue
            }
            switch validateValue(rawValue, input: input) {
            case .success(let canonical):
                out[input.name] = canonical
            case .failure(let failure):
                return .failure(failure)
            }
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
