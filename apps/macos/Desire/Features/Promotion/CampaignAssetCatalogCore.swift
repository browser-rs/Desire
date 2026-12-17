import Foundation

/// 运营战役素材清单（v0.9.35 B-07，Foundation-only 进 harness）。
/// manifest 只保存相对战役素材目录的路径、来源/时间、哈希/字节数、尺寸和
/// 渠道变体映射；不保存正文/凭据，写入前校验相对路径与 200 条上限。
nonisolated enum CampaignAssetCatalogCore {
    static let schema = "campaign-assets/1"
    static let maxRecords = 200

    enum SourceKind: String, Codable, CaseIterable {
        case contextMenu = "context-menu"
        case agentTool = "agent-tool"
        case manual
        case legacy
    }

    struct ValidationError: Error, Equatable {
        let code: String
        let message: String
    }

    struct Record: Codable, Equatable, Identifiable {
        var id: UUID
        /// Relative to CampaignAssets/<campaignID>/ (never absolute; no "..").
        var path: String
        var originalPath: String?
        var sourceURL: String?
        var pageURL: String?
        var pageTitle: String?
        var capturedAt: Date
        var sourceKind: SourceKind
        var sha256: String
        var byteCount: Int
        var width: Int?
        var height: Int?
        /// channelSlug → relative path inside the same campaign asset directory.
        var variants: [String: String]
        var licenseNote: String?

        private enum CodingKeys: String, CodingKey {
            case id, path, originalPath, sourceURL, pageURL, pageTitle, capturedAt,
                 sourceKind, sha256, byteCount, width, height, variants, licenseNote
        }

        init(id: UUID = UUID(), path: String, originalPath: String? = nil,
             sourceURL: String? = nil, pageURL: String? = nil, pageTitle: String? = nil,
             capturedAt: Date = Date(), sourceKind: SourceKind,
             sha256: String, byteCount: Int, width: Int? = nil, height: Int? = nil,
             variants: [String: String] = [:], licenseNote: String? = nil) {
            self.id = id
            self.path = path
            self.originalPath = originalPath
            self.sourceURL = sourceURL
            self.pageURL = pageURL
            self.pageTitle = pageTitle
            self.capturedAt = capturedAt
            self.sourceKind = sourceKind
            self.sha256 = sha256
            self.byteCount = byteCount
            self.width = width
            self.height = height
            self.variants = variants
            self.licenseNote = licenseNote
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
            originalPath = try c.decodeIfPresent(String.self, forKey: .originalPath)
            sourceURL = try c.decodeIfPresent(String.self, forKey: .sourceURL)
            pageURL = try c.decodeIfPresent(String.self, forKey: .pageURL)
            pageTitle = try c.decodeIfPresent(String.self, forKey: .pageTitle)
            capturedAt = try c.decodeIfPresent(Date.self, forKey: .capturedAt)
                ?? Date(timeIntervalSince1970: 0)
            sourceKind = try c.decodeIfPresent(SourceKind.self, forKey: .sourceKind) ?? .legacy
            sha256 = try c.decodeIfPresent(String.self, forKey: .sha256) ?? ""
            byteCount = try c.decodeIfPresent(Int.self, forKey: .byteCount) ?? 0
            width = try c.decodeIfPresent(Int.self, forKey: .width)
            height = try c.decodeIfPresent(Int.self, forKey: .height)
            variants = try c.decodeIfPresent([String: String].self, forKey: .variants) ?? [:]
            licenseNote = try c.decodeIfPresent(String.self, forKey: .licenseNote)
        }
    }

    struct Manifest: Codable, Equatable {
        var schema: String
        var records: [Record]

        init(schema: String = CampaignAssetCatalogCore.schema, records: [Record] = []) {
            self.schema = schema
            self.records = records
        }

        private enum CodingKeys: String, CodingKey {
            case schema, records
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = try c.decodeIfPresent(String.self, forKey: .schema)
                ?? CampaignAssetCatalogCore.schema
            records = try c.decodeIfPresent([Record].self, forKey: .records) ?? []
        }
    }

    enum MergeOutcome: Equatable {
        case added
        case duplicate(existingID: UUID)
        case limitReached
    }

    static func isSafeRelativePath(_ raw: String) -> Bool {
        let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, path == raw, !path.hasPrefix("/"), !path.hasPrefix("~"),
              !path.contains("\\"), !path.contains("\0"), !path.contains("://") else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty else { return false }
        for part in parts {
            if part.isEmpty || part == "." || part == ".." { return false }
        }
        return true
    }

    static func shaPrefix(_ record: Record) -> String {
        String(record.sha256.prefix(12))
    }

    static func merge(_ record: Record, into manifest: inout Manifest) -> MergeOutcome {
        if !record.sha256.isEmpty {
            let source = record.sourceURL ?? ""
            if let existing = manifest.records.first(where: {
                $0.sha256 == record.sha256 && ($0.sourceURL ?? "") == source
            }) {
                return .duplicate(existingID: existing.id)
            }
        }
        guard manifest.records.count < maxRecords else { return .limitReached }
        manifest.records.append(record)
        return .added
    }

    static func validate(_ manifest: Manifest) -> [ValidationError] {
        var errors: [ValidationError] = []
        if manifest.schema != schema {
            errors.append(.init(code: "manifest-invalid",
                message: String(localized: "Unsupported campaign asset manifest schema.")))
        }
        if manifest.records.count > maxRecords {
            errors.append(.init(code: "manifest-limit",
                message: String(localized: "Campaign asset manifest exceeds the 200-record limit.")))
        }
        var ids = Set<UUID>()
        var paths = Set<String>()
        for record in manifest.records {
            if !isSafeRelativePath(record.path) {
                errors.append(.init(code: "asset-unsafe-path",
                    message: String(localized: "Asset path escapes the campaign asset directory.")))
            } else if !paths.insert(record.path).inserted {
                errors.append(.init(code: "manifest-invalid",
                    message: String(localized: "Duplicate asset path in campaign asset manifest.")))
            }
            for (slug, variant) in record.variants {
                if slug.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !isSafeRelativePath(variant) {
                    errors.append(.init(code: "asset-unsafe-path",
                        message: String(localized: "Asset variant path is unsafe or missing a channel slug.")))
                }
            }
            if !ids.insert(record.id).inserted {
                errors.append(.init(code: "manifest-invalid",
                    message: String(localized: "Duplicate asset id in campaign asset manifest.")))
            }
        }
        return errors
    }

    static func encode(_ manifest: Manifest) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(manifest)
    }

    static func decode(_ data: Data) -> Result<Manifest, ValidationError> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let manifest: Manifest
        do {
            manifest = try decoder.decode(Manifest.self, from: data)
        } catch {
            return .failure(.init(code: "manifest-invalid",
                message: String(localized: "Campaign asset manifest could not be decoded.")))
        }
        let errors = validate(manifest)
        if let first = errors.first { return .failure(first) }
        return .success(manifest)
    }

    static func summaryJSON(_ record: Record) -> [String: Any] {
        var out: [String: Any] = [
            "id": record.id.uuidString,
            "path": record.path,
            "sourceKind": record.sourceKind.rawValue,
            "capturedAt": record.capturedAt.timeIntervalSince1970,
            "sha256Prefix": shaPrefix(record),
            "byteCount": record.byteCount,
            "variants": record.variants,
        ]
        if let sourceURL = record.sourceURL { out["sourceURL"] = sourceURL }
        if let pageURL = record.pageURL { out["pageURL"] = pageURL }
        if let pageTitle = record.pageTitle { out["pageTitle"] = pageTitle }
        if let width = record.width { out["width"] = width }
        if let height = record.height { out["height"] = height }
        if let licenseNote = record.licenseNote { out["licenseNote"] = licenseNote }
        return out
    }
}
