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
final class LocalProxy {
    static let shared = LocalProxy()

    private var service: SidecarClient.Service?
    private(set) var port: Int?
    private(set) var requests: Int = 0
    private(set) var blocked: Int = 0
    private(set) var mocked: Int = 0
    private(set) var ledger: [String: Int] = [:]
    /// HTTPS 检查看到的 URL（最近的在前，上限 50）。
    private(set) var recentURLs: [String] = []
    private(set) var lastError: String?

    var isRunning: Bool { service != nil }

    /// 按当前设置（重）启动；关闭/不支持时停掉并把 WebKit 恢复成直连或用户代理。
    func reload() async {
        await stop()
        lastError = nil
        let settings = LocalProxyStore.load()
        guard settings.isActive,
              await SidecarClient.info()?.supports("proxy") == true else { return }
        var args = settings.payload
        let upstream = ProxyEnvironment.current
        if upstream.isValid {
            args["upstream"] = [
                "kind": upstream.kind.rawValue,
                "host": upstream.trimmedHost,
                "port": upstream.port,
            ]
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
            ],
        ]
        if let lastError {
            status["error"] = lastError
        }
        return status
    }

    private func handle(event: String, data: [String: Any]) {
        guard event == "request" else { return }
        requests += 1
        if (data["blocked"] as? Bool) == true {
            blocked += 1
        }
        if (data["mocked"] as? Bool) == true {
            mocked += 1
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
