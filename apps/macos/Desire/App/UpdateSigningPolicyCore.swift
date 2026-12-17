import Foundation

/// 应用内更新的签名身份策略（v0.9.37 补充）。
///
/// 原因：发布包长期使用自签 `Desire Local Signing`（无 Apple Team ID）。
/// macOS Keychain 的 partition 校验对无 Team ID 的应用按 cdhash 绑定，每次
/// 更新后首次读 `app-secrets-v1` 都会要求输入一次登录密码；「始终允许」也只
/// 记录当次 cdhash。迁移到 Apple 签发的 Team 证书后，升级路径还要跨过一次
/// 「自签运行中 → Apple 签名新包」的身份切换。
///
/// 规则：
/// - 同一张叶子证书：接受（保持原行为，自签包也能升级）。
/// - 双方带 Apple Team ID 且相同：接受（Apple 证书续期/轮换同 Team 仍可升级）。
/// - 运行中是旧自签叶子、新包是绑定 Team 的 Apple 签名：接受（一次性过渡）。
/// - 运行中已切到 Apple Team、回滚到旧自签叶子：接受（保留上一版备份）。
/// - 其余一律拒绝，错误文案保持 `updated app was signed by a different identity`。
nonisolated enum UpdateSigningPolicyCore {
    struct Identity: Equatable, Sendable {
        var identifier: String
        var leafSHA256: String?
        var teamIdentifier: String?

        init(identifier: String, leafSHA256: String? = nil,
             teamIdentifier: String? = nil) {
            self.identifier = identifier
            self.leafSHA256 = leafSHA256
            self.teamIdentifier = teamIdentifier
        }
    }

    enum Decision: Equatable, Sendable {
        case accept(reason: String)
        case reject(message: String)

        var accepted: Bool {
            if case .accept = self { return true }
            return false
        }

        var reason: String? {
            if case .accept(let reason) = self { return reason }
            return nil
        }

        var rejectMessage: String? {
            if case .reject(let message) = self { return message }
            return nil
        }
    }

    /// 当前发布 Team；Apple 签发的更新包必须绑定它（自签证书无法伪造这个字段）。
    static let transitionTeamIdentifier = "F8JZTX6J52"
    /// 旧自签发布证书叶子 DER 的 SHA-256（公开证书指纹，只用于兼容升级/回滚）。
    static let legacySelfSignedLeafSHA256 = "7dee3410d9e3d744e30390e11c0206f6cf12f00b5418dbe8664f57d3c6a88465"

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func evaluate(running: Identity,
                         incoming: Identity) -> Decision {
        let runningIdentifier = nonEmpty(running.identifier)
        let incomingIdentifier = nonEmpty(incoming.identifier)
        guard let runningIdentifier, runningIdentifier == incomingIdentifier else {
            return .reject(message: "updated app was signed by a different identity")
        }
        let runningLeaf = nonEmpty(running.leafSHA256)?.lowercased()
        let incomingLeaf = nonEmpty(incoming.leafSHA256)?.lowercased()
        if let runningLeaf, let incomingLeaf, runningLeaf == incomingLeaf {
            return .accept(reason: "same-certificate")
        }
        let runningTeam = nonEmpty(running.teamIdentifier)
        let incomingTeam = nonEmpty(incoming.teamIdentifier)
        if let runningTeam, let incomingTeam, runningTeam == incomingTeam {
            return .accept(reason: "same-team")
        }
        if runningTeam == nil, runningLeaf == legacySelfSignedLeafSHA256,
           incomingTeam == transitionTeamIdentifier {
            return .accept(reason: "apple-team-transition")
        }
        if runningTeam == transitionTeamIdentifier, incomingTeam == nil,
           incomingLeaf == legacySelfSignedLeafSHA256 {
            return .accept(reason: "legacy-rollback")
        }
        return .reject(message: "updated app was signed by a different identity")
    }
}
