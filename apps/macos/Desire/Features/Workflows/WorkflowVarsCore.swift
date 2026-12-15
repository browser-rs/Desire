import Foundation

/// 工作流页面变量纯逻辑（v0.9.27 ③-1，Foundation-only，进 harness）：
/// 变量名/模板校验与 `{{name}}` 插值、抽取结果清洗、安全摘要。值只在运行内存里。
nonisolated enum WorkflowVarsCore {
    static let maxVariables = 32
    static let maxValueLength = 4_000
    static let maxNameLength = 32
    static let maxOutputLength = 8_000
    static let maxAttributeLength = 64
    static let reservedName = "main"

    enum Failure: Error, Equatable, Sendable {
        case invalidTemplate
        case undefinedVariable(String)
        case outputTooLong

        var message: String {
            switch self {
            case .invalidTemplate: return "invalid variable template"
            case .undefinedVariable(let name): return "undefined variable \(name)"
            case .outputTooLong: return "interpolated value is too long"
            }
        }
    }

    static func isValidName(_ raw: String) -> Bool {
        guard raw == raw.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        guard !raw.isEmpty, raw.count <= maxNameLength else { return false }
        guard raw.lowercased() != reservedName else { return false }
        let scalars = Array(raw.unicodeScalars)
        guard let first = scalars.first, isNameStart(first) else { return false }
        return scalars.dropFirst().allSatisfy(isNameContinue)
    }

    /// 标签句柄沿用同一命名空间（main 保留为主标签）。
    static func isValidTabHandle(_ raw: String) -> Bool {
        isValidName(raw)
    }

    private static func isNameStart(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value >= 65 && scalar.value <= 90)
            || (scalar.value >= 97 && scalar.value <= 122)
            || scalar.value == 95
    }

    private static func isNameContinue(_ scalar: Unicode.Scalar) -> Bool {
        isNameStart(scalar) || (scalar.value >= 48 && scalar.value <= 57)
    }

    static func mode(_ raw: String?) -> String {
        let value = (raw ?? "text").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["text", "value", "attribute", "title", "url"].contains(value) ? value : "text"
    }

    static func isValidExtractStep(variableName: String?,
                                   extractMode: String?,
                                   extractAttribute: String?,
                                   selectors: [String]) -> Bool {
        guard let name = variableName, isValidName(name) else { return false }
        let mode = mode(extractMode)
        if let rawMode = extractMode?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawMode.isEmpty,
           !["text", "value", "attribute", "title", "url"].contains(rawMode.lowercased()) {
            return false
        }
        switch mode {
        case "title", "url":
            return true
        case "attribute":
            guard let attr = extractAttribute?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !attr.isEmpty, attr.count <= maxAttributeLength,
                  attr.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
            return selectors.contains(where: WorkflowLogic.isValidSelector)
        default:
            return selectors.contains(where: WorkflowLogic.isValidSelector)
        }
    }

    /// 扫描模板里的变量名（保持出现顺序）；语法错误返回 invalidTemplate。
    static func templateVariables(_ template: String) -> Result<[String], Failure> {
        let chars = Array(template)
        var names: [String] = []
        var i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 2 < chars.count, chars[i + 1] == "{", chars[i + 2] == "{" {
                i += 3
                continue
            }
            if chars[i] == "{", i + 1 < chars.count, chars[i + 1] == "{" {
                var j = i + 2
                var found = false
                while j + 1 < chars.count {
                    if chars[j] == "}", chars[j + 1] == "}" {
                        found = true
                        break
                    }
                    j += 1
                }
                guard found else { return .failure(.invalidTemplate) }
                let rawName = String(chars[(i + 2)..<j])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard isValidName(rawName) else { return .failure(.invalidTemplate) }
                names.append(rawName)
                i = j + 2
                continue
            }
            i += 1
        }
        return .success(names)
    }

    static func templateSyntaxValid(_ template: String) -> Bool {
        if case .success = templateVariables(template) { return true }
        return false
    }

    /// 把 `{{name}}` 替换为 values[name]；`\{{` 转义为字面量 `{{`。未知变量报名字。
    static func interpolate(_ template: String, values: [String: String]) -> Result<String, Failure> {
        let chars = Array(template)
        var out = ""
        out.reserveCapacity(template.count)
        var i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 2 < chars.count, chars[i + 1] == "{", chars[i + 2] == "{" {
                out += "{{"
                i += 3
                continue
            }
            if chars[i] == "{", i + 1 < chars.count, chars[i + 1] == "{" {
                var j = i + 2
                var found = false
                while j + 1 < chars.count {
                    if chars[j] == "}", chars[j + 1] == "}" {
                        found = true
                        break
                    }
                    j += 1
                }
                guard found else { return .failure(.invalidTemplate) }
                let rawName = String(chars[(i + 2)..<j])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard isValidName(rawName) else { return .failure(.invalidTemplate) }
                guard let value = values[rawName] else {
                    return .failure(.undefinedVariable(rawName))
                }
                out += value
                if out.count > maxOutputLength { return .failure(.outputTooLong) }
                i = j + 2
                continue
            }
            out.append(chars[i])
            if out.count > maxOutputLength { return .failure(.outputTooLong) }
            i += 1
        }
        return .success(out)
    }

    /// 返回步骤里用到的变量名（按首次出现顺序）。
    static func referencedVariables(in steps: [Workflow.Step]) -> [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        func scan(_ text: String?) {
            guard let text, text.contains("{{") else { return }
            guard case .success(let names) = templateVariables(text) else { return }
            for name in names where seen.insert(name).inserted {
                ordered.append(name)
            }
        }
        for step in steps {
            switch step.kind {
            case .navigate, .openTab:
                scan(step.url)
            case .input, .select, .key:
                scan(step.value)
            case .assert, .ifCondition:
                scan(step.assertion?.expected)
            default:
                break
            }
        }
        return ordered
    }

    /// 抽取结果清洗：text 折叠空白；trim；按 4000 截断。
    static func sanitizeExtractValue(_ raw: String, mode rawMode: String? = "text") -> String {
        let mode = mode(rawMode)
        var value = raw
        if mode == "text" {
            value = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(value.prefix(maxValueLength))
    }

    /// 运行历史/日志用的固定安全摘要：绝不包含提取值或模板展开后的 URL。
    static func extractSummary(variableName: String, valueLength: Int,
                               truncated: Bool = false) -> String {
        "extract → \(variableName) (\(valueLength) chars\(truncated ? ", truncated" : ""))"
    }

    static func openTabSummary(handle: String?) -> String {
        if let handle, !handle.isEmpty { return "opened tab → \(handle)" }
        return "opened tab"
    }

    /// 粗校验 openTab URL：http(s)（可含合法 {{var}} 模板）。
    static func isValidOpenURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.rangeOfCharacter(from: .controlCharacters) == nil else {
            return false
        }
        if trimmed.contains("{{") {
            guard templateSyntaxValid(trimmed) else { return false }
        }
        var stuffed = ""
        if case .success(let variables) = templateVariables(trimmed) {
            var values: [String: String] = [:]
            for name in variables { values[name] = "placeholder" }
            guard case .success(let expanded) = interpolate(trimmed, values: values) else {
                return false
            }
            stuffed = expanded
        } else {
            stuffed = trimmed
        }
        guard let parsed = URL(string: stuffed),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              parsed.host?.isEmpty == false else { return false }
        return true
    }
}
