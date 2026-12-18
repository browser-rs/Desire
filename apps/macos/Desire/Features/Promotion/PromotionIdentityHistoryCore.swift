import Foundation

/// 运营账号身份观测历史纯逻辑（v0.9.39 P-11，Foundation-only 进 harness）。
///
/// 只保存脱敏观测元数据：不存 Cookie/HTML/密钥，不参与任何授权判定。
nonisolated enum PromotionIdentityHistoryCore {
    static let schemaVersion = 1
    static let maxEntriesPerAccount = 20
    static let maxTotalEntries = 200
    static let dedupeWindow: TimeInterval = 300

    enum ChangeKind: String, Codable, Equatable, Sendable {
        case first
        case unchanged
        case recovered
        case stableIDChanged = "stable-id-changed"
        case identityMismatch = "identity-mismatch"
        case bindingChanged = "binding-changed"
        case unavailable
    }

    struct Entry: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var accountID: UUID
        var bindingHash: String
        var origin: String
        var checkedAt: Date
        var identityMatched: Bool
        var source: String
        var stableID: String?
        var code: String
        var changeKind: ChangeKind

        init(id: UUID = UUID(), accountID: UUID, bindingHash: String, origin: String,
             checkedAt: Date, identityMatched: Bool, source: String,
             stableID: String?, code: String, changeKind: ChangeKind) {
            self.id = id
            self.accountID = accountID
            self.bindingHash = bindingHash
            self.origin = origin
            self.checkedAt = checkedAt
            self.identityMatched = identityMatched
            self.source = source
            self.stableID = stableID
            self.code = code
            self.changeKind = changeKind
        }

        private enum CodingKeys: String, CodingKey {
            case id, accountID, bindingHash, origin, checkedAt, identityMatched,
                 source, stableID, code, changeKind
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            accountID = try c.decode(UUID.self, forKey: .accountID)
            bindingHash = try c.decodeIfPresent(String.self, forKey: .bindingHash) ?? ""
            origin = try c.decodeIfPresent(String.self, forKey: .origin) ?? ""
            checkedAt = try c.decodeIfPresent(Date.self, forKey: .checkedAt) ?? Date()
            identityMatched = try c.decodeIfPresent(Bool.self, forKey: .identityMatched) ?? false
            source = try c.decodeIfPresent(String.self, forKey: .source) ?? "none"
            stableID = try c.decodeIfPresent(String.self, forKey: .stableID)
            code = try c.decodeIfPresent(String.self, forKey: .code) ?? "unknown"
            changeKind = (try c.decodeIfPresent(ChangeKind.self, forKey: .changeKind)) ?? .unchanged
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(accountID, forKey: .accountID)
            try c.encode(bindingHash, forKey: .bindingHash)
            try c.encode(origin, forKey: .origin)
            try c.encode(checkedAt, forKey: .checkedAt)
            try c.encode(identityMatched, forKey: .identityMatched)
            try c.encode(source, forKey: .source)
            try c.encodeIfPresent(stableID, forKey: .stableID)
            try c.encode(code, forKey: .code)
            try c.encode(changeKind, forKey: .changeKind)
        }
    }

    struct HistoryFile: Codable, Equatable, Sendable {
        var version: Int
        var entries: [Entry]

        init(version: Int = PromotionIdentityHistoryCore.schemaVersion,
             entries: [Entry]) {
            self.version = version
            self.entries = entries
        }

        private enum CodingKeys: String, CodingKey { case version, entries }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version)
                ?? PromotionIdentityHistoryCore.schemaVersion
            entries = try c.decodeIfPresent([Entry].self, forKey: .entries) ?? []
        }
    }

    /// 无法完成观测的稳定码（不是身份失配，而是页面/会话/容器暂不可用）。
    static let unavailableCodes: Set<String> = [
        "identity-check-in-progress",
        "account-session-unavailable",
        "account-container-or-window-unavailable",
        "identity-page-unavailable-or-origin-mismatch",
        "account-session-changed",
        "session-identity-unavailable",
        "identity-check-failed",
    ]

    static func classify(previous: Entry?, bindingHash: String, origin: String,
                         identityMatched: Bool, source: String,
                         stableID: String?, code: String) -> ChangeKind {
        guard let previous else { return .first }
        if previous.bindingHash != bindingHash { return .bindingChanged }
        if !identityMatched {
            return unavailableCodes.contains(code) ? .unavailable : .identityMismatch
        }
        if !previous.identityMatched { return .recovered }
        if let oldID = previous.stableID, let newID = stableID, oldID != newID {
            return .stableIDChanged
        }
        return .unchanged
    }

    static func record(entries: [Entry], accountID: UUID, bindingHash: String,
                       origin: String, checkedAt: Date = Date(),
                       identityMatched: Bool, source: String, stableID: String?,
                       code: String, uuid: UUID = UUID()) -> [Entry] {
        var next = entries
        if let index = next.firstIndex(where: { $0.accountID == accountID }) {
            let previous = next[index]
            let sameResult = previous.bindingHash == bindingHash
                && previous.origin == origin
                && previous.identityMatched == identityMatched
                && previous.source == source
                && previous.stableID == stableID
                && previous.code == code
            let delta = checkedAt.timeIntervalSince(previous.checkedAt)
            if sameResult && delta >= 0 && delta <= dedupeWindow {
                next[index].checkedAt = checkedAt
                return prune(next)
            }
            let kind = classify(previous: previous, bindingHash: bindingHash,
                                origin: origin, identityMatched: identityMatched,
                                source: source, stableID: stableID, code: code)
            let entry = Entry(id: uuid, accountID: accountID, bindingHash: bindingHash,
                              origin: origin, checkedAt: checkedAt,
                              identityMatched: identityMatched, source: source,
                              stableID: stableID, code: code, changeKind: kind)
            next.insert(entry, at: 0)
        } else {
            let entry = Entry(id: uuid, accountID: accountID, bindingHash: bindingHash,
                              origin: origin, checkedAt: checkedAt,
                              identityMatched: identityMatched, source: source,
                              stableID: stableID, code: code, changeKind: .first)
            next.insert(entry, at: 0)
        }
        return prune(next)
    }

    static func prune(_ entries: [Entry]) -> [Entry] {
        let sorted = entries.sorted { a, b in
            if a.checkedAt != b.checkedAt { return a.checkedAt > b.checkedAt }
            return a.id.uuidString > b.id.uuidString
        }
        var perAccount: [UUID: Int] = [:]
        var out: [Entry] = []
        for entry in sorted {
            guard out.count < maxTotalEntries else { break }
            let count = perAccount[entry.accountID, default: 0]
            guard count < maxEntriesPerAccount else { continue }
            perAccount[entry.accountID] = count + 1
            out.append(entry)
        }
        return out
    }

    static func clear(_ entries: [Entry], accountID: UUID?) -> [Entry] {
        guard let accountID else { return [] }
        return entries.filter { $0.accountID != accountID }
    }

    static func latest(_ entries: [Entry], accountID: UUID) -> Entry? {
        entries.first { $0.accountID == accountID }
    }
}
