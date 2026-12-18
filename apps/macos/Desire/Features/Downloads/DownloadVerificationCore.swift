import Foundation

/// 下载文件完整性基线与状态判定（v0.9.38 B-09，Foundation-only 进 harness）。
///
/// 只做纯判定：把已记录基线（字节数 / 可选 SHA-256）与当前文件观测结果
/// 映射为稳定状态；不读盘、不计算哈希、不改文件。
nonisolated enum DownloadVerificationCore {
    struct Baseline: Equatable, Sendable {
        var bytes: Int64?
        var sha256: String?

        init(bytes: Int64? = nil, sha256: String? = nil) {
            self.bytes = bytes
            self.sha256 = sha256
        }
    }

    enum Observation: Equatable, Sendable {
        case present(bytes: Int64, sha256: String)
        case unreadable
    }

    enum State: String, Codable, Equatable, Sendable {
        case verified
        case sizeOnly
        case noBaseline
        case missing
        case sizeMismatch
        case digestMismatch
        case unreadable
    }

    /// 64 位十六进制摘要归一化为小写；其余（nil/空/长度错/非法字符）返回 nil。
    static func normalizedDigest(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard value.count == 64,
              value.unicodeScalars.allSatisfy({ scalar in
                  (scalar.value >= 48 && scalar.value <= 57)
                      || (scalar.value >= 97 && scalar.value <= 102)
              }) else { return nil }
        return value
    }

    /// 判定优先级：不可读/缺失 → 无基线（无字节也无 hash）→ 字节数不匹配 →
    /// 有 hash 时比 hash → 只有字节数则 sizeOnly。
    static func evaluate(baseline: Baseline,
                         observation: Observation?) -> State {
        guard let observation else { return .missing }
        switch observation {
        case .unreadable:
            return .unreadable
        case .present(let bytes, let sha256):
            let expectedBytes = baseline.bytes
            let expectedDigest = normalizedDigest(baseline.sha256)
            if expectedBytes == nil && expectedDigest == nil {
                return .noBaseline
            }
            if let expectedBytes, bytes != expectedBytes {
                return .sizeMismatch
            }
            if let expectedDigest {
                let actual = normalizedDigest(sha256) ?? sha256.lowercased()
                return actual == expectedDigest ? .verified : .digestMismatch
            }
            return .sizeOnly
        }
    }
}
