import CryptoKit
import Foundation

/// 与 Mac 端同构的 E2E 加解密：AES-256-GCM，combined(nonce+密文+tag) → base64。
/// 会话密钥只在配对二维码里传输，中继服务器拿不到。
enum RemoteCrypto {
    static func encrypt(text: String, sessionKeyB64: String) -> String? {
        guard let keyData = Data(base64Encoded: sessionKeyB64), keyData.count == 32,
              let plain = text.data(using: .utf8) else { return nil }
        let key = SymmetricKey(data: keyData)
        guard let sealed = try? AES.GCM.seal(plain, using: key).combined else { return nil }
        return sealed.base64EncodedString()
    }

    static func decrypt(payloadB64: String, sessionKeyB64: String) -> String? {
        guard let keyData = Data(base64Encoded: sessionKeyB64), keyData.count == 32,
              let combined = Data(base64Encoded: payloadB64) else { return nil }
        let key = SymmetricKey(data: keyData)
        guard let box = try? AES.GCM.SealedBox(combined: combined),
              let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    // MARK: - 文件中转（v0.8.92 件 3）

    /// blob 体是**原始字节**的 AES-256-GCM combined（nonce ‖ 密文 ‖ tag），不转 base64；
    /// 与 Mac 端 RemoteBlobTransfer 同格式。
    static func seal(data: Data, sessionKeyB64: String) -> Data? {
        guard let keyData = Data(base64Encoded: sessionKeyB64), keyData.count == 32 else { return nil }
        return try? AES.GCM.seal(data, using: SymmetricKey(data: keyData)).combined
    }

    /// 解开 Mac 经 blob 送来的密文（产物预览的片段 / 首帧）。认证失败返回 nil。
    static func open(data ciphertext: Data, sessionKeyB64: String) -> Data? {
        guard let keyData = Data(base64Encoded: sessionKeyB64), keyData.count == 32 else { return nil }
        return try? AES.GCM.open(try AES.GCM.SealedBox(combined: ciphertext), using: SymmetricKey(data: keyData))
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 文件清单 → `meta`（上传的查询参数）。帧 24 小时就没了，离线更久的 Mac
    /// 补投时只有它可读。
    static func encryptedManifest(name: String, mime: String, size: Int, sha256: String,
                                  sessionKeyB64: String) -> String? {
        let object: [String: Any] = ["name": name, "mime": mime, "size": size, "sha256": sha256]
        guard let json = try? JSONSerialization.data(withJSONObject: object),
              let sealed = seal(data: json, sessionKeyB64: sessionKeyB64) else { return nil }
        return sealed.base64EncodedString()
    }

    /// 内层业务帧：prompt/cancel/sync（手机 → Mac）。
    /// 取任意 JSON 值（不止字符串）：`setFullAccess` 要发真 bool，
    /// Mac 端的 `RemoteInnerFrame.flag` 是 Bool 才能解出来。
    static func innerFrame(_ dict: [String: Any], sessionKeyB64: String) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return nil }
        return encrypt(text: String(data: data, encoding: .utf8) ?? "", sessionKeyB64: sessionKeyB64)
    }
}
