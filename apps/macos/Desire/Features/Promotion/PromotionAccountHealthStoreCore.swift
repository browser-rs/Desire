import CryptoKit
import Foundation

/// 运营账号健康检查结果持久化纯逻辑（v0.9.52 P-24，Foundation-only 进 harness）。
///
/// 只存脱敏结论元数据（state/detail 截断/code/contextMode/bindingHashPrefix/checkedAt）；
/// 永不存 Cookie、HTML、URL query、响应体、token 或容器 ID；不参与批准/发布授权。
nonisolated enum PromotionAccountHealthStoreCore {
    static let schema = "desire-promotion-account-health/1"
    static let maxRecords = 200
    static let maxDetailChars = 300
    /// 超过该时长视为 stale（UI 提示用，不修改数据）。
    static let staleAfter: TimeInterval = 24 * 3600

    struct Record: Codable, Equatable, Sendable {
        var accountID: UUID
        var host: String
        var state: String
        var detail: String
        var code: String?
        var contextMode: String?
        var bindingHashPrefix: String?
        var checkedAt: Date

        init(accountID: UUID, host: String, state: String, detail: String = "",
             code: String? = nil, contextMode: String? = nil,
             bindingHashPrefix: String? = nil, checkedAt: Date = Date()) {
            self.accountID = accountID
            self.host = PromotionAccountHealthStoreCore.normalizedHost(host)
            self.state = state
            self.detail = PromotionAccountHealthStoreCore.clippedDetail(detail)
            self.code = code
            self.contextMode = contextMode
            self.bindingHashPrefix = bindingHashPrefix
            self.checkedAt = checkedAt
        }

        private enum CodingKeys: String, CodingKey {
            case accountID, host, state, detail, code, contextMode, bindingHashPrefix, checkedAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            accountID = try c.decode(UUID.self, forKey: .accountID)
            host = PromotionAccountHealthStoreCore.normalizedHost(
                try c.decodeIfPresent(String.self, forKey: .host) ?? "")
            state = try c.decodeIfPresent(String.self, forKey: .state) ?? "unknown"
            detail = PromotionAccountHealthStoreCore.clippedDetail(
                try c.decodeIfPresent(String.self, forKey: .detail) ?? "")
            code = try c.decodeIfPresent(String.self, forKey: .code)
            contextMode = try c.decodeIfPresent(String.self, forKey: .contextMode)
            bindingHashPrefix = try c.decodeIfPresent(String.self, forKey: .bindingHashPrefix)
            checkedAt = try c.decodeIfPresent(Date.self, forKey: .checkedAt) ?? Date.distantPast
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(accountID, forKey: .accountID)
            try c.encode(host, forKey: .host)
            try c.encode(state, forKey: .state)
            try c.encode(detail, forKey: .detail)
            try c.encodeIfPresent(code, forKey: .code)
            try c.encodeIfPresent(contextMode, forKey: .contextMode)
            try c.encodeIfPresent(bindingHashPrefix, forKey: .bindingHashPrefix)
            try c.encode(checkedAt, forKey: .checkedAt)
        }
    }

    struct File: Codable, Equatable, Sendable {
        var schema: String = PromotionAccountHealthStoreCore.schema
        var records: [Record] = []

        init(schema: String = PromotionAccountHealthStoreCore.schema, records: [Record] = []) {
            self.schema = schema
            self.records = records
        }
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidSchema
        case tooLarge

        var code: String {
            switch self {
            case .invalidSchema: return "invalid-schema"
            case .tooLarge: return "too-large"
            }
        }
    }

    // MARK: - Normalization

    static func normalizedHost(_ raw: String) -> String {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        return host
    }

    static func clippedDetail(_ raw: String) -> String {
        let collapsed = raw.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard collapsed.count <= maxDetailChars else {
            return String(collapsed.prefix(maxDetailChars - 1)) + "…"
        }
        return collapsed
    }

    static func recordKey(accountID: UUID, host: String) -> String {
        "\(accountID.uuidString.lowercased())|\(normalizedHost(host))"
    }

    // MARK: - Merge / prune / clear / lookup

    static func merge(existing: [Record], incoming: Record) -> [Record] {
        let key = recordKey(accountID: incoming.accountID, host: incoming.host)
        var out = existing.filter {
            recordKey(accountID: $0.accountID, host: $0.host) != key
        }
        out.append(incoming)
        return pruned(out)
    }

    static func pruned(_ records: [Record], cap: Int = maxRecords) -> [Record] {
        // 同一 accountID+host 只留最新 checkedAt 一条。
        var best: [String: Record] = [:]
        for record in records {
            let key = recordKey(accountID: record.accountID, host: record.host)
            if let prev = best[key] {
                if record.checkedAt > prev.checkedAt { best[key] = record }
            } else {
                best[key] = record
            }
        }
        let sorted = best.values.sorted { a, b in
            if a.checkedAt != b.checkedAt { return a.checkedAt > b.checkedAt }
            return recordKey(accountID: a.accountID, host: a.host)
                < recordKey(accountID: b.accountID, host: b.host)
        }
        return Array(sorted.prefix(max(0, cap)))
    }

    static func pruneDeletedAccounts(_ records: [Record], liveAccountIDs: Set<UUID>) -> [Record] {
        records.filter { liveAccountIDs.contains($0.accountID) }
    }

    static func clear(_ records: [Record], accountID: UUID?) -> [Record] {
        guard let accountID else { return [] }
        return records.filter { $0.accountID != accountID }
    }

    static func latest(_ records: [Record], accountID: UUID, host: String) -> Record? {
        let key = recordKey(accountID: accountID, host: host)
        return records.first { recordKey(accountID: $0.accountID, host: $0.host) == key }
    }

    static func latestAnyAccount(_ records: [Record], host: String) -> Record? {
        let target = normalizedHost(host)
        return records.filter { $0.host == target }.max { $0.checkedAt < $1.checkedAt }
    }

    static func isStale(_ record: Record, now: Date = Date(),
                        maxAge: TimeInterval = staleAfter) -> Bool {
        now.timeIntervalSince(record.checkedAt) > maxAge
    }

    // MARK: - Codec (same codec on both ends)

    static func encode(_ records: [Record]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(File(records: records))
    }

    static func decode(_ data: Data) -> Result<[Record], Failure> {
        guard data.count <= 2_000_000 else { return .failure(.tooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(File.self, from: data) else {
            return .failure(.invalidSchema)
        }
        guard file.schema == schema else { return .failure(.invalidSchema) }
        return .success(pruned(file.records))
    }
}
