import Foundation

/// DPP 更新忽略偏好纯逻辑（v0.9.49 F-20，Foundation-only 进 harness）。
/// 按适配器名绑定远程包规范化摘要；仅精确匹配才忽略，不存包内容/密钥。
nonisolated enum DPPAdapterUpdatePrefsCore {
    static let maxIgnored = 100
    static let maxAdapterNameChars = 80

    struct IgnoreEntry: Codable, Equatable, Sendable {
        var digest: String
        var version: Int?
        var ignoredAt: Date

        private enum CodingKeys: String, CodingKey { case digest, version, ignoredAt }

        init(digest: String, version: Int? = nil, ignoredAt: Date = Date()) {
            self.digest = digest
            self.version = version
            self.ignoredAt = ignoredAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            digest = (try? c.decodeIfPresent(String.self, forKey: .digest)) ?? ""
            version = try? c.decodeIfPresent(Int.self, forKey: .version)
            ignoredAt = (try? c.decodeIfPresent(Date.self, forKey: .ignoredAt)) ?? Date(timeIntervalSince1970: 0)
        }
    }

    struct Prefs: Codable, Equatable, Sendable {
        var schemaVersion: Int = 1
        var ignored: [String: IgnoreEntry] = [:]

        private enum CodingKeys: String, CodingKey { case schemaVersion, ignored }

        init() {}
        init(ignored: [String: IgnoreEntry]) { self.ignored = ignored }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
            let raw = (try? c.decodeIfPresent([String: IgnoreEntry].self, forKey: .ignored)) ?? [:]
            var clean: [String: IgnoreEntry] = [:]
            for (name, entry) in raw {
                guard validAdapterName(name), let digest = canonicalDigest(entry.digest),
                      entry.version == nil || (entry.version ?? 0) >= 1 else { continue }
                clean[name] = IgnoreEntry(digest: digest, version: entry.version, ignoredAt: entry.ignoredAt)
                if clean.count >= maxIgnored { break }
            }
            ignored = clean
        }
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidInput
        case invalidDigest
        case prefsLimit

        var code: String {
            switch self {
            case .invalidInput: return "invalid-input"
            case .invalidDigest: return "invalid-digest"
            case .prefsLimit: return "prefs-limit"
            }
        }
    }

    static func validAdapterName(_ raw: String) -> Bool {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name.count <= maxAdapterNameChars && name == raw
    }

    static func canonicalDigest(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard text.count == 64,
              text.unicodeScalars.allSatisfy({ (48...57).contains($0.value) || (97...102).contains($0.value) }) else {
            return nil
        }
        return text
    }

    static func shouldIgnore(_ prefs: Prefs, name: String, remoteDigest: String?) -> Bool {
        guard let remote = canonicalDigest(remoteDigest ?? ""),
              let entry = prefs.ignored[name] else { return false }
        return entry.digest == remote
    }

    static func setIgnored(_ prefs: Prefs, name: String, digest: String,
                           version: Int? = nil, now: Date = Date()) -> Result<Prefs, Failure> {
        guard validAdapterName(name) else { return .failure(.invalidInput) }
        guard let canonical = canonicalDigest(digest) else { return .failure(.invalidDigest) }
        if let version, version < 1 { return .failure(.invalidInput) }
        var next = prefs
        if next.ignored[name] == nil, next.ignored.count >= maxIgnored {
            return .failure(.prefsLimit)
        }
        next.ignored[name] = IgnoreEntry(digest: canonical, version: version, ignoredAt: now)
        return .success(next)
    }

    static func clear(_ prefs: Prefs, name: String) -> Prefs {
        var next = prefs
        next.ignored.removeValue(forKey: name)
        return next
    }

    static func encode(_ prefs: Prefs) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        return try? encoder.encode(prefs)
    }

    static func decode(_ data: Data) -> Prefs? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(Prefs.self, from: data)
    }
}
