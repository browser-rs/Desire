import Foundation

/// 会话导出（Markdown）的**纯逻辑半边**：面板右键"Export as Markdown"与
/// slash `/export` 共用同一份渲染，保证两条路导出的文件一字不差。
/// Foundation-only：进 tests/run.sh。
nonisolated enum AgentConversationExport {
    /// v0.9.2 件 4：压缩归档的回合也要进导出（按 id 去重，归档在前）。
    /// 没有归档时输出与旧实现逐字节一致。
    static func markdown(_ messages: [AgentMessage], archived: [AgentMessage] = []) -> String {
        let liveIDs = Set(messages.map(\.id))
        let extra = archived.filter { !liveIDs.contains($0.id) }
        guard !extra.isEmpty else { return render(messages) }
        let header = "> Includes \(extra.count) archived turn(s) kept by compaction.\n\n"
        return header + render(extra + messages)
    }

    private static func render(_ messages: [AgentMessage]) -> String {
        messages.map { message -> String in
            switch message.role {
            case .user:
                var body = "## 🧑 User\n\n"
                if let quote = message.quoted {
                    let who = quote.role == "assistant" ? "Agent" : "User"
                    let excerpt = quote.excerpt.replacingOccurrences(of: "\n", with: "\n> ")
                    body += "> \(who): \(excerpt)\n\n"
                }
                body += message.content ?? ""
                return body
            case .assistant:
                let calls = (message.toolCalls ?? []).map { "`\($0.function.name)`" }.joined(separator: ", ")
                var body = "## 🤖 Agent\n\n"
                if !calls.isEmpty { body += "_tools: \(calls)_\n\n" }
                if let content = message.content, !content.isEmpty { body += content }
                return body
            case .tool:
                return "> tool result: \((message.content ?? "").prefix(600))"
            case .system:
                return ""
            }
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n\n---\n\n")
    }
}
