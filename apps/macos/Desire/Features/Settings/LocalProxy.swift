import Combine
import Foundation

/// URLSession 侧读取的本地代理端点（LocalProxy 起停时更新）。
/// 非 MainActor：下载/更新检查在后台线程创建 `URLSessionConfiguration`。
nonisolated enum LocalProxyEndpoint {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var port: Int?

    static var current: Int? {
        lock.lock()
        defer { lock.unlock() }
        return port
    }

    static func set(_ value: Int?) {
        lock.lock()
        defer { lock.unlock() }
        port = value
    }
}

extension Notification.Name {
    /// 本地代理起停：URLSession 持有方（下载）据此重建会话。
    static let localProxyDidChange = Notification.Name("desire.localProxyDidChange")
}

/// 本地代理（批 3a/3b）的控制器：起停 Rust 服务、把端口套到 WebKit、维护流量账本。
///
/// 3a = 节流 + 主机规则 + 账本；3b = HTTPS 检查（本地 CA + TLS 终止 →
/// 响应 mock、请求头改写、URL 级日志）。检查默认关，CA 私钥只在钥匙串里。
@MainActor
final class LocalProxy: ObservableObject {
    static let shared = LocalProxy()

    private var service: SidecarClient.Service?
    private(set) var port: Int?
    @Published private(set) var requests: Int = 0
    @Published private(set) var blocked: Int = 0
    @Published private(set) var mocked: Int = 0
    @Published private(set) var ledger: [String: Int] = [:]
    /// HTTPS 检查看到的 URL（最近的在前，上限 50）。
    @Published private(set) var recentURLs: [String] = []
    /// 最近请求事件（检查器用；最近的在前，上限 200）。
    @Published private(set) var events: [ProxyEvent] = []
    /// 命中断点、等待决策的请求（v0.8.100）。
    @Published private(set) var pendingBreakpoints: [PendingBreakpoint] = []
    /// DoH 运行计数（v0.9.10）：不记录查询域名，只记回退/失败次数。
    @Published private(set) var dnsQueries: Int = 0
    @Published private(set) var dnsFallbacks: Int = 0
    @Published private(set) var dnsFailures: Int = 0
    @Published private(set) var dohLastError: String?
    private(set) var lastError: String?

    var isRunning: Bool { service != nil }

    /// 按当前设置（重）启动；关闭/不支持时停掉并把 WebKit 恢复成直连或用户代理。
    func reload() async {
        await stop()
        lastError = nil
        dohLastError = nil
        let settings = LocalProxyStore.load()
        guard settings.isActive,
              await SidecarClient.info()?.supports("proxy") == true else { return }
        var args = settings.payload
        let upstream = ProxyEnvironment.current
        if upstream.isValid {
            var upstreamArgs: [String: Any] = [
                "kind": upstream.kind.rawValue,
                "host": upstream.trimmedHost,
                "port": upstream.port,
            ]
            let username = upstream.username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !username.isEmpty {
                upstreamArgs["username"] = username
                if let password = await Task.detached(operation: {
                    ProxyCredentialsStore.password
                }).value {
                    upstreamArgs["password"] = password
                }
            }
            args["upstream"] = upstreamArgs
        }
        if settings.httpsInspection {
            if let ca = MitmCAStore.load() {
                args["mitm"] = settings.mitmPayload(certPem: ca.certPem, keyPem: ca.keyPem)
            } else {
                lastError = "HTTPS inspection is on but the local CA is missing. Create it in Settings › Network."
            }
        }
        do {
            let service = try await SidecarClient.startService("proxy", args: args, timeout: 20) {
                [weak self] name, data in
                Task { @MainActor [weak self] in self?.handle(event: name, data: data) }
            }
            self.service = service
            self.port = service.port
            LocalProxyEndpoint.set(service.port)
            ProxyEnvironment.invalidateSession()
            NotificationCenter.default.post(name: .localProxyDidChange, object: nil)
        } catch {
            self.service = nil
            self.port = nil
            LocalProxyEndpoint.set(nil)
            ProxyEnvironment.invalidateSession()
            NotificationCenter.default.post(name: .localProxyDidChange, object: nil)
            self.lastError = "\(error)"
        }
        ProxyWebStores.applyAll()
    }

    func stop() async {
        service?.stop()
        service = nil
        port = nil
        LocalProxyEndpoint.set(nil)
        ProxyEnvironment.invalidateSession()
        NotificationCenter.default.post(name: .localProxyDidChange, object: nil)
        ProxyWebStores.applyAll()
    }

    func update(_ settings: LocalProxySettings) async {
        LocalProxyStore.save(settings)
        await reload()
    }

    /// 响应式栏的快捷入口：选档位即开关（off = 关）。
    func apply(preset: LocalProxySettings.Preset) async {
        var settings = LocalProxyStore.load()
        settings.preset = preset
        settings.enabled = preset != .off
        await update(settings)
    }

    func resetCounters() {
        requests = 0
        blocked = 0
        mocked = 0
        ledger = [:]
        recentURLs = []
        events = []
        pendingBreakpoints = []
    }

    func status() -> [String: Any] {
        let settings = LocalProxyStore.load()
        var status: [String: Any] = [
            "running": isRunning,
            "port": port ?? 0,
            "requests": requests,
            "blocked": blocked,
            "mocked": mocked,
            "hosts": ledger,
            "urls": recentURLs,
            "events": events.prefix(50).map(\.jsonObject),
            "breakpoints": pendingBreakpoints.map(\.jsonObject),
            "settings": [
                "enabled": settings.enabled,
                "preset": settings.preset.rawValue,
                "bytesPerSecond": settings.bytesPerSecond,
                "latencyMs": settings.latencyMs,
                "throttleHosts": settings.throttleHosts,
                "blockHosts": settings.blockHosts,
                "allowHosts": settings.allowHosts,
                "httpsInspection": settings.httpsInspection,
                "mitmHosts": settings.mitmHosts,
                "mitmExcludeHosts": settings.mitmExcludeHosts,
                "mocks": settings.mocks.count,
                "requestHeaders": settings.requestHeaders.count,
                "breakpoints": settings.breakpoints.count,
                "secureDNS": settings.secureDNS.rawValue,
                "customDoHURL": settings.customDoHURL,
                "dohConfigured": settings.dohConfigured,
            ],
            "dohActive": settings.dohConfigured && isRunning,
            "secureDNS": settings.secureDNS.rawValue,
            "customDoHURL": settings.customDoHURL,
            "dohConfigured": settings.dohConfigured,
            "dnsQueries": dnsQueries,
            "dnsFallbacks": dnsFallbacks,
            "dnsFailures": dnsFailures,
        ]
        if let lastError {
            status["error"] = lastError
        }
        if let dohLastError {
            status["dohError"] = dohLastError
        }
        return status
    }

    /// 断点决策（v0.8.100）：id 由 Rust 分配；动作 allow|block|mock|modify。
    /// v0.9.0 件 6：modify 可带 requestBody / responseBody（整体替换；请求体只对
    /// Fixed ≤ 64KB 的请求生效，chunked/超大体的替换会被服务端忽略）。
    func resolveBreakpoint(id: Int, action: String,
                           status: Int = 200, body: String = "{}",
                           requestBody: String? = nil, responseBody: String? = nil) {
        var control: [String: Any] = [
            "control": "resolveBreakpoint",
            "id": id,
            "action": action,
            "status": status,
            "contentType": "application/json",
            "body": body,
        ]
        if let requestBody { control["requestBody"] = requestBody }
        if let responseBody { control["responseBody"] = responseBody }
        service?.send(control)
        pendingBreakpoints.removeAll { $0.id == id }
    }

    private func handle(event: String, data: [String: Any]) {
        if event == "dns" {
            let state = data["status"] as? String ?? ""
            if state == "ok" {
                dnsQueries += 1
            } else if state == "fallback" {
                dnsFallbacks += 1
                dohLastError = "DoH failed; this request used system DNS."
            } else if state == "failed" {
                dnsFailures += 1
                dohLastError = data["message"] as? String ?? "DoH lookup failed"
            }
            return
        }
        if event == "breakpoint" {
            let id = (data["id"] as? NSNumber)?.intValue ?? 0
            guard id > 0 else { return }
            let pending = PendingBreakpoint(
                id: id,
                host: data["host"] as? String ?? "",
                method: data["method"] as? String ?? "",
                url: data["url"] as? String ?? "",
                headers: data["headers"] as? String ?? "",
                requestBody: data["requestBody"] as? String ?? "",
                requestBodyTruncated: data["requestBodyTruncated"] as? Bool ?? false,
                at: Date())
            pendingBreakpoints.removeAll { $0.id == id }
            pendingBreakpoints.insert(pending, at: 0)
            // 服务端 30 秒后自动放行；UI 同步移除，避免一条永远挂着的卡片。
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 31_000_000_000)
                self?.pendingBreakpoints.removeAll { $0.id == id }
            }
            return
        }
        guard event == "request" else { return }
        requests += 1
        if (data["blocked"] as? Bool) == true {
            blocked += 1
        }
        if (data["mocked"] as? Bool) == true {
            mocked += 1
        }
        let event = ProxyEvent(
            at: Date(),
            host: data["host"] as? String ?? "",
            kind: data["kind"] as? String ?? "",
            method: data["method"] as? String ?? "",
            status: (data["status"] as? NSNumber)?.intValue ?? 0,
            bytesIn: (data["bytesIn"] as? NSNumber)?.intValue ?? 0,
            bytesOut: (data["bytesOut"] as? NSNumber)?.intValue ?? 0,
            ms: (data["ms"] as? NSNumber)?.intValue ?? 0,
            blocked: (data["blocked"] as? Bool) == true,
            url: data["url"] as? String,
            mocked: (data["mocked"] as? Bool) == true,
            requestHeaders: data["requestHeaders"] as? String,
            requestBody: data["requestBody"] as? String,
            responseBody: data["responseBody"] as? String,
            bodyTruncated: (data["bodyTruncated"] as? Bool) == true)
        events.insert(event, at: 0)
        if events.count > 200 {
            events.removeLast(events.count - 200)
        }
        if let url = data["url"] as? String, !url.isEmpty {
            recentURLs.insert(url, at: 0)
            if recentURLs.count > 50 {
                recentURLs.removeLast(recentURLs.count - 50)
            }
        }
        let host = data["host"] as? String ?? ""
        guard !host.isEmpty else { return }
        let bytes = (data["bytesIn"] as? Int ?? 0) + (data["bytesOut"] as? Int ?? 0)
        ledger[host, default: 0] += bytes
    }
}
