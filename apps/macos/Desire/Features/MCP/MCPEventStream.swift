import Foundation
import os

/// MCP Streamable HTTP 的 GET SSE 通道（v0.8.100）：接收服务器通知与反向请求。
///
/// 连接建立后长活；服务器不支持（404/405）就停用，不做无意义重连。其他错误
/// 指数退避重连（1→2→4→…→15 秒），直到 `stop()`。
@MainActor
final class MCPEventStream {
    private enum StreamError: Error { case unsupported }

    private let endpoint: URL
    private let sessionID: String?
    private let authToken: String?
    private let onMessage: ([String: Any]) -> Void
    private var task: Task<Void, Never>?
    private var stopped = false

    init(endpoint: URL, sessionID: String?, authToken: String?,
         onMessage: @escaping ([String: Any]) -> Void) {
        self.endpoint = endpoint
        self.sessionID = sessionID
        self.authToken = authToken
        self.onMessage = onMessage
    }

    func start() {
        guard task == nil else { return }
        stopped = false
        task = Task { [weak self] in await self?.run() }
    }

    func stop() {
        stopped = true
        task?.cancel()
        task = nil
    }

    private func run() async {
        var backoff: UInt64 = 1
        while !stopped && !Task.isCancelled {
            do {
                try await listen()
                backoff = 1
            } catch StreamError.unsupported {
                Log.ai.info("MCP event stream \(self.endpoint.host ?? "-", privacy: .public): server has no GET SSE channel")
                stopped = true
                break
            } catch {
                Log.ai.info("MCP event stream \(self.endpoint.host ?? "-", privacy: .public) ended: \(error.localizedDescription, privacy: .public)")
            }
            guard !stopped && !Task.isCancelled else { break }
            try? await Task.sleep(nanoseconds: backoff * 1_000_000_000)
            backoff = min(backoff * 2, 15)
        }
    }

    private func listen() async throws {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 3600
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let sessionID {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        if let authToken, !authToken.isEmpty {
            request.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        }
        let (bytes, response) = try await Self.session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw MCPError.badResponse }
        if http.statusCode == 404 || http.statusCode == 405 {
            throw StreamError.unsupported
        }
        guard (200...299).contains(http.statusCode) else {
            throw MCPError.http(http.statusCode, "event stream")
        }
        var dataLines: [String] = []
        for try await line in bytes.lines {
            if stopped || Task.isCancelled { break }
            if line.isEmpty {
                guard !dataLines.isEmpty else { continue }
                let payload = dataLines.joined(separator: "\n")
                dataLines.removeAll()
                guard let data = payload.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }
                Log.ai.info("MCP event \(object["method"] as? String ?? "-", privacy: .public)")
                onMessage(object)
            } else if line.hasPrefix("data:") {
                let chunk = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                // MCP 每条消息是一行完整 JSON：立即派发，不依赖尾随空行
                // （某些 URLSession 版本不会把 SSE 帧末尾的空行交给 lines）。
                if !chunk.isEmpty,
                   let data = chunk.data(using: .utf8),
                   let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    Log.ai.info("MCP event \(object["method"] as? String ?? "-", privacy: .public)")
                    onMessage(object)
                } else if !chunk.isEmpty {
                    dataLines.append(chunk)
                }
            }
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        ProxyEnvironment.apply(to: config)
        config.timeoutIntervalForRequest = 3600
        return URLSession(configuration: config)
    }()
}
