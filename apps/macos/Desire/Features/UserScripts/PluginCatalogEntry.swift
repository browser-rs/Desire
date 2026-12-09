import Foundation

/// 扩展目录条目（v0.9.7 件 ①-2）。`catalog.json` 是唯一真相；包本身仍以
/// `.msex`/zip 形态存在，安装时重新算哈希并（有签名时）校验 Ed25519。
/// 所有字段 Optional 以外都带默认值，旧/残缺目录解码安全。
struct PluginCatalogEntry: Codable, Identifiable, Sendable {
    var name: String
    var version: String
    var author: String?
    var description: String?
    var homepage: String?
    /// 随包资源名（含扩展名，如 `page-word-count.msex`）。与 downloadURL 二选一。
    var resource: String?
    /// 下载地址；发布目录只接受 https。与 resource 二选一。
    var downloadURL: String?
    /// 包 SHA-256（hex，必填——没有校验和就不允许从目录安装）。
    var sha256: String
    /// Ed25519 签名（base64，对 sha256 摘要字节签名）。远程下载必须提供。
    var signature: String?
    /// 与 signature 配对的公钥（base64）。可放在条目或目录顶层。
    var publicKey: String?
    /// 目录声明的权限（展示用；真值仍以包内 manifest 为准）。
    var permissions: [String]?
    var hostPermissions: [String]?
    var optionalPermissions: [String]?
    var minAppVersion: String?

    var id: String { "\(name)|\(version)" }

    /// 目录安装资格检查（纯逻辑）：公告的必填项是否齐全。
    var isInstallable: Bool {
        let hasSource = (resource?.isEmpty == false) || (downloadURL?.isEmpty == false)
        return hasSource && !sha256.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var isRemote: Bool { downloadURL?.lowercased().hasPrefix("https://") == true }

    /// 远程包必须有签名 + 公钥（本地/随包资源由文件来源与 App 签名兜底）。
    var hasRequiredSignature: Bool {
        guard isRemote else { return true }
        return signature?.isEmpty == false && publicKey?.isEmpty == false
    }
}
