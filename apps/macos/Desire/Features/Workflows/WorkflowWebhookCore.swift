import CoreFoundation
import Foundation

/// 工作流 Webhook 触发的纯逻辑（v0.9.29 ③-1，Foundation-only，进 harness）：
/// token/路径匹配、payload → 非敏感输入解析、无人值守预检。token 与输入值
/// 都不写日志/历史；监听在 `WebhookTriggerServer`。
nonisolated enum WorkflowWebhookCore {
    static let pathPrefix = "/workflow-hook/"
    static let maxConcurrentPerWorkflow = 1
    static let maxGlobalConcurrent = 4

    static func newToken() -> String { WebhookTriggerCore.newToken() }
    static func normalizedToken(_ raw: String?) -> String? {
        WebhookTriggerCore.normalizedToken(raw)
    }

    static func hookPath(token: String) -> String { pathPrefix + token }

    /// 工作流能否由 Webhook 无人值守触发。不要求 required 输入有默认值——
    /// 允许由请求体提供；敏感步骤/敏感输入/跨标签步骤一律拒绝。
    static func preflightFailure(for workflow: Workflow) -> String? {
        if workflow.steps.contains(where: { $0.sensitive }) {
            return "webhook runs cannot fill sensitive steps — run it manually"
        }
        if (workflow.inputs ?? []).contains(where: { $0.sensitive }) {
            return "webhook runs cannot fill sensitive inputs — run it manually"
        }
        let crossTabKinds: [Workflow.Step.Kind] = [.openTab, .switchTab, .closeTab]
        if workflow.steps.contains(where: { crossTabKinds.contains($0.kind) }) {
            return "webhook runs cannot open or switch tabs — run it manually"
        }
        return nil
    }

    enum PayloadFailure: Error, Equatable, Sendable {
        case tooManyBytes
        case notJSONObject
        case unsupportedValue(String)
        case valueTooLong(String)
        case unknownInput(String)
        case missingRequired(String)
        case invalidInput(String)

        var message: String {
            switch self {
            case .tooManyBytes: return "payload is too large"
            case .notJSONObject: return "body must be a JSON object"
            case .unsupportedValue(let name): return "unsupported value for input: \(name)"
            case .valueTooLong(let name): return "input value is too long: \(name)"
            case .unknownInput(let name): return "unknown input: \(name)"
            case .missingRequired(let name): return "missing required input: \(name)"
            case .invalidInput(let message): return message
            }
        }
    }

    /// 请求体 → 已解析的工作流输入值。只接受顶层 JSON 对象，值仅支持 string /
    /// number / bool（number/bool 规范转为字符串）；空 body 用声明默认值。
    static func decodePayload(_ rawBody: Data, workflow: Workflow)
        -> Result<[String: String], PayloadFailure> {
        if rawBody.count > WebhookTriggerCore.bodyLimit { return .failure(.tooManyBytes) }
        let trimmed = String(data: rawBody, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return resolve(workflow: workflow, provided: [:])
        }
        guard let object = try? JSONSerialization.jsonObject(with: rawBody, options: []),
              let dict = object as? [String: Any] else {
            return .failure(.notJSONObject)
        }
        let declaredInputs = Dictionary(uniqueKeysWithValues: (workflow.inputs ?? []).map { ($0.name, $0) })
        var values: [String: String] = [:]
        for key in dict.keys.sorted() {
            guard let input = declaredInputs[key] else { return .failure(.unknownInput(key)) }
            guard let raw = dict[key] else { continue }
            if raw is NSNull { return .failure(.unsupportedValue(key)) }
            let explicitType = WorkflowInputsCore.isExplicitlyTyped(input)
            let type = WorkflowInputsCore.effectiveType(of: input)
            let text: String
            if let string = raw as? String {
                text = string
            } else if let number = raw as? NSNumber {
                let isBool = CFGetTypeID(number) == CFBooleanGetTypeID()
                if explicitType {
                    if isBool, type == "boolean" {
                        text = number.boolValue ? "true" : "false"
                    } else if !isBool, type == "number" {
                        // v0.9.30：typed number 必须用 JSON 字符串传值，避免 NSNumber→Double 丢精度/改词法。
                        return .failure(.invalidInput("numeric-input-requires-string: \(key)"))
                    } else {
                        return .failure(.unsupportedValue(key))
                    }
                } else if isBool {
                    text = number.boolValue ? "true" : "false"
                } else {
                    let value = number.doubleValue
                    guard value.isFinite else { return .failure(.unsupportedValue(key)) }
                    if value.rounded() == value, abs(value) <= 9_007_199_254_740_992 {
                        text = String(number.int64Value)
                    } else {
                        text = String(value)
                    }
                }
            } else {
                return .failure(.unsupportedValue(key))
            }
            guard text.count <= WorkflowInputsCore.maxValueLength else {
                return .failure(.valueTooLong(key))
            }
            values[key] = text
        }
        return resolve(workflow: workflow, provided: values)
    }

    private static func resolve(workflow: Workflow, provided: [String: String])
        -> Result<[String: String], PayloadFailure> {
        switch WorkflowInputsCore.resolveInputs(inputs: workflow.inputs, provided: provided) {
        case .success(let resolved):
            return .success(resolved)
        case .failure(let failure):
            switch failure {
            case .unknownInput(let name): return .failure(.unknownInput(name))
            case .missingRequiredInput(let name): return .failure(.missingRequired(name))
            case .inputValueTooLong(let name): return .failure(.valueTooLong(name))
            case .invalidNumber, .outOfRange, .invalidBoolean, .invalidEnum, .invalidURL:
                let name = failure.inputName ?? "input"
                return .failure(.invalidInput("\(failure.code): \(name)"))
            default: return .failure(.invalidInput(failure.message))
            }
        }
    }

    enum RouteMatch: Equatable {
        case workflow(UUID)
        case notFound
        case methodNotAllowed
        case payloadTooLarge
    }

    /// 校验一次工作流 webhook 请求：方法必须 POST；路径 `/workflow-hook/<token>`；
    /// body 不超上限。与任务 `/hook/<token>` 分流。
    static func match(method: String, path: String, contentLength: Int?,
                      tokens: [String: UUID]) -> RouteMatch {
        guard method.uppercased() == "POST" else { return .methodNotAllowed }
        let cleanPath = path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? path
        guard cleanPath.hasPrefix(pathPrefix),
              let token = normalizedToken(String(cleanPath.dropFirst(pathPrefix.count))),
              let workflowID = tokens[token] else {
            return .notFound
        }
        if let contentLength, contentLength > WebhookTriggerCore.bodyLimit {
            return .payloadTooLarge
        }
        return .workflow(workflowID)
    }
}
