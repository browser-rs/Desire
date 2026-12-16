import Foundation

/// Office 批量转换 manifest（v0.9.33 W-06，Foundation-only 进 harness）。
/// 记录逐项状态、错误码、尝试次数与相对路径；与图片批处理/EXIF 各自独立。
nonisolated enum OfficeBatchManifestCore {
    enum ItemState: String, Codable, CaseIterable, Sendable {
        case pending, done, failed, cancelled, skipped
    }

    enum ErrorCode: String, Codable, CaseIterable, Sendable {
        case sourceMissing = "source-missing"
        case readFailed = "read-failed"
        case unsupportedFormat = "unsupported-format"
        case conversionFailed = "conversion-failed"
        case writeFailed = "write-failed"
        case cancelled
        case unknown
    }

    struct Item: Codable, Equatable, Sendable, Identifiable {
        var id: UUID = UUID()
        var sourceRelativePath: String
        var outputRelativePath: String?
        var state: ItemState = .pending
        var errorCode: ErrorCode?
        var attempts: Int = 0
        var lastAttemptAt: Date?

        init(id: UUID = UUID(), sourceRelativePath: String,
             outputRelativePath: String? = nil, state: ItemState = .pending,
             errorCode: ErrorCode? = nil, attempts: Int = 0,
             lastAttemptAt: Date? = nil) {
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
        var version: Int = 1
        var batchID: UUID
        var folder: String
        var outputDirName: String
        var format: String
        var recursive: Bool
        var createdAt: Date
        var updatedAt: Date
        var items: [Item]

        init(batchID: UUID, folder: String, outputDirName: String,
             format: String, recursive: Bool, createdAt: Date,
             updatedAt: Date, items: [Item], version: Int = 1) {
            self.version = version
            self.batchID = batchID
            self.folder = folder
            self.outputDirName = outputDirName
            self.format = format
            self.recursive = recursive
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.items = items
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

    static let currentVersion = 1
    static let manifestFileName = "manifest.json"
    static let backupFileName = "manifest.json.bak"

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

    static func plannedItems(files: [URL], folder: URL) -> [Item] {
        let relatives = Set(files.compactMap { relativePath(of: $0, in: folder) }).sorted()
        return relatives.map { Item(sourceRelativePath: $0) }
    }

    static func makeManifest(batchID: UUID, folder: URL, outputDirName: String,
                             format: String, recursive: Bool, files: [URL],
                             now: Date = Date()) -> Manifest {
        Manifest(batchID: batchID, folder: folder.standardizedFileURL.path,
                 outputDirName: outputDirName, format: format, recursive: recursive,
                 createdAt: now, updatedAt: now,
                 items: plannedItems(files: files, folder: folder))
    }

    static func retryIndices(_ manifest: Manifest) -> [Int] {
        manifest.items.indices.filter { manifest.items[$0].state == .failed }
    }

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
        } else if state == .cancelled {
            manifest.items[index].outputRelativePath = nil
            manifest.items[index].errorCode = .cancelled
        }
        manifest.items[index].state = state
        manifest.items[index].lastAttemptAt = now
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

    static func validate(_ manifest: Manifest) -> ValidationFailure? {
        guard manifest.version == currentVersion else { return .invalidVersion }
        guard !manifest.folder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              isValidRelativePath(manifest.outputDirName),
              !manifest.outputDirName.contains("/"),
              !manifest.format.trimmingCharacters(in: .whitespaces).isEmpty else {
            return .manifestInvalid
        }
        var ids = Set<UUID>()
        for item in manifest.items {
            guard ids.insert(item.id).inserted else { return .duplicateID }
            guard isValidRelativePath(item.sourceRelativePath) else { return .invalidPath }
            if let output = item.outputRelativePath {
                guard isValidRelativePath(output) else { return .invalidPath }
            }
            if item.state == .done, item.outputRelativePath == nil {
                return .manifestInvalid
            }
            if item.attempts < 0 { return .manifestInvalid }
        }
        return nil
    }
}
