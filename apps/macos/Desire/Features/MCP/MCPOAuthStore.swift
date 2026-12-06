import Foundation

/// OAuth 令牌的钥匙串存取（每服务器一条 JSON，账号 `mcp-oauth-<uuid>`）。
nonisolated enum MCPOAuthStore {
    static func account(_ id: UUID) -> String {
        "mcp-oauth-\(id.uuidString.lowercased())"
    }

    static func load(_ id: UUID) -> MCPOAuthCore.Tokens? {
        guard let raw = KeychainService.readString(account: account(id)),
              let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(MCPOAuthCore.Tokens.self, from: data)
    }

    static func save(_ tokens: MCPOAuthCore.Tokens, for id: UUID) {
        guard let data = try? JSONEncoder().encode(tokens),
              let raw = String(data: data, encoding: .utf8) else { return }
        KeychainService.write(raw, account: account(id))
    }

    static func delete(_ id: UUID) {
        KeychainService.delete(account: account(id))
    }

    static func exists(_ id: UUID) -> Bool {
        KeychainService.exists(account: account(id))
    }
}
