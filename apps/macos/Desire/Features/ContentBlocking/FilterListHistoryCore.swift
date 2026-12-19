import CryptoKit
import Foundation

/// 过滤订阅更新历史纯逻辑（v0.9.42 B-13，Foundation-only）。
///
/// 历史只保存原始 ABP 文本与元数据（不含编译后 JSON/密钥）；每列表最多 3 代；
/// 回滚先临时 probe 编译再确认，失败不触碰当前可用列表。
nonisolated enum FilterListHistoryCore {
    static let maxVersionsPerList = 3
    static let maxRawBytes = 8 * 1024 * 1024
    static let maxSampleLines = 40
    static let maxHistoryTotalBytes = 64 * 1024 * 1024

    struct VersionMeta: Codable, Equatable, Sendable {
        var id: String
        var capturedAt: Date
        var reason: String
        var sourceHost: String
        var bytes: Int
        var lineCount: Int
        var ruleLineCount: Int
        var sha256: String
        var ruleCount: Int?
    }

    struct DiffSummary: Equatable, Sendable {
        var addedRules: Int
        var removedRules: Int
        var unchangedRules: Int
        var sampleAdded: [String]
        var sampleRemoved: [String]
        var truncated: Bool
    }

    struct RestoreReceipt: Equatable, Sendable {
        var id: String
        var entryID: String
        var ruleCount: Int
        var restoredAt: Date
        var historyEntryID: String?
    }

    struct CaptureResult: Equatable, Sendable {
        var meta: VersionMeta
        var created: Bool
    }

    enum Failure: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case tooLarge = "history-too-large"
        case invalidMeta = "invalid-meta"
        case invalidUTF8 = "invalid-utf8"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }

    enum RestoreError: String, Swift.Error, Equatable, Sendable {
        case confirmRequired = "confirm-required"
        case invalidInput = "invalid-input"
        case listNotFound = "list-not-found"
        case historyNotFound = "history-not-found"
        case invalidHistory = "invalid-history"
        case compileFailed = "compile-failed"
        case historyWriteFailed = "history-write-failed"
        case writeFailed = "write-failed"
        case rollbackFailed = "rollback-failed"
    }

    static func validListID(_ raw: String) -> Bool {
        guard !raw.isEmpty, raw.count <= 64 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return raw.unicodeScalars.allSatisfy { allowed.contains($0) } && raw != "." && raw != ".."
    }

    static func validID(_ raw: String) -> Bool {
        guard raw.count <= 64, parseID(raw) != nil else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        return raw.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func stampUTC(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }

    static func makeID(reason: String, now: Date = Date(), uuid: UUID = UUID()) -> String {
        let prefix = reason == "before-rollback" ? "before-rollback" : "backup"
        return "\(prefix)-\(stampUTC(now))-\(uuid.uuidString.lowercased().prefix(8))"
    }

    static func parseID(_ raw: String) -> Date? {
        guard !raw.isEmpty, raw.count <= 64 else { return nil }
        let parts = raw.split(separator: "-", omittingEmptySubsequences: false)
        // backup-yyyyMMdd-HHmmss-uuid8 (4) or before-rollback-yyyyMMdd-HHmmss-uuid8 (5)
        let stamp: String
        let suffix: String
        if parts.count == 4, parts[0] == "backup" {
            stamp = "\(parts[1])-\(parts[2])"
            suffix = String(parts[3])
        } else if parts.count == 5, parts[0] == "before", parts[1] == "rollback" {
            stamp = "\(parts[2])-\(parts[3])"
            suffix = String(parts[4])
        } else {
            return nil
        }
        guard stamp.count == 15, suffix.count == 8,
              suffix.allSatisfy({ $0.isHexDigit }) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.date(from: stamp)
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func ruleLines(_ raw: String) -> [String] {
        raw.split(whereSeparator: \.isNewline).compactMap { line in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, !text.hasPrefix("!"), !text.hasPrefix("[") else { return nil }
            return text
        }
    }

    static func rawStats(_ raw: String) -> (bytes: Int, lineCount: Int, ruleLineCount: Int) {
        let lines = raw.split(whereSeparator: \.isNewline)
        return (raw.utf8.count, lines.count, ruleLines(raw).count)
    }

    static func diff(current: String, version: String) -> DiffSummary {
        let cur = ruleLines(current)
        let old = ruleLines(version)
        var oldCounts: [String: Int] = [:]
        for line in old { oldCounts[line, default: 0] += 1 }
        var added: [String] = []
        var unchanged = 0
        for line in cur {
            if let count = oldCounts[line], count > 0 {
                oldCounts[line] = count - 1
                unchanged += 1
            } else {
                added.append(line)
            }
        }
        var removed: [String] = []
        var remaining = oldCounts
        for line in old {
            guard let count = remaining[line], count > 0 else { continue }
            removed.append(line)
            remaining[line] = count - 1
        }
        var sampleAdded: [String] = []
        var seenAdded = Set<String>()
        for line in added where seenAdded.insert(line).inserted {
            sampleAdded.append(line)
            if sampleAdded.count >= maxSampleLines { break }
        }
        var sampleRemoved: [String] = []
        var seenRemoved = Set<String>()
        for line in removed where seenRemoved.insert(line).inserted {
            sampleRemoved.append(line)
            if sampleRemoved.count >= maxSampleLines { break }
        }
        return DiffSummary(
            addedRules: added.count, removedRules: removed.count,
            unchangedRules: unchanged,
            sampleAdded: sampleAdded, sampleRemoved: sampleRemoved,
            truncated: added.count > maxSampleLines || removed.count > maxSampleLines)
    }

    static func validate(meta: VersionMeta, rawData: Data) -> Bool {
        guard validID(meta.id), !meta.sha256.isEmpty,
              rawData.count <= maxRawBytes,
              meta.bytes == rawData.count,
              meta.sha256 == sha256Hex(rawData),
              let text = String(data: rawData, encoding: .utf8) else { return false }
        let stats = rawStats(text)
        return stats.bytes == meta.bytes && stats.lineCount == meta.lineCount
            && stats.ruleLineCount == meta.ruleLineCount
    }

    static func prune(_ metas: [VersionMeta], keep: Int = maxVersionsPerList) -> [VersionMeta] {
        // 用完整 capturedAt 排序：id 的时间戳只到秒，同一秒内多次捕获若按
        // parseID 排序会并列，再由随机 uuid8 决定保留哪条，可能误删最新版本。
        metas.sorted { a, b in
            if a.capturedAt != b.capturedAt { return a.capturedAt > b.capturedAt }
            return a.id > b.id
        }.prefix(max(0, keep)).map { $0 }
    }

    private static func parseISO(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }

    static func metaJSON(_ meta: VersionMeta) -> Data? {
        let e = JSONEncoder()
        // 同一秒内可连续捕获多次；写入小数秒，避免顺序比较退化为随机 uuid 并列。
        e.dateEncodingStrategy = .custom { date, encoder in
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var container = encoder.singleValueContainer()
            try container.encode(fractional.string(from: date))
        }
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? e.encode(meta)
    }

    static func decodeMeta(_ data: Data) -> VersionMeta? {
        let d = JSONDecoder()
        // 兼容旧版无小数秒 meta.json。
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = parseISO(text) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "invalid ISO8601 date")
            }
            return date
        }
        return try? d.decode(VersionMeta.self, from: data)
    }
}
