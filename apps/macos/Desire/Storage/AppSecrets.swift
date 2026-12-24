import Foundation

/// `AppSecretsVault` 的单条目内容（Foundation-only，进纯逻辑单测）。
///
/// - `aiKeys`：AI 档案 Key，按 Keychain account 字符串索引；
/// - `aiChecked`：已迁移/显式删除过的账号——区分"没迁移过"与"确认没有 Key"，
///   否则先建好的 app vault 会把旧 AI Key 误判为已删除；
/// - `sync`：同步的主密钥/access/refresh；
/// - `workflowWebhookKeys`：工作流 Webhook 签名密钥，按稳定随机 secretRef 索引
///   （v0.9.30 ④-1）。可选 + 手写 decodeIfPresent：旧 vault 缺键无损。
/// - `dppSigningKey`：DPP 适配器本机 Ed25519 发布者签名私钥（raw 32 字节 base64；
///   v0.9.53 F-24）。可选 + 手写 decodeIfPresent：旧 vault 缺键无损。永不进备份、
///   同步、日志或导出包；仅本机使用。
nonisolated struct AppSecrets: Codable {
    var aiKeys: [String: String] = [:]
    var aiChecked: Set<String> = []
    var sync: SyncSecretBundle = .init()
    var workflowWebhookKeys: [String: WorkflowWebhookSecret]? = nil
    var dppSigningKey: String? = nil

    private enum CodingKeys: String, CodingKey {
        case aiKeys, aiChecked, sync, workflowWebhookKeys, dppSigningKey
    }

    init(aiKeys: [String: String] = [:], aiChecked: Set<String> = [],
         sync: SyncSecretBundle = .init(),
         workflowWebhookKeys: [String: WorkflowWebhookSecret]? = nil,
         dppSigningKey: String? = nil) {
        self.aiKeys = aiKeys
        self.aiChecked = aiChecked
        self.sync = sync
        self.workflowWebhookKeys = workflowWebhookKeys
        self.dppSigningKey = dppSigningKey
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        aiKeys = try c.decodeIfPresent([String: String].self, forKey: .aiKeys) ?? [:]
        aiChecked = try c.decodeIfPresent(Set<String>.self, forKey: .aiChecked) ?? []
        sync = try c.decodeIfPresent(SyncSecretBundle.self, forKey: .sync) ?? SyncSecretBundle()
        workflowWebhookKeys = try c.decodeIfPresent([String: WorkflowWebhookSecret].self,
                                                    forKey: .workflowWebhookKeys)
        dppSigningKey = try c.decodeIfPresent(String.self, forKey: .dppSigningKey)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(aiKeys, forKey: .aiKeys)
        try c.encode(aiChecked, forKey: .aiChecked)
        try c.encode(sync, forKey: .sync)
        try c.encodeIfPresent(workflowWebhookKeys, forKey: .workflowWebhookKeys)
        try c.encodeIfPresent(dppSigningKey, forKey: .dppSigningKey)
    }

    var isEmpty: Bool {
        aiKeys.isEmpty && sync.isEmpty && (workflowWebhookKeys?.isEmpty ?? true)
            && (dppSigningKey?.isEmpty ?? true)
    }
}
