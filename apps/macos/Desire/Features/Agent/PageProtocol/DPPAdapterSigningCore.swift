import CryptoKit
import Foundation

/// DPP 适配包签名信封（v0.9.15 ③-1，Foundation-only）。
///
/// URL 分发的包使用：
/// `{"payload": { ...adapter... }, "signature": "base64", "publicKey": "base64"}`
/// 签名对象 = canonical payload 的 SHA-256（与插件包同一 Ed25519 约定）。
/// 裸 adapter JSON 仍可由本地文件导入（未签名，UI 需显式确认）。
nonisolated enum DPPAdapterSigningCore {
    struct Envelope: Equatable, Sendable {
        /// canonical JSON 的 payload 字节，交给 DPPAdapter 解码。
        var payload: Data
        var signature: String
        var publicKey: String
        var claimedFingerprint: String?
    }

    enum Verification: Equatable, Sendable {
        case signed(fingerprint: String)
        case unknownKey(fingerprint: String)
        case invalidSignature
        case malformed(String)
    }

    static func parseEnvelope(_ data: Data) -> Envelope? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = object["payload"] as? [String: Any],
              let signature = object["signature"] as? String, !signature.isEmpty,
              let publicKey = object["publicKey"] as? String, !publicKey.isEmpty,
              let payloadData = canonicalJSON(payload) else { return nil }
        return Envelope(payload: payloadData, signature: signature,
                        publicKey: publicKey,
                        claimedFingerprint: object["keyFingerprint"] as? String)
    }

    /// 稳定 canonical JSON（sorted keys、无空白）。只接受 JSON 容器。
    static func canonicalJSON(_ object: Any) -> Data? {
        guard JSONSerialization.isValidJSONObject(object) else { return nil }
        return try? JSONSerialization.data(withJSONObject: object,
                                           options: [.sortedKeys])
    }

    static func fingerprint(publicKeyBase64: String) -> String? {
        guard let data = Data(base64Encoded: publicKeyBase64,
                              options: .ignoreUnknownCharacters) else { return nil }
        let digest = SHA256.hash(data: data)
        return "sha256:" + digest.map { String(format: "%02x", $0) }.joined()
    }

    static func verify(_ envelope: Envelope,
                       trustedFingerprints: Set<String>) -> Verification {
        guard let fingerprint = fingerprint(publicKeyBase64: envelope.publicKey) else {
            return .malformed("invalid public key")
        }
        if let claimed = envelope.claimedFingerprint,
           claimed.lowercased() != fingerprint.lowercased() {
            return .malformed("key fingerprint does not match the key")
        }
        let payloadHash = SHA256.hash(data: envelope.payload)
            .map { String(format: "%02x", $0) }.joined()
        guard PluginPackageCore.verifySignature(
            hashHex: payloadHash, signatureBase64: envelope.signature,
            publicKeyBase64: envelope.publicKey) else {
            return .invalidSignature
        }
        return trustedFingerprints.contains(fingerprint.lowercased())
            ? .signed(fingerprint: fingerprint)
            : .unknownKey(fingerprint: fingerprint)
    }

    /// 给本地签名工具/测试用：对 canonical payload 的 SHA-256 签名。
    static func payloadHashHex(_ payload: Data) -> String {
        SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    }
}
