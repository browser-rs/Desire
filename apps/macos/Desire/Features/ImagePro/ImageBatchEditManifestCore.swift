import Foundation

/// 图片批量编辑 manifest（v0.9.33 I-05，Foundation-only 进 harness）。
/// 与 ImageBatchEXIF 的 manifest 相互独立：只服务 `ImageBatchEditStore` 的
/// 批量修图/缩放/转码/抠图；记录逐项状态、错误码、尝试次数与相对路径，
/// 不保存像素/base64/源内容。
nonisolated enum ImageBatchEditManifestCore {
    enum ItemState: String, Codable, CaseIterable, Sendable {
        case pending, done, failed, cancelled, skipped
    }

    enum ErrorCode: String, Codable, CaseIterable, Sendable {
        case sourceMissing = "source-missing"
        case largeImageLimit = "large-image-limit"
        case loadFailed = "load-failed"
        case cutoutNoSubject = "cutout-no-subject"
        case cutoutFailed = "cutout-failed"
        case renderFailed = "render-failed"
        case writeFailed = "write-failed"
        case verifyFailed = "verify-failed"
        case invalidOverride = "invalid-override"
        case cancelled
        case unknown
    }

    struct Operation: Codable, Equatable, Sendable {
        var format: String
        var quality: Double
        var longEdge: Int?
        var presetName: String?
        var filterRaw: String?
        var cutout: Bool
        /// 内联调整参数的 JSON（非敏感数值；nil = 无内联参数）。
        var adjustJSON: String? = nil

        init(format: String, quality: Double, longEdge: Int? = nil,
             presetName: String? = nil, filterRaw: String? = nil,
             cutout: Bool = false, adjustJSON: String? = nil) {
            self.format = format
            self.quality = quality
            self.longEdge = longEdge
            self.presetName = presetName
            self.filterRaw = filterRaw
            self.cutout = cutout
            self.adjustJSON = adjustJSON
        }
    }

    struct Item: Codable, Equatable, Sendable, Identifiable {
        var id: UUID = UUID()
        var sourceRelativePath: String
        var outputRelativePath: String?
        var state: ItemState = .pending
        var errorCode: ErrorCode?
        var attempts: Int = 0
        var lastAttemptAt: Date?
        /// 逐图参数覆盖（v0.9.52 I-23）：nil = 跟随 manifest.operation（base）。
        var override: Operation? = nil

        init(id: UUID = UUID(), sourceRelativePath: String,
             outputRelativePath: String? = nil, state: ItemState = .pending,
             errorCode: ErrorCode? = nil, attempts: Int = 0,
             lastAttemptAt: Date? = nil, override: Operation? = nil) {
            self.id = id
            self.sourceRelativePath = sourceRelativePath
            self.outputRelativePath = outputRelativePath
            self.state = state
            self.errorCode = errorCode
            self.attempts = attempts
            self.lastAttemptAt = lastAttemptAt
            self.override = override
        }

        private enum CodingKeys: String, CodingKey {
            case id, sourceRelativePath, outputRelativePath, state, errorCode, attempts, lastAttemptAt
            case override
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            sourceRelativePath = try c.decode(String.self, forKey: .sourceRelativePath)
            outputRelativePath = try c.decodeIfPresent(String.self, forKey: .outputRelativePath)
            state = try c.decodeIfPresent(ItemState.self, forKey: .state) ?? .pending
            errorCode = try c.decodeIfPresent(ErrorCode.self, forKey: .errorCode)
            attempts = try c.decodeIfPresent(Int.self, forKey: .attempts) ?? 0
            lastAttemptAt = try c.decodeIfPresent(Date.self, forKey: .lastAttemptAt)
            override = try? c.decodeIfPresent(Operation.self, forKey: .override)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(sourceRelativePath, forKey: .sourceRelativePath)
            try c.encodeIfPresent(outputRelativePath, forKey: .outputRelativePath)
            try c.encode(state, forKey: .state)
            try c.encodeIfPresent(errorCode, forKey: .errorCode)
            try c.encode(attempts, forKey: .attempts)
            try c.encodeIfPresent(lastAttemptAt, forKey: .lastAttemptAt)
            try c.encodeIfPresent(override, forKey: .override)
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var version: Int = 2
        var batchID: UUID
        var folder: String
        var outputDirName: String
        var operation: Operation
        var createdAt: Date
        var updatedAt: Date
        var items: [Item]

        init(batchID: UUID, folder: String, outputDirName: String,
             operation: Operation, createdAt: Date, updatedAt: Date,
             items: [Item], version: Int = 2) {
            self.version = version
            self.batchID = batchID
            self.folder = folder
            self.outputDirName = outputDirName
            self.operation = operation
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.items = items
        }

        private enum CodingKeys: String, CodingKey {
            case version, batchID, folder, outputDirName, operation, createdAt, updatedAt, items
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            // v0.9.52 I-23：v1 manifest（无逐图 override）解码兼容；写出统一升 v2。
            let rawVersion = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
            version = rawVersion == 1 ? 2 : rawVersion
            batchID = try c.decode(UUID.self, forKey: .batchID)
            folder = try c.decode(String.self, forKey: .folder)
            outputDirName = try c.decode(String.self, forKey: .outputDirName)
            operation = try c.decode(Operation.self, forKey: .operation)
            createdAt = try c.decode(Date.self, forKey: .createdAt)
            updatedAt = try c.decode(Date.self, forKey: .updatedAt)
            items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
        }
    }

    struct Summary: Equatable, Sendable {
        var total: Int
        var done: Int
        var failed: Int
        var pending: Int
        var cancelled: Int
        var skipped: Int

        var bridgeJSON: [String: Any] {
            ["total": total, "done": done, "failed": failed, "pending": pending,
             "cancelled": cancelled, "skipped": skipped]
        }
    }

    enum ValidationFailure: String, Error, Equatable, Sendable {
        case manifestInvalid = "manifest-invalid"
        case invalidVersion = "invalid-version"
        case invalidPath = "invalid-path"
        case duplicateID = "duplicate-id"
    }

    static let currentVersion = 2
    static let legacyVersion = 1
    static let supportedFormats: Set<String> = ["jpeg", "png", "heic"]
    static let manifestFileName = "manifest.json"
    static let backupFileName = "manifest.json.bak"

    // MARK: - 路径与计划

    static func isValidRelativePath(_ raw: String) -> Bool {
        guard !raw.isEmpty, !raw.hasPrefix("/"), !raw.hasPrefix("~"),
              !raw.contains("\\"), !raw.contains("\0") else { return false }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return false }
        return !parts.contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    static func resolveInside(_ base: URL, relative: String) -> URL? {
        guard isValidRelativePath(relative) else { return nil }
        let baseURL = base.standardizedFileURL
        let target = baseURL.appendingPathComponent(relative).standardizedFileURL
        let basePath = baseURL.path
        let targetPath = target.path
        guard targetPath == basePath || targetPath.hasPrefix(basePath + "/") else { return nil }
        return target
    }

    static func relativePath(of url: URL, in folder: URL) -> String? {
        let folderURL = folder.standardizedFileURL
        let fileURL = url.standardizedFileURL
        let prefix = folderURL.path.hasSuffix("/") ? folderURL.path : folderURL.path + "/"
        guard fileURL.path.hasPrefix(prefix) else { return nil }
        let relative = String(fileURL.path.dropFirst(prefix.count))
        return isValidRelativePath(relative) ? relative : nil
    }

    /// 稳定按相对路径排序并去重；只保留位于 folder 内的文件。
    static func plannedItems(files: [URL], folder: URL) -> [Item] {
        let relatives = Set(files.compactMap { relativePath(of: $0, in: folder) }).sorted()
        return relatives.map { Item(sourceRelativePath: $0) }
    }

    static func makeManifest(batchID: UUID, folder: URL, outputDirName: String,
                             operation: Operation, files: [URL],
                             now: Date = Date()) -> Manifest {
        Manifest(batchID: batchID, folder: folder.standardizedFileURL.path,
                 outputDirName: outputDirName, operation: operation,
                 createdAt: now, updatedAt: now,
                 items: plannedItems(files: files, folder: folder))
    }

    static func retryIndices(_ manifest: Manifest) -> [Int] {
        manifest.items.indices.filter { manifest.items[$0].state == .failed }
    }

    /// 取消后继续剩余项：只取 `cancelled` 与 `pending`（不重跑 done/failed/skipped）。
    static func resumeIndices(_ manifest: Manifest) -> [Int] {
        manifest.items.indices.filter {
            let state = manifest.items[$0].state
            return state == .cancelled || state == .pending
        }
    }

    // MARK: - Per-item overrides (v0.9.52 I-23)

    enum OverrideFailure: Error, Equatable, Sendable {
        case jobNotFound
        case notImageBatch
        case manifestMissing
        case manifestInvalid
        case itemNotFound
        case itemDone
        case jobActive
        case invalidOverride(String)
        case invalidParams(String)

        var code: String {
            switch self {
            case .jobNotFound: return "invalid-job"
            case .notImageBatch: return "not-image-batch"
            case .manifestMissing: return "manifest-missing"
            case .manifestInvalid: return "manifest-invalid"
            case .itemNotFound: return "item-not-found"
            case .itemDone: return "item-done"
            case .jobActive: return "job-active"
            case .invalidOverride: return "invalid-override"
            case .invalidParams: return "invalid-params"
            }
        }

        /// Detailed sub-reason for `invalid-override` / `invalid-params`.
        var reason: String? {
            switch self {
            case .invalidOverride(let c), .invalidParams(let c): return c
            default: return nil
            }
        }
    }

    /// nil when the operation is structurally valid; otherwise a stable reason code.
    static func overrideValidationCode(_ op: Operation) -> String? {
        let format = op.format.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard supportedFormats.contains(format) else { return "invalid-format" }
        guard op.quality.isFinite, op.quality >= 0, op.quality <= 1 else { return "invalid-quality" }
        if let edge = op.longEdge, edge < 16 || edge > 20000 { return "invalid-long-edge" }
        if op.cutout && format != "png" { return "invalid-cutout-format" }
        return nil
    }

    static func sanitizedOperation(_ op: Operation) -> Operation {
        var out = op
        out.format = op.format.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        out.quality = min(1, max(0, op.quality))
        if let edge = op.longEdge { out.longEdge = min(20000, max(16, edge)) }
        let preset = op.presetName?.trimmingCharacters(in: .whitespacesAndNewlines)
        out.presetName = (preset?.isEmpty ?? true) ? nil : preset
        let filter = op.filterRaw?.trimmingCharacters(in: .whitespacesAndNewlines)
        out.filterRaw = (filter?.isEmpty ?? true) ? nil : filter
        let adjust = op.adjustJSON?.trimmingCharacters(in: .whitespacesAndNewlines)
        out.adjustJSON = (adjust?.isEmpty ?? true) ? nil : adjust
        return out
    }

    /// Effective operation for processing; when an override exists but is invalid the
    /// caller must fail the item with `invalid-override` (do not silently fall back).
    static func effectiveOperation(for item: Item, manifest: Manifest) -> Operation {
        guard let override = item.override else { return manifest.operation }
        if overrideValidationCode(override) != nil { return override }
        return sanitizedOperation(override)
    }

    static func effectiveSource(for item: Item) -> String {
        item.override == nil ? "batch" : "custom"
    }

    static func setOverride(itemID: UUID, operation: Operation?, in manifest: inout Manifest)
        -> Result<Void, OverrideFailure> {
        guard let idx = manifest.items.firstIndex(where: { $0.id == itemID }) else {
            return .failure(.itemNotFound)
        }
        guard manifest.items[idx].state != .done else { return .failure(.itemDone) }
        guard let operation else {
            manifest.items[idx].override = nil
            return .success(())
        }
        if let code = overrideValidationCode(operation) {
            return .failure(.invalidOverride(code))
        }
        manifest.items[idx].override = sanitizedOperation(operation)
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
    static func setBaseOperation(_ operation: Operation, in manifest: inout Manifest)
        -> Result<Int, OverrideFailure> {
        if let code = overrideValidationCode(operation) {
            return .failure(.invalidParams(code))
        }
        manifest.operation = sanitizedOperation(operation)
        let affected = manifest.items.filter { $0.override == nil && $0.state != .done }.count
        return .success(affected)
    }

    // MARK: - 状态迁移与摘要

    static func summary(_ manifest: Manifest) -> Summary {
        var done = 0, failed = 0, pending = 0, cancelled = 0, skipped = 0
        for item in manifest.items {
            switch item.state {
            case .done: done += 1
            case .failed: failed += 1
            case .pending: pending += 1
            case .cancelled: cancelled += 1
            case .skipped: skipped += 1
            }
        }
        return Summary(total: manifest.items.count, done: done, failed: failed,
                       pending: pending, cancelled: cancelled, skipped: skipped)
    }

    /// 单项终态更新：done/failed 的 attempts 单调 +1；done 必须写回合法输出相对路径；
    /// failed 清掉输出路径并记录错误码；done 清掉错误码。
    @discardableResult
    static func mark(_ manifest: inout Manifest, index: Int,
                     state: ItemState, errorCode: ErrorCode? = nil,
                     outputRelativePath: String? = nil,
                     now: Date = Date()) -> Bool {
        guard manifest.items.indices.contains(index) else { return false }
        if state == .done {
            guard let outputRelativePath, isValidRelativePath(outputRelativePath) else {
                return false
            }
            manifest.items[index].outputRelativePath = outputRelativePath
            manifest.items[index].errorCode = nil
            manifest.items[index].attempts += 1
        } else if state == .failed {
            manifest.items[index].outputRelativePath = nil
            manifest.items[index].errorCode = errorCode ?? .unknown
            manifest.items[index].attempts += 1
        } else if state == .skipped {
            manifest.items[index].outputRelativePath = nil
            manifest.items[index].errorCode = errorCode
        } else if state == .pending || state == .cancelled {
            if state == .cancelled {
                manifest.items[index].outputRelativePath = nil
                manifest.items[index].errorCode = .cancelled
            }
        }
        manifest.items[index].state = state
        manifest.items[index].lastAttemptAt = now
        manifest.updatedAt = now
        return true
    }

    /// 取消：只把仍 pending 的项标 cancelled；已完成/失败/跳过保持不动。
    @discardableResult
    static func cancelPending(_ manifest: inout Manifest, now: Date = Date()) -> Int {
        var count = 0
        for index in manifest.items.indices where manifest.items[index].state == .pending {
            manifest.items[index].state = .cancelled
            manifest.items[index].errorCode = .cancelled
            manifest.items[index].lastAttemptAt = now
            count += 1
        }
        if count > 0 { manifest.updatedAt = now }
        return count
    }

    // MARK: - 校验

    static func validate(_ manifest: Manifest) -> ValidationFailure? {
        guard manifest.version == currentVersion || manifest.version == legacyVersion else {
            return .invalidVersion
        }
        guard !manifest.folder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              isValidRelativePath(manifest.outputDirName),
              !manifest.outputDirName.contains("/"),
              !manifest.operation.format.trimmingCharacters(in: .whitespaces).isEmpty else {
            return .manifestInvalid
        }
        var ids = Set<UUID>()
        for item in manifest.items {
            guard ids.insert(item.id).inserted else { return .duplicateID }
            guard isValidRelativePath(item.sourceRelativePath) else { return .invalidPath }
            if let output = item.outputRelativePath {
                guard isValidRelativePath(output) else { return .invalidPath }
            }
            if item.state == .done {
                guard item.outputRelativePath != nil else { return .manifestInvalid }
            }
            if item.attempts < 0 { return .manifestInvalid }
        }
        return nil
    }

    // MARK: - 输出回读校验

    struct ReadbackExpectation: Equatable, Sendable {
        var sourceWidth: Int
        var sourceHeight: Int
        var format: String
        var longEdge: Int?
        var cutout: Bool
    }

    struct Readback: Equatable, Sendable {
        var readable: Bool
        var width: Int
        var height: Int
        var format: String
        var hasAlpha: Bool

        init(readable: Bool, width: Int, height: Int, format: String,
             hasAlpha: Bool) {
            self.readable = readable
            self.width = width
            self.height = height
            self.format = format
            self.hasAlpha = hasAlpha
        }
    }

    /// 与 ImageBatchEditStore 的缩放规则一致：长边超过 longEdge 才等比缩小，
    /// 不放大；不使用偶数取整。
    static func expectedDimensions(sourceWidth: Int, sourceHeight: Int,
                                   longEdge: Int?) -> (width: Int, height: Int) {
        guard let edge = longEdge, edge >= 16,
              sourceWidth > 0, sourceHeight > 0 else {
            return (sourceWidth, sourceHeight)
        }
        let longest = max(sourceWidth, sourceHeight)
        guard longest > edge else { return (sourceWidth, sourceHeight) }
        let scale = Double(edge) / Double(longest)
        return (max(1, Int((Double(sourceWidth) * scale).rounded())),
                max(1, Int((Double(sourceHeight) * scale).rounded())))
    }

    /// 回读校验失败统一映射 `verify-failed`：可读/尺寸/格式/抠图 alpha。
    static func verifyReadback(expectation: ReadbackExpectation,
                               actual: Readback) -> ErrorCode? {
        guard actual.readable else { return .verifyFailed }
        let expected = expectedDimensions(sourceWidth: expectation.sourceWidth,
                                          sourceHeight: expectation.sourceHeight,
                                          longEdge: expectation.longEdge)
        guard actual.width == expected.width, actual.height == expected.height else {
            return .verifyFailed
        }
        let wantFormat = expectation.format.lowercased()
        guard actual.format.lowercased() == wantFormat else { return .verifyFailed }
        if expectation.cutout {
            guard wantFormat == "png", actual.hasAlpha else { return .verifyFailed }
        }
        return nil
    }
}
