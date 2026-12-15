import Combine
import Foundation
import Network
import os

/// 本机 Webhook 触发监听器（v0.9.24 ④-1）：
/// - 只在存在启用的 webhook 任务时监听；仅绑 `127.0.0.1`；
/// - 端口偏好 `tasks.webhook.port`（默认 8797，占用回退 8796 / 8795）；
/// - `POST /hook/<token>`：token 对应启用任务 → 以 UNTRUSTED 上下文触发该任务；
/// - 请求体上限 16KB；token/请求体不写日志。
@MainActor
final class WebhookTriggerServer: ObservableObject {
    static let shared = WebhookTriggerServer()

    @Published private(set) var listening = false
    @Published private(set) var port: UInt16?
    @Published private(set) var error: String?

    nonisolated(unsafe) private var listener: NWListener?
    nonisolated private static let queue = DispatchQueue(label: "me.siwi.Desire.webhook")
    private static let log = Logger(subsystem: "me.siwi.Desire", category: "webhook")
    /// v0.9.28 ④-1：进程内重放缓存（仅 requireTimestamp 任务记录）。
    private var replayGuard = ReplayGuard()
    /// v0.9.29 ③-1：工作流 webhook 单飞/全局并发计数。
    private var webhookRunCounts: [UUID: Int] = [:]
    private var globalWebhookRuns = 0

    private init() {}

    /// 当前 base URL（未监听 = nil）。
    var baseURL: String? {
        guard listening, let port else { return nil }
        return "http://127.0.0.1:\(port)"
    }

    func url(for token: String) -> String? {
        guard let baseURL else { return nil }
        return baseURL + WebhookTriggerCore.hookPath(token: token)
    }

    func workflowURL(for token: String) -> String? {
        guard let baseURL else { return nil }
        return baseURL + WorkflowWebhookCore.hookPath(token: token)
    }

    /// 任务/工作流表变化后调用：有启用的 webhook 任务或工作流就确保监听，否则停掉。
    func reload() {
        let taskWanted = AgentScheduler.shared.tasks.contains {
            $0.isEnabled && $0.trigger?.kind == .webhook
        }
        let workflowWanted = WorkflowStore.shared.workflows.contains { workflow in
            guard let webhook = workflow.webhook, webhook.enabled,
                  WorkflowWebhookCore.normalizedToken(webhook.token) != nil else { return false }
            return WorkflowWebhookCore.preflightFailure(for: workflow) == nil
        }
        if taskWanted || workflowWanted {
            if !listening { start() }
        } else {
            stop()
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        listening = false
        port = nil
    }

    private func start() {
        stop()
        let configured = AppPrefs.defaults.integer(forKey: "tasks.webhook.port")
        let preferred = (1...65_535).contains(configured) ? configured : 8797
        var candidates = [preferred]
        for fallback in [8796, 8795] where fallback != preferred { candidates.append(fallback) }
        for raw in candidates {
            guard let nwPort = NWEndpoint.Port(rawValue: UInt16(raw)) else { continue }
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: nwPort)
            guard let candidate = try? NWListener(using: params) else { continue }
            let boundRaw = UInt16(raw)
            candidate.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    Task { @MainActor in
                        WebhookTriggerServer.shared.noteReady(port: boundRaw)
                    }
                case .failed(let failure):
                    Task { @MainActor in
                        WebhookTriggerServer.shared.noteFailed(port: boundRaw,
                                                              message: failure.localizedDescription)
                    }
                default:
                    break
                }
            }
            candidate.newConnectionHandler = { connection in
                connection.start(queue: Self.queue)
                Self.receive(connection, accumulated: Data())
            }
            listener = candidate
            listening = true
            port = UInt16(raw)
            error = nil
            candidate.start(queue: Self.queue)
            Self.log.info("webhook listener starting on 127.0.0.1:\(raw, privacy: .public)")
            return
        }
        listening = false
        port = nil
        error = "No loopback port available for webhook triggers (tried \(candidates.map(String.init).joined(separator: ", ")))"
    }

    private func noteReady(port readyPort: UInt16) {
        guard self.port == readyPort || !listening else { return }
        listening = true
        port = readyPort
        error = nil
    }

    private func noteFailed(port failedPort: UInt16, message: String) {
        guard port == failedPort else { return }
        listening = false
        port = nil
        error = message
    }

    // MARK: - HTTP（POSIX 队列）

    private nonisolated static func receive(_ connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, isComplete, error in
            var buffer = accumulated
            if let data { buffer.append(data) }
            guard let headRange = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                if buffer.count > 32 * 1024 {
                    respond(connection, status: 400, body: #"{"ok":false,"error":"bad request"}"#)
                } else if error == nil, !isComplete {
                    receive(connection, accumulated: buffer)
                } else {
                    connection.cancel()
                }
                return
            }
            let headData = buffer.subdata(in: buffer.startIndex..<headRange.lowerBound)
            let head = String(data: headData, encoding: .utf8) ?? ""
            let lines = head.components(separatedBy: "\r\n")
            let requestLine = lines.first ?? ""
            let parts = requestLine.split(separator: " ")
            let method = parts.first.map(String.init) ?? ""
            let path = parts.count > 1 ? String(parts[1]) : "/"
            var contentLength = 0
            var contentType = ""
            var signatureHeader = ""
            var timestampHeader = ""
            for line in lines.dropFirst() {
                let lower = line.lowercased()
                if lower.hasPrefix("content-length:") {
                    let value = line.split(separator: ":", maxSplits: 1).last?
                        .trimmingCharacters(in: .whitespaces) ?? ""
                    contentLength = Int(value) ?? 0
                } else if lower.hasPrefix("content-type:") {
                    contentType = line.split(separator: ":", maxSplits: 1).last?
                        .trimmingCharacters(in: .whitespaces) ?? ""
                } else if lower.hasPrefix("x-desire-signature-256:") {
                    signatureHeader = line.split(separator: ":", maxSplits: 1).last?
                        .trimmingCharacters(in: .whitespaces) ?? ""
                } else if lower.hasPrefix("x-desire-timestamp:") {
                    timestampHeader = line.split(separator: ":", maxSplits: 1).last?
                        .trimmingCharacters(in: .whitespaces) ?? ""
                }
            }
            if contentLength > WebhookTriggerCore.bodyLimit {
                respond(connection, status: 413, body: #"{"ok":false,"error":"payload too large"}"#)
                return
            }
            let bodyData = buffer.subdata(in: headRange.upperBound..<buffer.endIndex)
            if bodyData.count < contentLength, error == nil, !isComplete, buffer.count < 32 * 1024 {
                receive(connection, accumulated: buffer)
                return
            }
            let rawBody = Data(bodyData.prefix(max(0, contentLength)))
            let body = String(data: rawBody, encoding: .utf8) ?? ""
            let length = contentLength
            let type = contentType
            let signature = signatureHeader
            let timestamp = timestampHeader
            Task { @MainActor in
                WebhookTriggerServer.shared.handle(
                    connection: connection, method: method, path: path,
                    contentLength: length, contentType: type, body: body,
                    rawBody: rawBody, signature: signature, timestamp: timestamp)
            }
        }
    }

    @MainActor
    private func handle(connection: NWConnection, method: String, path: String,
                        contentLength: Int, contentType: String, body: String,
                        rawBody: Data, signature: String, timestamp: String) {
        let cleanPath = path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? path
        if cleanPath.hasPrefix(WorkflowWebhookCore.pathPrefix) {
            handleWorkflow(connection: connection, method: method, path: path,
                           contentLength: contentLength, rawBody: rawBody)
            return
        }
        var tokens: [String: UUID] = [:]
        for task in AgentScheduler.shared.tasks where task.isEnabled {
            guard let trigger = task.trigger, trigger.kind == .webhook,
                  let raw = trigger.token,
                  let token = WebhookTriggerCore.normalizedToken(raw) else { continue }
            tokens[token] = task.id
        }
        switch WebhookTriggerCore.match(method: method, path: path,
                                        contentLength: contentLength, tokens: tokens) {
        case .methodNotAllowed:
            Self.respond(connection, status: 405, body: #"{"ok":false,"error":"method not allowed"}"#)
        case .notFound, .badRequest:
            Self.respond(connection, status: 404, body: #"{"ok":false,"error":"not found"}"#)
        case .payloadTooLarge:
            Self.respond(connection, status: 413, body: #"{"ok":false,"error":"payload too large"}"#)
        case .task(let id):
            // v0.9.27/v0.9.28 ④-1：有签名密钥时先验签（原始字节 + 可选时间戳），
            // 再查重放缓存；失败 401，不评估条件、不触发、不更新 lastTriggeredAt/节流。
            if let task = AgentScheduler.shared.tasks.first(where: { $0.id == id }),
               let trigger = task.trigger,
               let rawSecret = trigger.signingSecret,
               !rawSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let current = WebhookSignatureCore.normalizedSecret(rawSecret) ?? rawSecret
                var secrets = [current]
                if let previous = trigger.previousSigningSecret,
                   let normalizedPrevious = WebhookSignatureCore.normalizedSecret(previous)
                       ?? (previous.isEmpty ? nil : previous),
                   trigger.previousSecretExpiresAt.map({ Date() <= $0 }) ?? true {
                    if normalizedPrevious != current { secrets.append(normalizedPrevious) }
                }
                let requireTimestamp = trigger.requireTimestamp == true
                let now = Int(Date().timeIntervalSince1970)
                var result = WebhookSignatureCore.VerifyResult.invalidSignature
                for secret in secrets {
                    let attempt = WebhookSignatureCore.verify(
                        header: signature, timestampHeader: timestamp, body: rawBody,
                        secret: secret, now: now, requireTimestamp: requireTimestamp)
                    result = attempt
                    if attempt.isValid { break }
                }
                guard result.isValid else {
                    AgentScheduler.shared.noteSkipReason(
                        taskID: id, reason: result.skipReason ?? "signature-invalid")
                    Self.respond(connection, status: 401, body: WebhookSignatureCore.status401)
                    return
                }
                if requireTimestamp, case .valid(let usedTimestamp?) = result {
                    guard replayGuard.accept(taskID: id, timestamp: usedTimestamp,
                                             signature: signature, now: now) else {
                        AgentScheduler.shared.noteSkipReason(taskID: id, reason: "replay-detected")
                        Self.respond(connection, status: 401, body: WebhookSignatureCore.status401)
                        return
                    }
                }
            }
            if let task = AgentScheduler.shared.tasks.first(where: { $0.id == id }),
               let conditions = task.trigger?.conditions, !conditions.isEmpty {
                let evaluation = TaskConditionCore.evaluateWebhook(
                    conditions: conditions, body: body, contentType: contentType)
                if !evaluation.matched {
                    let detail = evaluation.failures.prefix(2).joined(separator: "; ")
                    AgentScheduler.shared.noteSkipReason(
                        taskID: id, reason: "conditions-unmet" + (detail.isEmpty ? "" : ": " + detail))
                    Self.respond(connection, status: 200,
                                 body: #"{"ok":true,"fired":false,"reason":"conditions-unmet"}"#)
                    return
                }
            }
            let context = WebhookTriggerCore.context(body: body, contentType: contentType)
            let fired = TaskTriggerCenter.shared.fire(
                taskID: id, kind: .webhook, force: false, context: context)
            if fired {
                Self.respond(connection, status: 200, body: #"{"ok":true,"fired":true}"#)
            } else {
                Self.respond(connection, status: 429, body: #"{"ok":false,"reason":"throttled"}"#)
            }
        }
    }

    @MainActor
    private func handleWorkflow(connection: NWConnection, method: String, path: String,
                                contentLength: Int, rawBody: Data) {
        var tokens: [String: UUID] = [:]
        for workflow in WorkflowStore.shared.workflows {
            guard let webhook = workflow.webhook, webhook.enabled,
                  let token = WorkflowWebhookCore.normalizedToken(webhook.token) else { continue }
            guard WorkflowWebhookCore.preflightFailure(for: workflow) == nil else { continue }
            tokens[token] = workflow.id
        }
        switch WorkflowWebhookCore.match(method: method, path: path,
                                         contentLength: contentLength, tokens: tokens) {
        case .methodNotAllowed:
            Self.respond(connection, status: 405,
                         body: #"{"ok":false,"error":"method not allowed"}"#)
        case .notFound:
            Self.respond(connection, status: 404, body: #"{"ok":false,"error":"not found"}"#)
        case .payloadTooLarge:
            Self.respond(connection, status: 413,
                         body: #"{"ok":false,"error":"payload too large"}"#)
        case .workflow(let id):
            guard let workflow = WorkflowStore.shared.workflows.first(where: { $0.id == id }) else {
                Self.respond(connection, status: 404, body: #"{"ok":false,"error":"not found"}"#)
                return
            }
            guard workflow.webhook?.enabled == true else {
                Self.respond(connection, status: 422,
                             body: Self.jsonBody(["ok": false, "error": "workflow webhook is disabled"]))
                return
            }
            if let reason = WorkflowWebhookCore.preflightFailure(for: workflow) {
                Self.respond(connection, status: 422,
                             body: Self.jsonBody(["ok": false, "error": reason]))
                return
            }
            let values: [String: String]
            switch WorkflowWebhookCore.decodePayload(rawBody, workflow: workflow) {
            case .failure(let failure):
                Self.respond(connection, status: 400,
                             body: Self.jsonBody(["ok": false, "error": failure.message]))
                return
            case .success(let resolved):
                values = resolved
            }
            if (webhookRunCounts[id] ?? 0) >= WorkflowWebhookCore.maxConcurrentPerWorkflow
                || globalWebhookRuns >= WorkflowWebhookCore.maxGlobalConcurrent {
                Self.respond(connection, status: 429,
                             body: #"{"ok":false,"error":"workflow busy"}"#)
                return
            }
            webhookRunCounts[id, default: 0] += 1
            globalWebhookRuns += 1
            Self.respond(connection, status: 202,
                         body: Self.jsonBody([
                            "ok": true,
                            "accepted": true,
                            "workflowID": workflow.id.uuidString,
                         ]))
            Task { @MainActor [weak self] in
                defer { self?.finishWorkflowWebhookRun(id) }
                _ = await WorkflowScheduledRunner.run(workflow, trigger: "webhook", inputs: values)
            }
        }
    }

    private func finishWorkflowWebhookRun(_ id: UUID) {
        if let count = webhookRunCounts[id] {
            let next = count - 1
            if next <= 0 { webhookRunCounts.removeValue(forKey: id) }
            else { webhookRunCounts[id] = next }
        }
        globalWebhookRuns = max(0, globalWebhookRuns - 1)
    }

    private nonisolated static func jsonBody(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return #"{"ok":false}"# }
        return text
    }

    private nonisolated static func respond(_ connection: NWConnection, status: Int, body: String) {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 202: reason = "Accepted"
        case 401: reason = "Unauthorized"
        case 404: reason = "Not Found"
        case 405: reason = "Method Not Allowed"
        case 413: reason = "Payload Too Large"
        case 422: reason = "Unprocessable Entity"
        case 429: reason = "Too Many Requests"
        default: reason = "Bad Request"
        }
        let data = Data(body.utf8)
        let head = "HTTP/1.1 \(status) \(reason)\r\n"
            + "Content-Type: application/json\r\n"
            + "Content-Length: \(data.count)\r\n"
            + "Connection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + data,
                        completion: .contentProcessed { _ in connection.cancel() })
    }
}
