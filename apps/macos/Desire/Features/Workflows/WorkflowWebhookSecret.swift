import Foundation

/// AppSecretsVault 中一条工作流 Webhook 签名密钥记录（v0.9.30 ④-1）。
/// 明文只存在 app-secrets-v1 的 `workflowWebhookKeys` 字典里，不进工作流 JSON、
/// 导出/备份/同步模型；元数据只保留 `secretRef` 与短指纹。
/// 新字段全部 Optional + 手写 decodeIfPresent：旧 vault 缺键或旧记录无 previous 均无损。
nonisolated struct WorkflowWebhookSecret: Codable, Equatable, Sendable {
    var current: String
    var previous: String? = nil
    var previousExpiresAt: Date? = nil

    private enum CodingKeys: String, CodingKey {
        case current, previous, previousExpiresAt
    }

    init(current: String, previous: String? = nil, previousExpiresAt: Date? = nil) {
        self.current = current
        self.previous = previous
        self.previousExpiresAt = previousExpiresAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        current = try c.decode(String.self, forKey: .current)
        previous = try c.decodeIfPresent(String.self, forKey: .previous)
        previousExpiresAt = try c.decodeIfPresent(Date.self, forKey: .previousExpiresAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(current, forKey: .current)
        try c.encodeIfPresent(previous, forKey: .previous)
        try c.encodeIfPresent(previousExpiresAt, forKey: .previousExpiresAt)
    }
}
