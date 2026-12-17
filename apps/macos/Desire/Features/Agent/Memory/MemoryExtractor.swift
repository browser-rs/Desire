import Foundation
import os

/// Turns raw conversation turns into layered memory: L1 durable facts and
/// L2 conversation summaries. Runs in the background after agent turns —
/// never blocks the interactive loop. Extraction uses the SAME provider
/// chain as the agent (respecting Auto routing), with no tools offered.
@MainActor
enum MemoryExtractor {
    private static let log = Log.ai

    // MARK: - L1: fact extraction

    /// Extracts durable USER facts (preferences, habits, corrections) from
    /// the conversation tail and merges them into the memory store.
    /// `onUsage(prompt, completion, model)`：旁路调用的 token 上报 + 实际所用模型
    /// （响应自报的 `model` 优先，服务端没给才退回请求时所选）。成本路由后旁路
    /// 跑的模型可能 ≠ 主模型，逐笔记账要带上它。
    static func extractFacts(
        preference: AgentPreferenceStore,
        memory: AgentMemoryStore,
        messages: [AgentMessage],
        source: String? = nil,
        profileID: UUID? = nil,
        conversationID: UUID? = nil,
        pageHost: String? = nil,
        onUsage: ((Int, Int, String?) -> Void)? = nil
    ) async {
        guard preference.memoryLearning else { return }
        let transcript = transcript(of: messages, maxChars: 6000)
        guard !transcript.isEmpty else { return }

        let existing = memory.archive.facts.map(\.content).joined(separator: "\n- ")
        let system = """
        You are the memory subsystem of a browser agent. Extract DURABLE facts \
        about the USER (never page content, never one-off task state) from the \
        conversation. Reply with STRICT JSON only, no prose:
        {"facts":[{"content":"...","category":"preference|habit|fact|correction",\
        "scope":"global|site"}],"profile":{"name":"","language":"","style":"","custom":""}}
        Rules: at most 5 facts; only lasting user traits (sites they frequent, \
        preferred reply style, language, how they want tasks done); skip \
        anything already in the existing list; use empty arrays/strings when \
        nothing new. Use "site" only for facts about this specific website \
        (account/layout/per-site setting); preferences and habits are "global".
        """
        let hostLine = (pageHost ?? "").isEmpty ? "(none)" : (pageHost ?? "")
        let user = """
        Existing facts:
        - \(existing.isEmpty ? "(none)" : existing)

        Current page host:
        \(hostLine)

        Conversation:
        \(transcript)
        """

        let text = await collectText(preference: preference, system: system, user: user, onUsage: onUsage)
        guard let data = jsonPayload(from: text),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            log.debug("memory extraction: no parseable JSON returned")
            return
        }

        if let facts = obj["facts"] as? [[String: Any]] {
            for fact in facts.prefix(5) {
                guard let content = fact["content"] as? String, !content.isEmpty else { continue }
                // v0.9.14 ④-2：模型显式说 site 才落 host；其余保持全局。
                let requested = (fact["scope"] as? String)?.lowercased()
                let scope = requested == "site"
                    ? (MemoryScopeCore.writeScope(explicit: nil, pageHost: pageHost) ?? "global")
                    : "global"
                memory.addFact(
                    content: String(content.prefix(200)),
                    category: fact["category"] as? String ?? "fact",
                    scope: scope,
                    source: source,
                    profileID: profileID,
                    origin: "conversation",
                    sourceConversationID: conversationID
                )
                // 自动路径不能打断回合——相关但非近似重复的候选进复核队列
                // （记忆面板横幅→向导；口径=近似判定、不声称语义冲突）。
                memory.noteAutoConflictIfNeeded(
                    insertedFactContent: String(content.prefix(200)),
                    category: fact["category"] as? String ?? "fact",
                    scope: scope)
            }
        }
        if let profile = obj["profile"] as? [String: Any] {
            memory.updateProfile { p in
                if let v = profile["name"] as? String, !v.isEmpty { p.name = String(v.prefix(60)) }
                if let v = profile["language"] as? String, !v.isEmpty { p.language = String(v.prefix(40)) }
                if let v = profile["style"] as? String, !v.isEmpty { p.style = String(v.prefix(60)) }
                if let v = profile["custom"] as? String, !v.isEmpty { p.customInstructions = String(v.prefix(500)) }
            }
        }
    }

    // MARK: - L2: conversation summary

    /// Digests a conversation into a short summary stored under its id, so
    /// future sessions can recall it without the raw transcript.
    static func summarize(
        preference: AgentPreferenceStore,
        memory: AgentMemoryStore,
        conversationId: UUID,
        messages: [AgentMessage],
        profileID: UUID? = nil,
        onUsage: ((Int, Int, String?) -> Void)? = nil
    ) async {
        guard preference.memoryLearning else { return }
        let transcript = transcript(of: messages, maxChars: 8000)
        guard !transcript.isEmpty else { return }

        let system = """
        Summarize this browser-agent conversation for long-term recall in at \
        most 80 words: what the user wanted, the key outcome, and any durable \
        preferences observed. Plain text only, no preamble.
        """
        let text = await collectText(
            preference: preference,
            system: system,
            user: transcript,
            onUsage: onUsage
        )
        memory.upsertSummary(conversationId: conversationId,
                             summary: String(text.prefix(600)),
                             profileID: profileID)
    }

    /// Generates a short conversation title in the user's language.
    static func generateTitle(
        preference: AgentPreferenceStore, messages: [AgentMessage],
        onUsage: ((Int, Int, String?) -> Void)? = nil
    ) async -> String? {
        let transcript = transcript(of: messages, maxChars: 2000)
        guard !transcript.isEmpty else { return nil }
        let text = await collectText(
            preference: preference,
            system: "Generate a conversation title of at most 6 words in the user's language. Plain text only, no quotes, no period.",
            user: transcript,
            onUsage: onUsage
        )
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        guard !cleaned.isEmpty, cleaned.count <= 80 else { return nil }
        return cleaned
    }

    // MARK: - Plumbing

    private static func transcript(of messages: [AgentMessage], maxChars: Int) -> String {
        var lines: [String] = []
        for message in messages where message.role == .user || message.role == .assistant {
            guard var content = message.content, !content.isEmpty else { continue }
            if !(message.imageDataURIs ?? []).isEmpty {
                content = "[image attached] " + content
            }
            let role = message.role == .user ? "USER" : "ASSISTANT"
            lines.append("\(role): \(content)")
        }
        var text = lines.joined(separator: "\n")
        if text.count > maxChars {
            text = "…[earlier omitted]\n" + text.suffix(maxChars)
        }
        return text
    }

    /// 一次旁路纯文本补全（internal：GuardReviewer 的动作复查复用同一条管道）。
    static func collectText(
        preference: AgentPreferenceStore, system: String, user: String,
        onUsage: ((Int, Int, String?) -> Void)? = nil
    ) async -> String {
        var output = ""
        let messages = [
            AgentMessage(role: .system, content: system),
            AgentMessage(role: .user, content: user),
        ]
        let provider = preference.provider
        // 用量在流**结束后**统一上报：OpenAI 兼容线上 `.usage` 先于 `.model` 到，
        // 边收边报会拿不到响应自报的模型。
        var usagePrompt = 0
        var usageCompletion = 0
        var reportedModel: String?
        do {
            // 同一套停摆看门狗（2026-11-15）：旁路调用挂死会让回合收尾的
            // 标题/记忆整理永远等不到，面板虽已还"忙"但任务在后台悬着。
            let guarded = AgentStreamWatchdog.wrap(
                provider.stream(messages: messages, tools: [], prefs: preference))
            for try await event in guarded {
                switch event {
                case .text(let delta): output += delta
                case .usage(let prompt, let completion):
                    usagePrompt = prompt
                    usageCompletion = completion
                case .model(let name): reportedModel = name
                default: break
                }
            }
            if usagePrompt > 0 || usageCompletion > 0 {
                onUsage?(usagePrompt, usageCompletion,
                         reportedModel ?? (preference.model.isEmpty ? nil : preference.model))
            }
        } catch {
            log.debug("memory call failed: \(error.localizedDescription, privacy: .public)")
            return ""
        }
        return output
    }

    /// Pulls the first {...} JSON object out of a possibly chatty reply.
    private static func jsonPayload(from text: String) -> Data? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start < end else { return nil }
        return Data(String(text[start...end]).utf8)
    }
}
