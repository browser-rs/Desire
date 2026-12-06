import Foundation
import Security

/// 本地 HTTPS 检查用的 CA（批 3b）：证书公开，私钥只进钥匙串。
///
/// 由 Rust 扩展 `mitm-ca` 生成（rcgen），Swift 只负责存取与"系统信任"开关。
nonisolated struct MitmCA: Codable, Equatable {
    var certPem: String
    var keyPem: String

    /// PEM → DER（信任设置接口只收 `SecCertificate`）。
    var certificateDER: Data? {
        let base64 = certPem
            .split(separator: "\n")
            .filter { !$0.hasPrefix("-----") }
            .joined()
        return Data(base64Encoded: base64)
    }

    func certificate() -> SecCertificate? {
        guard let der = certificateDER else { return nil }
        return SecCertificateCreateWithData(nil, der as CFData)
    }
}

/// CA 的存取（钥匙串账号 `mitm-ca-v1`）与系统信任状态。
///
/// 安装/移除信任会弹一次系统授权窗——只在用户点按对应按钮时调用，
/// 绝不放启动路径，也不在测试里自动触发。
nonisolated enum MitmCAStore {
    static let account = "mitm-ca-v1"

    static func load() -> MitmCA? {
        guard let raw = KeychainService.readString(account: account),
              let data = raw.data(using: .utf8),
              let ca = try? JSONDecoder().decode(MitmCA.self, from: data) else {
            return nil
        }
        return ca
    }

    static func save(_ ca: MitmCA) {
        guard let data = try? JSONEncoder().encode(ca),
              let raw = String(data: data, encoding: .utf8) else { return }
        KeychainService.write(raw, account: account)
    }

    static func delete() {
        KeychainService.delete(account: account)
    }

    /// 生成并存入钥匙串（`desire-tools mitm-ca`，一次性命令）。
    static func generate() async throws -> MitmCA {
        let result = try await SidecarClient.run("mitm-ca", timeout: 30)
        guard let cert = result["certPem"] as? String,
              let key = result["keyPem"] as? String,
              !cert.isEmpty, !key.isEmpty else {
            throw SidecarClient.Failure.protocolViolation("mitm-ca returned no certificate")
        }
        let ca = MitmCA(certPem: cert, keyPem: key)
        save(ca)
        return ca
    }

    /// 用户域里有没有这张证书的信任设置（空数组 = 默认信任，即我们装的形态）。
    static func isTrusted() -> Bool {
        guard let certificate = load()?.certificate() else { return false }
        var settings: CFArray?
        let status = SecTrustSettingsCopyTrustSettings(certificate, .user, &settings)
        guard status == errSecSuccess else { return false }
        guard let array = settings as? [Any], let first = array.first else { return true }
        guard let entry = first as? [String: Any],
              let result = entry[kSecTrustSettingsResult as String] as? NSNumber else {
            return true
        }
        return result.intValue == Int(SecTrustSettingsResult.trustRoot.rawValue)
    }

    /// 安装为受信任根。系统会弹授权窗，所以调用方放在后台线程。
    static func installTrust() -> String? {
        guard let certificate = load()?.certificate() else {
            return "Create the local CA first."
        }
        let status = SecTrustSettingsSetTrustSettings(certificate, .user, nil)
        return status == errSecSuccess ? nil : "Trust settings failed (OSStatus \(status))."
    }

    static func removeTrust() -> String? {
        guard let certificate = load()?.certificate() else { return nil }
        let status = SecTrustSettingsRemoveTrustSettings(certificate, .user)
        return status == errSecSuccess || status == errSecItemNotFound
            ? nil : "Removing trust failed (OSStatus \(status))."
    }
}
