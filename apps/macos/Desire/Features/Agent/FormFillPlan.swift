import Foundation

/// 表单作业纯逻辑（v0.8.4 P2）：字段映射 → pageAction 步骤 DSL。
/// Agent 工具 fillForm 用它把结构化字段转成 pageAction 可执行的步骤。
/// Foundation-only，进 harness。
nonisolated enum FormFillPlan {
    struct Field: Equatable {
        var selector: String
        var value: String
        var kind: Kind
        /// 字段语义类型（v0.9.21 ⑩）：email / tel / url / date / number / boolean；
        /// nil = 不校验。来自 `data-dpp-field-type` 或工具参数。
        var type: String? = nil

        enum Kind: String, Codable {
            case text
            case select
            case checkbox
        }
    }

    /// 把字段列表转成 pageAction 步骤 JSON 字符串。
    /// text/textarea → fill；select → select；checkbox → click（勾选/取消）。
    static func steps(fields: [Field]) -> String? {
        guard !fields.isEmpty else { return nil }
        var steps: [[String: Any]] = []
        for field in fields {
            switch field.kind {
            case .text:
                steps.append(["fill": [field.selector: field.value]])
            case .select:
                steps.append(["select": [field.selector: field.value]])
            case .checkbox:
                // checkbox 勾选/取消由值决定：非空 = 勾选。
                if !field.value.isEmpty {
                    steps.append(["click": field.selector])
                }
            }
        }
        guard !steps.isEmpty else { return nil }
        guard let data = try? JSONSerialization.data(withJSONObject: steps) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 字段类型校验（v0.9.21 ⑩）：只校验声明了类型的字段；命中即返回可读错误，
    /// 让模型自查重填（不做静默改写）。未知类型透传不校验。
    static func validationErrors(fields: [Field]) -> [String] {
        var errors: [String] = []
        for field in fields {
            guard let type = field.type?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !type.isEmpty else { continue }
            let value = field.value
            func fail(_ expectation: String) {
                errors.append("field '\(field.selector)' expects \(type) (\(expectation)), got '\(value)'")
            }
            switch type {
            case "email":
                let parts = value.split(separator: "@", omittingEmptySubsequences: false)
                if parts.count != 2 || parts[0].isEmpty || parts[1].isEmpty
                    || !parts[1].contains(".") || parts[1].hasPrefix(".") || parts[1].hasSuffix(".") {
                    fail("name@example.com")
                }
            case "tel":
                let allowed = CharacterSet(charactersIn: "0123456789+-(). ")
                let digits = value.filter(\.isNumber).count
                if value.isEmpty || digits < 5
                    || value.unicodeScalars.contains(where: { !allowed.contains($0) }) {
                    fail("digits with + - ( ) and spaces")
                }
            case "url":
                let parsed = URL(string: value)
                let scheme = parsed?.scheme?.lowercased() ?? ""
                if !["http", "https"].contains(scheme) || parsed?.host?.isEmpty != false {
                    fail("https://example.com/path")
                }
            case "date":
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.dateFormat = "yyyy-MM-dd"
                formatter.isLenient = false
                // DateFormatter 对分隔符很宽容（2026/01/01 也认）——先卡形状再解析。
                let shape = value.range(of: #"^\d{4}-\d{2}-\d{2}$"#,
                                        options: .regularExpression) != nil
                if !shape || formatter.date(from: value) == nil { fail("yyyy-MM-dd") }
            case "number":
                if Double(value) == nil { fail("a number") }
            case "boolean":
                if Bool(value) == nil { fail("true or false") }
            default:
                break
            }
        }
        return errors
    }

    /// 从 HTML 表单自动检测字段选择器（executeJS 用；此处纯映射）。
    /// Agent 在页面上 executeJS 获取表单结构后，把检测结果传入此函数
    /// 生成 saveDPPAdapter 兼容的 views.actions 声明。
    static func detectFields(_ formHTML: String) -> [String] {
        // 常见表单元素选择器优先级（保守多候选）。
        let selectors = [
            "input[type='text']", "input[type='email']", "input[type='tel']",
            "input[type='url']", "input[type='number']", "input[type='search']",
            "input:not([type])", "textarea", "select",
            "[contenteditable='true']",
        ]
        return selectors
    }
}
