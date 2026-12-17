import CryptoKit
import Foundation

/// Webhook HMAC 签名校验纯逻辑（v0.9.27 ④-1，Foundation + CryptoKit，进 harness）。
/// 发送方对**原始 body 字节**计算 HMAC-SHA256，放入 `X-Desire-Signature-256:
/// sha256=<64 hex>`；密钥为 32...128 位 hex 字符串（按 UTF-8 字节作为 HMAC key）。
nonisolated enum WebhookSignatureCore {
    static let headerName = "X-Desire-Signature-256"
    static let timestampHeaderName = "X-Desire-Timestamp"
    static let prefix = "sha256="
    static let minSecretLength = 32
    static let maxSecretLength = 128
    static let digestLength = 64
    /// v0.9.28 ④-1：时间戳允许偏差（秒）、重放缓存窗口（秒）与上限。
    static let timestampToleranceSeconds = 300
    static let replayWindowSeconds = 600
    static let maxReplayEntries = 2_048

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

    /// 验签结果（v0.9.28 ④-1）：调用方据此写 skip reason，但 401 响应体保持统一。
    enum VerifyResult: Equatable, Sendable {
        case valid(usedTimestamp: Int?)
        case missingTimestamp
        case invalidTimestamp
        case staleTimestamp
        case invalidSignature

        var isValid: Bool {
            if case .valid = self { return true }
            return false
        }

        var skipReason: String? {
            switch self {
            case .valid: return nil
            case .missingTimestamp: return "timestamp-missing"
            case .invalidTimestamp: return "timestamp-invalid"
            case .staleTimestamp: return "timestamp-stale"
            case .invalidSignature: return "signature-invalid"
            }
        }
    }

    /// 解析 `X-Desire-Timestamp`：仅 ASCII 十进制非负整数（最多 12 位防溢出）。
    static func parseTimestamp(_ raw: String?) -> Int? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty, trimmed.count <= 12 else { return nil }
        guard trimmed.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
        return Int(trimmed)
    }

    /// 时间戳签名载荷：`"<timestamp>." + rawBody`。
    static func timestampPayload(timestamp: Int, body: Data) -> Data {
        Data("\(timestamp).".utf8) + body
    }

    static func isTimestampFresh(timestamp: Int, now: Int,
                                 tolerance: Int = WebhookSignatureCore.timestampToleranceSeconds) -> Bool {
        let delta = now >= timestamp ? now - timestamp : timestamp - now
        return delta <= tolerance
    }

    static func isFresh(timestamp: Int, now: Int,
                        tolerance: Int = WebhookSignatureCore.timestampToleranceSeconds) -> Bool {
        isTimestampFresh(timestamp: timestamp, now: now, tolerance: tolerance)
    }

    static func signature(timestamp: Int, body: Data, secret: String) -> String {
        signature(body: timestampPayload(timestamp: timestamp, body: body), secret: secret)
    }

    static func signature(body: Data, secret: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let code = HMAC<SHA256>.authenticationCode(for: body, using: key)
        return prefix + code.map { String(format: "%02x", $0) }.joined()
    }

    /// 验签入口（v0.9.28 ④-1）：requireTimestamp 时先校验时间戳新鲜度再对
    /// `timestamp + "." + body` 验签；关时保持旧 body-only 兼容行为。
    static func verify(header: String?, timestampHeader: String?, body: Data,
                       secret: String, now: Int, requireTimestamp: Bool) -> VerifyResult {
        if requireTimestamp {
            guard let raw = timestampHeader,
                  !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .missingTimestamp
            }
            guard let timestamp = parseTimestamp(raw) else { return .invalidTimestamp }
            guard isTimestampFresh(timestamp: timestamp, now: now) else { return .staleTimestamp }
            let payload = timestampPayload(timestamp: timestamp, body: body)
            return verify(header: header, body: payload, secret: secret)
                ? .valid(usedTimestamp: timestamp) : .invalidSignature
        }
        return verify(header: header, body: body, secret: secret)
            ? .valid(usedTimestamp: nil) : .invalidSignature
    }

    /// 兼容旧调用：提供合法 timestampHeader 时按 `timestamp.body` 验签，否则按
    /// 旧 body-only 公式；不校验时间戳新鲜度/重放（由 requireTimestamp 入口负责）。
    static func verify(header: String?, timestampHeader: String?, body: Data, secret: String) -> Bool {
        if let raw = timestampHeader, let timestamp = parseTimestamp(raw) {
            return verify(header: header, body: timestampPayload(timestamp: timestamp, body: body),
                          secret: secret)
        }
        return verify(header: header, body: body, secret: secret)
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

    /// 重放缓存摘要：对规整后的 signature header 取 SHA-256（避免在内存存原始头）。
    static func signatureDigest(_ header: String) -> String {
        let normalized = header.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// 内存重放缓存（v0.9.28 ④-1，纯逻辑，进 harness）：同 task + timestamp + 签名
/// 在窗口内只接受一次；超窗或超过容量按时间/插入顺序淘汰。
nonisolated struct ReplayGuard: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let taskID: UUID
        let timestamp: Int
        let signatureDigest: String
        let seenAt: Int
    }

    private(set) var entries: [Entry] = []

    init(entries: [Entry] = []) {
        self.entries = entries
    }

    var count: Int { entries.count }

    mutating func reset() {
        entries.removeAll()
    }

    mutating func prune(now: Int,
                        window: Int = WebhookSignatureCore.replayWindowSeconds) {
        entries.removeAll { entry in
            now < entry.seenAt || now - entry.seenAt >= window
        }
    }

    /// 接受一次新请求返回 true；窗口内重复（同 task/timestamp/签名）返回 false。
    mutating func accept(taskID: UUID, timestamp: Int, signature: String, now: Int,
                         window: Int = WebhookSignatureCore.replayWindowSeconds,
                         maxEntries: Int = WebhookSignatureCore.maxReplayEntries) -> Bool {
        prune(now: now, window: window)
        let digest = WebhookSignatureCore.signatureDigest(signature)
        if entries.contains(where: {
            $0.taskID == taskID && $0.timestamp == timestamp && $0.signatureDigest == digest
        }) {
            return false
        }
        entries.append(Entry(taskID: taskID, timestamp: timestamp,
                             signatureDigest: digest, seenAt: now))
        let cap = max(1, maxEntries)
        if entries.count > cap {
            entries.removeFirst(entries.count - cap)
        }
        return true
    }

    /// 不变异查询：窗口内是否已有同一 task/timestamp/签名（v0.9.30 ④-1：工作流
    /// 路由在忙/参数/资格校验前查重放，只有真正 202 接受时才 accept）。
    func contains(taskID: UUID, timestamp: Int, signature: String, now: Int,
                  window: Int = WebhookSignatureCore.replayWindowSeconds) -> Bool {
        let digest = WebhookSignatureCore.signatureDigest(signature)
        return entries.contains { entry in
            entry.taskID == taskID && entry.timestamp == timestamp
                && entry.signatureDigest == digest
                && now >= entry.seenAt && now - entry.seenAt < window
        }
    }

    /// 删除某个身份的全部重放条目（工作流删除时清理；不用于轮换/停用以免
    /// 让窗口内旧签名重放复活）。
    mutating func removeEntries(taskID: UUID) {
        entries.removeAll { $0.taskID == taskID }
    }

    /// 无状态调用入口（计划约定）：直接读写调用方持有 entries。
    static func checkAndRecord(entries: inout [Entry], taskID: UUID, timestamp: Int,
                               header: String, now: Int,
                               window: Int = WebhookSignatureCore.replayWindowSeconds,
                               maxEntries: Int = WebhookSignatureCore.maxReplayEntries) -> Bool {
        var guardState = ReplayGuard(entries: entries)
        let accepted = guardState.accept(taskID: taskID, timestamp: timestamp,
                                         signature: header, now: now,
                                         window: window, maxEntries: maxEntries)
        entries = guardState.entries
        return accepted
    }
}
