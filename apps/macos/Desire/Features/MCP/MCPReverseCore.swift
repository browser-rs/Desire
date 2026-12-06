import Foundation

/// MCP 反向请求（sampling / elicitation）的纯逻辑（v0.8.100）：提示词拼装、
/// 平铺 schema 解析。Foundation-only，进 tests/run.sh。
nonisolated enum MCPReverseCore {
    struct SamplingRequest: Equatable {
        var system: String
        var user: String
        var maxTokens: Int
    }

    static func samplingRequest(from params: [String: Any],
                                defaultMaxTokens: Int = 512,
                                cap: Int = 4096) -> SamplingRequest {
        var system = (params["systemPrompt"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if system.isEmpty {
            system = "Answer the request concisely. You are serving an MCP client's sampling call."
        }
        var lines: [String] = []
        if let messages = params["messages"] as? [[String: Any]] {
            for message in messages {
                let role = (message["role"] as? String ?? "user").uppercased()
                let text = text(from: message["content"])
                if !text.isEmpty {
                    lines.append("\(role): \(text)")
                }
            }
        }
        let requested = params["maxTokens"] as? Int ?? defaultMaxTokens
        return SamplingRequest(system: system,
                               user: lines.joined(separator: "\n\n"),
                               maxTokens: max(1, min(requested, cap)))
    }

    static func text(from content: Any?) -> String {
        if let text = content as? String { return text }
        if let item = content as? [String: Any] {
            if let text = item["text"] as? String { return text }
            if item["type"] as? String == "image" { return "[image omitted]" }
            return ""
        }
        if let items = content as? [[String: Any]] {
            return items.map { text(from: $0) }.filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        return ""
    }

    struct ElicitationField: Equatable {
        var name: String
        var title: String
        /// string | number | integer | boolean
        var type: String
        var options: [String]
        var required: Bool
    }

    /// 平铺对象 schema → 字段表；嵌套对象/数组返回 nil（v1 不支持）。
    static func elicitationFields(schema: [String: Any]) -> [ElicitationField]? {
        guard (schema["type"] as? String ?? "object") == "object",
              let properties = schema["properties"] as? [String: Any] else { return nil }
        let required = Set(schema["required"] as? [String] ?? [])
        var fields: [ElicitationField] = []
        for name in properties.keys.sorted() {
            guard let spec = properties[name] as? [String: Any] else { return nil }
            let type = spec["type"] as? String ?? "string"
            guard ["string", "number", "integer", "boolean"].contains(type) else { return nil }
            fields.append(ElicitationField(
                name: name,
                title: (spec["title"] as? String) ?? name,
                type: type,
                options: (spec["enum"] as? [String]) ?? [],
                required: required.contains(name)))
        }
        return fields.isEmpty ? nil : fields
    }
}
