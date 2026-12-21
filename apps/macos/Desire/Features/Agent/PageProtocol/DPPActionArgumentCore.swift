import Foundation

/// DPP 动作参数契约纯逻辑（v0.9.46 F-18，Foundation-only）。
///
/// 审批前预检、执行期与 Studio 校验共用这一份规则：
/// - 动作存在（unknown-action）
/// - 必填参数齐全（missing-required，全部缺失键排序返回）
/// - 声明 number 的参数可解析为有限数值（invalid-number）
/// - 声明 boolean 的参数为 true/false（invalid-boolean；兼容 JSON 布尔与字符串）
/// 不拒绝未知参数（保持执行期既有语义）；参数值规范化后供 `{param}` 模板填充。
nonisolated enum DPPActionArgumentCore {
    enum Failure: String, Error, Equatable, Sendable, CaseIterable {
        case unknownAction = "unknown-action"
        case missingRequired = "missing-required"
        case invalidNumber = "invalid-number"
        case invalidBoolean = "invalid-boolean"
        case invalidInput = "invalid-input"
    }

    struct Issue: Error, Equatable, Sendable {
        let code: Failure
        let message: String
        let field: String?
        let missing: [String]
        let invalid: [String]
    }

    private static let maxValueEcho = 40

    private static func boundedEcho(_ value: Any) -> String {
        let text = String(describing: value)
        return String(text.prefix(maxValueEcho))
    }

    /// 把 JSON/Any 值规范成模板字符串：布尔统一 true/false；整数不带 .0；
    /// 字符串原样；NSNull 视作空串。
    static func normalizedString(_ value: Any) -> String {
        if value is NSNull { return "" }
        if let number = value as? NSNumber {
            // 必须先按 CoreFoundation 布尔类型识别：JSONSerialization 的数字 0/1
            // 通过 `as? Bool` 也会成功桥接，不能被误当成布尔。
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            let double = number.doubleValue
            if double.isFinite, double == double.rounded(),
               abs(double) < 9_007_199_254_740_992 {
                return String(Int64(double))
            }
            return number.stringValue
        }
        if let bool = value as? Bool { return bool ? "true" : "false" }
        if let int = value as? Int { return String(int) }
        if let double = value as? Double { return double.isFinite ? String(double) : "\(double)" }
        if let string = value as? String { return string }
        return String(describing: value)
    }

    /// 未知动作。
    static func unknownAction(name: String, available: [String]) -> Issue {
        let suffix = available.isEmpty
            ? ""
            : ". Available: \(available.prefix(12).joined(separator: ", "))"
        return Issue(code: .unknownAction,
                     message: "Unknown action '\(name)'\(suffix)",
                     field: nil, missing: [], invalid: [])
    }

    /// 校验动作参数；成功返回所有参数的规范字符串字典。
    static func validate(action: DesireProtocol.ProtocolAction?,
                         actionName: String,
                         args: [String: Any],
                         availableActions: [String] = [])
        -> Result<[String: String], Issue> {
        guard !actionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(Issue(code: .invalidInput,
                                  message: "Action name is empty",
                                  field: nil, missing: [], invalid: []))
        }
        guard let action else {
            return .failure(unknownAction(name: actionName, available: availableActions))
        }
        let params = action.params ?? [:]
        var normalized: [String: String] = [:]
        for (key, raw) in args {
            normalized[key] = normalizedString(raw)
        }
        let missing = params
            .filter { key, spec in
                guard spec.required == true else { return false }
                guard let raw = args[key] else { return true }
                return raw is NSNull
            }
            .map(\.key)
            .sorted()
        if !missing.isEmpty {
            return .failure(Issue(
                code: .missingRequired,
                message: "Action '\(actionName)' missing required argument(s): \(missing.joined(separator: ", "))",
                field: missing.first,
                missing: missing, invalid: []))
        }
        var invalid: [String] = []
        var firstIssue: Issue?
        for key in params.keys.sorted() {
            guard let spec = params[key],
                  let raw = args[key], !(raw is NSNull) else { continue }
            let text = normalized[key] ?? normalizedString(raw)
            switch spec.type?.lowercased() {
            case "number":
                if let number = Double(text), number.isFinite {
                    normalized[key] = normalizedString(raw)
                } else {
                    let message = "Action '\(actionName)' argument '\(key)' expects a number, got '\(boundedEcho(raw))'"
                    invalid.append(key)
                    if firstIssue == nil {
                        firstIssue = Issue(code: .invalidNumber, message: message,
                                           field: key, missing: [], invalid: [key])
                    }
                }
            case "boolean":
                let folded = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if folded == "true" || folded == "false" {
                    normalized[key] = folded
                } else {
                    let message = "Action '\(actionName)' argument '\(key)' expects a boolean, got '\(boundedEcho(raw))'"
                    invalid.append(key)
                    if firstIssue == nil {
                        firstIssue = Issue(code: .invalidBoolean, message: message,
                                           field: key, missing: [], invalid: [key])
                    }
                }
            default:
                break
            }
        }
        if let firstIssue {
            return .failure(Issue(code: firstIssue.code, message: firstIssue.message,
                                  field: firstIssue.field, missing: [],
                                  invalid: invalid.sorted()))
        }
        return .success(normalized)
    }

    /// 缺失必填键（供快速诊断；与 validate 同口径）。
    static func missingRequired(params: [String: DesireProtocol.ProtocolParam]?,
                                args: [String: Any]) -> [String] {
        (params ?? [:]).filter { key, spec in
            guard spec.required == true else { return false }
            guard let raw = args[key] else { return true }
            return raw is NSNull
        }.map(\.key).sorted()
    }

    /// 只读参数声明摘要（桥 `/protocol/inspect` 与 Studio 校验展示；不含参数值）。
    static func describeParams(_ params: [String: DesireProtocol.ProtocolParam]?)
        -> [[String: Any]] {
        guard let params, !params.isEmpty else { return [] }
        return params.keys.sorted().compactMap { key in
            guard let spec = params[key] else { return nil }
            var row: [String: Any] = ["name": key,
                                      "required": spec.required == true]
            if let type = spec.type, !type.isEmpty { row["type"] = type }
            if let description = spec.description, !description.isEmpty {
                row["description"] = description
            }
            return row
        }
    }
}
