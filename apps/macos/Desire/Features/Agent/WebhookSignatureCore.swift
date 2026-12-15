import CryptoKit
import Foundation

/// Webhook HMAC 签名校验纯逻辑（v0.9.27 ④-1，Foundation + CryptoKit，进 harness）。
/// 发送方对**原始 body 字节**计算 HMAC-SHA256，放入 `X-Desire-Signature-256:
/// sha256=<64 hex>`；密钥为 32...128 位 hex 字符串（按 UTF-8 字节作为 HMAC key）。
nonisolated enum WebhookSignatureCore {
    static let headerName = "X-Desire-Signature-256"
    static let prefix = "sha256="
    static let minSecretLength = 32
    static let maxSecretLength = 128
    static let digestLength = 64

    /// 401 响应体（不区分缺签名/格式错/不匹配，绝不回显密钥/签名）。
    static let status401 = #"{"ok":false,"error":"invalid signature"}"#

    /// 32 随机字节 → 64 位小写 hex。
    static func newSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        var rng = SystemRandomNumberGenerator()
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...255, using: &rng)
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// 规范化外部传入的密钥：去空白、小写；只接受 32...128 位 hex。
    static func normalizedSecret(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              trimmed.count >= minSecretLength, trimmed.count <= maxSecretLength else {
            return nil
        }
        guard trimmed.allSatisfy({ ch in
            ("0"..."9").contains(ch) || ("a"..."f").contains(ch)
        }) else { return nil }
        return trimmed
    }

    /// 末 4 位提示（列表/桥可见，不泄露完整密钥）。
    static func secretHint(_ secret: String) -> String {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.suffix(4))
    }

    static func signature(body: Data, secret: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let code = HMAC<SHA256>.authenticationCode(for: body, using: key)
        return prefix + code.map { String(format: "%02x", $0) }.joined()
    }

    /// 验签：要求 `sha256=` + 64 位 hex（hex 大小写均接受）；常数时间比较字节。
    static func verify(header: String?, body: Data, secret: String) -> Bool {
        guard let header = header?.trimmingCharacters(in: .whitespacesAndNewlines),
              header.hasPrefix(prefix) else { return false }
        let hex = String(header.dropFirst(prefix.count))
        guard hex.count == digestLength, let provided = hexBytes(hex) else { return false }
        let key = SymmetricKey(data: Data(secret.utf8))
        let expected = Array(HMAC<SHA256>.authenticationCode(for: body, using: key))
        return constantTimeEqual(Array(provided), expected)
    }

    private static func hexBytes(_ hex: String) -> [UInt8]? {
        let chars = Array(hex.lowercased())
        guard chars.count % 2 == 0 else { return nil }
        var out = [UInt8]()
        out.reserveCapacity(chars.count / 2)
        func nibble(_ ch: Character) -> UInt8? {
            switch ch {
            case "0"..."9": UInt8(ch.asciiValue! - Character("0").asciiValue!)
            case "a"..."f": UInt8(ch.asciiValue! - Character("a").asciiValue! + 10)
            default: nil
            }
        }
        var i = 0
        while i < chars.count {
            guard let hi = nibble(chars[i]), let lo = nibble(chars[i + 1]) else { return nil }
            out.append(hi << 4 | lo)
            i += 2
        }
        return out
    }

    private static func constantTimeEqual(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for index in a.indices { diff |= a[index] ^ b[index] }
        return diff == 0
    }
}
