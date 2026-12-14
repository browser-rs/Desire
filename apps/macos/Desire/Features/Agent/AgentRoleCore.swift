import Foundation

/// 子代理 / crew 角色化的纯逻辑（v0.9.24 ②-1，Foundation-only，进 harness）：
/// 人设按名/id 解析、模型名校验、角色指令块与结果标签。名册存储与请求构造在
/// AgentRosterStore / AgentSessionStore / AgentCrewStore。
nonisolated enum AgentRoleCore {
    /// 与 `AgentRosterStore.AgentPersona` 对齐的纯值（避免纯逻辑依赖 Store）。
    struct Persona: Equatable, Sendable {
        let id: UUID?
        let name: String
        let tone: String

        init(id: UUID? = nil, name: String, tone: String = "") {
            self.id = id
            self.name = name
            self.tone = tone
        }
    }

    enum RoleError: Error, Equatable {
        case unknownPersona(String, available: [String])
        case invalidModel

        /// 工具回执统一的 `Error: ` 文本（英文，和子代理其它错误一致）。
        var message: String {
            switch self {
            case .unknownPersona(let raw, let available):
                if available.isEmpty {
                    return "Unknown persona '\(raw)'. No personas are defined yet — create one in Settings → Agent → Personas."
                }
                return "Unknown persona '\(raw)'. Available: \(available.joined(separator: ", "))"
            case .invalidModel:
                return "Invalid model name: must be 1–120 characters without control characters."
            }
        }
    }

    /// nil/空 = 无角色；UUID 字符串按 id；否则按名字大小写不敏感。
    static func resolvePersona(_ spec: String?, roster: [Persona])
        -> Result<Persona?, RoleError> {
        guard let trimmed = spec?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return .success(nil) }
        if let id = UUID(uuidString: trimmed),
           let match = roster.first(where: { $0.id == id }) {
            return .success(match)
        }
        if let match = roster.first(where: {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .compare(trimmed, options: [.caseInsensitive]) == .orderedSame
        }) {
            return .success(match)
        }
        let available = roster.map(\.name).filter { !$0.isEmpty }.sorted()
        return .failure(.unknownPersona(trimmed, available: available))
    }

    /// 空/空白 = 跟随当前档案（nil）；拒绝超长与换行/控制字符。
    static func validateModel(_ raw: String?) -> Result<String?, RoleError> {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return .success(nil) }
        guard trimmed.count <= 120 else { return .failure(.invalidModel) }
        for scalar in trimmed.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                return .failure(.invalidModel)
            }
        }
        return .success(trimmed)
    }

    /// 与主会话 `<persona>` 同格式的角色块（空名/空语气时省略对应句）。
    static func personaBlock(name: String, tone: String) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = tone.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts: [String] = []
        if !n.isEmpty { parts.append("Your name is \(n).") }
        if !t.isEmpty { parts.append("Tone and style: \(t)") }
        guard !parts.isEmpty else { return "" }
        return "<persona>\n" + parts.joined(separator: " ") + "\n</persona>"
    }

    /// 子代理报告头：有角色/模型时 `[Subagent N · 角色 · 模型]`，否则保留旧格式。
    static func resultHeader(index: Int, persona: Persona?, model: String?,
                             label: String) -> String {
        var parts = ["Subagent \(index)"]
        if let name = persona?.name.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty { parts.append(name) }
        if let model, !model.isEmpty { parts.append(model) }
        if parts.count > 1 {
            return "[" + parts.joined(separator: " · ") + "]"
        }
        return "[Subagent \(index): \(label)]"
    }
}
