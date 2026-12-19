import Foundation

/// 批量 EXIF / 隐私清理纯逻辑（v0.9.28 ⑥-1，Foundation-only，进 harness）：
/// Job 校验、关键词解析、递归输入扫描（跳过输出目录，不支持扩展计 skipped）、
/// 输出唯一命名、manifest 结构与字段/清理摘要。写文件在 ImageBatchEXIFService。
nonisolated enum ImageBatchEXIFCore {
    static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "tiff", "tif",
    ]
    static let maxFiles = 200
    static let maxFieldLength = 500
    static let maxKeywords = 50
    static let maxKeywordLength = 100
    static let defaultOutputFolderName = "MetadataCleaned"

    struct Job: Codable, Identifiable, Equatable, Sendable {
        var id: UUID = UUID()
        var folder: String
        var output: String? = nil
        var recursive: Bool = false
        var limit: Int = ImageBatchEXIFCore.maxFiles
        var title: String? = nil
        var artist: String? = nil
        var copyright: String? = nil
        var description: String? = nil
        var keywords: [String] = []
        var clearGPS: Bool = false
        var clearAll: Bool = false
        var createdAt: Date = Date()
        var conversationID: UUID? = nil

        enum CodingKeys: String, CodingKey {
            case id, folder, output, recursive, limit, title, artist, copyright
            case description, keywords, clearGPS, clearAll, createdAt, conversationID
        }

        init(id: UUID = UUID(), folder: String, output: String? = nil,
             recursive: Bool = false, limit: Int = ImageBatchEXIFCore.maxFiles,
             title: String? = nil, artist: String? = nil, copyright: String? = nil,
             description: String? = nil, keywords: [String] = [],
             clearGPS: Bool = false, clearAll: Bool = false,
             createdAt: Date = Date(), conversationID: UUID? = nil) {
            self.id = id
            self.folder = folder
            self.output = output
            self.recursive = recursive
            self.limit = limit
            self.title = title
            self.artist = artist
            self.copyright = copyright
            self.description = description
            self.keywords = keywords
            self.clearGPS = clearGPS
            self.clearAll = clearAll
            self.createdAt = createdAt
            self.conversationID = conversationID
        }

        /// 旧/缺键安全：所有可选字段 decodeIfPresent。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            folder = try c.decodeIfPresent(String.self, forKey: .folder) ?? ""
            output = try c.decodeIfPresent(String.self, forKey: .output)
            recursive = try c.decodeIfPresent(Bool.self, forKey: .recursive) ?? false
            limit = try c.decodeIfPresent(Int.self, forKey: .limit)
                ?? ImageBatchEXIFCore.maxFiles
            title = try c.decodeIfPresent(String.self, forKey: .title)
            artist = try c.decodeIfPresent(String.self, forKey: .artist)
            copyright = try c.decodeIfPresent(String.self, forKey: .copyright)
            description = try c.decodeIfPresent(String.self, forKey: .description)
            keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
            clearGPS = try c.decodeIfPresent(Bool.self, forKey: .clearGPS) ?? false
            clearAll = try c.decodeIfPresent(Bool.self, forKey: .clearAll) ?? false
            createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
            conversationID = try c.decodeIfPresent(UUID.self, forKey: .conversationID)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(folder, forKey: .folder)
            try c.encodeIfPresent(output, forKey: .output)
            try c.encode(recursive, forKey: .recursive)
            try c.encode(limit, forKey: .limit)
            try c.encodeIfPresent(title, forKey: .title)
            try c.encodeIfPresent(artist, forKey: .artist)
            try c.encodeIfPresent(copyright, forKey: .copyright)
            try c.encodeIfPresent(description, forKey: .description)
            try c.encode(keywords, forKey: .keywords)
            try c.encode(clearGPS, forKey: .clearGPS)
            try c.encode(clearAll, forKey: .clearAll)
            try c.encode(createdAt, forKey: .createdAt)
            try c.encodeIfPresent(conversationID, forKey: .conversationID)
        }
    }

    struct Normalized: Equatable, Sendable {
        let title: String?
        let artist: String?
        let copyright: String?
        let description: String?
        let keywords: [String]
        let clearGPS: Bool
        let clearAll: Bool
    }

    struct Scan: Equatable, Sendable {
        let supported: [URL]
        let skipped: [URL]
    }

    struct FileRow: Codable, Equatable, Sendable {
        var source: String
        var output: String
        var renamed: Bool? = nil
        /// v2 失败项补跑新增成功文件时为 true（v1 / 普通运行省略）。
        var retried: Bool? = nil

        enum CodingKeys: String, CodingKey {
            case source, output, renamed, retried
        }

        init(source: String, output: String, renamed: Bool? = nil,
             retried: Bool? = nil) {
            self.source = source
            self.output = output
            self.renamed = renamed
            self.retried = retried
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            source = try c.decode(String.self, forKey: .source)
            output = try c.decode(String.self, forKey: .output)
            renamed = try c.decodeIfPresent(Bool.self, forKey: .renamed)
            retried = try c.decodeIfPresent(Bool.self, forKey: .retried)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(source, forKey: .source)
            try c.encode(output, forKey: .output)
            try c.encodeIfPresent(renamed, forKey: .renamed)
            try c.encodeIfPresent(retried, forKey: .retried)
        }
    }

    struct FailureRow: Codable, Equatable, Sendable {
        var source: String
        var error: String
        /// 单文件失败码（v2：source-missing / write-failed；v1 为 nil）。
        var code: String? = nil

        enum CodingKeys: String, CodingKey {
            case source, error, code
        }

        init(source: String, error: String, code: String? = nil) {
            self.source = source
            self.error = error
            self.code = code
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            source = try c.decode(String.self, forKey: .source)
            error = try c.decode(String.self, forKey: .error)
            code = try c.decodeIfPresent(String.self, forKey: .code)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(source, forKey: .source)
            try c.encode(error, forKey: .error)
            try c.encodeIfPresent(code, forKey: .code)
        }
    }

    /// 一次失败项补跑的摘要（v2 manifest.attempts，最多 10 条）。
    struct Attempt: Codable, Equatable, Sendable {
        var number: Int
        var startedAt: Date
        var finishedAt: Date
        var retriedSources: Int
        var succeeded: Int
        var failed: Int
        var failureCodes: [String: Int]? = nil

        enum CodingKeys: String, CodingKey {
            case number, startedAt, finishedAt, retriedSources, succeeded, failed
            case failureCodes
        }

        init(number: Int, startedAt: Date, finishedAt: Date,
             retriedSources: Int, succeeded: Int, failed: Int,
             failureCodes: [String: Int]? = nil) {
            self.number = number
            self.startedAt = startedAt
            self.finishedAt = finishedAt
            self.retriedSources = retriedSources
            self.succeeded = succeeded
            self.failed = failed
            self.failureCodes = failureCodes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            number = try c.decode(Int.self, forKey: .number)
            startedAt = try c.decode(Date.self, forKey: .startedAt)
            finishedAt = try c.decode(Date.self, forKey: .finishedAt)
            retriedSources = try c.decode(Int.self, forKey: .retriedSources)
            succeeded = try c.decode(Int.self, forKey: .succeeded)
            failed = try c.decode(Int.self, forKey: .failed)
            failureCodes = try c.decodeIfPresent([String: Int].self, forKey: .failureCodes)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(number, forKey: .number)
            try c.encode(startedAt, forKey: .startedAt)
            try c.encode(finishedAt, forKey: .finishedAt)
            try c.encode(retriedSources, forKey: .retriedSources)
            try c.encode(succeeded, forKey: .succeeded)
            try c.encode(failed, forKey: .failed)
            try c.encodeIfPresent(failureCodes, forKey: .failureCodes)
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var version: Int = 1
        var folder: String
        var output: String
        var processed: Int
        var total: Int
        var skipped: [String]
        var failures: [FailureRow]
        var files: [FileRow]
        var fieldsApplied: [String]
        var cleared: [String]
        /// v2 可选字段：operation 仅本地保存在输出目录 manifest，不返回桥/日志正文。
        var operation: Job? = nil
        var retryOfBatchID: UUID? = nil
        var attempts: [Attempt]? = nil

        enum CodingKeys: String, CodingKey {
            case version, folder, output, processed, total, skipped, failures, files
            case fieldsApplied, cleared, operation, retryOfBatchID, attempts
        }

        init(version: Int = 1, folder: String, output: String, processed: Int,
             total: Int, skipped: [String], failures: [FailureRow],
             files: [FileRow], fieldsApplied: [String], cleared: [String],
             operation: Job? = nil, retryOfBatchID: UUID? = nil,
             attempts: [Attempt]? = nil) {
            self.version = version
            self.folder = folder
            self.output = output
            self.processed = processed
            self.total = total
            self.skipped = skipped
            self.failures = failures
            self.files = files
            self.fieldsApplied = fieldsApplied
            self.cleared = cleared
            self.operation = operation
            self.retryOfBatchID = retryOfBatchID
            self.attempts = attempts
        }

        /// v1 兼容：v2 新字段全部 decodeIfPresent；旧字段保持必需。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
            folder = try c.decode(String.self, forKey: .folder)
            output = try c.decode(String.self, forKey: .output)
            processed = try c.decode(Int.self, forKey: .processed)
            total = try c.decode(Int.self, forKey: .total)
            skipped = try c.decode([String].self, forKey: .skipped)
            failures = try c.decode([FailureRow].self, forKey: .failures)
            files = try c.decode([FileRow].self, forKey: .files)
            fieldsApplied = try c.decode([String].self, forKey: .fieldsApplied)
            cleared = try c.decode([String].self, forKey: .cleared)
            operation = try c.decodeIfPresent(Job.self, forKey: .operation)
            retryOfBatchID = try c.decodeIfPresent(UUID.self, forKey: .retryOfBatchID)
            attempts = try c.decodeIfPresent([Attempt].self, forKey: .attempts)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(version, forKey: .version)
            try c.encode(folder, forKey: .folder)
            try c.encode(output, forKey: .output)
            try c.encode(processed, forKey: .processed)
            try c.encode(total, forKey: .total)
            try c.encode(skipped, forKey: .skipped)
            try c.encode(failures, forKey: .failures)
            try c.encode(files, forKey: .files)
            try c.encode(fieldsApplied, forKey: .fieldsApplied)
            try c.encode(cleared, forKey: .cleared)
            try c.encodeIfPresent(operation, forKey: .operation)
            try c.encodeIfPresent(retryOfBatchID, forKey: .retryOfBatchID)
            try c.encodeIfPresent(attempts, forKey: .attempts)
        }
    }

    enum Failure: Error, Equatable, Sendable {
        case folderMissing(String)
        case folderNotDirectory(String)
        case outputPointsToSource(String)
        case outputNotDirectory(String)
        case invalidLimit
        case tooManyFiles(found: Int, limit: Int)
        case noOperation
        case fieldTooLong(String)
        case noInputFiles
        case outputUnwritable(String)
        case manifestWriteFailed(String)

        var message: String {
            switch self {
            case .folderMissing(let path): return "folder does not exist: \(path)"
            case .folderNotDirectory(let path): return "not a folder: \(path)"
            case .outputPointsToSource(let path):
                return "output folder must be a new directory, not the source folder: \(path)"
            case .outputNotDirectory(let path):
                return "output path is not a directory: \(path)"
            case .invalidLimit:
                return "limit must be between 1 and \(ImageBatchEXIFCore.maxFiles)"
            case .tooManyFiles(let found, let limit):
                return "too many image files: \(found) (limit \(limit))"
            case .noOperation:
                return "no metadata operation requested (give fields, clearGPS or clearAll)"
            case .fieldTooLong(let name):
                return "field is too long: \(name) (max \(ImageBatchEXIFCore.maxFieldLength))"
            case .noInputFiles:
                return "no supported image files found"
            case .outputUnwritable(let detail):
                return "cannot create output folder: \(detail)"
            case .manifestWriteFailed(let detail):
                return "manifest write failed: \(detail)"
            }
        }
    }

    private static func trimmed(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// 关键词拆分：`,`/`，`/`、`/换行，trim、去空、保序去重、每个限 100 字、最多 50 个。
    static func parseKeywords(_ raw: String) -> [String] {
        normalizeKeywords([raw])
    }

    static func normalizeKeywords(_ rawValues: [String]) -> [String] {
        let separators = CharacterSet(charactersIn: ",，、\n\r")
        var seen = Set<String>()
        var out: [String] = []
        for raw in rawValues {
            for part in raw.components(separatedBy: separators) {
                let token = part.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !token.isEmpty else { continue }
                let clipped = String(token.prefix(maxKeywordLength))
                guard seen.insert(clipped).inserted else { continue }
                out.append(clipped)
                if out.count >= maxKeywords { return out }
            }
        }
        return out
    }

    static func outputURL(folder: URL, output: String?) -> URL {
        let raw = (output ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            return folder.appendingPathComponent(defaultOutputFolderName, isDirectory: true)
        }
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath,
                   isDirectory: true)
    }

    static func normalized(_ job: Job) -> Normalized {
        if job.clearAll {
            return Normalized(title: nil, artist: nil, copyright: nil, description: nil,
                              keywords: [], clearGPS: false, clearAll: true)
        }
        return Normalized(
            title: trimmed(job.title),
            artist: trimmed(job.artist),
            copyright: trimmed(job.copyright),
            description: trimmed(job.description),
            keywords: normalizeKeywords(job.keywords),
            clearGPS: job.clearGPS,
            clearAll: false)
    }

    static func fieldsApplied(_ job: Job) -> [String] {
        let value = normalized(job)
        guard !value.clearAll else { return [] }
        var out: [String] = []
        if value.title != nil { out.append("title") }
        if value.artist != nil { out.append("artist") }
        if value.copyright != nil { out.append("copyright") }
        if value.description != nil { out.append("description") }
        if !value.keywords.isEmpty { out.append("keywords") }
        return out
    }

    static func cleared(_ job: Job) -> [String] {
        if job.clearAll { return ["all"] }
        if job.clearGPS { return ["gps"] }
        return []
    }

    /// 校验：folder 存在且是目录；output 不能等于源目录；limit 1…200；
    /// 字段长度 ≤500；无任何操作拒绝；输入扫描后数量限制/非空校验。
    static func validate(_ job: Job) -> Failure? {
        let fm = FileManager.default
        let folder = URL(fileURLWithPath: (job.folder as NSString).expandingTildeInPath)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folder.path, isDirectory: &isDir) else {
            return .folderMissing(folder.path)
        }
        guard isDir.boolValue else { return .folderNotDirectory(folder.path) }
        guard (1...maxFiles).contains(job.limit) else { return .invalidLimit }
        let output = outputURL(folder: folder, output: job.output)
        if output.standardizedFileURL.path == folder.standardizedFileURL.path {
            return .outputPointsToSource(output.path)
        }
        if fm.fileExists(atPath: output.path, isDirectory: &isDir), !isDir.boolValue {
            return .outputNotDirectory(output.path)
        }
        let value = normalized(job)
        if !value.clearAll {
            let fields: [(String, String?)] = [
                ("title", value.title), ("artist", value.artist),
                ("copyright", value.copyright), ("description", value.description),
            ]
            for (name, raw) in fields {
                if let raw, raw.count > maxFieldLength { return .fieldTooLong(name) }
            }
            let hasFields = value.title != nil || value.artist != nil
                || value.copyright != nil || value.description != nil
                || !value.keywords.isEmpty
            if !hasFields && !value.clearGPS { return .noOperation }
        }
        let scan = scan(folder: folder, output: output, recursive: job.recursive)
        guard !scan.supported.isEmpty else { return .noInputFiles }
        guard scan.supported.count <= job.limit else {
            return .tooManyFiles(found: scan.supported.count, limit: job.limit)
        }
        return nil
    }

    /// 扫描文件夹：支持的扩展进 supported；其余普通文件进 skipped；
    /// 递归时跳过输出目录子树（防自吃）；结果按路径排序确定。
    static func scan(folder: URL, output: URL, recursive: Bool,
                     fileManager: FileManager = .default) -> Scan {
        var supported: [URL] = []
        var skipped: [URL] = []
        let outputPath = output.standardizedFileURL.path
        func consider(_ url: URL) {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { return }
            if supportedExtensions.contains(url.pathExtension.lowercased()) {
                supported.append(url)
            } else {
                skipped.append(url)
            }
        }
        if recursive {
            if let enumerator = fileManager.enumerator(
                at: folder,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                options: [.skipsHiddenFiles],
                errorHandler: { _, _ in true }) {
                while let item = enumerator.nextObject() as? URL {
                    let values = try? item.resourceValues(forKeys: [.isDirectoryKey])
                    if values?.isDirectory == true {
                        if item.standardizedFileURL.path == outputPath {
                            enumerator.skipDescendants()
                        }
                        continue
                    }
                    consider(item)
                }
            }
        } else {
            let urls = (try? fileManager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles])) ?? []
            for url in urls { consider(url) }
        }
        return Scan(supported: supported.sorted { $0.path < $1.path },
                    skipped: skipped.sorted { $0.path < $1.path })
    }

    /// 输出唯一命名：同 basename+扩展；已存在（磁盘/本次 reserved）追加 `-2`、`-3`…
    /// 返回目标 URL 与是否重命名。reserved 存小写文件名。
    static func uniqueOutputURL(for source: URL, in outputDir: URL,
                                reserved: inout Set<String>,
                                fileManager: FileManager = .default)
        -> (url: URL, renamed: Bool) {
        let stem = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension
        func name(_ suffix: String) -> String {
            ext.isEmpty ? "\(stem)\(suffix)" : "\(stem)\(suffix).\(ext)"
        }
        var candidate = outputDir.appendingPathComponent(name(""))
        var renamed = false
        var counter = 2
        while reserved.contains(candidate.lastPathComponent.lowercased())
            || fileManager.fileExists(atPath: candidate.path) {
            renamed = true
            candidate = outputDir.appendingPathComponent(name("-\(counter)"))
            counter += 1
        }
        reserved.insert(candidate.lastPathComponent.lowercased())
        return (candidate, renamed)
    }

    static func makeManifest(job: Job, output: URL, processed: Int, total: Int,
                             skipped: [URL], failures: [FailureRow],
                             files: [FileRow]) -> Manifest {
        let folder = URL(fileURLWithPath: (job.folder as NSString).expandingTildeInPath)
        return Manifest(version: 1, folder: folder.path, output: output.path,
                        processed: processed, total: total,
                        skipped: skipped.map(\.path), failures: failures, files: files,
                        fieldsApplied: fieldsApplied(job), cleared: cleared(job))
    }
}
