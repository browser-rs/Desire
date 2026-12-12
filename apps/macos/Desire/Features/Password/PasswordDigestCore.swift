import CryptoKit
import Foundation

/// 保存密码的变更检测摘要（v0.9.19 F1，纯逻辑进 harness）。
///
/// 触发点（登录/改密提交）在页面加载后不久，此时**不能读钥匙串**——为一次
/// 普通登录弹一次钥匙串授权不值得（旧实现因此干脆不比较，把每次重新登录
/// 都当成"密码变了"）。这里在保存/读取密码时留一份加本地 pepper 的摘要：
/// 提交时只算摘要比对，元数据即可判定"是不是同一条密码"。
nonisolated enum PasswordDigestCore {
    /// SHA-256(pepper | domain | username | password) 的十六进制。
    /// 域名与用户名参与摘要，摘要不能跨站点搬运；`\u{1F}` 作分隔符避免
    /// 拼接歧义（域名/用户名/密码都可能含任意字符）。
    static func digest(domain: String, username: String, password: String,
                       pepper: String) -> String {
        let material = "\(pepper)\u{1F}\(domain.lowercased())\u{1F}\(username)\u{1F}\(password)"
        let hash = SHA256.hash(data: Data(material.utf8))
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}
