import Foundation

/// 模型服务档案迁移包纯逻辑（v0.9.39 A-10，Foundation-only 进 harness）。
///
/// 白名单字段、敏感 header 剥离、冲突预览/重命名；不读 Keychain、不联网、
/// 不覆盖现有档案。
nonisolated enum ModelProfilePortableCore {
    static let schema = "desire-model-profiles/1"
    static let maxProfiles = 50
    static let maxFileBytes = 1_048_576
    static let maxModels = 100
    static let maxHeaders = 64
    static let maxFieldLength = 2048

    enum ConflictPolicy: String, Codable, CaseIterable, Equatable, Sendable {
        case rename
        case skip
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidJSON = "invalid-json"
        case unsupportedSchema = "unsupported-schema"
        case tooLarge = "too-large"
        case tooManyProfiles = "too-many-profiles"
        case invalidProfile = "invalid-profile"
        case invalidEndpoint = "invalid-endpoint"
        case invalidHeader = "invalid-header"
        case emptyPack = "empty-pack"
    }

    struct PortableProfile: Codable, Equatable, Sendable {
        var name: String
        var endpoint: String
        var model: String
        var modelList: [String]
        var headers: [String: String]
        var apiFormat: String?
        var contextWindowTokens: Int?

        init(name: String, endpoint: String, model: String = "",
             modelList: [String] = [], headers: [String: String] = [:],
             apiFormat: String? = nil, contextWindowTokens: Int? = nil) {
            self.name = name
            self.endpoint = endpoint
            self.model = model
            self.modelList = modelList
            self.headers = headers
            self.apiFormat = apiFormat
            self.contextWindowTokens = contextWindowTokens
        }

        private enum CodingKeys: String, CodingKey {
            case name, endpoint, model, modelList, headers, apiFormat, contextWindowTokens
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint) ?? ""
            model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
            modelList = try c.decodeIfPresent([String].self, forKey: .modelList) ?? []
            headers = try c.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
            apiFormat = try c.decodeIfPresent(String.self, forKey: .apiFormat)
            contextWindowTokens = try c.decodeIfPresent(Int.self, forKey: .contextWindowTokens)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(name, forKey: .name)
            try c.encode(endpoint, forKey: .endpoint)
            try c.encode(model, forKey: .model)
            try c.encode(modelList, forKey: .modelList)
            try c.encode(headers, forKey: .headers)
            try c.encodeIfPresent(apiFormat, forKey: .apiFormat)
            try c.encodeIfPresent(contextWindowTokens, forKey: .contextWindowTokens)
        }
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: Date
        var profiles: [PortableProfile]
        var strippedHeaderCount: Int

        init(schema: String = ModelProfilePortableCore.schema,
             exportedAt: Date = Date(),
             profiles: [PortableProfile],
             strippedHeaderCount: Int = 0) {
            self.schema = schema
            self.exportedAt = exportedAt
            self.profiles = profiles
            self.strippedHeaderCount = strippedHeaderCount
        }

        private enum CodingKeys: String, CodingKey {
            case schema, exportedAt, profiles, strippedHeaderCount
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = try c.decodeIfPresent(String.self, forKey: .schema) ?? ""
            exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date.distantPast
            profiles = try c.decodeIfPresent([PortableProfile].self, forKey: .profiles) ?? []
            strippedHeaderCount = try c.decodeIfPresent(Int.self, forKey: .strippedHeaderCount) ?? 0
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(schema, forKey: .schema)
            try c.encode(exportedAt, forKey: .exportedAt)
            try c.encode(profiles, forKey: .profiles)
            try c.encode(strippedHeaderCount, forKey: .strippedHeaderCount)
        }
    }

    struct PreviewItem: Equatable, Sendable {
        var name: String
        var endpoint: String
        var model: String
        var nameConflict: Bool
        var endpointConflict: Bool
        var strippedHeaders: Int

        var bridgeJSON: [String: Any] {
            ["name": name, "endpoint": endpoint, "model": model,
             "nameConflict": nameConflict, "endpointConflict": endpointConflict,
             "strippedHeaders": strippedHeaders]
        }
    }

    struct Preview: Equatable, Sendable {
        var items: [PreviewItem]
        var existingNameConflictCount: Int
        var endpointConflictCount: Int
        var strippedHeaderCount: Int

        var bridgeJSON: [String: Any] {
            ["items": items.map(\.bridgeJSON),
             "profileCount": items.count,
             "existingNameConflictCount": existingNameConflictCount,
             "endpointConflictCount": endpointConflictCount,
             "strippedHeaderCount": strippedHeaderCount]
        }
    }

    struct ResolvedProfile: Equatable, Sendable {
        var originalName: String
        var name: String
        var endpoint: String
        var model: String
        var modelList: [String]
        var headers: [String: String]
        var apiFormat: String?
        var contextWindowTokens: Int?
    }

    struct ApplyPlan: Equatable, Sendable {
        var profiles: [ResolvedProfile]
        var skippedNames: [String]
    }

    static let sensitiveTokens = [
        "authorization", "cookie", "apikey", "token", "secret",
        "password", "credential", "xauth",
    ]

    /// 大小写/分隔符不敏感地剥离敏感请求头，并返回剥离计数。
    static func sanitizeHeaders(_ raw: [String: String]) -> (headers: [String: String], stripped: Int) {
        var kept: [String: String] = [:]
        var stripped = 0
        for (name, value) in raw {
            let compact = name.lowercased()
                .replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: "_", with: "")
                .replacingOccurrences(of: " ", with: "")
            if sensitiveTokens.contains(where: { compact.contains($0) }) {
                stripped += 1
            } else {
                kept[name] = value
            }
        }
        return (kept, stripped)
    }

    static func validateProfile(_ profile: PortableProfile) -> Failure? {
        let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80 else { return .invalidProfile }
        let endpoint = profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !endpoint.isEmpty, endpoint.count <= maxFieldLength else { return .invalidEndpoint }
        guard let url = URL(string: endpoint),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return .invalidEndpoint }
        guard profile.model.count <= 200 else { return .invalidProfile }
        guard profile.modelList.count <= maxModels else { return .invalidProfile }
        let models = profile.modelList.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard models.allSatisfy({ !$0.isEmpty && $0.count <= 200 }) else { return .invalidProfile }
        guard Set(models).count == models.count else { return .invalidProfile }
        guard profile.headers.count <= maxHeaders else { return .invalidHeader }
        for (headerName, value) in profile.headers {
            let trimmed = headerName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 128,
                  value.count <= maxFieldLength else { return .invalidHeader }
        }
        if let format = profile.apiFormat, !format.isEmpty,
           ![ "openai", "anthropic" ].contains(format) { return .invalidProfile }
        if let tokens = profile.contextWindowTokens,
           tokens <= 0 || tokens > 10_000_000 { return .invalidProfile }
        return nil
    }

    static func makePack(profiles: [PortableProfile], now: Date = Date()) -> Pack {
        var out: [PortableProfile] = []
        var strippedTotal = 0
        for profile in profiles {
            let sanitized = sanitizeHeaders(profile.headers)
            strippedTotal += sanitized.stripped
            var copy = profile
            copy.headers = sanitized.headers
            out.append(copy)
        }
        return Pack(exportedAt: now, profiles: out, strippedHeaderCount: strippedTotal)
    }

    static func encode(_ pack: Pack) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(pack)
    }

    static func parse(_ data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxFileBytes else { return .failure(.tooLarge) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let raw = try? decoder.decode(Pack.self, from: data) else {
            return .failure(.invalidJSON)
        }
        guard raw.schema == schema else { return .failure(.unsupportedSchema) }
        guard !raw.profiles.isEmpty else { return .failure(.emptyPack) }
        guard raw.profiles.count <= maxProfiles else { return .failure(.tooManyProfiles) }
        var normalized: [PortableProfile] = []
        var strippedTotal = 0
        for profile in raw.profiles {
            let sanitized = sanitizeHeaders(profile.headers)
            strippedTotal += sanitized.stripped
            var copy = profile
            copy.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            copy.endpoint = profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            copy.model = profile.model.trimmingCharacters(in: .whitespacesAndNewlines)
            copy.modelList = profile.modelList.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            copy.headers = sanitized.headers
            if profile.headers.count > maxHeaders { return .failure(.invalidHeader) }
            if let failure = validateProfile(copy) { return .failure(failure) }
            normalized.append(copy)
        }
        return .success(Pack(schema: schema, exportedAt: raw.exportedAt,
                             profiles: normalized, strippedHeaderCount: strippedTotal))
    }

    static func preview(_ pack: Pack, existingNames: Set<String>,
                        existingEndpoints: Set<String>) -> Preview {
        let names = Set(existingNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let endpoints = Set(existingEndpoints.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        var items: [PreviewItem] = []
        for profile in pack.profiles {
            let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let endpoint = profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            let stripped = sanitizeHeaders(profile.headers).stripped
            items.append(PreviewItem(
                name: name, endpoint: endpoint, model: profile.model,
                nameConflict: names.contains(name.lowercased()),
                endpointConflict: endpoints.contains(endpoint.lowercased()),
                strippedHeaders: stripped))
        }
        return Preview(
            items: items,
            existingNameConflictCount: items.filter(\.nameConflict).count,
            endpointConflictCount: items.filter(\.endpointConflict).count,
            strippedHeaderCount: pack.strippedHeaderCount + items.reduce(0) { $0 + $1.strippedHeaders })
    }

    static func apply(_ pack: Pack, existingNames: Set<String>,
                      policy: ConflictPolicy) -> ApplyPlan {
        var used = Set(existingNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        var resolved: [ResolvedProfile] = []
        var skipped: [String] = []
        for profile in pack.profiles {
            let base = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            var finalName = base
            if used.contains(base.lowercased()) {
                if policy == .skip {
                    skipped.append(base)
                    continue
                }
                var n = 1
                while true {
                    let suffix = n == 1 ? " (Imported)" : " (Imported \(n))"
                    let candidate = base + suffix
                    if !used.contains(candidate.lowercased()) { finalName = candidate; break }
                    n += 1
                }
            }
            used.insert(finalName.lowercased())
            var seen = Set<String>()
            let models = profile.modelList.filter { seen.insert($0).inserted }
            resolved.append(ResolvedProfile(
                originalName: base, name: finalName,
                endpoint: profile.endpoint.trimmingCharacters(in: .whitespacesAndNewlines),
                model: profile.model.trimmingCharacters(in: .whitespacesAndNewlines),
                modelList: models, headers: profile.headers,
                apiFormat: profile.apiFormat.flatMap { $0.isEmpty ? nil : $0 },
                contextWindowTokens: profile.contextWindowTokens))
        }
        return ApplyPlan(profiles: resolved, skippedNames: skipped)
    }
}
