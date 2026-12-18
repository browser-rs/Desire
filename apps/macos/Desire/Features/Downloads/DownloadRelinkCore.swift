import Foundation

/// 下载文件重新定位的纯判定逻辑（v0.9.39 B-10，Foundation-only 进 harness）。
/// 只做路径/目标/基线判定，不读盘、不哈希、不修改文件。
nonisolated enum DownloadRelinkCore {
    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case downloadNotFound = "download-not-found"
        case notCompleted = "not-completed"
        case fileStillPresent = "file-still-present"
        case pathInUse = "path-in-use"
        case targetMissing = "target-missing"
        case notRegularFile = "not-regular-file"
        case unreadable = "unreadable"
        case sizeMismatch = "size-mismatch"
        case digestMismatch = "digest-mismatch"
    }

    struct Target: Equatable, Sendable {
        var exists: Bool
        var isDirectory: Bool
        var isSymlink: Bool
        var isReadable: Bool

        init(exists: Bool = false, isDirectory: Bool = false,
             isSymlink: Bool = false, isReadable: Bool = false) {
            self.exists = exists
            self.isDirectory = isDirectory
            self.isSymlink = isSymlink
            self.isReadable = isReadable
        }
    }

    enum Observation: Equatable, Sendable {
        case present(bytes: Int64, sha256: String?)
        case unreadable
    }

    struct Plan: Equatable, Sendable {
        var state: DownloadVerificationCore.State
        var normalizedPath: String
        var filename: String
    }

    /// 展开 ~、标准化路径；空路径或含 NUL 返回 nil。
    static func normalizePath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    static func filename(for normalizedPath: String) -> String {
        let name = URL(fileURLWithPath: normalizedPath).lastPathComponent
        return name.isEmpty ? normalizedPath : name
    }

    static func validateTarget(oldFilePresent: Bool, replace: Bool,
                               pathInUse: Bool, target: Target) -> Result<Void, Failure> {
        if oldFilePresent && !replace { return .failure(.fileStillPresent) }
        if pathInUse { return .failure(.pathInUse) }
        if !target.exists { return .failure(.targetMissing) }
        if target.isSymlink || target.isDirectory { return .failure(.notRegularFile) }
        if !target.isReadable { return .failure(.unreadable) }
        return .success(())
    }

    /// 新文件必须满足基线：有 hash 必须字节+hash 一致（verified）；无 hash 时
    /// 有字节基线则只校验字节（sizeOnly）；无字节基线 → noBaseline。
    static func evaluate(baseline: DownloadVerificationCore.Baseline,
                         observation: Observation?) -> Result<DownloadVerificationCore.State, Failure> {
        guard let observation else { return .failure(.targetMissing) }
        switch observation {
        case .unreadable:
            return .failure(.unreadable)
        case .present(let bytes, let sha256):
            if DownloadVerificationCore.normalizedDigest(baseline.sha256) != nil {
                let actual = DownloadVerificationCore.normalizedDigest(sha256) ?? ""
                let state = DownloadVerificationCore.evaluate(
                    baseline: baseline,
                    observation: .present(bytes: bytes, sha256: actual))
                switch state {
                case .verified:
                    return .success(.verified)
                case .sizeMismatch:
                    return .failure(.sizeMismatch)
                case .digestMismatch:
                    return .failure(.digestMismatch)
                case .unreadable:
                    return .failure(.unreadable)
                case .missing:
                    return .failure(.targetMissing)
                case .noBaseline, .sizeOnly:
                    return .failure(.digestMismatch)
                }
            }
            if let expectedBytes = baseline.bytes {
                return bytes == expectedBytes ? .success(.sizeOnly) : .failure(.sizeMismatch)
            }
            return .success(.noBaseline)
        }
    }

    static func plan(path raw: String, baseline: DownloadVerificationCore.Baseline,
                     observation: Observation?, oldFilePresent: Bool, replace: Bool,
                     pathInUse: Bool, target: Target) -> Result<Plan, Failure> {
        guard let normalized = normalizePath(raw) else { return .failure(.invalidInput) }
        switch validateTarget(oldFilePresent: oldFilePresent, replace: replace,
                              pathInUse: pathInUse, target: target) {
        case .failure(let error): return .failure(error)
        case .success: break
        }
        switch evaluate(baseline: baseline, observation: observation) {
        case .failure(let error): return .failure(error)
        case .success(let state):
            return .success(Plan(state: state, normalizedPath: normalized,
                                 filename: filename(for: normalized)))
        }
    }

    /// 从已持久化条目构造基线；旧数据缺项为 nil。
    static func baseline(downloadedBytes: Int64, totalBytes: Int64,
                         sha256: String?) -> DownloadVerificationCore.Baseline {
        let bytes: Int64? = downloadedBytes > 0
            ? downloadedBytes
            : (totalBytes > 0 ? totalBytes : nil)
        return DownloadVerificationCore.Baseline(
            bytes: bytes, sha256: DownloadVerificationCore.normalizedDigest(sha256))
    }
}
