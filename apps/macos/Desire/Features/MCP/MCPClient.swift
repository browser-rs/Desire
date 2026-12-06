import Foundation

/// One tool exposed by an MCP server, converted into Desire's tool schema.
struct MCPTool {
    let name: String
    let description: String
    let inputSchemaJSON: String
    /// tools/list 的 annotations（v0.8.99）：只读/破坏性提示。
    var readOnlyHint: Bool? = nil
    var destructiveHint: Bool? = nil
}

/// Minimal JSON-RPC error surfaced to callers with its server-side message.
enum MCPError: LocalizedError {
    case badResponse
    case http(Int, String)
    case rpc(String)

    var errorDescription: String? {
        switch self {
        case .badResponse: return "Malformed MCP response"
        case .http(let code, let body): return "HTTP \(code): \(body.prefix(200))"
        case .rpc(let message): return message
        }
    }
}

/// JSON-RPC client for one MCP server over the Streamable HTTP transport
/// (POST JSON-RPC to the endpoint; responses arrive as application/json or
/// as an SSE stream of `data:` lines). Tracks the `Mcp-Session-Id` header.
struct MCPConnection {
    let endpoint: URL
    let authToken: String?
    private(set) var sessionID: String?
    private var nextRequestID = 1

    /// Explicit init: the synthesized memberwise one is private on older
    /// Swift compilers (any `private` stored property taints it), which
    /// broke the CI build while local Xcode compiled fine.
    init(endpoint: URL, authToken: String?) {
        self.endpoint = endpoint
        self.authToken = authToken
    }

    /// Handshake: initialize → notifications/initialized → tools/list.
    mutating func connect() async throws -> [MCPTool] {
        _ = try await post(
            method: "initialize",
            params: [
                "protocolVersion": "2025-06-18",
                "capabilities": [String: Any](),
                "clientInfo": ["name": "Desire", "version": "0.1"],
            ],
            notification: false
        )
        _ = try? await post(method: "notifications/initialized", params: nil, notification: true)
        return try await listTools()
    }

    /// 重新拉取工具表（服务器发 `notifications/tools/list_changed` 时用）。
    mutating func listTools() async throws -> [MCPTool] {
        let listResponse = try await post(method: "tools/list",
                                          params: [String: Any](), notification: false)
        guard let result = listResponse.resultObject else { throw MCPError.badResponse }
        let toolsJSON = result["tools"] as? [[String: Any]] ?? []
        return toolsJSON.compactMap(Self.tool(fromJSON:))
    }

    mutating func callTool(named name: String, arguments: [String: Any]) async throws -> String {
        let response = try await post(
            method: "tools/call",
            params: ["name": name, "arguments": arguments],
            notification: false
        )
        guard let result = response.resultObject else { throw MCPError.badResponse }
        let parsed = MCPContentCore.parse(content: result["content"],
                                          structured: result["structuredContent"])
        if (result["isError"] as? Bool) == true {
            throw MCPError.rpc(parsed.text.isEmpty ? "Tool reported an error" : parsed.text)
        }
        return MCPContentCore.encode(parsed)
    }

    // MARK: - Transport

    /// 回复服务器发起的请求（HTTP：JSON-RPC response 走一次 POST，无 method）。
    mutating func respond(id: Any, result: [String: Any]) async throws {
        try await postObject(["jsonrpc": "2.0", "id": id, "result": result])
    }

    mutating func respondError(id: Any, code: Int, message: String) async throws {
        try await postObject(["jsonrpc": "2.0", "id": id,
                              "error": ["code": code, "message": message]])
    }

    private mutating func postObject(_ body: [String: Any]) async throws {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let sessionID {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        if let authToken, !authToken.isEmpty {
            request.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MCPError.badResponse }
        if let session = http.value(forHTTPHeaderField: "Mcp-Session-Id"), sessionID == nil {
            sessionID = session
        }
        guard (200...299).contains(http.statusCode) else {
            throw MCPError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
    }

    struct Response {
        let resultObject: [String: Any]?
    }

    mutating func post(method: String, params: [String: Any]?, notification: Bool) async throws -> Response {
        nextRequestID += 1
        let id = nextRequestID
        var body: [String: Any] = ["jsonrpc": "2.0", "method": method]
        if let params { body["params"] = params }
        if !notification { body["id"] = id }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let sessionID {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        if let authToken, !authToken.isEmpty {
            request.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MCPError.badResponse }
        if let session = http.value(forHTTPHeaderField: "Mcp-Session-Id"), sessionID == nil {
            sessionID = session
        }
        guard (200...299).contains(http.statusCode) else {
            throw MCPError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        if notification { return Response(resultObject: nil) }

        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        var payload: [String: Any]?
        if contentType.contains("text/event-stream") {
            // SSE: responses arrive as `data: {json}` lines; pick the one
            // carrying our request id.
            let text = String(data: data, encoding: .utf8) ?? ""
            for line in text.split(whereSeparator: \.isNewline).reversed() {
                guard line.hasPrefix("data:") else { continue }
                let chunk = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if let obj = try? JSONSerialization.jsonObject(with: Data(chunk.utf8)) as? [String: Any],
                   obj["id"] as? Int == id {
                    payload = obj
                    break
                }
            }
        } else {
            payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }
        guard let payloadObject = payload else { throw MCPError.badResponse }
        if let error = payloadObject["error"] as? [String: Any] {
            throw MCPError.rpc((error["message"] as? String) ?? "MCP error")
        }
        return Response(resultObject: payloadObject["result"] as? [String: Any])
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        ProxyEnvironment.apply(to: config)
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    // MARK: - prompts / resources（2026-10-02 完整 MCP 补强）

    /// `prompts/list`——外部服务器提供的提示模板。
    mutating func listPrompts() async throws -> [[String: Any]] {
        let response = try await post(method: "prompts/list", params: [String: Any](), notification: false)
        return response.resultObject?["prompts"] as? [[String: Any]] ?? []
    }

    /// `prompts/get`——按名取模板（服务器渲染后的 messages）。
    mutating func getPrompt(named name: String, arguments: [String: String]) async throws -> [String: Any] {
        let response = try await post(
            method: "prompts/get",
            params: ["name": name, "arguments": arguments],
            notification: false
        )
        guard let result = response.resultObject else { throw MCPError.badResponse }
        return result
    }

    /// `resources/list`——服务器暴露的资源清单。
    mutating func listResources() async throws -> [[String: Any]] {
        let response = try await post(method: "resources/list", params: [String: Any](), notification: false)
        return response.resultObject?["resources"] as? [[String: Any]] ?? []
    }

    /// `resources/read`——读资源内容（text 优先，binary 走 base64 标注）。
    mutating func readResource(uri: String) async throws -> String {
        let response = try await post(
            method: "resources/read",
            params: ["uri": uri],
            notification: false
        )
        guard let result = response.resultObject else { throw MCPError.badResponse }
        let contents = result["contents"] as? [[String: Any]] ?? []
        let texts = contents.compactMap { item -> String? in
            if let text = item["text"] as? String { return text }
            if let blob = item["blob"] as? String {
                return "(binary resource, \((blob as NSString).length) base64 chars) \(item["uri"] as? String ?? "")"
            }
            return nil
        }
        return texts.joined(separator: "\n").isEmpty
            ? "(empty resource)"
            : texts.joined(separator: "\n")
    }

    // MARK: - Parsing

    static func tool(fromJSON json: [String: Any]) -> MCPTool? {
        guard let name = json["name"] as? String, !name.isEmpty else { return nil }
        let description = (json["description"] as? String) ?? ""
        var inputSchemaJSON = "{}"
        if let schema = json["inputSchema"],
           let data = try? JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys]) {
            inputSchemaJSON = String(data: data, encoding: .utf8) ?? "{}"
        }
        let annotations = json["annotations"] as? [String: Any]
        return MCPTool(
            name: name,
            description: description,
            inputSchemaJSON: inputSchemaJSON,
            readOnlyHint: annotations?["readOnlyHint"] as? Bool,
            destructiveHint: annotations?["destructiveHint"] as? Bool)
    }

    static func text(fromContent content: Any?) -> String {
        MCPContentCore.parse(content: content).text
    }
}
