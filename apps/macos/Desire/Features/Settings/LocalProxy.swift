import Foundation

/// 本地代理（批 3a）的控制器：起停 Rust 服务、把端口套到 WebKit、维护流量账本。
///
/// 只做"节流 + 主机规则 + 账本"；响应 mock / 请求头改写需要 MITM，不在这一批。
@MainActor
final class LocalProxy {
    static let shared = LocalProxy()

    private var service: SidecarClient.Service?
    private(set) var port: Int?
    private(set) var requests: Int = 0
    private(set) var blocked: Int = 0
    private(set) var ledger: [String: Int] = [:]
    private(set) var lastError: String?

    var isRunning: Bool { service != nil }

    /// 按当前设置（重）启动；关闭/不支持时停掉并把 WebKit 恢复成直连或用户代理。
    func reload() async {
        await stop()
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
        do {
            let service = try await SidecarClient.startService("proxy", args: args, timeout: 20) {
                [weak self] name, data in
                Task { @MainActor [weak self] in self?.handle(event: name, data: data) }
            }
            self.service = service
            self.port = service.port
            self.lastError = nil
        } catch {
            self.service = nil
            self.port = nil
            self.lastError = "\(error)"
        }
        ProxyWebStores.applyAll()
    }

    func stop() async {
        service?.stop()
        service = nil
        port = nil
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
        ledger = [:]
    }

    func status() -> [String: Any] {
        let settings = LocalProxyStore.load()
        var status: [String: Any] = [
            "running": isRunning,
            "port": port ?? 0,
            "requests": requests,
            "blocked": blocked,
            "hosts": ledger,
            "settings": [
                "enabled": settings.enabled,
                "preset": settings.preset.rawValue,
                "bytesPerSecond": settings.bytesPerSecond,
                "latencyMs": settings.latencyMs,
                "blockHosts": settings.blockHosts,
                "allowHosts": settings.allowHosts,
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
        let host = data["host"] as? String ?? ""
        guard !host.isEmpty else { return }
        let bytes = (data["bytesIn"] as? Int ?? 0) + (data["bytesOut"] as? Int ?? 0)
        ledger[host, default: 0] += bytes
    }
}
