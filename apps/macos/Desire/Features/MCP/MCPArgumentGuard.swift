import Foundation

/// MCP 工具参数守卫（v0.8.100）：在审批之前拒绝越界参数。
///
/// 例：`writeThing.path` 必须是 `/tmp/agent` 前缀；`runQuery.sql` 不得包含
/// `DROP`。多条规则按 AND；缺失参数视为不满足（宁可拒绝）。纯逻辑，进 harness。
nonisolated struct MCPArgumentGuard: Codable, Equatable, Identifiable {
    enum Mode: String, Codable, CaseIterable {
        case prefix
        case suffix
        case contains
        case notContains
        case regex
    }

    var id: UUID = UUID()
    var tool: String = ""
    var argument: String = ""
    var mode: Mode = .prefix
    var value: String = ""

    init(tool: String = "", argument: String = "",
         mode: Mode = .prefix, value: String = "") {
        self.tool = tool
        self.argument = argument
        self.mode = mode
        self.value = value
    }

    /// `id` 可省略（桥/手写 JSON 常常只给四个字段）。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        tool = try container.decodeIfPresent(String.self, forKey: .tool) ?? ""
        argument = try container.decodeIfPresent(String.self, forKey: .argument) ?? ""
        mode = try container.decodeIfPresent(Mode.self, forKey: .mode) ?? .prefix
        value = try container.decodeIfPresent(String.self, forKey: .value) ?? ""
    }
}

nonisolated enum MCPArgumentGuardCore {
    enum Verdict: Equatable {
        case allow
        case reject(String)
    }

    /// 非法正则（保存时也会拦，运行时兜底）。
    static func isValid(_ guardRule: MCPArgumentGuard) -> Bool {
        guard guardRule.mode == .regex else { return true }
        return (try? NSRegularExpression(pattern: guardRule.value)) != nil
    }

    static func verdict(guards: [MCPArgumentGuard], tool: String,
                        arguments: [String: Any]) -> Verdict {
        for rule in guards where rule.tool == tool {
            guard isValid(rule) else {
                return .reject("\(rule.argument) (invalid regex)")
            }
            guard let raw = arguments[rule.argument] else {
                return .reject("\(rule.argument) (missing)")
            }
            let value = String(describing: raw)
            let ok: Bool
            switch rule.mode {
            case .prefix: ok = value.hasPrefix(rule.value)
            case .suffix: ok = value.hasSuffix(rule.value)
            case .contains: ok = value.contains(rule.value)
            case .notContains: ok = !value.contains(rule.value)
            case .regex:
                ok = value.range(of: rule.value, options: .regularExpression) != nil
            }
            if !ok {
                return .reject("\(rule.argument) (\(rule.mode.rawValue) \(rule.value))")
            }
        }
        return .allow
    }
}
