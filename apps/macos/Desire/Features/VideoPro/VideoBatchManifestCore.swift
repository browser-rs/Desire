import Foundation

/// 视频批量逐项 manifest（v0.9.45 W-17，Foundation-only 进 harness）。
/// 只记录相对源目录/输出目录的安全路径、逐项状态、错误码与尝试次数；
/// 不保存绝对源/输出路径、媒体内容或任何源文件字节。
nonisolated enum VideoBatchManifestCore {
    enum Mode: String, Codable, CaseIterable, Sendable {
        case trim
        case audio
        case concat
    }

    enum ItemState: String, Codable, CaseIterable, Sendable {
        case pending
        case done
        case failed
        case cancelled
        case skipped
    }

    enum ErrorCode: String, Codable, CaseIterable, Sendable {
        case sourceMissing = "source-missing"
        case readFailed = "read-failed"
        case renderFailed = "render-failed"
        case writeFailed = "write-failed"
        case cancelled
        case unknown
    }

    struct Options: Codable, Equatable, Sendable {
        var start: Double?
        var end: Double?
        var recursive: Bool
        var height: Double?

        init(start: Double? = nil, end: Double? = nil,
             recursive: Bool = false, height: Double? = nil) {
            self.start = start
            self.end = end
            self.recursive = recursive
            self.height = height
        }
    }

    struct Item: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var sourceRelativePath: String
        var outputRelativePath: String?
        var state: ItemState
        var errorCode: ErrorCode?
        var attempts: Int
        var lastAttemptAt: Date?

        init(id: UUID = UUID(), sourceRelativePath: String,
             outputRelativePath: String? = nil,
             state: ItemState = .pending, errorCode: ErrorCode? = nil,
             attempts: Int = 0, lastAttemptAt: Date? = nil) {
            self.id = id
            self.sourceRelativePath = sourceRelativePath
            self.outputRelativePath = outputRelativePath
            self.state = state
            self.errorCode = errorCode
            self.attempts = attempts
            self.lastAttemptAt = lastAttemptAt
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var version: Int
        var mode: Mode
        var options: Options
        var outputDirectoryName: String
        var items: [Item]
        var concatOutputRelativePath: String?
        var createdAt: Date
        var updatedAt: Date

        init(version: Int = 1, mode: Mode, options: Options,
             outputDirectoryName: String, items: [Item],
             concatOutputRelativePath: String? = nil,
             createdAt: Date, updatedAt: Date) {
            self.version = version
            self.mode = mode
            self.options = options
            self.outputDirectoryName = outputDirectoryName
            self.items = items
            self.concatOutputRelativePath = concatOutputRelativePath
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    struct Summary: Equatable, Sendable {
        var total: Int
        var done: Int
        var failed: Int
        var pending: Int
        var cancelled: Int
        var skipped: Int
        var attemptsSum: Int
        var retryableCount: Int

        var bridgeJSON: [String: Any] {
            [
                "total": total,
                "done": done,
                "failed": failed,
                "pending": pending,
                "cancelled": cancelled,
                "skipped": skipped,
                "attemptsSum": attemptsSum,
                "retryableCount": retryableCount,
            ]
        }
    }

    enum ValidationFailure: String, Error, Equatable, Sendable {
        case manifestInvalid = "manifest-invalid"
        case invalidVersion = "invalid-version"
        case tooManyItems = "too-many-items"
        case manifestTooLarge = "manifest-too-large"
        case invalidOutputDirectory = "invalid-output-directory"
        case invalidOptions = "invalid-options"
        case pathEscape = "path-escape"
        case duplicateID = "duplicate-id"
        case duplicateOutput = "duplicate-output"
        case missingOutput = "missing-output"
        case invalidErrorCode = "invalid-error-code"
        case attemptsOutOfRange = "attempts-out-of-range"
    }

    static let currentVersion = 1
    static let manifestFileName = "manifest.json"
    static let backupFileName = "manifest.json.bak"
    static let maxItems = 5_000
    static let maxAttempts = 99
    static let maxManifestBytes = 1024 * 1024
    static let allowedOutputDirectoryNames: Set<String> = ["Audio", "Merged", "Trimmed"]

    // MARK: - 路径安全

    static func isValidRelativePath(_ raw: String) -> Bool {
        guard !raw.isEmpty,
              !raw.hasPrefix("/"),
              !raw.hasPrefix("~"),
              !raw.contains("\\"),
              !raw.contains("\0") else { return false }
        let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return false }
        return !parts.contains {
            $0.isEmpty || $0 == "." || $0 == ".."
        }
    }

    /// 词法解析：拒绝绝对路径、`..`、反斜杠与任何逃出 base 的路径。
    static func resolveInside(_ base: URL, relative: String) -> URL? {
        guard isValidRelativePath(relative) else { return nil }
        let baseURL = base.standardizedFileURL
        let target = baseURL.appendingPathComponent(relative).standardizedFileURL
        let basePath = baseURL.path
        let targetPath = target.path
        guard targetPath == basePath || targetPath.hasPrefix(basePath + "/") else {
            return nil
        }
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

    // MARK: - 计划 / 构造

    static func outputDirectoryName(for mode: Mode) -> String {
        switch mode {
        case .trim: return "Trimmed"
        case .audio: return "Audio"
        case .concat: return "Merged"
        }
    }

    static func concatOutputFileName(audioOnly: Bool) -> String {
        audioOnly ? "merged.m4a" : "merged.mp4"
    }

    static func plannedItems(relativePaths: [String]) -> [Item] {
        let relatives = Set(relativePaths.filter { isValidRelativePath($0) }).sorted()
        return relatives.map { Item(sourceRelativePath: $0) }
    }

    static func plannedItems(files: [URL], folder: URL) -> [Item] {
        plannedItems(relativePaths: files.compactMap { relativePath(of: $0, in: folder) })
    }

    static func makeManifest(files: [URL], folder: URL, options: Options,
                             mode: Mode, outputDirectoryName: String? = nil,
                             now: Date = Date()) -> Manifest {
        makeManifest(relativePaths: files.compactMap { relativePath(of: $0, in: folder) },
                     options: options, mode: mode,
                     outputDirectoryName: outputDirectoryName, now: now)
    }

    static func makeManifest(files: [String], options: Options, mode: Mode,
                             outputDirectoryName: String? = nil,
                             now: Date = Date()) -> Manifest {
        makeManifest(relativePaths: files, options: options, mode: mode,
                     outputDirectoryName: outputDirectoryName, now: now)
    }

    static func makeManifest(relativePaths: [String], options: Options, mode: Mode,
                             outputDirectoryName: String? = nil,
                             now: Date = Date()) -> Manifest {
        Manifest(version: currentVersion, mode: mode, options: options,
                 outputDirectoryName: outputDirectoryName ?? Self.outputDirectoryName(for: mode),
                 items: plannedItems(relativePaths: relativePaths),
                 createdAt: now, updatedAt: now)
    }

    /// 单项输出命名（trim/audio 逐项）：`<base>-trimmed.mp4` / `<base>.m4a`，
    /// counter ≥ 2 时加 `-2`/`-3`；保持旧版避让命名不变。
    static func outputFileName(sourceRelativePath: String, mode: Mode,
                               counter: Int = 1) -> String {
        let last = (sourceRelativePath as NSString).lastPathComponent
        let base = (last as NSString).deletingPathExtension
        let suffix: String
        let ext: String
        switch mode {
        case .audio:
            suffix = ""
            ext = "m4a"
        case .trim, .concat:
            suffix = mode == .trim ? "-trimmed" : ""
            ext = "mp4"
        }
        let n = max(1, counter)
        let stem = n <= 1 ? "\(base)\(suffix)" : "\(base)\(suffix)-\(n)"
        return "\(stem).\(ext)"
    }

    // MARK: - 状态迁移 / 摘要

    static func retryIndices(_ manifest: Manifest) -> [Int] {
        guard manifest.mode != .concat else { return [] }
        return manifest.items.indices.filter { manifest.items[$0].state == .failed }
    }

    static func summary(_ manifest: Manifest) -> Summary {
        var done = 0, failed = 0, pending = 0, cancelled = 0, skipped = 0
        var attemptsSum = 0
        for item in manifest.items {
            attemptsSum += item.attempts
            switch item.state {
            case .done: done += 1
            case .failed: failed += 1
            case .pending: pending += 1
            case .cancelled: cancelled += 1
            case .skipped: skipped += 1
            }
        }
        let retryable = manifest.mode == .concat ? 0 : failed
        return Summary(total: manifest.items.count, done: done, failed: failed,
                       pending: pending, cancelled: cancelled, skipped: skipped,
                       attemptsSum: attemptsSum, retryableCount: retryable)
    }

    /// 单项终态更新：只有 done/failed 递增 attempts（上限 99）；
    /// done 必须带合法输出相对路径；failed 清空输出并记录错误码（缺省 unknown）。
    @discardableResult
    static func mark(_ manifest: inout Manifest, index: Int,
                     state: ItemState, outputRelativePath: String? = nil,
                     errorCode: ErrorCode? = nil,
                     now: Date = Date()) -> Bool {
        guard manifest.items.indices.contains(index) else { return false }
        switch state {
        case .done:
            guard let outputRelativePath,
                  isValidRelativePath(outputRelativePath) else { return false }
            manifest.items[index].outputRelativePath = outputRelativePath
            manifest.items[index].errorCode = nil
            manifest.items[index].attempts = min(maxAttempts, manifest.items[index].attempts + 1)
            manifest.items[index].lastAttemptAt = now
        case .failed:
            manifest.items[index].outputRelativePath = nil
            manifest.items[index].errorCode = errorCode ?? .unknown
            manifest.items[index].attempts = min(maxAttempts, manifest.items[index].attempts + 1)
            manifest.items[index].lastAttemptAt = now
        case .cancelled:
            manifest.items[index].outputRelativePath = nil
            manifest.items[index].errorCode = .cancelled
            manifest.items[index].lastAttemptAt = now
        case .skipped:
            manifest.items[index].outputRelativePath = nil
            manifest.items[index].errorCode = errorCode
            manifest.items[index].lastAttemptAt = now
        case .pending:
            break
        }
        manifest.items[index].state = state
        manifest.updatedAt = now
        return true
    }

    /// 取消时只把仍 pending 的项标 cancelled；done/failed/skipped 保持不动。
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

    // MARK: - 校验 / 编解码

    static func validateOptions(_ options: Options) -> ValidationFailure? {
        if let start = options.start {
            guard start.isFinite, start >= 0 else { return .invalidOptions }
        }
        if let end = options.end {
            guard end.isFinite, end > 0 else { return .invalidOptions }
        }
        if let start = options.start, let end = options.end, end <= start {
            return .invalidOptions
        }
        if let height = options.height {
            guard height.isFinite, height > 0 else { return .invalidOptions }
        }
        return nil
    }

    static func validate(_ manifest: Manifest) -> ValidationFailure? {
        guard manifest.version == currentVersion else { return .invalidVersion }
        guard manifest.items.count <= maxItems else { return .tooManyItems }
        guard allowedOutputDirectoryNames.contains(manifest.outputDirectoryName) else {
            return .invalidOutputDirectory
        }
        if let failure = validateOptions(manifest.options) { return failure }
        if let concatOutput = manifest.concatOutputRelativePath {
            guard manifest.mode == .concat else { return .manifestInvalid }
            guard isValidRelativePath(concatOutput) else { return .pathEscape }
        }
        var ids = Set<UUID>()
        var outputs = Set<String>()
        for item in manifest.items {
            guard ids.insert(item.id).inserted else { return .duplicateID }
            guard isValidRelativePath(item.sourceRelativePath) else { return .pathEscape }
            if let output = item.outputRelativePath {
                guard isValidRelativePath(output) else { return .pathEscape }
                guard outputs.insert(output).inserted else { return .duplicateOutput }
            }
            guard (0...maxAttempts).contains(item.attempts) else { return .attemptsOutOfRange }
            switch item.state {
            case .done:
                guard item.outputRelativePath != nil else { return .missingOutput }
            case .failed:
                guard item.errorCode != nil else { return .invalidErrorCode }
            case .pending, .cancelled, .skipped:
                break
            }
        }
        return nil
    }

    static func encode(_ manifest: Manifest) throws -> Data {
        if let failure = validate(manifest) { throw failure }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(manifest)
        guard data.count <= maxManifestBytes else { throw ValidationFailure.manifestTooLarge }
        return data
    }

    static func decodeAndValidate(_ data: Data) -> Result<Manifest, ValidationFailure> {
        guard data.count <= maxManifestBytes else {
            return .failure(.manifestTooLarge)
        }
        do {
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)
            if let failure = validate(manifest) { return .failure(failure) }
            return .success(manifest)
        } catch {
            return .failure(.manifestInvalid)
        }
    }

    // MARK: - 桥 JSON（仅相对路径 / 无媒体内容）

    static func itemBridgeJSON(index: Int, item: Item) -> [String: Any] {
        var row: [String: Any] = [
            "id": item.id.uuidString,
            "index": index,
            "sourceRelativePath": item.sourceRelativePath,
            "state": item.state.rawValue,
            "attempts": item.attempts,
        ]
        if let output = item.outputRelativePath {
            row["outputRelativePath"] = output
        } else {
            row["outputRelativePath"] = NSNull()
        }
        if let code = item.errorCode { row["errorCode"] = code.rawValue }
        if let at = item.lastAttemptAt {
            row["lastAttemptAt"] = ISO8601DateFormatter().string(from: at)
        }
        return row
    }

    static func optionsBridgeJSON(_ options: Options) -> [String: Any] {
        [
            "recursive": options.recursive,
            "start": options.start ?? NSNull(),
            "end": options.end ?? NSNull(),
            "height": options.height ?? NSNull(),
        ]
    }
}
