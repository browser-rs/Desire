import CryptoKit
import Foundation

/// 记忆 JSON 备份纯逻辑（v0.9.53 A-24，Foundation-only 进 harness）。
///
/// 导出 `desire-memory/1`：画像 + 事实白名单（content/category/pinned/scope/source/createdAt）
/// + checksum。导入兼容三种形态：`desire-memory/1`、旧对象 `{profile,facts,exportedAt}`、
/// 旧顶层数组 `[{content,category,scope}]`。不导入画像/摘要；不改变 A-16 预览/容量/undo 语义。
nonisolated enum MemoryPortableCore {
    static let schema = "desire-memory/1"
    static let maxBytes = 1_048_576
    static let maxFacts = 500
    static let maxContentCharacters = 2_000
    static let maxSourceChars = 300

    enum Failure: Error, Equatable, Sendable {
        case invalidJSON
        case unsupportedSchema
        case invalidPack
        case tooLarge
        case emptyFacts
        case writeFailed

        var code: String {
            switch self {
            case .invalidJSON: return "invalid-json"
            case .unsupportedSchema: return "unsupported-schema"
            case .invalidPack: return "invalid-pack"
            case .tooLarge: return "too-large"
            case .emptyFacts: return "empty-facts"
            case .writeFailed: return "write-failed"
            }
        }

        var message: String {
            switch self {
            case .invalidJSON: return String(localized: "The memory JSON backup is not valid JSON.")
            case .unsupportedSchema: return String(localized: "This memory backup uses an unsupported schema.")
            case .invalidPack: return String(localized: "This memory backup is invalid or failed its checksum.")
            case .tooLarge: return String(localized: "The memory backup is too large.")
            case .emptyFacts: return String(localized: "The memory backup has no facts to import.")
            case .writeFailed: return String(localized: "Could not write the memory backup.")
            }
        }
    }

    struct Profile: Codable, Equatable, Sendable {
        var name: String = ""
        var language: String = ""
        var style: String = ""
        var customInstructions: String = ""

        var isEmpty: Bool {
            name.isEmpty && language.isEmpty && style.isEmpty && customInstructions.isEmpty
        }
    }

    struct Fact: Codable, Equatable, Sendable {
        var content: String
        var category: String
        var pinned: Bool
        var scope: String
        var source: String? = nil
        var createdAt: Date? = nil

        private enum CodingKeys: String, CodingKey {
            case content, category, pinned, scope, source, createdAt
        }

        init(content: String, category: String, pinned: Bool, scope: String,
             source: String? = nil, createdAt: Date? = nil) {
            self.content = content
            self.category = category
            self.pinned = pinned
            self.scope = scope
            self.source = source
            self.createdAt = createdAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            content = (try? c.decodeIfPresent(String.self, forKey: .content)) ?? ""
            category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? "fact"
            pinned = (try? c.decodeIfPresent(Bool.self, forKey: .pinned)) ?? false
            scope = (try? c.decodeIfPresent(String.self, forKey: .scope)) ?? "global"
            source = try? c.decodeIfPresent(String.self, forKey: .source)
            createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        }
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String = MemoryPortableCore.schema
        var exportedAt: Date
        var appVersion: String
        var count: Int
        var profile: Profile
        var facts: [Fact]
        var checksum: String

        private enum CodingKeys: String, CodingKey {
            case schema, exportedAt, appVersion, count, profile, facts, checksum
        }

        init(schema: String = MemoryPortableCore.schema, exportedAt: Date,
             appVersion: String, count: Int, profile: Profile, facts: [Fact], checksum: String) {
            self.schema = schema
            self.exportedAt = exportedAt
            self.appVersion = appVersion
            self.count = count
            self.profile = profile
            self.facts = facts
            self.checksum = checksum
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = (try? c.decodeIfPresent(String.self, forKey: .schema)) ?? ""
            exportedAt = (try? c.decodeIfPresent(Date.self, forKey: .exportedAt))
                ?? Date(timeIntervalSince1970: 0)
            appVersion = (try? c.decodeIfPresent(String.self, forKey: .appVersion)) ?? ""
            count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
            profile = (try? c.decodeIfPresent(Profile.self, forKey: .profile)) ?? Profile()
            facts = (try? c.decodeIfPresent([Fact].self, forKey: .facts)) ?? []
            checksum = (try? c.decodeIfPresent(String.self, forKey: .checksum)) ?? ""
        }
    }

    enum SourceFormat: String, Equatable, Sendable {
        case jsonV1 = "json-v1"
        case legacyObject = "legacy-object"
        case legacyArray = "legacy-array"
    }

    struct ParsedExport: Equatable, Sendable {
        var format: SourceFormat
        var schema: String?
        var profile: Profile?
        var facts: [MemoryImport.ParsedFact]
        var warnings: [String]
        var dropped: Int
        var bytes: Int
    }

    // MARK: - Hashing / encode

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func canonicalFactsData(_ facts: [Fact]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(facts)
    }

    static func checksum(for facts: [Fact]) -> String? {
        guard let data = canonicalFactsData(facts) else { return nil }
        return sha256Hex(data)
    }

    static func sanitizedFact(_ raw: Fact) -> Fact? {
        let content = raw.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, content.count <= maxContentCharacters else { return nil }
        let category = raw.category.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = raw.scope.trimmingCharacters(in: .whitespacesAndNewlines)
        var source = raw.source?.trimmingCharacters(in: .whitespacesAndNewlines)
        if source?.isEmpty == true { source = nil }
        if let src = source, src.count > maxSourceChars {
            source = String(src.prefix(maxSourceChars))
        }
        var created = raw.createdAt
        if let date = created {
            created = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        }
        return Fact(content: content, category: category.isEmpty ? "fact" : category,
                    pinned: raw.pinned, scope: scope.isEmpty ? "global" : scope,
                    source: source, createdAt: created)
    }

    static func makePack(profile: Profile, facts rawFacts: [Fact], appVersion: String,
                         now: Date = Date()) -> Result<Pack, Failure> {
        guard !rawFacts.isEmpty else { return .failure(.emptyFacts) }
        var facts: [Fact] = []
        for raw in rawFacts {
            if let clean = sanitizedFact(raw) {
                facts.append(clean)
            }
        }
        guard !facts.isEmpty else { return .failure(.emptyFacts) }
        guard facts.count <= maxFacts else { return .failure(.tooLarge) }
        guard let sum = checksum(for: facts) else { return .failure(.writeFailed) }
        let pack = Pack(exportedAt: now, appVersion: String(appVersion.prefix(64)),
                        count: facts.count, profile: profile, facts: facts, checksum: sum)
        guard let data = encode(pack), data.count <= maxBytes else { return .failure(.tooLarge) }
        return .success(pack)
    }

    static func encode(_ pack: Pack) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(pack)
    }

    static func encodeString(_ pack: Pack) -> String? {
        guard let data = encode(pack) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decode(data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxBytes else { return .failure(.tooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let pack = try? decoder.decode(Pack.self, from: data) else {
            return .failure(.invalidPack)
        }
        guard pack.schema == schema else { return .failure(.unsupportedSchema) }
        guard pack.count == pack.facts.count else { return .failure(.invalidPack) }
        guard pack.facts.count <= maxFacts else { return .failure(.tooLarge) }
        guard let expected = checksum(for: pack.facts), expected == pack.checksum else {
            return .failure(.invalidPack)
        }
        return .success(pack)
    }

    // MARK: - Parse (three shapes)

    private static func parsedFact(from dict: [String: Any]) -> MemoryImport.ParsedFact? {
        guard let content = dict["content"] as? String,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let category = (dict["category"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = (dict["scope"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceRaw = (dict["source"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = (sourceRaw?.isEmpty ?? true) ? nil : sourceRaw
        let pinned = (dict["pinned"] as? Bool) ?? false
        return MemoryImport.ParsedFact(content: content,
                                       category: category.isEmpty ? "fact" : category,
                                       scope: scope.isEmpty ? "global" : scope,
                                       source: source, pinned: pinned)
    }

    static func parse(data: Data) -> Result<ParsedExport, Failure> {
        guard data.count <= maxBytes else { return .failure(.tooLarge) }
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              !(object is String), !(object is NSNumber), !(object is NSNull) else {
            return .failure(.invalidJSON)
        }
        var warnings: [String] = []
        var dropped = 0

        // 1) desire-memory/1 (or object with schema key)
        if let dict = object as? [String: Any], let rawSchema = dict["schema"] as? String {
            if rawSchema != schema {
                return .failure(.unsupportedSchema)
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let pack = try? decoder.decode(Pack.self, from: data) {
                guard pack.count == pack.facts.count else { return .failure(.invalidPack) }
                guard let expected = checksum(for: pack.facts), expected == pack.checksum else {
                    return .failure(.invalidPack)
                }
                guard pack.facts.count <= maxFacts else { return .failure(.tooLarge) }
                var facts: [MemoryImport.ParsedFact] = []
                for fact in pack.facts {
                    if let clean = sanitizedFact(fact) {
                        facts.append(MemoryImport.ParsedFact(content: clean.content,
                                                             category: clean.category,
                                                             scope: clean.scope,
                                                             source: clean.source,
                                                             pinned: clean.pinned))
                    } else {
                        dropped += 1
                    }
                }
                if dropped > 0 { warnings.append("dropped-invalid-facts") }
                guard !facts.isEmpty else { return .failure(.emptyFacts) }
                return .success(ParsedExport(format: .jsonV1, schema: schema,
                                             profile: pack.profile, facts: facts,
                                             warnings: warnings, dropped: dropped,
                                             bytes: data.count))
            }
            // Valid schema but not decodable as a pack: allow manual edits only if
            // facts array is still readable (no strict checksum); treat as legacy-object
            // shape with warning.
            warnings.append("checksum-not-verified")
        }

        // 2) legacy object {profile?, facts: [...]} (exportJSON pre-v0.9.53)
        if let dict = object as? [String: Any], let list = dict["facts"] as? [[String: Any]] {
            let limited = Array(list.prefix(maxFacts))
            if list.count > maxFacts { return .failure(.tooLarge) }
            var facts: [MemoryImport.ParsedFact] = []
            for row in limited {
                if let fact = parsedFact(from: row) { facts.append(fact) } else { dropped += 1 }
            }
            if dropped > 0 { warnings.append("dropped-invalid-facts") }
            guard !facts.isEmpty else { return .failure(.emptyFacts) }
            var profile: Profile? = nil
            if let rawProfile = dict["profile"] as? [String: Any] {
                let p = Profile(name: rawProfile["name"] as? String ?? "",
                                language: rawProfile["language"] as? String ?? "",
                                style: rawProfile["style"] as? String ?? "",
                                customInstructions: rawProfile["customInstructions"] as? String ?? "")
                if !p.isEmpty { profile = p }
            }
            return .success(ParsedExport(format: .legacyObject, schema: nil,
                                         profile: profile, facts: facts,
                                         warnings: warnings, dropped: dropped,
                                         bytes: data.count))
        }

        // 3) legacy top-level array (importFacts shape / pre-v0.9.53 exportJSON facts)
        if let list = object as? [[String: Any]] {
            if list.count > maxFacts { return .failure(.tooLarge) }
            var facts: [MemoryImport.ParsedFact] = []
            for row in list {
                if let fact = parsedFact(from: row) { facts.append(fact) } else { dropped += 1 }
            }
            if dropped > 0 { warnings.append("dropped-invalid-facts") }
            guard !facts.isEmpty else { return .failure(.emptyFacts) }
            return .success(ParsedExport(format: .legacyArray, schema: nil,
                                         profile: nil, facts: facts,
                                         warnings: warnings, dropped: dropped,
                                         bytes: data.count))
        }

        return .failure(.invalidJSON)
    }

    static func parse(text: String) -> Result<ParsedExport, Failure> {
        parse(data: Data(text.utf8))
    }
}
