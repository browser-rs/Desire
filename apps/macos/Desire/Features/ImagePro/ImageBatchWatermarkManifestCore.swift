import Foundation

/// 批量水印 manifest 纯逻辑（v0.9.48 I-19；v0.9.51 I-22 逐图覆盖，Foundation-only 进 harness）。
nonisolated enum ImageBatchWatermarkManifestCore {
    static let schema = "image-batch-watermark/2"
    static let legacySchema = "image-batch-watermark/1"
    static let maxAttempts = 10
    static let maxItems = 2000

    enum ItemState: String, Codable, Sendable {
        case pending, done, failed, cancelled
    }

    struct Item: Codable, Equatable, Sendable {
        var id: UUID
        var sourceRelativePath: String
        var outputRelativePath: String?
        var state: ItemState
        var attempts: Int
        var errorCode: String?
        var lastAttemptAt: Date?
        /// 逐图水印覆盖（v0.9.51 I-22）：nil = 跟随 manifest.operation。
        var override: ImageWatermarkParams? = nil

        private enum CodingKeys: String, CodingKey {
            case id, sourceRelativePath, outputRelativePath, state, attempts, errorCode, lastAttemptAt
            case override
        }

        init(id: UUID = UUID(), sourceRelativePath: String, outputRelativePath: String? = nil,
             state: ItemState = .pending, attempts: Int = 0,
             errorCode: String? = nil, lastAttemptAt: Date? = nil,
             override: ImageWatermarkParams? = nil) {
            self.id = id
            self.sourceRelativePath = sourceRelativePath
            self.outputRelativePath = outputRelativePath
            self.state = state
            self.attempts = attempts
            self.errorCode = errorCode
            self.lastAttemptAt = lastAttemptAt
            self.override = override
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
            sourceRelativePath = try c.decode(String.self, forKey: .sourceRelativePath)
            outputRelativePath = try c.decodeIfPresent(String.self, forKey: .outputRelativePath)
            state = try c.decodeIfPresent(ItemState.self, forKey: .state) ?? .pending
            attempts = try c.decodeIfPresent(Int.self, forKey: .attempts) ?? 0
            errorCode = try c.decodeIfPresent(String.self, forKey: .errorCode)
            lastAttemptAt = try c.decodeIfPresent(Date.self, forKey: .lastAttemptAt)
            override = try? c.decodeIfPresent(ImageWatermarkParams.self, forKey: .override)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(sourceRelativePath, forKey: .sourceRelativePath)
            try c.encodeIfPresent(outputRelativePath, forKey: .outputRelativePath)
            try c.encode(state, forKey: .state)
            try c.encode(attempts, forKey: .attempts)
            try c.encodeIfPresent(errorCode, forKey: .errorCode)
            try c.encodeIfPresent(lastAttemptAt, forKey: .lastAttemptAt)
            try c.encodeIfPresent(override, forKey: .override)
        }
    }

    struct Summary: Codable, Equatable, Sendable {
        var total = 0
        var done = 0
        var failed = 0
        var cancelled = 0
        var pending = 0

        init() {}
        init(items: [Item]) {
            total = items.count
            done = items.filter { $0.state == .done }.count
            failed = items.filter { $0.state == .failed }.count
            cancelled = items.filter { $0.state == .cancelled }.count
            pending = items.filter { $0.state == .pending }.count
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String = ImageBatchWatermarkManifestCore.schema
        var batchID = UUID()
        var jobID = UUID()
        var folder: String
        var outputDir: String
        var createdAt = Date()
        var operation: ImageWatermarkParams
        var items: [Item]
        var summary = Summary()

        private enum CodingKeys: String, CodingKey {
            case schema, batchID, jobID, folder, outputDir, createdAt, operation, items, summary
        }

        init(folder: String, outputDir: String, operation: ImageWatermarkParams,
             items: [Item], batchID: UUID = UUID(), jobID: UUID, createdAt: Date = Date()) {
            self.batchID = batchID
            self.jobID = jobID
            self.folder = folder
            self.outputDir = outputDir
            self.operation = operation
            self.items = items
            self.summary = Summary(items: items)
            self.createdAt = createdAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let rawSchema = try c.decodeIfPresent(String.self, forKey: .schema)
                ?? ImageBatchWatermarkManifestCore.schema
            schema = (rawSchema == ImageBatchWatermarkManifestCore.legacySchema
                || rawSchema == ImageBatchWatermarkManifestCore.schema)
                ? ImageBatchWatermarkManifestCore.schema : rawSchema
            batchID = try c.decodeIfPresent(UUID.self, forKey: .batchID) ?? UUID()
            jobID = try c.decodeIfPresent(UUID.self, forKey: .jobID) ?? UUID()
            folder = try c.decode(String.self, forKey: .folder)
            outputDir = try c.decode(String.self, forKey: .outputDir)
            createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
            operation = try c.decode(ImageWatermarkParams.self, forKey: .operation)
            items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
            summary = try c.decodeIfPresent(Summary.self, forKey: .summary) ?? Summary(items: items)
        }
    }

    static func makeManifest(folder: URL, outputDir: URL, operation: ImageWatermarkParams,
                             jobID: UUID, sourceFiles: [URL], folderRoot: URL) -> Manifest {
        let items = sourceFiles.prefix(maxItems).map { url in
            Item(sourceRelativePath: relativePath(of: url, in: folderRoot))
        }
        return Manifest(folder: folder.path, outputDir: outputDir.path,
                        operation: ImageWatermarkParams.clamped(operation),
                        items: Array(items), jobID: jobID)
    }

    static func relativePath(of url: URL, in root: URL) -> String {
        let base = root.standardizedFileURL.path
        let full = url.standardizedFileURL.path
        if full.hasPrefix(base + "/") { return String(full.dropFirst(base.count + 1)) }
        return url.lastPathComponent
    }

    static func updatedSummary(_ manifest: inout Manifest) {
        manifest.summary = Summary(items: manifest.items)
    }

    static func failedIndices(_ manifest: Manifest) -> [Int] {
        manifest.items.indices.filter { manifest.items[$0].state == .failed }
    }

    static func validate(_ manifest: Manifest) -> Bool {
        guard manifest.schema == schema || manifest.schema == legacySchema,
              !manifest.folder.isEmpty,
              !manifest.items.isEmpty, manifest.items.count <= maxItems else { return false }
        return true
    }

    // MARK: - Per-item overrides (v0.9.51 I-22)

    enum OverrideFailure: Error, Equatable, Sendable {
        case itemNotFound
        case itemDone
        case jobActive
        case invalidOverride(String)
        case invalidParams(String)

        var code: String {
            switch self {
            case .itemNotFound: return "item-not-found"
            case .itemDone: return "item-done"
            case .jobActive: return "job-active"
            case .invalidOverride: return "invalid-override"
            case .invalidParams: return "invalid-params"
            }
        }

        var validationCode: String? {
            switch self {
            case .invalidOverride(let c), .invalidParams(let c): return c
            default: return nil
            }
        }
    }

    /// nil when the item has no override or the override is valid.
    static func overrideValidationCode(for item: Item) -> String? {
        guard let override = item.override else { return nil }
        return ImageWatermarkValidation.code(override)
    }

    /// Effective params for processing; when an override exists but is invalid the
    /// caller must fail the item with `invalid-override` (do not silently fall back).
    static func effectiveParams(for item: Item, manifest: Manifest) -> ImageWatermarkParams {
        if let override = item.override, ImageWatermarkValidation.code(override) == nil {
            return ImageWatermarkParams.clamped(override)
        }
        return manifest.operation
    }

    static func effectiveSource(for item: Item) -> String {
        item.override == nil ? "batch" : "custom"
    }

    static func setOverride(itemID: UUID, params: ImageWatermarkParams?, in manifest: inout Manifest)
        -> Result<Void, OverrideFailure> {
        guard let idx = manifest.items.firstIndex(where: { $0.id == itemID }) else {
            return .failure(.itemNotFound)
        }
        guard manifest.items[idx].state != .done else { return .failure(.itemDone) }
        guard let params else {
            manifest.items[idx].override = nil
            return .success(())
        }
        if let failure = ImageWatermarkValidation.code(params) {
            return .failure(.invalidOverride(failure))
        }
        manifest.items[idx].override = ImageWatermarkParams.clamped(params)
        return .success(())
    }

    @discardableResult
    static func clearOverride(itemID: UUID, in manifest: inout Manifest) -> Result<Void, OverrideFailure> {
        guard let idx = manifest.items.firstIndex(where: { $0.id == itemID }) else {
            return .failure(.itemNotFound)
        }
        guard manifest.items[idx].state != .done else { return .failure(.itemDone) }
        manifest.items[idx].override = nil
        return .success(())
    }

    @discardableResult
    static func clearAllOverrides(in manifest: inout Manifest) -> Int {
        var count = 0
        for idx in manifest.items.indices where manifest.items[idx].state != .done {
            if manifest.items[idx].override != nil {
                manifest.items[idx].override = nil
                count += 1
            }
        }
        return count
    }

    @discardableResult
    static func setBaseOperation(_ params: ImageWatermarkParams, in manifest: inout Manifest)
        -> Result<Int, OverrideFailure> {
        if let failure = ImageWatermarkValidation.code(params) {
            return .failure(.invalidParams(failure))
        }
        manifest.operation = ImageWatermarkParams.clamped(params)
        let affected = manifest.items.filter { $0.override == nil && $0.state != .done }.count
        return .success(affected)
    }

    static func encode(_ manifest: Manifest) -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(manifest)
    }

    static func decode(_ data: Data) -> Manifest? {
        let dec = JSONDecoder()
        guard let manifest = try? dec.decode(Manifest.self, from: data),
              validate(manifest) else { return nil }
        return manifest
    }

    static func operationValid(_ params: ImageWatermarkParams) -> String? {
        ImageWatermarkValidation.code(params)
    }
}
