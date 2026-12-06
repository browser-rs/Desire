import Foundation

/// 本地代理（批 3a）的设置：节流预设 + 主机规则。
///
/// 只描述"要什么"；真正跑代理的是 Rust 扩展 `desire-tools proxy`（`LocalProxy` 控制）。
/// 纯逻辑，harness 可测。
nonisolated struct LocalProxySettings: Codable, Equatable {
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

    var enabled: Bool = false
    var preset: Preset = .off
    var customBytesPerSecond: Int = 500_000
    var customLatencyMs: Int = 100
    var blockHosts: [String] = []
    var allowHosts: [String] = []

    var bytesPerSecond: Int {
        preset == .custom ? max(0, customBytesPerSecond) : preset.bytesPerSecond
    }

    var latencyMs: Int {
        preset == .custom ? max(0, customLatencyMs) : preset.latencyMs
    }

    /// 要真的跑代理：开启且选了非 off 的档位。
    var isActive: Bool { enabled && preset != .off }

    /// 传给 `desire-tools proxy` 的参数（不含上游——上游由调用方按用户代理设置补）。
    var payload: [String: Any] {
        var payload: [String: Any] = [
            "throttle": ["bytesPerSecond": bytesPerSecond, "latencyMs": latencyMs],
        ]
        if !blockHosts.isEmpty || !allowHosts.isEmpty {
            payload["rules"] = ["blockHosts": blockHosts, "allowHosts": allowHosts]
        }
        return payload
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
