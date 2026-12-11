import Foundation

/// pageAction 步骤的可读预览（v0.9.16 ③-1，Foundation-only）。
///
/// 只解析已有 DSL（fill/click/select/waitForText/waitFor/hover/pressKey/
/// upload/navigate），把原始 JSON 变成审批卡里的行；不执行、不改风险。
nonisolated enum PageActionPreviewCore {
    struct StepRow: Equatable, Sendable {
        var index: Int
        var action: String
        var target: String
        var value: String?
        var note: String?
    }

    static func preview(runJSON: String, arguments: [String: String] = [:]) -> [StepRow] {
        guard let data = runJSON.data(using: .utf8),
              let steps = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return []
        }
        return preview(steps: steps, arguments: arguments)
    }

    static func preview(steps: [Any],
                        arguments: [String: String] = [:]) -> [StepRow] {
        steps.enumerated().compactMap { index, raw in
            guard let dict = raw as? [String: Any], dict.count == 1,
                  let entry = dict.first else {
                return StepRow(index: index + 1, action: "unknown",
                               target: String(describing: raw).prefix(120).description,
                               value: nil, note: "Unknown step")
            }
            let action = entry.key
            let payload = entry.value
            switch action {
            case "fill", "select", "upload":
                guard let pair = payload as? [String: Any], pair.count == 1,
                      let pairEntry = pair.first else {
                    return StepRow(index: index + 1, action: action,
                                   target: String(describing: payload).prefix(120).description,
                                   value: nil, note: "Malformed step")
                }
                let selector = pairEntry.key
                let value = substitute(String(describing: pairEntry.value),
                                       arguments: arguments)
                return StepRow(index: index + 1, action: action,
                               target: selector,
                               value: redact(value, selector: selector),
                               note: action == "upload" ? "Uploads a file" : nil)
            case "click", "hover", "waitFor", "pressKey", "navigate":
                let target = substitute(String(describing: payload), arguments: arguments)
                return StepRow(index: index + 1, action: action, target: target,
                               value: nil,
                               note: action == "navigate" ? "Navigates the page" : nil)
            case "waitForText":
                return StepRow(index: index + 1, action: action,
                               target: String(describing: payload).prefix(120).description,
                               value: nil, note: "Waits for text")
            default:
                return StepRow(index: index + 1, action: action,
                               target: String(describing: payload).prefix(120).description,
                               value: nil, note: "Unknown step")
            }
        }
    }

    /// `{name}` 模板替换（选择器与值都替换）。
    static func substitute(_ text: String, arguments: [String: String]) -> String {
        var out = text
        for (key, value) in arguments {
            out = out.replacingOccurrences(of: "{\(key)}", with: value)
        }
        return out
    }

    /// 密码/支付/OTP 值在预览里脱敏；普通值只截前 80 字符。
    static func redact(_ value: String, selector: String) -> String {
        let lowered = selector.lowercased()
        let digits = value.filter(\.isNumber)
        // 卡号先按数字形态脱敏（保留 last4 便于用户核对），再按敏感字段兜底。
        if digits.count >= 13, digits.count == value.count {
            return "•••• " + String(digits.suffix(4))
        }
        let sensitive = ["password", "passwd", "card", "cvv", "cvc", "otp",
                         "security code", "安全码", "密码", "卡号"]
        if sensitive.contains(where: { lowered.contains($0) }) {
            return "••••"
        }
        if value.count <= 3, digits.count == value.count, digits.count >= 3 {
            return "•••"
        }
        return String(value.prefix(80))
    }
}
