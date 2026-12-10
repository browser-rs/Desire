import Foundation

/// 本地代理（批 3a/3b）的设置：节流预设 + 主机规则 + HTTPS 检查。
///
/// 只描述"要什么"；真正跑代理的是 Rust 扩展 `desire-tools proxy`（`LocalProxy` 控制）。
/// 纯逻辑（不碰钥匙串 / Security），harness 可测。
nonisolated struct LocalProxySettings: Codable, Equatable {
    /// DNS over HTTPS（v0.9.10）：只对经本地代理的流量生效。
    enum SecureDNS: String, Codable, CaseIterable {
        case system
        case cloudflare
        case quad9
        case google
        case custom

        var title: String {
            switch self {
            case .system: return String(localized: "System DNS")
            case .cloudflare: return "Cloudflare"
            case .quad9: return "Quad9"
            case .google: return "Google"
            case .custom: return String(localized: "Custom DoH…")
            }
        }
    }

    enum Preset: String, Codable, CaseIterable {
        case off
        case slow3G
        case fast3G
        case wifi
        case custom

        /// 预设带宽（字节/秒，0 = 不限速）。
        var bytesPerSecond: Int {
            switch self {
            case .off, .custom: 0
            case .slow3G: 50_000       // ≈ 400 kbps
            case .fast3G: 200_000      // ≈ 1.6 Mbps
            case .wifi: 3_750_000      // ≈ 30 Mbps
            }
        }

        /// 预设单程延迟（毫秒）。
        var latencyMs: Int {
            switch self {
            case .off, .custom: 0
            case .slow3G: 400
            case .fast3G: 150
            case .wifi: 20
            }
        }
    }

    /// HTTPS 检查的响应 mock（URL 包含即命中；不碰源站）。
    struct MockRule: Codable, Equatable, Identifiable {
        var id = UUID()
        var urlContains: String = ""
        var status: Int = 200
        var contentType: String = "application/json"
        var body: String = ""
    }

    /// HTTPS 检查的请求头覆盖（同名覆盖，不存在则追加）。
    struct HeaderRule: Codable, Equatable, Identifiable {
        var id = UUID()
        var name: String = ""
        var value: String = ""
    }

    /// URL 断点（v0.8.100）：URL 包含 pattern 时挂起，等 UI/Agent 决策。
    struct BreakpointRule: Codable, Equatable, Identifiable {
        var id = UUID()
        var pattern: String = ""
        var methods: [String] = []
    }

    var enabled: Bool = false
    var preset: Preset = .off
    var customBytesPerSecond: Int = 500_000
    var customLatencyMs: Int = 100
    /// 只对这些主机限速（空 = 全部；相等或子域后缀）。
    var throttleHosts: [String] = []
    var blockHosts: [String] = []
    var allowHosts: [String] = []
    /// HTTPS 检查（MITM）：默认关；开启前必须有本地 CA 并被系统信任。
    var httpsInspection: Bool = false
    /// 只检查这些主机（空 = 全部）。
    var mitmHosts: [String] = []
    /// 这些主机不检查（直接隧道；证书固定 / WebSocket 站点用）。
    var mitmExcludeHosts: [String] = []
    var mocks: [MockRule] = []
    var requestHeaders: [HeaderRule] = []
    var breakpoints: [BreakpointRule] = []
    /// DoH：默认系统 DNS；只有经本地代理的流量走 DoH。
    var secureDNS: SecureDNS = .system
    /// custom provider 的 DoH endpoint（必须 https）。
    var customDoHURL: String = ""

    init(enabled: Bool = false,
         preset: Preset = .off,
         customBytesPerSecond: Int = 500_000,
         customLatencyMs: Int = 100,
         throttleHosts: [String] = [],
         blockHosts: [String] = [],
         allowHosts: [String] = [],
         httpsInspection: Bool = false,
         mitmHosts: [String] = [],
         mitmExcludeHosts: [String] = [],
         mocks: [MockRule] = [],
         requestHeaders: [HeaderRule] = [],
         breakpoints: [BreakpointRule] = [],
         secureDNS: SecureDNS = .system,
         customDoHURL: String = "") {
        self.enabled = enabled
        self.preset = preset
        self.customBytesPerSecond = customBytesPerSecond
        self.customLatencyMs = customLatencyMs
        self.throttleHosts = throttleHosts
        self.blockHosts = blockHosts
        self.allowHosts = allowHosts
        self.httpsInspection = httpsInspection
        self.mitmHosts = mitmHosts
        self.mitmExcludeHosts = mitmExcludeHosts
        self.mocks = mocks
        self.requestHeaders = requestHeaders
        self.breakpoints = breakpoints
        self.secureDNS = secureDNS
        self.customDoHURL = customDoHURL
    }

    /// 旧版本存下的 JSON 没有 3b 的键——缺的键按默认值补，别让整份设置解码失败。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        preset = try container.decodeIfPresent(Preset.self, forKey: .preset) ?? .off
        customBytesPerSecond = try container.decodeIfPresent(Int.self, forKey: .customBytesPerSecond) ?? 500_000
        customLatencyMs = try container.decodeIfPresent(Int.self, forKey: .customLatencyMs) ?? 100
        throttleHosts = try container.decodeIfPresent([String].self, forKey: .throttleHosts) ?? []
        blockHosts = try container.decodeIfPresent([String].self, forKey: .blockHosts) ?? []
        allowHosts = try container.decodeIfPresent([String].self, forKey: .allowHosts) ?? []
        httpsInspection = try container.decodeIfPresent(Bool.self, forKey: .httpsInspection) ?? false
        mitmHosts = try container.decodeIfPresent([String].self, forKey: .mitmHosts) ?? []
        mitmExcludeHosts = try container.decodeIfPresent([String].self, forKey: .mitmExcludeHosts) ?? []
        mocks = try container.decodeIfPresent([MockRule].self, forKey: .mocks) ?? []
        requestHeaders = try container.decodeIfPresent([HeaderRule].self, forKey: .requestHeaders) ?? []
        breakpoints = try container.decodeIfPresent([BreakpointRule].self, forKey: .breakpoints) ?? []
        secureDNS = try container.decodeIfPresent(SecureDNS.self, forKey: .secureDNS) ?? .system
        customDoHURL = try container.decodeIfPresent(String.self, forKey: .customDoHURL) ?? ""
    }

    var bytesPerSecond: Int {
        preset == .custom ? max(0, customBytesPerSecond) : preset.bytesPerSecond
    }

    var latencyMs: Int {
        preset == .custom ? max(0, customLatencyMs) : preset.latencyMs
    }

    /// DoH 配置是否完整（custom 必须有 https URL）。
    var dohConfigured: Bool {
        switch secureDNS {
        case .system: return false
        case .cloudflare, .quad9, .google: return true
        case .custom:
            let raw = customDoHURL.trimmingCharacters(in: .whitespacesAndNewlines)
            return URL(string: raw)?.scheme?.lowercased() == "https"
        }
    }

    /// 要真的跑代理：开启且选了非 off 的档位，或开了 DoH。
    var isActive: Bool { enabled && (preset != .off || dohConfigured) }

    /// 传给 `desire-tools proxy` 的参数（不含上游与 MITM——那两项由调用方补）。
    var payload: [String: Any] {
        var throttle: [String: Any] = ["bytesPerSecond": bytesPerSecond, "latencyMs": latencyMs]
        if !throttleHosts.isEmpty {
            throttle["hosts"] = throttleHosts
        }
        var payload: [String: Any] = ["throttle": throttle]
        if !blockHosts.isEmpty || !allowHosts.isEmpty {
            payload["rules"] = ["blockHosts": blockHosts, "allowHosts": allowHosts]
        }
        if dohConfigured {
            var dns: [String: Any] = [
                "mode": "doh",
                "provider": secureDNS.rawValue,
                "timeoutMs": 5_000,
                "fallbackToSystem": true,
            ]
            if secureDNS == .custom {
                dns["url"] = customDoHURL.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            payload["dns"] = dns
        }
        return payload
    }

    /// HTTPS 检查参数（CA 由调用方从钥匙串取）。
    func mitmPayload(certPem: String, keyPem: String) -> [String: Any] {
        var mitm: [String: Any] = ["certPem": certPem, "keyPem": keyPem]
        if !mitmHosts.isEmpty {
            mitm["hosts"] = mitmHosts
        }
        if !mitmExcludeHosts.isEmpty {
            mitm["excludeHosts"] = mitmExcludeHosts
        }
        if !mocks.isEmpty {
            mitm["mocks"] = mocks.map { rule in
                [
                    "urlContains": rule.urlContains,
                    "status": rule.status,
                    "contentType": rule.contentType,
                    "body": rule.body,
                ]
            }
        }
        if !requestHeaders.isEmpty {
            mitm["requestHeaders"] = requestHeaders.map { rule in
                ["name": rule.name, "value": rule.value]
            }
        }
        if !breakpoints.isEmpty {
            mitm["breakpoints"] = breakpoints.map { rule in
                ["pattern": rule.pattern, "methods": rule.methods]
            }
        }
        return mitm
    }
}

/// 本地代理设置的读写（偏好键 `localProxy.settings`）。
nonisolated enum LocalProxyStore {
    static let key = "localProxy.settings"

    static func load() -> LocalProxySettings {
        guard let raw = AppPrefs.defaults.string(forKey: key),
              let data = raw.data(using: .utf8),
              let settings = try? JSONDecoder().decode(LocalProxySettings.self, from: data) else {
            return LocalProxySettings()
        }
        return settings
    }

    static func save(_ settings: LocalProxySettings) {
        let data = (try? JSONEncoder().encode(settings)) ?? Data()
        AppPrefs.defaults.set(String(data: data, encoding: .utf8) ?? "", forKey: key)
    }
}
