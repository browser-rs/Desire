import Foundation

/// 批量水印 manifest 纯逻辑（v0.9.48 I-19，Foundation-only 进 harness）。
nonisolated enum ImageBatchWatermarkManifestCore {
    static let schema = "image-batch-watermark/1"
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

        private enum CodingKeys: String, CodingKey {
            case id, sourceRelativePath, outputRelativePath, state, attempts, errorCode, lastAttemptAt
        }

        init(id: UUID = UUID(), sourceRelativePath: String, outputRelativePath: String? = nil,
             state: ItemState = .pending, attempts: Int = 0,
             errorCode: String? = nil, lastAttemptAt: Date? = nil) {
            self.id = id
            self.sourceRelativePath = sourceRelativePath
            self.outputRelativePath = outputRelativePath
            self.state = state
            self.attempts = attempts
            self.errorCode = errorCode
            self.lastAttemptAt = lastAttemptAt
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
            schema = try c.decodeIfPresent(String.self, forKey: .schema) ?? ImageBatchWatermarkManifestCore.schema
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
        guard manifest.schema == schema, !manifest.folder.isEmpty,
              !manifest.items.isEmpty, manifest.items.count <= maxItems else { return false }
        return true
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
