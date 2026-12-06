import Foundation
import os

/// Shared OpenAI-compatible streaming client.
///
/// Both `CloudOpenAIProvider` (OpenAI / OpenRouter / LiteLLM / DeepSeek / …)
/// and `OllamaProvider` (local `http://localhost:11434/v1`) speak the same
/// Chat Completions SSE protocol. The only differences are request
/// construction (auth header, endpoint). This enum owns the response parsing
/// so neither provider duplicates the ~80-line SSE loop.
enum OpenAICompatSSE {
    /// Drives a streaming Chat Completions request built by the caller.
    ///
    /// - Assumes `request` already has method/body/headers set.
    /// - Yields `.text` deltas and `.toolCall` events as they arrive.
    static func stream(for request: URLRequest) -> AsyncThrowingStream<AgentStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await ProxyEnvironment.session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        continuation.finish(throwing: AgentServiceError.network(NSError(domain: "AI", code: -1)))
                        return
                    }
                    guard http.statusCode == 200 else {
                        var errBody = ""
                        for try await line in bytes.lines { errBody += line }
                        #if DEBUG
                        Log.ai.error("AI request failed — status: \(http.statusCode, privacy: .public), url: \(request.url?.absoluteString ?? "?", privacy: .public), body: \(errBody)")
                        #endif
                        continuation.finish(throwing: AgentServiceError.httpStatus(http.statusCode, errBody))
                        return
                    }

                    // A single assistant turn can carry MULTIPLE parallel
                    // tool calls ("open three tabs and check each"); their
                    // deltas arrive interleaved, keyed by `index`. The old
                    // accumulator only kept index 0, silently dropping every
                    // call after the first. Track one partial per index and
                    // flush them all in first-seen order.
                    var partials: [Int: (id: String, name: String, arguments: String)] = [:]
                    var order: [Int] = []
                    /// 只上报一次服务端自报的模型（每个 chunk 都带 `model`）。
                    var sawModel = false

                    func flushToolCalls() {
                        for idx in order {
                            let p = partials[idx] ?? (id: "", name: "", arguments: "")
                            // Some OpenAI-compatible servers (older Ollama)
                            // omit ids; the agent loop correlates tool
                            // results by id, so synthesize a unique one.
                            let id = p.id.isEmpty
                                ? "call_\(idx)_\(UUID().uuidString.prefix(8))"
                                : p.id
                            continuation.yield(.toolCall(AgentToolCall(
                                id: id,
                                type: "function",
                                function: AgentToolFunction(name: p.name, arguments: p.arguments)
                            )))
                        }
                        partials.removeAll()
                        order.removeAll()
                    }

                    for try await line in bytes.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let data = String(line.dropFirst(6))
                        if data == "[DONE]" { break }
                        guard let json = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any] else { continue }

                        // Usage rides at the CHUNK level — OpenAI's final
                        // usage chunk has an empty choices array, so this
                        // check must precede the choices guard.
                        if let usage = json["usage"] as? [String: Any] {
                            let prompt = usage["prompt_tokens"] as? Int ?? 0
                            let completion = usage["completion_tokens"] as? Int ?? 0
                            if prompt > 0 || completion > 0 {
                                continuation.yield(.usage(promptTokens: prompt, completionTokens: completion))
                                // 提示词缓存命中（v0.8.80）：OpenAI details / DeepSeek hit 字段。
                                let cached = PromptCacheAccounting.cachedTokens(openAIUsage: usage)
                                if cached > 0 {
                                    continuation.yield(.cacheUsage(cachedPromptTokens: cached))
                                }
                            }
                        }

                        // 服务端自报的模型：一次流里报一次就够（成本按它查单价）。
                        if !sawModel, let reported = json["model"] as? String, !reported.isEmpty {
                            sawModel = true
                            continuation.yield(.model(reported))
                        }

                        // 有些 OpenAI 兼容服务把错误**塞在流里**（`{"error":{…}}`），
                        // 而不是用非 200 状态码（实测 amd 网关在上下文/上游出错时这样）。
                        // 以前这种负载没有 choices，被 `continue` 静默丢弃 → 整轮
                        // 无内容、用户看不到任何反应。
                        if let error = json["error"] {
                            let message = (error as? [String: Any])?["message"] as? String
                                ?? (error as? String)
                                ?? "\(error)"
                            continuation.finish(throwing: AgentServiceError.httpStatus(http.statusCode, message))
                            return
                        }

                        guard let choices = json["choices"] as? [[String: Any]],
                              let choice = choices.first,
                              let delta = choice["delta"] as? [String: Any] else { continue }

                        if let text = delta["content"] as? String {
                            continuation.yield(.text(text))
                        }

                        // 思考过程：DeepSeek / Qwen(vLLM) → reasoning_content；
                        // OpenRouter 等网关 → reasoning / thinking。字段可能是 null。
                        if let reasoning = (delta["reasoning_content"] as? String)
                            ?? (delta["reasoning"] as? String)
                            ?? (delta["thinking"] as? String), !reasoning.isEmpty {
                            continuation.yield(.reasoning(reasoning))
                        }

                        if let toolCalls = delta["tool_calls"] as? [[String: Any]] {
                            for tc in toolCalls {
                                let idx = tc["index"] as? Int ?? 0
                                if partials[idx] == nil {
                                    partials[idx] = (id: "", name: "", arguments: "")
                                    order.append(idx)
                                }
                                var p = partials[idx]!
                                if let id = tc["id"] as? String, !id.isEmpty { p.id = id }
                                if let fn = tc["function"] as? [String: Any] {
                                    if let name = fn["name"] as? String, !name.isEmpty { p.name += name }
                                    if let args = fn["arguments"] as? String { p.arguments += args }
                                }
                                partials[idx] = p
                            }
                        }

                        if let finishReason = choice["finish_reason"] as? String,
                           finishReason == "tool_calls" {
                            flushToolCalls()
                        }
                    }

                    // Some servers end the stream without finish_reason.
                    flushToolCalls()

                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: AgentServiceError.network(error))
                }
            }
            // Stop must actually stop: without onTermination the internal
            // task kept downloading the SSE stream to the end after the
            // consumer was cancelled (wasting tokens on an abandoned turn).
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    /// Encodes an `AgentMessage` to the OpenAI chat message dict shape, including
    /// `tool_calls` and `tool_call_id`/`name` fields for tool-use turns.
    ///
    /// Pure encoding helper with no shared state — `nonisolated` so callers
    /// from any isolation domain can use it without hopping actors.
    nonisolated static func encodeMessage(_ msg: AgentMessage) -> [String: Any] {
        var m: [String: Any] = ["role": msg.role.rawValue]
        // Multimodal turns: user-attached images and screenshot tool results
        // are encoded as a content array so vision models can see them.
        if let images = msg.imageDataURIs, !images.isEmpty, msg.role == .user {
            var parts: [[String: Any]] = []
            if let text = msg.content, !text.isEmpty {
                parts.append(["type": "text", "text": text])
            }
            for uri in images {
                parts.append(["type": "image_url", "image_url": ["url": uri]])
            }
            m["content"] = parts
        } else if msg.role == .tool, let images = msg.imageDataURIs, !images.isEmpty {
            // MCP 富内容（v0.8.100）：文本 + 一张或多张图一起进 vision。
            var parts: [[String: Any]] = [[
                "type": "text",
                "text": msg.content ?? AgentVisionResult.label(tool: msg.toolName),
            ]]
            for uri in images {
                parts.append(["type": "image_url", "image_url": ["url": uri]])
            }
            m["content"] = parts
        } else if msg.role == .tool, let content = msg.content,
           ToolResultDispatch.isImage(content) {
            // 任何 dataURI 工具结果都进 vision（与 AnthropicProvider 同口径）——
            // 此前硬编码只认 screenshot/screenshotElement，pdfPageScreenshot、
            // whiteboard 自检截图、editImage lookImage 在 OpenAI 端点上模型
            // 看不到图（v0.8.55 批 1 放宽）。
            m["content"] = [
                ["type": "text", "text": AgentVisionResult.label(tool: msg.toolName)],
                ["type": "image_url", "image_url": ["url": content]],
            ]
        } else if let content = msg.content {
            m["content"] = content
        }
        if let tcs = msg.toolCalls {
            m["tool_calls"] = tcs.map { tc in
                [
                    "id": tc.id,
                    "type": tc.type,
                    "function": [
                        "name": tc.function.name,
                        "arguments": tc.function.arguments,
                    ],
                ]
            }
        }
        if let tid = msg.toolCallId {
            m["tool_call_id"] = tid
            // OpenCode Go (and several OpenAI-compatible proxies) require
            // the `name` field on tool messages — the function name that
            // produced this result. Without it they 400 with
            // "invalid_request_error / Upstream request failed" on the
            // second turn of a tool-use conversation.
            if let name = msg.toolName {
                m["name"] = name
            }
        }
        return m
    }

    /// Encodes a tool definition to the OpenAI `tools` array shape. Pure —
    /// see `encodeMessage` for the `nonisolated` rationale.
    nonisolated static func encodeTool(_ t: AgentToolDef) -> [String: Any] {
        [
            "type": t.type,
            "function": [
                "name": t.function.name,
                "description": t.function.description,
                "parameters": encodeJSONSchema(t.function.parameters),
            ],
        ]
    }

    // `AgentJSONSchema` is a Swift `Codable` struct, not an `[String: Any]`,
    // so JSONSerialization refuses to encode it ("Invalid type in JSON
    // write __SwiftValue"). Round-trip through `JSONEncoder` to get a real
    // dictionary we can hand to JSONSerialization.
    private nonisolated static func encodeJSONSchema(_ schema: AgentJSONSchema) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(schema),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return dict
    }
}

/// Cloud model provider speaking the OpenAI Chat Completions streaming
/// protocol. Works with OpenAI directly and any compatible proxy
/// (OpenRouter, LiteLLM, OpenCode Go, DeepSeek, Together, …).
///
/// History note: this type was previously `struct AgentService` with a single
/// `static func stream(...)`. It has been renamed to `CloudOpenAIProvider`
/// and conforms to `ModelProvider` so the agent loop can swap providers.
/// The `AgentService` typealias below keeps any external references compiling.
struct CloudOpenAIProvider: ModelProvider {
    func stream(
        messages: [AgentMessage],
        tools: [AgentToolDef],
        prefs: AgentPreferenceStore
    ) -> AsyncThrowingStream<AgentStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                guard let apiKey = prefs.loadAPIKey() else {
                    continuation.finish(throwing: AgentServiceError.noAPIKey)
                    return
                }

                let urlStr = prefs.endpoint.hasSuffix("/chat/completions")
                    ? prefs.endpoint : prefs.endpoint + "/chat/completions"
                guard let url = URL(string: urlStr) else {
                    continuation.finish(throwing: AgentServiceError.network(NSError(domain: "AI", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid endpoint URL"])))
                    return
                }

                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                req.setValue("chatcmpl-\(String(UUID().uuidString.prefix(8)))", forHTTPHeaderField: "X-Request-Id")

                // 当前服务档案的自定义请求头（自定义网关常见：租户 id、路由键…）。
                // Authorization / Content-Type 由上面掌管，这里不覆盖。
                for (name, value) in prefs.activeHeaders {
                    let header = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !header.isEmpty,
                          !header.lowercased().hasPrefix("authorization"),
                          !header.lowercased().hasPrefix("content-type") else { continue }
                    req.setValue(value, forHTTPHeaderField: header)
                }

                // OpenCode Go requires a session header for request routing.
                // A stable UUID per launch is sufficient — the server uses it
                // for sticky backend selection.
                if urlStr.contains("opencode") {
                    let sessionKey = "aiOpencodeSessionID"
                    let sessionID = AppPrefs.defaults.string(forKey: sessionKey)
                        ?? UUID().uuidString
                    AppPrefs.defaults.set(sessionID, forKey: sessionKey)
                    req.setValue(sessionID, forHTTPHeaderField: "x-opencode-session")
                }

                // 思考档位按该服务**实际支持的词**映射（有的网关最大档叫
                // xhigh/max，直接发 high 会 400）。未知时用标准拼写；学到
                // "不支持可调档"时得到 nil → 请求体里完全不出现该参数。
                let supported = ReasoningEffortPolicy.supportedValues(
                    endpoint: prefs.endpoint, model: prefs.model)
                let wireEffort = ReasoningEffortPolicy.wireValue(
                    for: prefs.reasoningEffort, supported: supported)
                req.httpBody = Self.buildBody(messages: messages, tools: tools, model: prefs.model, maxTokens: prefs.maxTokens, temperature: prefs.temperature, reasoningEffort: wireEffort)

                #if DEBUG
                Self.logRequest(url: url, model: prefs.model, messages: messages, tools: tools, body: req.httpBody)
                #endif

                let sse = OpenAICompatSSE.stream(for: req)
                do {
                    for try await event in sse {
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    static func buildBody(messages: [AgentMessage], tools: [AgentToolDef], model: String, maxTokens: Int, temperature: Double, reasoningEffort: String? = nil) -> Data? {
        var body: [String: Any] = [
            "model": model,
            "messages": messages.map(OpenAICompatSSE.encodeMessage),
            "stream": true,
            "max_tokens": maxTokens,
            "temperature": temperature,
        ]
        // 思考等级只在映射出线值时发送：OpenAI 兼容服务对不认识的参数
        // 处理不一（有的忽略、有的直接 400），默认态必须保持请求体与旧版一致。
        if let reasoningEffort, reasoningEffort != "off" {
            body["reasoning_effort"] = reasoningEffort
        }
        if !tools.isEmpty {
            body["tools"] = tools.map(OpenAICompatSSE.encodeTool)
        }
        return try? JSONSerialization.data(withJSONObject: body)
    }

    /// 每个请求一行 **info**（持久化，事后能从统一日志里查）——诊断"聊天行为不对"时，
    /// 第一件要确认的就是"请求到底打到了哪个端点、哪个模型"。
    /// 踩过（2026-09-23）：测试用的假端点占着用户网关的端口，任何输入都得到同一句回复；
    /// 而请求行当时只在 `#if DEBUG` 里且是 debug 级（统一日志默认不持久化 debug）、
    /// 事后查不到，只能靠翻会话文件与进程列表反推。正文 dump 仍留在 DEBUG 里。
    static func logRequest(url: URL, model: String, messages: [AgentMessage], tools: [AgentToolDef], body: Data?) {
        Log.ai.info("AI request — endpoint: \(url.absoluteString, privacy: .public), model: \(model, privacy: .public), messages: \(messages.count), tools: \(tools.count)")
        #if DEBUG
        if let data = body,
           let obj = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
           let s = String(data: pretty, encoding: .utf8) {
            Log.ai.debug("AI request body: \(s)")
        }
        #endif
    }
}
