import Foundation

/// MCP 服务器的 Bearer / OAuth 令牌（v0.8.99）：只进钥匙串，不进 mcp-servers.json。
///
/// 此前 `MCPServer.authToken` 随 `servers` 明文落盘；现在模型不再持久化它，
/// 旧配置里的 token 在启动时迁移进钥匙串并从配置文件清掉。
nonisolated enum MCPTokenStore {
    static func account(_ id: UUID) -> String {
        "mcp-token-\(id.uuidString.lowercased())"
    }

    static func token(for id: UUID) -> String? {
        KeychainService.readString(account: account(id))
    }

    static func save(_ token: String, for id: UUID) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete(for: id)
        } else {
            KeychainService.write(trimmed, account: account(id))
        }
    }

    static func delete(for id: UUID) {
        KeychainService.delete(account: account(id))
    }

    static func exists(for id: UUID) -> Bool {
        KeychainService.exists(account: account(id))
    }
}
