import Foundation

/// VideoPro 缺失素材批量重链纯逻辑（v0.9.39 V-11，Foundation-only 进 harness）。
///
/// 只做同名候选匹配、元数据消歧与整批映射预检；扫描/探测/写回由 Service/Store 负责。
nonisolated enum VideoMediaRelinkCore {
    static let maxScanDepth = 4
    static let maxCandidates = 3000
    static let maxAmbiguousCandidates = 12
    static let durationToleranceSeconds = 0.5

    enum Kind: String, Codable, Equatable, Sendable {
        case image, video, audio, unknown
    }

    struct Request: Equatable, Sendable {
        var id: UUID
        var originalPath: String
        var displayName: String
        var duration: Double
        var hasVideo: Bool
        var isStill: Bool
        var width: Double?
        var height: Double?
        var fileSizeBytes: Int64?
        /// 源当前是否处于缺失状态（apply 校验 source-not-missing；旧调用缺省视为缺失）。
        var isMissing: Bool

        init(id: UUID, originalPath: String, displayName: String,
             duration: Double, hasVideo: Bool, isStill: Bool,
             width: Double? = nil, height: Double? = nil,
             fileSizeBytes: Int64? = nil, isMissing: Bool = true) {
            self.id = id
            self.originalPath = originalPath
            self.displayName = displayName
            self.duration = duration
            self.hasVideo = hasVideo
            self.isStill = isStill
            self.width = width
            self.height = height
            self.fileSizeBytes = fileSizeBytes
            self.isMissing = isMissing
        }
    }

    struct Candidate: Equatable, Sendable {
        var path: String
        var name: String
        var kind: Kind
        var fileSizeBytes: Int64?
        var duration: Double?
        var width: Double?
        var height: Double?
        var readable: Bool

        init(path: String, name: String, kind: Kind,
             fileSizeBytes: Int64? = nil, duration: Double? = nil,
             width: Double? = nil, height: Double? = nil,
             readable: Bool = true) {
            self.path = path
            self.name = name
            self.kind = kind
            self.fileSizeBytes = fileSizeBytes
            self.duration = duration
            self.width = width
            self.height = height
            self.readable = readable
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "path": path,
                "name": name,
                "kind": kind.rawValue,
                "readable": readable,
            ]
            if let fileSizeBytes { out["fileSizeBytes"] = fileSizeBytes }
            if let duration { out["duration"] = duration }
            if let width { out["width"] = width }
            if let height { out["height"] = height }
            return out
        }
    }

    enum MatchStatus: String, Codable, Equatable, Sendable {
        case matched, ambiguous, missing, unreadable
    }

    enum MatchReason: String, Codable, Equatable, Sendable {
        case sameNameSize = "same-name+size"
        case sameNameMetadata = "same-name+metadata"
        case sameName = "same-name"
    }

    struct Match: Equatable, Sendable {
        var id: UUID
        var originalPath: String
        var displayName: String
        var status: MatchStatus
        var reason: MatchReason?
        var candidatePath: String?
        var candidates: [Candidate]

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "id": id.uuidString,
                "originalPath": originalPath,
                "displayName": displayName,
                "status": status.rawValue,
                "candidates": candidates.map(\.bridgeJSON),
            ]
            if let reason { out["reason"] = reason.rawValue }
            if let candidatePath { out["candidatePath"] = candidatePath }
            return out
        }
    }

    enum ApplyError: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case candidateMissing = "candidate-missing"
        case candidateInvalid = "candidate-invalid"
        case sizeMismatch = "size-mismatch"
        case notMedia = "not-media"
        case sourceNotFound = "source-not-found"
        case sourceNotMissing = "source-not-missing"
        case mappingConflict = "mapping-conflict"
    }

    struct Mapping: Equatable, Sendable {
        var id: UUID
        var newPath: String

        init(id: UUID, newPath: String) {
            self.id = id
            self.newPath = newPath
        }
    }

    struct TargetInfo: Equatable, Sendable {
        var path: String
        var exists: Bool
        var isRegularFile: Bool
        var isSymlink: Bool
        var readable: Bool
        var fileSizeBytes: Int64?
        var kind: Kind

        init(path: String, exists: Bool, isRegularFile: Bool, isSymlink: Bool,
             readable: Bool, fileSizeBytes: Int64?, kind: Kind) {
            self.path = path
            self.exists = exists
            self.isRegularFile = isRegularFile
            self.isSymlink = isSymlink
            self.readable = readable
            self.fileSizeBytes = fileSizeBytes
            self.kind = kind
        }
    }

    struct ValidatedMapping: Equatable, Sendable {
        var sourceID: UUID
        var oldPath: String
        var newPath: String
        var fileSizeBytes: Int64?
        var kind: Kind
    }

    /// 文件名归一化：取 basename、兼容 Unicode、小写。
    static func normalizeName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let base = (trimmed as NSString).lastPathComponent
        return base.precomposedStringWithCanonicalMapping.lowercased()
    }

    static func normalizedPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\u{0}") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    static func expectedKind(for request: Request) -> Kind {
        if request.isStill { return .image }
        return request.hasVideo ? .video : .audio
    }

    static func kindCompatible(request: Request, candidate: Candidate) -> Bool {
        let expected = expectedKind(for: request)
        return candidate.kind == expected
    }

    private static func sortedCandidates(_ candidates: [Candidate]) -> [Candidate] {
        candidates.sorted {
            if $0.path != $1.path { return $0.path < $1.path }
            return $0.name < $1.name
        }
    }

    private static func matched(_ request: Request, _ reason: MatchReason,
                                _ candidate: Candidate) -> Match {
        Match(id: request.id, originalPath: request.originalPath,
              displayName: request.displayName, status: .matched,
              reason: reason, candidatePath: candidate.path, candidates: [])
    }

    private static func missing(_ request: Request) -> Match {
        Match(id: request.id, originalPath: request.originalPath,
              displayName: request.displayName, status: .missing,
              reason: nil, candidatePath: nil, candidates: [])
    }

    /// 同名候选匹配真值表（纯函数，无文件 IO）。
    static func match(request: Request, candidates: [Candidate]) -> Match {
        let targetName = normalizeName(request.displayName.isEmpty
                                       ? request.originalPath : request.displayName)
        guard !targetName.isEmpty else { return missing(request) }
        let sameName = sortedCandidates(candidates.filter {
            let name = normalizeName($0.name.isEmpty ? $0.path : $0.name)
            return name == targetName
        })
        guard !sameName.isEmpty else { return missing(request) }
        let readable = sameName.filter(\.readable)
        guard !readable.isEmpty else {
            return Match(id: request.id, originalPath: request.originalPath,
                         displayName: request.displayName, status: .unreadable,
                         reason: nil, candidatePath: nil,
                         candidates: Array(sameName.prefix(maxAmbiguousCandidates)))
        }
        if readable.count == 1 {
            let candidate = readable[0]
            if let size = request.fileSizeBytes, let candidateSize = candidate.fileSizeBytes,
               size != candidateSize {
                return missing(request)
            }
            guard kindCompatible(request: request, candidate: candidate) else {
                return missing(request)
            }
            let reason: MatchReason
            if let size = request.fileSizeBytes, candidate.fileSizeBytes == size {
                reason = .sameNameSize
            } else {
                reason = .sameName
            }
            return matched(request, reason, candidate)
        }

        var pool = readable
        if let size = request.fileSizeBytes {
            pool = pool.filter { $0.fileSizeBytes == size }
            guard !pool.isEmpty else { return missing(request) }
            if pool.count == 1 {
                return matched(request, .sameNameSize, pool[0])
            }
        }
        pool = pool.filter { kindCompatible(request: request, candidate: $0) }
        guard !pool.isEmpty else { return missing(request) }
        if !request.isStill, request.duration > 0 {
            pool = pool.filter { candidate in
                guard let duration = candidate.duration else { return true }
                return abs(duration - request.duration) <= durationToleranceSeconds
            }
            guard !pool.isEmpty else { return missing(request) }
        }
        if let width = request.width, let height = request.height {
            pool = pool.filter { candidate in
                guard let cw = candidate.width, let ch = candidate.height else { return true }
                return abs(cw - width) < 0.001 && abs(ch - height) < 0.001
            }
            guard !pool.isEmpty else { return missing(request) }
        }
        if pool.count == 1 {
            return matched(request, .sameNameMetadata, pool[0])
        }
        return Match(id: request.id, originalPath: request.originalPath,
                     displayName: request.displayName, status: .ambiguous,
                     reason: nil, candidatePath: nil,
                     candidates: Array(sortedCandidates(pool).prefix(maxAmbiguousCandidates)))
    }

    /// 整批映射预检（纯函数）：任一映射非法即整批失败，调用方不得部分应用。
    static func validateMappings(
        mappings: [Mapping], sources: [Request], targets: [String: TargetInfo]
    ) -> Result<[ValidatedMapping], ApplyError> {
        guard !mappings.isEmpty else { return .failure(.invalidInput) }
        let byID = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
        var seenSources = Set<UUID>()
        var seenPaths = Set<String>()
        var validated: [ValidatedMapping] = []
        for mapping in mappings {
            guard let source = byID[mapping.id] else { return .failure(.sourceNotFound) }
            guard seenSources.insert(mapping.id).inserted else { return .failure(.mappingConflict) }
            guard source.isMissing else { return .failure(.sourceNotMissing) }
            guard let path = normalizedPath(mapping.newPath) else {
                return .failure(.invalidInput)
            }
            guard seenPaths.insert(path).inserted else { return .failure(.mappingConflict) }
            guard let target = targets[path] else { return .failure(.candidateMissing) }
            guard target.exists else { return .failure(.candidateMissing) }
            guard !target.isSymlink, target.isRegularFile, target.readable else {
                return .failure(.candidateInvalid)
            }
            if let expectedSize = source.fileSizeBytes {
                guard let actualSize = target.fileSizeBytes, actualSize == expectedSize else {
                    return .failure(.sizeMismatch)
                }
            }
            guard target.kind != .unknown,
                  kindCompatible(request: source,
                                 candidate: Candidate(path: path, name: (path as NSString).lastPathComponent,
                                                      kind: target.kind)) else {
                return .failure(.notMedia)
            }
            validated.append(ValidatedMapping(sourceID: source.id, oldPath: source.originalPath,
                                              newPath: path, fileSizeBytes: target.fileSizeBytes,
                                              kind: target.kind))
        }
        return .success(validated)
    }
}
