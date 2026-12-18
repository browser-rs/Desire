import Foundation

/// 下载库批量重链与缺失记录清理纯逻辑（v0.9.40 B-11，Foundation-only 进 harness）。
///
/// 只做候选匹配/过滤与状态判定；不读写盘、不哈希、不修改文件。
nonisolated enum DownloadLibraryCore {
    static let maxTargets = 500
    static let maxScanFiles = 3000
    static let maxScanDepth = 4
    static let maxAmbiguousCandidates = 8

    enum MatchState: String, Codable, Equatable, Sendable {
        case matched
        case ambiguous
        case missing
        case invalid
    }

    struct Target: Equatable, Sendable {
        var id: UUID
        var filename: String
        var downloadedBytes: Int64
        var totalBytes: Int64
        var sha256: String?

        init(id: UUID, filename: String, downloadedBytes: Int64,
             totalBytes: Int64, sha256: String?) {
            self.id = id
            self.filename = filename
            self.downloadedBytes = downloadedBytes
            self.totalBytes = totalBytes
            self.sha256 = sha256
        }
    }

    struct Candidate: Equatable, Sendable {
        var path: String
        var name: String
        var bytes: Int64?
        var regular: Bool
        var readable: Bool
        var symlink: Bool

        init(path: String, name: String, bytes: Int64?, regular: Bool,
             readable: Bool, symlink: Bool) {
            self.path = path
            self.name = name
            self.bytes = bytes
            self.regular = regular
            self.readable = readable
            self.symlink = symlink
        }
    }

    struct MatchResult: Equatable, Sendable {
        var state: MatchState
        var reason: String?
        var candidate: Candidate?
        var candidates: [Candidate]

        init(state: MatchState, reason: String? = nil,
             candidate: Candidate? = nil, candidates: [Candidate] = []) {
            self.state = state
            self.reason = reason
            self.candidate = candidate
            self.candidates = candidates
        }
    }

    struct Summary: Equatable, Sendable {
        var matched: Int = 0
        var ambiguous: Int = 0
        var missing: Int = 0
        var invalid: Int = 0
        var scannedFiles: Int = 0
        var truncatedScan: Bool = false
        var targetTruncated: Bool = false

        init(matched: Int = 0, ambiguous: Int = 0, missing: Int = 0, invalid: Int = 0,
             scannedFiles: Int = 0, truncatedScan: Bool = false,
             targetTruncated: Bool = false) {
            self.matched = matched
            self.ambiguous = ambiguous
            self.missing = missing
            self.invalid = invalid
            self.scannedFiles = scannedFiles
            self.truncatedScan = truncatedScan
            self.targetTruncated = targetTruncated
        }
    }

    /// 展开 ~、标准化路径；空/NUL 返回 nil。
    static func normalizePath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\u{0}") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    static func baselineBytes(for target: Target) -> Int64? {
        if target.downloadedBytes > 0 { return target.downloadedBytes }
        if target.totalBytes > 0 { return target.totalBytes }
        return nil
    }

    /// 按文件名、候选可用性、路径占用与字节基线筛选候选。
    /// 唯一候选返回 `.matched`（SHA 校验由 Service 复用 B-10 probe 完成）；
    /// 多个候选返回 `.ambiguous`（最多 8 个，按 path 排序）。
    static func match(target: Target, candidates: [Candidate],
                      pathInUse: Set<String> = []) -> MatchResult {
        let wanted = target.filename.lowercased()
        let named = candidates.filter { $0.name.lowercased() == wanted }
        guard !named.isEmpty else {
            return MatchResult(state: .missing)
        }
        let usable = named.filter { $0.regular && !$0.symlink && $0.readable }
        guard !usable.isEmpty else {
            let reason = named.contains { $0.symlink || !$0.regular }
                ? "not-regular-file" : "unreadable"
            return MatchResult(state: .invalid, reason: reason)
        }
        let free = usable.filter { candidate in
            guard let path = normalizePath(candidate.path) else { return false }
            return !pathInUse.contains(path)
        }
        guard !free.isEmpty else {
            return MatchResult(state: .invalid, reason: "path-in-use")
        }
        var filtered = free
        if let expected = baselineBytes(for: target) {
            filtered = free.filter { $0.bytes == expected }
            guard !filtered.isEmpty else {
                return MatchResult(state: .invalid, reason: "size-mismatch")
            }
        }
        if filtered.count == 1 {
            let candidate = filtered[0]
            let hasDigest = DownloadVerificationCore.normalizedDigest(target.sha256) != nil
            let reason = hasDigest ? "hash-pending"
                : (baselineBytes(for: target) != nil ? "size-only" : "no-baseline")
            return MatchResult(state: .matched, reason: reason, candidate: candidate)
        }
        let sorted = filtered.sorted { $0.path < $1.path }
        return MatchResult(state: .ambiguous,
                           candidates: Array(sorted.prefix(maxAmbiguousCandidates)))
    }

    static func applyFailureReason(_ code: String) -> String {
        code
    }
}
