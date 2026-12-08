import Foundation
import os

/// MCP client over the **stdio transport** (2026-10-02 完整 MCP)：本地子进程
/// 的 stdin/stdout 上跑 JSON-RPC，消息为换行分隔的 JSON（MCP 规范：行内
/// 不得有裸换行）。与 HTTP 版（MCPConnection）同一握手与 tools 语义。
///
/// 生命周期：init 即 spawn；`connect()` 握手；`terminate()` 撕进程。
/// 响应按 JSON-RPC id 匹配挂起的 continuation；通知/日志行（无 id）丢弃。
@MainActor
final class MCPStdioConnection {
    private let process: Process
    private let stdinHandle: FileHandle
    private let stdoutHandle: FileHandle
    private let stderrHandle: FileHandle
    /// 诊断尾随（连接失败时带回最后几行 stderr）。
    private var stderrTail: [String] = []
    private let serverName: String

    private var buffer = Data()
    private var nextRequestID = 0
    private var pending: [Int: CheckedContinuation<[String: Any]?, Error>] = [:]
    private var didExit = false
    /// 服务器通知（tools/prompts/resources list_changed 等）；由 MCPStore 注入。
    /// 反向请求（带 id 的 sampling/elicitation）在 v0.8.100 件 6 接同一回调。
    var onNotification: (([String: Any]) -> Void)?
    /// stderr 行回调（v0.9.2 件 6：MCPStore 的每服务器日志环消费）。
    var onStderrLine: ((String) -> Void)?
    private var exitStatus: Int32 = 0

    static let log = Log.ai
    /// tools/list 走握手；tools/call 可能是真的在跑慢工具——放宽。
    private var callTimeout: TimeInterval = 120

    /// 裸命令名 → PATH 解析；含 "/" 或解析不到则原样返回（Process 自己报错）。
    private static func resolveExecutable(_ name: String) -> String {
        guard !name.contains("/") else { return name }
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin"
        for dir in path.split(separator: ":") {
            let candidate = dir + "/" + name
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return name
    }

    init(serverName: String, argv: [String], env: [String: String]?,
         inheritEnvironment: Bool = true) throws {
        guard let rawExecutable = argv.first, !rawExecutable.isEmpty else {
            throw MCPError.badResponse
        }
        self.serverName = serverName
        let proc = Process()
        // Process 不做 PATH 查找——裸命令名（python3/npx）按环境 PATH 解析，
        // 与 shell 语义一致（生态配置里几乎没人写绝对路径）。
        let executable = Self.resolveExecutable(rawExecutable)
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = Array(argv.dropFirst())
        proc.environment = MCPEnvironment.build(
            parent: ProcessInfo.processInfo.environment,
            overrides: env ?? [:],
            inheritAll: inheritEnvironment)

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        try proc.run()
        self.process = proc
        self.stdinHandle = stdinPipe.fileHandleForWriting
        self.stdoutHandle = stdoutPipe.fileHandleForReading
        self.stderrHandle = stderrPipe.fileHandleForReading

        // 两段初始化：存储属性全部赋值后才能碰 self——handler 在 run 之后装
        // 也覆盖得到退出（进程刚跑就退的竞态由 didExit 标志兜底）。
        proc.terminationHandler = { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.didExit = true
                // 进程死了：所有挂起请求以失败唤醒（否则 await 永远悬挂）。
                for (_, continuation) in self.pending {
                    continuation.resume(throwing: MCPError.rpc("stdio server exited"))
                }
                self.pending.removeAll()
            }
        }

        stdoutHandle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let self else { return }
            Task { @MainActor in self.ingest(data) }
        }
        stderrHandle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let self else { return }
            Task { @MainActor in
                if let line = String(data: data, encoding: .utf8) {
                    let lines = line.split(separator: "\n").map(String.init)
                    self.stderrTail = (self.stderrTail + lines).suffix(8)
                    lines.forEach { self.onStderrLine?($0) }
                    Self.log.debug("stdio MCP \(self.serverName, privacy: .public) stderr: \(line.prefix(200), privacy: .public)")
                }
            }
        }
        Self.log.info("stdio MCP server \(serverName, privacy: .public) spawned: \(executable, privacy: .public)")
    }

    deinit {
        stdoutHandle.readabilityHandler = nil
        stderrHandle.readabilityHandler = nil
        if process.isRunning {
            process.terminate()
        }
    }

    func terminate() {
        stdoutHandle.readabilityHandler = nil
        stderrHandle.readabilityHandler = nil
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        process.terminate()
        // 兜底：2 秒还不退就 SIGKILL（MCP 服务器常是 npx/python 包装，会留子进程）。
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, self.process.isRunning else { return }
            kill(pid, SIGKILL)
        }
    }

    var isRunning: Bool { process.isRunning && !didExit }

    var lastStderr: String { stderrTail.joined(separator: " | ") }

    // MARK: - Handshake + tools

    func connect() async throws -> [MCPTool] {
        _ = try await request(method: "initialize", params: [
            "protocolVersion": "2025-06-18",
            "capabilities": [String: Any](),
            "clientInfo": ["name": "Desire", "version": "0.1"],
        ], timeout: 20)
        sendNotification(method: "notifications/initialized", params: nil)
        let listResult = try await request(method: "tools/list", params: [String: Any](), timeout: 20)
        let toolsJSON = listResult["tools"] as? [[String: Any]] ?? []
        return toolsJSON.compactMap(MCPConnection.tool(fromJSON:))
    }

    /// 重新拉取工具表（服务器发 list_changed 时用）。
    func listTools() async throws -> [MCPTool] {
        let result = try await request(method: "tools/list", params: [String: Any](), timeout: 20)
        let toolsJSON = result["tools"] as? [[String: Any]] ?? []
        return toolsJSON.compactMap(MCPConnection.tool(fromJSON:))
    }

    // MARK: - prompts / resources（与 HTTP 版同语义）

    func listPrompts() async throws -> [[String: Any]] {
        let result = try await request(method: "prompts/list", params: [String: Any](), timeout: 20)
        return result["prompts"] as? [[String: Any]] ?? []
    }

    func getPrompt(named name: String, arguments: [String: String]) async throws -> [String: Any] {
        try await request(
            method: "prompts/get",
            params: ["name": name, "arguments": arguments],
            timeout: callTimeout
        )
    }

    func listResources() async throws -> [[String: Any]] {
        let result = try await request(method: "resources/list", params: [String: Any](), timeout: 20)
        return result["resources"] as? [[String: Any]] ?? []
    }

    func readResource(uri: String) async throws -> String {
        let result = try await request(method: "resources/read", params: ["uri": uri], timeout: callTimeout)
        let contents = result["contents"] as? [[String: Any]] ?? []
        let texts = contents.compactMap { item -> String? in
            if let text = item["text"] as? String { return text }
            if let blob = item["blob"] as? String {
                return "(binary resource, \(blob.count) base64 chars) \(item["uri"] as? String ?? "")"
            }
            return nil
        }
        return texts.isEmpty ? "(empty resource)" : texts.joined(separator: "\n")
    }

    func callTool(named name: String, arguments: [String: Any]) async throws -> String {
        let result = try await request(
            method: "tools/call",
            params: ["name": name, "arguments": arguments],
            timeout: callTimeout
        )
        let parsed = MCPContentCore.parse(content: result["content"],
                                          structured: result["structuredContent"])
        if (result["isError"] as? Bool) == true {
            throw MCPError.rpc(parsed.text.isEmpty ? "Tool reported an error" : parsed.text)
        }
        return MCPContentCore.encode(parsed)
    }

    // MARK: - JSON-RPC over lines

    private func ingest(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !lineData.isEmpty,
                  let obj = try? JSONSerialization.jsonObject(with: Data(lineData)) as? [String: Any]
            else { continue }
            if obj["id"] == nil {
                // 无 id：通知（list_changed / message）或错误日志。通知交给 MCPStore。
                if (obj["method"] as? String) != nil {
                    onNotification?(obj)
                } else if let error = obj["error"] as? [String: Any] {
                    Self.log.debug("stdio MCP \(self.serverName, privacy: .public) notice: \(error["message"] as? String ?? "?", privacy: .public)")
                }
                continue
            }
            guard let id = obj["id"] as? Int else { continue }
            guard let continuation = pending.removeValue(forKey: id) else {
                // 带 id 但不是我们的响应 = 服务器发起的反向请求（sampling/elicitation/roots）。
                if obj["method"] != nil {
                    onNotification?(obj)
                }
                continue
            }
            if let error = obj["error"] as? [String: Any] {
                continuation.resume(throwing: MCPError.rpc((error["message"] as? String) ?? "MCP error"))
            } else {
                continuation.resume(returning: obj["result"] as? [String: Any])
            }
        }
    }

    private func request(method: String, params: [String: Any]?, timeout: TimeInterval) async throws -> [String: Any] {
        guard isRunning else {
            throw MCPError.rpc("stdio server not running. \(lastStderr)")
        }
        nextRequestID += 1
        let id = nextRequestID
        var body: [String: Any] = ["jsonrpc": "2.0", "method": method, "id": id]
        if let params { body["params"] = params }

        let lineData = try JSONSerialization.data(withJSONObject: body)
        var line = lineData
        line.append(0x0A)
        stdinHandle.write(line)

        let result: [String: Any]? = try await withThrowingTaskGroup(of: [String: Any]?.self) { group in
            group.addTask { @MainActor in
                try await withCheckedThrowingContinuation { continuation in
                    if self.didExit {
                        continuation.resume(throwing: MCPError.rpc("stdio server exited"))
                        return
                    }
                    self.pending[id] = continuation
                }
            }
            group.addTask { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if let continuation = self.pending.removeValue(forKey: id) {
                    continuation.resume(throwing: MCPError.rpc("stdio request timed out (\(Int(timeout))s)"))
                }
                return nil
            }
            let first = try await group.next()!
            group.cancelAll()
            return first
        }
        guard let resultObject = result else { throw MCPError.badResponse }
        return resultObject
    }

    private func sendNotification(method: String, params: [String: Any]?) {
        var body: [String: Any] = ["jsonrpc": "2.0", "method": method]
        if let params { body["params"] = params }
        sendObject(body)
    }

    /// 回复服务器发起的请求（sampling / elicitation / roots，v0.8.100）。
    func respond(id: Any, result: [String: Any]) {
        sendObject(["jsonrpc": "2.0", "id": id, "result": result])
    }

    func respondError(id: Any, code: Int, message: String) {
        sendObject(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
    }

    private func sendObject(_ body: [String: Any]) {
        guard let lineData = try? JSONSerialization.data(withJSONObject: body) else { return }
        var line = lineData
        line.append(0x0A)
        stdinHandle.write(line)
    }
}
