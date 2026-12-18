import Combine
import Foundation
import os

/// Registry + bridge for MCP servers: config persistence, connections,
/// and the mapping MCP tools <-> Desire's `AgentToolDef` tool schema.
///
/// Bridged tool names are `mcp_<server>_<tool>` (sanitized, lowercased) so
/// they can ride the same OpenAI-style tool-calling path as built-ins and
/// inherit the same approval gating (unknown tools classify as sideEffect).
@MainActor
class MCPStore: ObservableObject {
    static let shared = MCPStore()

    @Published private(set) var servers: [MCPServer] = []
    /// Tool definitions offered to the agent (enabled + connected servers).
    @Published private(set) var toolDefs: [AgentToolDef] = []
    /// Human-readable per-server status for the settings UI.
    @Published private(set) var statuses: [UUID: String] = [:]
    /// 哪些服务器在钥匙串里有令牌（UI 只读这个，不在 body 里读 Keychain）。
    @Published private(set) var tokenServerIDs: Set<UUID> = []
    /// 哪些服务器持有 OAuth 令牌（v0.8.99；UI 显示 Signed in / Sign Out）。
    @Published private(set) var oauthServerIDs: Set<UUID> = []
    /// 最近一次连接因缺少授权失败（401 且无 refresh 可用）。
    @Published private(set) var oauthRequiredServerIDs: Set<UUID> = []
    /// 服务器最近的 `notifications/message` 文本（UI/桥可读，截 200 字）。
    @Published private(set) var serverNotices: [UUID: String] = [:]
    /// 每服务器日志环（v0.9.2 件 6）：notifications + stdio stderr，最近 100 行。
    @Published private(set) var serverLogs: [UUID: [String]] = [:]

    func appendServerLog(_ text: String, for id: UUID) {
        var lines = serverLogs[id] ?? []
        let stamp = Self.logTimeFormatter.string(from: Date())
        lines.append("[\(stamp)] \(text)")
        if lines.count > 100 { lines.removeFirst(lines.count - 100) }
        serverLogs[id] = lines
    }

    private static let logTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private var connections: [UUID: MCPConnection] = [:]
    /// 各服务器声明的 prompts / resources（握手后拉取；`mcpPrompts`/
    /// `mcpResources`/`mcpReadResource` 工具消费）。
    private(set) var serverPrompts: [UUID: [[String: Any]]] = [:]
    private(set) var serverResources: [UUID: [[String: Any]]] = [:]
    /// stdio 传输的连接（子进程生命周期归 store 管）。
    private var stdioConnections: [UUID: MCPStdioConnection] = [:]
    /// HTTP 传输的 GET SSE 通道（通知/反向请求；v0.8.100）。
    private var eventStreams: [UUID: MCPEventStream] = [:]
    /// defName -> (server id, raw tool name on that server).
    private var toolRoutes: [String: (serverID: UUID, toolName: String)] = [:]
    private var cachedTools: [UUID: [MCPTool]] = [:]
    private let storageKey = "mcp-servers"

    private init() {
        servers = DiskStore.load([MCPServer].self, key: storageKey) ?? []
        var migrated = false
        for index in servers.indices {
            // 旧配置里的明文 token：搬进钥匙串，并从模型/落盘配置里清掉。
            if let legacy = servers[index].authToken, !legacy.isEmpty {
                MCPTokenStore.save(legacy, for: servers[index].id)
                servers[index].authToken = nil
                migrated = true
            }
            if MCPTokenStore.exists(for: servers[index].id) {
                tokenServerIDs.insert(servers[index].id)
            }
            if MCPOAuthStore.exists(servers[index].id) {
                oauthServerIDs.insert(servers[index].id)
            }
        }
        if migrated {
            save()
        }
        for server in servers where server.isEnabled {
            Task { await connect(server) }
        }
    }

    // MARK: - Configuration

    /// stdio 服务器：command 为空格分隔 argv（带引号的段作整体）。
    /// 返回新建服务器（重名/非法输入 → nil；v0.9.2 件 6 不再接受重名）。
    @discardableResult
    func addStdioServer(name: String, command: String,
                        envPairs: [String: String] = [:]) -> MCPServer? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let argv = Self.parseArgv(command)
        guard !trimmedName.isEmpty, let executable = argv.first, !executable.isEmpty else { return nil }
        guard !servers.contains(where: { $0.name.lowercased() == trimmedName.lowercased() }) else {
            return nil
        }
        let server = MCPServer(id: UUID(), name: trimmedName, url: "",
                               isEnabled: true, transport: "stdio",
                               command: argv,
                               env: envPairs.isEmpty ? nil : envPairs,
                               inheritEnvironment: false)
        servers.append(server)
        save()
        Task { await connect(server) }
        return server
    }

    /// 切换 stdio 服务器是否继承应用环境（v0.8.97）：改完重连生效。
    func setInheritEnvironment(_ value: Bool, for id: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[index].inheritEnvironment = value
        save()
        let server = servers[index]
        Task { await connect(server) }
    }

    /// 空格分隔 argv 解析：双/单引号段作整体（python3 "/tmp/a b/s.py" → 两段）。
    static func parseArgv(_ raw: String) -> [String] {
        var argv: [String] = []
        var current = ""
        var quote: Character? = nil
        var hasToken = false
        for ch in raw {
            if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
            } else if ch == "'" || ch == "\"" {
                quote = ch
                hasToken = true
            } else if ch == " " || ch == "\t" {
                if hasToken || !current.isEmpty {
                    argv.append(current)
                    current = ""
                    hasToken = false
                }
            } else {
                current.append(ch)
            }
        }
        if hasToken || !current.isEmpty { argv.append(current) }
        return argv
    }

    /// 远程 HTTP 服务器（重名 → nil）。
    @discardableResult
    func addServer(name: String, url: String) -> MCPServer? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, let _ = URL(string: trimmedURL), trimmedURL.hasPrefix("http") else { return nil }
        guard !servers.contains(where: { $0.name.lowercased() == trimmedName.lowercased() }) else {
            return nil
        }
        let server = MCPServer(id: UUID(), name: trimmedName, url: trimmedURL)
        servers.append(server)
        save()
        if server.isEnabled {
            Task { await connect(server) }
        }
        return server
    }

    /// 编辑现有服务器（v0.9.2 件 6）：名称不可撞其他服务器；stdio 改
    /// command/env，HTTP 改 url。返回错误文本（nil = 成功）。
    func updateServer(id: UUID, name: String, url: String, command: String,
                      envPairs: [String: String]) -> String? {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return "no such server" }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return "name is required" }
        if servers.contains(where: {
            $0.id != id && $0.name.lowercased() == trimmedName.lowercased()
        }) {
            return "duplicate name: \(trimmedName)"
        }
        servers[index].name = trimmedName
        if servers[index].isStdio {
            let argv = Self.parseArgv(command)
            guard let executable = argv.first, !executable.isEmpty else {
                return "command is required"
            }
            servers[index].command = argv
            servers[index].env = envPairs.isEmpty ? nil : envPairs
        } else {
            let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard URL(string: trimmedURL) != nil, trimmedURL.hasPrefix("http") else {
                return "url must start with http"
            }
            servers[index].url = trimmedURL
        }
        save()
        reconnect(id)
        return nil
    }

    func removeServer(_ id: UUID) {
        MCPTokenStore.delete(for: id)
        tokenServerIDs.remove(id)
        MCPOAuthStore.delete(id)
        oauthServerIDs.remove(id)
        oauthRequiredServerIDs.remove(id)
        servers.removeAll { $0.id == id }
        connections[id] = nil
        eventStreams[id]?.stop()
        eventStreams[id] = nil
        stdioConnections[id]?.terminate()
        stdioConnections[id] = nil
        serverNotices[id] = nil
        serverPrompts[id] = nil
        serverResources[id] = nil
        cachedTools[id] = nil
        MCPToolInventoryStore.shared.remove(serverID: id)
        rebuildTools()
        save()
    }

    func setEnabled(_ enabled: Bool, for id: UUID) {
        guard let i = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[i].isEnabled = enabled
        save()
        if enabled {
            Task { await connect(servers[i]) }
        } else {
            connections[id] = nil
            eventStreams[id]?.stop()
            eventStreams[id] = nil
            stdioConnections[id]?.terminate()
            stdioConnections[id] = nil
            statuses[id] = "disabled"
            rebuildTools()
        }
    }

    /// Raw tool names exposed by a connected server (settings disclosure).
    func toolNames(for id: UUID) -> [String] {
        (cachedTools[id] ?? []).map(\.name)
    }

    /// Last cached tool table of a server (for inventory/bridge summary).
    func allTools(for id: UUID) -> [MCPTool] {
        cachedTools[id] ?? []
    }

    func updateAuthToken(_ token: String, for id: UUID) {
        guard let idx = servers.firstIndex(where: { $0.id == id }) else { return }
        MCPTokenStore.save(token, for: id)
        servers[idx].authToken = nil
        if MCPTokenStore.exists(for: id) {
            tokenServerIDs.insert(id)
        } else {
            tokenServerIDs.remove(id)
        }
        save()
        if servers[idx].isEnabled { Task { await connect(servers[idx]) } }
    }

    func hasToken(for id: UUID) -> Bool {
        tokenServerIDs.contains(id)
    }

    // MARK: - Server notifications (v0.8.100)

    private func startEventStream(for server: MCPServer, connection: MCPConnection) {
        eventStreams[server.id]?.stop()
        let stream = MCPEventStream(
            endpoint: connection.endpoint,
            sessionID: connection.sessionID,
            authToken: connection.authToken) { [weak self] message in
                self?.handleServerMessage(message, server: server)
            }
        eventStreams[server.id] = stream
        stream.start()
    }

    private func handleServerMessage(_ message: [String: Any], server: MCPServer) {
        let method = message["method"] as? String ?? ""
        Log.ai.info("MCP server message \(server.name, privacy: .public): \(method, privacy: .public)")
        // 反向请求（带 id）：sampling / elicitation / roots（v0.8.100）。
        if let id = message["id"], !method.hasPrefix("notifications/") {
            let params = message["params"] as? [String: Any] ?? [:]
            switch method {
            case "sampling/createMessage":
                handleSamplingRequest(id: id, params: params, server: server)
            case "elicitation/create":
                handleElicitationRequest(id: id, params: params, server: server)
            case "roots/list":
                handleRootsRequest(id: id, server: server)
            default:
                Task { await respondError(server: server, id: id,
                                          code: -32601, message: "Method not found") }
            }
            return
        }
        switch method {
        case "notifications/tools/list_changed":
            Task { await refreshTools(for: server) }
        case "notifications/prompts/list_changed":
            Task { await refreshPrompts(for: server) }
        case "notifications/resources/list_changed":
            Task { await refreshResources(for: server) }
        case "notifications/message":
            if let params = message["params"] as? [String: Any],
               let text = (params["data"] as? String) ?? (params["message"] as? String) {
                serverNotices[server.id] = String(text.prefix(200))
                appendServerLog("notice: \(text.prefix(400))", for: server.id)
            }
        default:
            break // 反向请求（sampling/elicitation）在 v0.8.100 件 6 接这里
        }
    }

    // MARK: - Server-initiated requests (v0.8.100)

    private func respond(server: MCPServer, id: Any, result: [String: Any]) async {
        if let stdio = stdioConnections[server.id] {
            stdio.respond(id: id, result: result)
            return
        }
        guard var connection = connections[server.id] else { return }
        do {
            try await connection.respond(id: id, result: result)
            connections[server.id] = connection
        } catch {
            Log.ai.error("MCP respond failed for \(server.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func respondError(server: MCPServer, id: Any,
                              code: Int, message: String) async {
        if let stdio = stdioConnections[server.id] {
            stdio.respondError(id: id, code: code, message: message)
            return
        }
        guard var connection = connections[server.id] else { return }
        do {
            try await connection.respondError(id: id, code: code, message: message)
            connections[server.id] = connection
        } catch {
            Log.ai.error("MCP respondError failed for \(server.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 连接/事件流捕获的是服务器快照；权限开关在连接后可变，处理请求时现查。
    private func currentServer(_ server: MCPServer) -> MCPServer {
        servers.first(where: { $0.id == server.id }) ?? server
    }

    private func handleSamplingRequest(id: Any, params: [String: Any], server: MCPServer) {
        let server = currentServer(server)
        guard server.allowSampling ?? false else {
            Task { await respondError(server: server, id: id, code: -32601,
                                      message: "Sampling is disabled for this server") }
            return
        }
        guard let preference = AgentPreferenceStore.sharedMain else {
            Task { await respondError(server: server, id: id, code: -32603,
                                      message: "No model configuration") }
            return
        }
        let request = MCPReverseCore.samplingRequest(from: params)
        guard !request.user.isEmpty else {
            Task { await respondError(server: server, id: id, code: -32602,
                                      message: "Missing sampling messages") }
            return
        }
        let needsApproval = server.samplingRequireApproval ?? false
        Task {
            // v0.9.0 件 4：逐次审批（30 秒无人应答默认拒绝）。"总是允许"写回
            // per-server，后续不再弹。
            if needsApproval {
                let summary = [request.system, request.user]
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n\n")
                let decision = await MCPConsentCenter.shared.requestSampling(
                    serverName: server.name,
                    summary: String(summary.prefix(300)),
                    maxTokens: request.maxTokens,
                    model: preference.model)
                switch decision {
                case .deny:
                    await self.respondError(server: server, id: id, code: -32800,
                                            message: "Sampling rejected by the user")
                    return
                case .alwaysAllow:
                    self.setSamplingRequireApproval(false, for: server.id)
                case .allowOnce:
                    break
                }
            }
            var usagePrompt = 0
            var usageCompletion = 0
            var usageModel: String?
            let text = await MemoryExtractor.collectText(
                preference: preference,
                system: request.system,
                user: request.user,
                onUsage: { prompt, completion, model in
                    usagePrompt = prompt
                    usageCompletion = completion
                    usageModel = model
                })
            guard !text.isEmpty else {
                await self.respondError(server: server, id: id, code: -32603,
                                        message: "The model returned no text")
                return
            }
            // maxTokens 作为输出上限（按 ~4 字符/token 估算截断；提供商没有
            // 单次覆盖接口，v1 以此约束回传长度）。
            let capped = String(text.prefix(request.maxTokens * 4))
            await self.respond(server: server, id: id, result: [
                "role": "assistant",
                "content": ["type": "text", "text": capped],
                "model": preference.model,
            ])
            if usagePrompt > 0 || usageCompletion > 0 {
                let modelText = (usageModel ?? preference.model).isEmpty
                    ? "" : " · \(usageModel ?? preference.model)"
                AgentScheduler.shared.deliveryTarget?.appendExternalNote(
                    "MCP sampling (\(server.name)): \(usagePrompt) prompt + \(usageCompletion) completion tokens\(modelText)")
            }
        }
    }

    private func handleElicitationRequest(id: Any, params: [String: Any], server: MCPServer) {
        guard let schema = params["requestedSchema"] as? [String: Any] else {
            Task { await respondError(server: server, id: id, code: -32602,
                                      message: "Missing requestedSchema") }
            return
        }
        let message = params["message"] as? String ?? ""
        Task {
            let result = await MCPConsentCenter.shared.requestElicitation(
                serverName: server.name, message: message, schema: schema)
            var payload: [String: Any] = ["action": result.action]
            if let content = result.content {
                payload["content"] = content
            }
            await self.respond(server: server, id: id, result: payload)
        }
    }

    private func handleRootsRequest(id: Any, server: MCPServer) {
        Task {
            let server = self.currentServer(server)
            guard server.allowRoots ?? false else {
                await self.respond(server: server, id: id, result: ["roots": []])
                return
            }
            let path = AgentWorkspace.shared.directory.path
            var roots: [[String: String]] = [
                ["uri": URL(fileURLWithPath: path).absoluteString, "name": "Agent workspace"],
            ]
            // v0.9.0 件 5：用户显式添加的目录（失效的静默剔除）。
            for directory in server.rootDirectories ?? [] {
                let expanded = (directory as NSString).expandingTildeInPath
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory),
                      isDirectory.boolValue else { continue }
                let url = URL(fileURLWithPath: expanded)
                roots.append(["uri": url.absoluteString, "name": url.lastPathComponent])
            }
            await self.respond(server: server, id: id, result: ["roots": roots])
        }
    }

    private func setCachedTools(_ tools: [MCPTool]?, for server: MCPServer) {
        cachedTools[server.id] = tools
        if let tools {
            MCPToolInventoryStore.shared.observe(server: server, tools: tools)
        }
    }

    private func refreshTools(for server: MCPServer) async {
        if var connection = connections[server.id] {
            let tools: [MCPTool]
            do {
                tools = try await connection.listTools()
            } catch {
                Log.ai.error("MCP tools refresh failed for \(server.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                return
            }
            connections[server.id] = connection
            setCachedTools(tools, for: server)
            statuses[server.id] = "ready · \(tools.count) tools"
            rebuildTools()
            Log.ai.info("MCP server \(server.name, privacy: .public) tools refreshed — \(tools.count)")
        } else if let stdio = stdioConnections[server.id] {
            guard let tools = try? await stdio.listTools() else { return }
            setCachedTools(tools, for: server)
            statuses[server.id] = "ready · \(tools.count) tools"
            rebuildTools()
            Log.ai.info("MCP server \(server.name, privacy: .public) tools refreshed — \(tools.count)")
        }
    }

    private func refreshPrompts(for server: MCPServer) async {
        if var connection = connections[server.id] {
            guard let prompts = try? await connection.listPrompts() else { return }
            connections[server.id] = connection
            serverPrompts[server.id] = prompts
        } else if let stdio = stdioConnections[server.id] {
            guard let prompts = try? await stdio.listPrompts() else { return }
            serverPrompts[server.id] = prompts
        }
    }

    private func refreshResources(for server: MCPServer) async {
        if var connection = connections[server.id] {
            guard let resources = try? await connection.listResources() else { return }
            connections[server.id] = connection
            serverResources[server.id] = resources
        } else if let stdio = stdioConnections[server.id] {
            guard let resources = try? await stdio.listResources() else { return }
            serverResources[server.id] = resources
        }
    }

    // MARK: - OAuth (v0.8.99)

    func hasOAuth(for id: UUID) -> Bool { oauthServerIDs.contains(id) }

    func needsOAuth(for id: UUID) -> Bool { oauthRequiredServerIDs.contains(id) }

    /// 发现 + 注册 + PKCE，返回授权 URL（不弹浏览器；桥的测试入口）。
    func startOAuth(for id: UUID) async throws -> URL {
        guard let server = servers.first(where: { $0.id == id }) else {
            throw MCPOAuthClient.Failure(message: "Unknown MCP server")
        }
        return try await MCPOAuthClient.shared.start(server: server)
    }

    /// 授权码 → token → 存钥匙串 → 重连。
    func completeOAuth(for id: UUID, code: String, state: String) async throws {
        guard let server = servers.first(where: { $0.id == id }) else {
            throw MCPOAuthClient.Failure(message: "Unknown MCP server")
        }
        let tokens = try await MCPOAuthClient.shared.complete(server: server, code: code, state: state)
        MCPOAuthStore.save(tokens, for: id)
        oauthServerIDs.insert(id)
        oauthRequiredServerIDs.remove(id)
        await connect(server)
    }

    /// 交互式登录（设置页按钮；ASWebAuthenticationSession 需要用户点按）。
    func authorizeOAuth(for id: UUID) async throws {
        guard let server = servers.first(where: { $0.id == id }) else {
            throw MCPOAuthClient.Failure(message: "Unknown MCP server")
        }
        let tokens = try await MCPOAuthClient.shared.authorizeInteractively(server: server)
        MCPOAuthStore.save(tokens, for: id)
        oauthServerIDs.insert(id)
        oauthRequiredServerIDs.remove(id)
        await connect(server)
    }

    func signOutOAuth(for id: UUID) {
        MCPOAuthClient.shared.signOut(serverID: id)
        oauthServerIDs.remove(id)
        if let server = servers.first(where: { $0.id == id }), server.isEnabled {
            Task { await connect(server) }
        }
    }

    func noteOAuthError(_ message: String, for id: UUID) {
        statuses[id] = "failed: \(message)"
    }

    /// 每个工具的风险（设置页徽章；raw 工具名）。
    func toolRisks(for id: UUID) -> [(name: String, risk: ToolRisk)] {
        guard let server = servers.first(where: { $0.id == id }),
              let tools = cachedTools[id] else { return [] }
        return tools.map { tool in
            (tool.name, MCPToolRisk.classify(
                readOnlyHint: tool.readOnlyHint,
                destructiveHint: tool.destructiveHint,
                requireApproval: server.requireApproval ?? false))
        }
    }

    /// 工具级开关（v0.8.99）：禁用后不进 toolDefs / 提示词 / 风险表。
    func setTool(_ tool: String, enabled: Bool, for id: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        var disabled = Set(servers[index].disabledTools ?? [])
        if enabled {
            disabled.remove(tool)
        } else {
            disabled.insert(tool)
        }
        servers[index].disabledTools = disabled.isEmpty ? nil : disabled.sorted()
        save()
        rebuildTools()
    }

    func setRequireApproval(_ value: Bool, for id: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[index].requireApproval = value
        save()
        rebuildTools()
    }

    /// 允许服务器借用模型（sampling；v0.8.100，默认关）。
    /// v0.9.0 件 4：打开时默认**逐次审批**（`samplingRequireApproval` 未设置则置
    /// true）；用户可在设置里关掉逐次询问（"总是允许"）。
    func setAllowSampling(_ value: Bool, for id: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[index].allowSampling = value
        if value, servers[index].samplingRequireApproval == nil {
            servers[index].samplingRequireApproval = true
        }
        save()
    }

    /// 逐次审批开关（v0.9.0 件 4；"总是允许"与设置页都写这里）。
    func setSamplingRequireApproval(_ value: Bool, for id: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[index].samplingRequireApproval = value
        save()
    }

    /// 允许服务器读取 Agent 工作目录（roots/list；默认关）。
    func setAllowRoots(_ value: Bool, for id: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[index].allowRoots = value
        save()
    }

    /// roots/list 额外目录（v0.9.0 件 5；空 = 只给工作目录）。
    func setRootDirectories(_ directories: [String], for id: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        let cleaned = directories
            .map { ($0 as NSString).expandingTildeInPath }
            .filter { !$0.isEmpty }
        servers[index].rootDirectories = cleaned.isEmpty ? nil : cleaned
        save()
    }

    func setArgumentGuards(_ guards: [MCPArgumentGuard], for id: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[index].argumentGuards = guards.isEmpty ? nil : guards
        save()
    }

    func reconnect(_ id: UUID) {
        guard let server = servers.first(where: { $0.id == id }) else { return }
        Task { await connect(server) }
    }

    private func save() {
        // 令牌永远不进配置文件：落盘前清空 authToken（真正的值在钥匙串）。
        var sanitized = servers
        for index in sanitized.indices {
            sanitized[index].authToken = nil
        }
        DiskStore.save(sanitized, key: storageKey)
    }

    // MARK: - Connection + bridging

    func connect(_ server: MCPServer) async {
        guard server.isEnabled else { return }
        if server.isStdio {
            await connectStdio(server)
            return
        }
        guard let endpoint = URL(string: server.url) else { return }
        eventStreams[server.id]?.stop()
        eventStreams[server.id] = nil
        statuses[server.id] = "connecting…"
        // OAuth 令牌优先于手填 Bearer；过期且有 refresh 就先换（都在后台读）。
        var oauth = await Task.detached { MCPOAuthStore.load(server.id) }.value
        if let current = oauth, MCPOAuthCore.isExpired(current), current.refreshToken != nil,
           let refreshed = try? await MCPOAuthClient.shared.refresh(server: server, tokens: current) {
            MCPOAuthStore.save(refreshed, for: server.id)
            oauth = refreshed
        }
        let manualToken = await Task.detached { MCPTokenStore.token(for: server.id) }.value
        var connection = MCPConnection(endpoint: endpoint, authToken: oauth?.accessToken ?? manualToken)
        do {
            let tools: [MCPTool]
            do {
                tools = try await connection.connect()
            } catch MCPError.http(let code, _) where code == 401 {
                // 令牌过期或被撤销：换一次再重试；没有 refresh 就提示登录。
                guard let current = oauth, current.refreshToken != nil,
                      let refreshed = try? await MCPOAuthClient.shared.refresh(
                        server: server, tokens: current) else {
                    oauthRequiredServerIDs.insert(server.id)
                    throw MCPError.http(401, "Authorization required")
                }
                MCPOAuthStore.save(refreshed, for: server.id)
                oauth = refreshed
                connection = MCPConnection(endpoint: endpoint, authToken: refreshed.accessToken)
                tools = try await connection.connect()
            }
            oauthRequiredServerIDs.remove(server.id)
            if oauth != nil { oauthServerIDs.insert(server.id) }
            connections[server.id] = connection
            setCachedTools(tools, for: server)
            statuses[server.id] = "ready · \(tools.count) tools"
            startEventStream(for: server, connection: connection)
            rebuildTools()
            Log.ai.info("MCP server \(server.name, privacy: .public) connected — \(tools.count) tools")
            // prompts/resources 尽力拉取（服务器不支持 = 空表；失败不影响连接）。
            if var conn = connections[server.id] {
                serverPrompts[server.id] = (try? await conn.listPrompts()) ?? []
                serverResources[server.id] = (try? await conn.listResources()) ?? []
                connections[server.id] = conn
            }
        } catch {
            connections[server.id] = nil
            eventStreams[server.id]?.stop()
            eventStreams[server.id] = nil
            setCachedTools(nil, for: server)
            statuses[server.id] = "failed: \(error.localizedDescription)"
            rebuildTools()
            Log.ai.error("MCP server \(server.name, privacy: .public) failed: \(error.localizedDescription)")
        }
    }

    private func connectStdio(_ server: MCPServer) async {
        let argv = server.command ?? []
        guard !argv.isEmpty else {
            statuses[server.id] = "failed: empty command"
            return
        }
        statuses[server.id] = "spawning…"
        stdioConnections[server.id]?.terminate()
        stdioConnections[server.id] = nil
        do {
            let connection = try MCPStdioConnection(
                serverName: server.name, argv: argv, env: server.env,
                inheritEnvironment: server.inheritsAppEnvironment)
            connection.onStderrLine = { [weak self] line in
                self?.appendServerLog("stderr: \(line)", for: server.id)
            }
            let tools = try await connection.connect()
            connection.onNotification = { [weak self] message in
                self?.handleServerMessage(message, server: server)
            }
            stdioConnections[server.id] = connection
            setCachedTools(tools, for: server)
            statuses[server.id] = "ready · \(tools.count) tools"
            rebuildTools()
            // prompts/resources 尽力拉取（同 HTTP 分支）。
            serverPrompts[server.id] = (try? await connection.listPrompts()) ?? []
            serverResources[server.id] = (try? await connection.listResources()) ?? []
            Log.ai.info("stdio MCP server \(server.name, privacy: .public) connected — \(tools.count, privacy: .public) tools, prompts=\(self.serverPrompts[server.id]?.count ?? 0, privacy: .public), resources=\(self.serverResources[server.id]?.count ?? 0, privacy: .public)")
        } catch {
            stdioConnections[server.id]?.terminate()
            stdioConnections[server.id] = nil
            setCachedTools(nil, for: server)
            let stderr = (try? MCPStdioConnection(
                serverName: server.name, argv: argv, env: server.env,
                inheritEnvironment: server.inheritsAppEnvironment))?.lastStderr ?? ""
            statuses[server.id] = "failed: \(error.localizedDescription)"
            rebuildTools()
            Log.ai.error("stdio MCP server \(server.name, privacy: .public) failed: \(error.localizedDescription, privacy: .public) stderr: \(stderr, privacy: .public)")
        }
    }

    // MARK: - prompts / resources（agent 工具消费端，2026-10-02）

    /// 所有已连接服务器的 prompts 汇总：`[{server, name, description}]`。
    func allPrompts() -> [[String: Any]] {
        var out: [[String: Any]] = []
        for (serverID, prompts) in serverPrompts {
            guard let server = servers.first(where: { $0.id == serverID }), server.isEnabled else { continue }
            for p in prompts {
                out.append([
                    "server": server.name,
                    "name": p["name"] as? String ?? "",
                    "description": p["description"] as? String ?? "",
                ])
            }
        }
        return out
    }

    /// 取渲染后的 prompt（messages 拼成可读文本给模型）。
    func getPrompt(server serverName: String, name: String,
                   arguments: [String: String]) async -> String {
        guard let server = servers.first(where: { $0.name == serverName }) else {
            return "Error: MCP server not connected: \(serverName)"
        }
        if let stdio = stdioConnections[server.id] {
            do {
                let result = try await stdio.getPrompt(named: name, arguments: arguments)
                let messages = result["messages"] as? [[String: Any]] ?? []
                return messages.map { m -> String in
                    let role = m["role"] as? String ?? "user"
                    let content = (m["content"] as? [String: Any])?["text"] as? String ?? ""
                    return "[\(role)] \(content)"
                }.joined(separator: "\n").isEmpty ? "(empty prompt)"
                    : messages.map { m -> String in
                        let role = m["role"] as? String ?? "user"
                        let content = (m["content"] as? [String: Any])?["text"] as? String ?? ""
                        return "[\(role)] \(content)"
                    }.joined(separator: "\n")
            } catch {
                return "Error: MCP prompt error: \(error.localizedDescription)"
            }
        }
        guard var conn = connections[server.id] else {
            return "Error: MCP server not connected: \(serverName)"
        }
        do {
            let result = try await conn.getPrompt(named: name, arguments: arguments)
            connections[server.id] = conn
            let messages = result["messages"] as? [[String: Any]] ?? []
            let lines = messages.map { m -> String in
                let role = m["role"] as? String ?? "user"
                let content = (m["content"] as? [String: Any])?["text"] as? String ?? ""
                return "[\(role)] \(content)"
            }
            return lines.isEmpty ? "(empty prompt)" : lines.joined(separator: "\n")
        } catch {
            connections[server.id] = conn
            return "Error: MCP prompt error: \(error.localizedDescription)"
        }
    }

    /// 所有已连接服务器的 resources 汇总：`[{server, uri, name, description}]`。
    func allResources() -> [[String: Any]] {
        var out: [[String: Any]] = []
        for (serverID, resources) in serverResources {
            guard let server = servers.first(where: { $0.id == serverID }), server.isEnabled else { continue }
            for r in resources {
                out.append([
                    "server": server.name,
                    "uri": r["uri"] as? String ?? "",
                    "name": r["name"] as? String ?? "",
                    "description": r["description"] as? String ?? "",
                ])
            }
        }
        return out
    }

    /// 读资源（按 server 名 + uri 寻址）。
    func readResource(server serverName: String, uri: String) async -> String {
        guard let server = servers.first(where: { $0.name == serverName }) else {
            return "Error: MCP server not connected: \(serverName)"
        }
        if let stdio = stdioConnections[server.id] {
            do {
                return try await stdio.readResource(uri: uri)
            } catch {
                return "Error: MCP resource error: \(error.localizedDescription)"
            }
        }
        guard var conn = connections[server.id] else {
            return "Error: MCP server not connected: \(serverName)"
        }
        do {
            let text = try await conn.readResource(uri: uri)
            connections[server.id] = conn
            return text
        } catch {
            connections[server.id] = conn
            return "Error: MCP resource error: \(error.localizedDescription)"
        }
    }

    // MARK: - 工作台目录 / 渲染 / 读取 / 刷新（v0.9.28 ②-1）

    /// 按名查服务器（大小写不敏感；服务器名在添加/编辑时已拒绝重复）。
    func server(named name: String) -> MCPServer? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return servers.first { $0.name.lowercased() == trimmed.lowercased() }
    }

    /// 该服务器的 prompt / resource 目录（仅启用且已连接缓存；确定性排序）。
    /// 未知服务器返回 nil；已知但禁用/未连接返回空目录。
    func catalog(serverName: String) -> MCPCatalogCore.Catalog? {
        guard let server = server(named: serverName) else { return nil }
        guard server.isEnabled else { return MCPCatalogCore.Catalog() }
        return MCPCatalogCore.catalog(prompts: serverPrompts[server.id] ?? [],
                                      resources: serverResources[server.id] ?? [])
    }

    /// 渲染 prompt（先按声明的 arguments 校验，缺 required 不调用服务器）。
    func renderPrompt(server serverName: String, name: String,
                      arguments: [String: String])
        async -> Result<MCPCatalogCore.PromptPreview, MCPCatalogCore.Failure> {
        guard let server = server(named: serverName) else {
            return .failure(.unknownServer(serverName))
        }
        guard server.isEnabled else {
            return .failure(.transport("MCP server is disabled: \(server.name)"))
        }
        let catalog = MCPCatalogCore.catalog(prompts: serverPrompts[server.id] ?? [],
                                             resources: [])
        guard let prompt = catalog.prompts.first(where: { $0.name == name }) else {
            return .failure(.unknownPrompt(name))
        }
        let resolved: [String: String]
        switch MCPCatalogCore.validate(arguments: arguments, against: prompt.arguments) {
        case .success(let value):
            resolved = value
        case .failure(let failure):
            return .failure(failure)
        }
        let messages: [[String: Any]]
        if let stdio = stdioConnections[server.id] {
            do {
                let result = try await stdio.getPrompt(named: name, arguments: resolved)
                messages = result["messages"] as? [[String: Any]] ?? []
            } catch {
                return .failure(.transport("MCP prompt error: \(error.localizedDescription)"))
            }
        } else {
            guard var conn = connections[server.id] else {
                return .failure(.transport("MCP server not connected: \(serverName)"))
            }
            do {
                let result = try await conn.getPrompt(named: name, arguments: resolved)
                connections[server.id] = conn
                messages = result["messages"] as? [[String: Any]] ?? []
            } catch {
                connections[server.id] = conn
                return .failure(.transport("MCP prompt error: \(error.localizedDescription)"))
            }
        }
        return .success(MCPCatalogCore.promptPreview(messages: messages))
    }

    /// 读取资源预览：校验 URI 属于该 server 的已拉列表（未知 URI 不调用服务器），
    /// 复用现有文本/binary 说明语义并按 60,000 字符截断。
    func readResourcePreview(server serverName: String, uri: String)
        async -> Result<MCPCatalogCore.ResourcePreview, MCPCatalogCore.Failure> {
        guard let server = server(named: serverName) else {
            return .failure(.unknownServer(serverName))
        }
        guard server.isEnabled else {
            return .failure(.transport("MCP server is disabled: \(server.name)"))
        }
        let trimmedURI = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MCPCatalogCore.isValidURI(trimmedURI),
              let catalog = catalog(serverName: server.name),
              catalog.resources.contains(where: { $0.uri == trimmedURI }) else {
            return .failure(.unknownResource(trimmedURI.isEmpty ? uri : trimmedURI))
        }
        let text: String
        if let stdio = stdioConnections[server.id] {
            do {
                text = try await stdio.readResource(uri: trimmedURI)
            } catch {
                return .failure(.transport("MCP resource error: \(error.localizedDescription)"))
            }
        } else {
            guard var conn = connections[server.id] else {
                return .failure(.transport("MCP server not connected: \(serverName)"))
            }
            do {
                text = try await conn.readResource(uri: trimmedURI)
                connections[server.id] = conn
            } catch {
                connections[server.id] = conn
                return .failure(.transport("MCP resource error: \(error.localizedDescription)"))
            }
        }
        return .success(MCPCatalogCore.resourcePreview(text: text))
    }

    /// 重新拉取 prompts/list + resources/list：成功替换缓存，任一失败保留旧缓存并返回错误。
    func refreshCatalog(serverName: String)
        async -> Result<MCPCatalogCore.Catalog, MCPCatalogCore.Failure> {
        guard let server = server(named: serverName) else {
            return .failure(.unknownServer(serverName))
        }
        guard server.isEnabled else {
            return .failure(.transport("MCP server is disabled: \(server.name)"))
        }
        if var conn = connections[server.id] {
            do {
                let prompts = try await conn.listPrompts()
                let resources = try await conn.listResources()
                connections[server.id] = conn
                serverPrompts[server.id] = prompts
                serverResources[server.id] = resources
                return .success(MCPCatalogCore.catalog(prompts: prompts,
                                                       resources: resources))
            } catch {
                connections[server.id] = conn
                return .failure(.transport("MCP catalog refresh failed: \(error.localizedDescription)"))
            }
        }
        if let stdio = stdioConnections[server.id] {
            do {
                let prompts = try await stdio.listPrompts()
                let resources = try await stdio.listResources()
                serverPrompts[server.id] = prompts
                serverResources[server.id] = resources
                return .success(MCPCatalogCore.catalog(prompts: prompts,
                                                       resources: resources))
            } catch {
                return .failure(.transport("MCP catalog refresh failed: \(error.localizedDescription)"))
            }
        }
        return .failure(.transport("MCP server not connected: \(serverName)"))
    }

    private func rebuildTools() {
        var defs: [AgentToolDef] = []
        var routes: [String: (serverID: UUID, toolName: String)] = [:]
        var riskEntries: [(name: String, risk: ToolRisk, server: String)] = []
        for server in servers where server.isEnabled {
            // HTTP 与 stdio 两种连接任一存活即可（stdio 的连接表是
            // stdioConnections——只查 connections 会把 stdio 工具全部漏掉）。
            guard connections[server.id] != nil || stdioConnections[server.id] != nil,
                  let tools = cachedTools[server.id] else { continue }
            let disabled = Set(server.disabledTools ?? [])
            for tool in tools where !disabled.contains(tool.name) {
                let defName = Self.bridgedToolName(server: server.name, tool: tool.name)
                guard routes[defName] == nil else { continue }
                routes[defName] = (server.id, tool.name)
                riskEntries.append((
                    defName,
                    MCPToolRisk.classify(
                        readOnlyHint: tool.readOnlyHint,
                        destructiveHint: tool.destructiveHint,
                        requireApproval: server.requireApproval ?? false),
                    server.name))
                defs.append(AgentToolDef(
                    type: "function",
                    function: AgentToolFunctionDef(
                        name: defName,
                        description: Self.bridgedDescription(server: server, tool: tool),
                        parameters: Self.parametersSchema(for: tool)
                    )
                ))
            }
        }
        Log.ai.info("MCP rebuildTools: defs=\(defs.count, privacy: .public) http=\(self.connections.count, privacy: .public) stdio=\(self.stdioConnections.count, privacy: .public) enabled=\(self.servers.filter(\.isEnabled).count, privacy: .public)")
        toolDefs = defs
        toolRoutes = routes
        MCPToolRiskRegistry.replace(riskEntries)
    }

    /// `mcp_<server>_<tool>`, lowercased and sanitized to the tool-name
    /// charset OpenAI-style APIs accept.
    private static func bridgedToolName(server: String, tool: String) -> String {
        func sanitize(_ s: String) -> String {
            String(s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "_" })
        }
        return "mcp_\(sanitize(server))_\(sanitize(tool))"
    }

    private static func bridgedDescription(server: MCPServer, tool: MCPTool) -> String {
        var text = "[MCP · \(server.name)] "
        text += tool.description.isEmpty ? tool.name : tool.description
        // The schema passed to the model is depth-limited by our Codable
        // shape — carry the RAW schema in the description so enum/items
        // constraints still reach the model.
        text += "\nArguments JSON schema: \(tool.inputSchemaJSON.prefix(800))"
        return text
    }

    private static func parametersSchema(for tool: MCPTool) -> AgentJSONSchema {
        if let data = tool.inputSchemaJSON.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(AgentJSONSchema.self, from: data) {
            return decoded
        }
        return AgentJSONSchema(type: "object", properties: [:])
    }

    /// Executes an agent tool call bridged to an MCP server.
    func callTool(defName: String, argumentsJSON: String) async -> String {
        guard let route = toolRoutes[defName] else {
            Log.ai.error("MCP callTool: route missing for \(defName, privacy: .public) — routes=\(self.toolRoutes.count, privacy: .public) http=\(self.connections.count, privacy: .public) stdio=\(self.stdioConnections.count, privacy: .public) defs=\(self.toolDefs.count, privacy: .public)")
            // 失败约定与 BrowserToolProvider.fail 一致（Error: 前缀）：
            // 模型与机械核验都靠它识别"这次调用没有成功"。
            return "Error: MCP tool unavailable — server disconnected"
        }
        let arguments = (try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8))) as? [String: Any] ?? [:]
        // 参数守卫（v0.8.100）：在审批之前拒绝越界参数（不弹卡、不执行）。
        if let server = servers.first(where: { $0.id == route.serverID }),
           case .reject(let reason) = MCPArgumentGuardCore.verdict(
               guards: server.argumentGuards ?? [],
               tool: route.toolName,
               arguments: arguments) {
            return "Error: argument guard rejected \(reason)"
        }
        // stdio 传输分派
        if let stdio = stdioConnections[route.serverID] {
            do {
                let text = try await stdio.callTool(named: route.toolName, arguments: arguments)
                Log.ai.info("stdio MCP tool ok: \(route.toolName, privacy: .public)")
                return text
            } catch {
                Log.ai.error("stdio MCP tool failed: \(route.toolName, privacy: .public) — \(error.localizedDescription, privacy: .public)")
                return "Error: MCP tool error: \(error.localizedDescription)"
            }
        }
        guard var connection = connections[route.serverID] else {
            Log.ai.error("MCP callTool: no connection for \(defName, privacy: .public) — routes=\(self.toolRoutes.count, privacy: .public) stdio=\(self.stdioConnections.count, privacy: .public) http=\(self.connections.count, privacy: .public)")
            return "Error: MCP tool unavailable — server disconnected"
        }
        do {
            let text = try await connection.callTool(named: route.toolName, arguments: arguments)
            connections[route.serverID] = connection
            return text
        } catch {
            connections[route.serverID] = connection
            return "Error: MCP tool error: \(error.localizedDescription)"
        }
    }
}
