import Foundation

/// MCP stdio 子进程的环境构造（v0.8.97）。
///
/// 默认只给最小集合：第三方 MCP 服务器拿不到应用环境里的 API Key、令牌、
/// 代理口令等；`inheritAll`（存量服务器的默认）保留旧行为，显式传的
/// `overrides` 始终生效。纯逻辑，harness 可测。
nonisolated enum MCPEnvironment {
    /// 进程启动与本地化需要的最小变量；`LC_*` 整族放行。
    static let allowlist: Set<String> = [
        "PATH", "HOME", "TMPDIR", "USER", "SHELL", "LANG", "TERM",
    ]

    static func build(parent: [String: String],
                      overrides: [String: String] = [:],
                      inheritAll: Bool) -> [String: String] {
        var environment: [String: String]
        if inheritAll {
            environment = parent
        } else {
            environment = parent.filter { key, _ in
                allowlist.contains(key) || key.hasPrefix("LC_")
            }
        }
        for (key, value) in overrides {
            environment[key] = value
        }
        return environment
    }
}
