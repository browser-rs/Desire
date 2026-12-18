import Foundation

/// 工程 LUT 体检与缺失 LUT 重链纯逻辑（v0.9.40 V-12，Foundation-only 进 harness）。
nonisolated enum VideoLUTHealthCore {
    static let maxRefs = 256
    static let maxScanFiles = 3000
    static let maxScanDepth = 4
    static let maxAmbiguous = 8

    enum Status: String, Codable, Equatable, Sendable {
        case ok, missing, unreadable, invalid
    }

    struct Reference: Equatable, Sendable {
        var pathKey: String
        var rawPath: String
        var clipIDs: [UUID]
        var clipCount: Int { clipIDs.count }
    }

    struct HealthEntry: Equatable, Sendable {
        var pathKey: String
        var rawPath: String
        var clipIDs: [UUID]
        var status: Status
        var errorCode: String?
        var title: String?
        var dimension: Int?
    }

    struct Summary: Equatable, Sendable {
        var total: Int = 0
        var ok: Int = 0
        var missing: Int = 0
        var invalid: Int = 0
        var unreadable: Int = 0
        var affectedClips: Int = 0
        var truncated: Bool = false

        init(total: Int = 0, ok: Int = 0, missing: Int = 0, invalid: Int = 0,
             unreadable: Int = 0, affectedClips: Int = 0, truncated: Bool = false) {
            self.total = total
            self.ok = ok
            self.missing = missing
            self.invalid = invalid
            self.unreadable = unreadable
            self.affectedClips = affectedClips
            self.truncated = truncated
        }
    }

    struct Candidate: Equatable, Sendable {
        var path: String
        var name: String
        var title: String?
        var dimension: Int?
        var error: String?

        init(path: String, name: String, title: String? = nil,
             dimension: Int? = nil, error: String? = nil) {
            self.path = path
            self.name = name
            self.title = title
            self.dimension = dimension
            self.error = error
        }
    }

    enum MatchState: String, Codable, Equatable, Sendable {
        case matched, ambiguous, missing, invalid
    }

    struct RelinkItem: Equatable, Sendable {
        var pathKey: String
        var rawPath: String
        var clipIDs: [UUID]
        var state: MatchState
        var candidate: Candidate?
        var candidates: [Candidate]
        var reason: String?
    }

    static func normalizePath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\u{0}") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    /// 去掉受管导入的 8 位十六进制内容前缀（`abcd1234-look.cube` → `look.cube`）。
    static func logicalName(for basename: String) -> String {
        guard basename.count > 9 else { return basename }
        let end = basename.index(basename.startIndex, offsetBy: 8)
        let prefix = basename[basename.startIndex..<end]
        guard basename[end] == "-", prefix.allSatisfy({ $0.isHexDigit }) else {
            return basename
        }
        let rest = String(basename[basename.index(after: end)...])
        guard !rest.isEmpty, rest.contains(".") else { return basename }
        return rest
    }

    static func buildReferences(from clips: [(id: UUID, lutPath: String)])
        -> (refs: [Reference], truncated: Bool) {
        var byKey: [String: Reference] = [:]
        for (id, raw) in clips {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = normalizePath(trimmed) ?? trimmed
            if var ref = byKey[key] {
                if !ref.clipIDs.contains(id) {
                    ref.clipIDs.append(id)
                    ref.clipIDs.sort { $0.uuidString < $1.uuidString }
                }
                byKey[key] = ref
            } else {
                byKey[key] = Reference(pathKey: key, rawPath: trimmed, clipIDs: [id])
            }
        }
        let refs = byKey.values.sorted { $0.pathKey < $1.pathKey }
        let truncated = refs.count > maxRefs
        return (Array(refs.prefix(maxRefs)), truncated)
    }

    static func match(for ref: Reference, candidates: [Candidate])
        -> (MatchState, Candidate?, [Candidate], String?) {
        let base = (ref.rawPath as NSString).lastPathComponent
        let full = base.lowercased()
        let logical = logicalName(for: base).lowercased()
        let named = candidates.filter {
            let lower = $0.name.lowercased()
            return lower == full || lower == logical
        }
        guard !named.isEmpty else { return (.missing, nil, [], nil) }
        let valid = named.filter { $0.error == nil }
        guard !valid.isEmpty else { return (.invalid, nil, [], "candidate-invalid") }
        let sorted = valid.sorted { $0.path < $1.path }
        if sorted.count == 1 {
            return (.matched, sorted[0], [], "matched")
        }
        return (.ambiguous, nil, Array(sorted.prefix(maxAmbiguous)), nil)
    }

    static func validateMappings(_ mappings: [(fromPath: String, newPath: String)]) -> String? {
        guard !mappings.isEmpty, mappings.count <= maxRefs else { return "invalid-input" }
        var seen = Set<String>()
        for mapping in mappings {
            guard let from = normalizePath(mapping.fromPath),
                  let new = normalizePath(mapping.newPath) else { return "invalid-input" }
            guard seen.insert(from).inserted else { return "mapping-conflict" }
            if from.isEmpty || new.isEmpty { return "invalid-input" }
        }
        return nil
    }

    static func summary(for entries: [HealthEntry], truncated: Bool = false) -> Summary {
        var out = Summary(total: entries.count, truncated: truncated)
        for entry in entries {
            switch entry.status {
            case .ok: out.ok += 1
            case .missing: out.missing += 1
            case .invalid: out.invalid += 1
            case .unreadable: out.unreadable += 1
            }
            if entry.status != .ok {
                out.affectedClips += entry.clipIDs.count
            }
        }
        return out
    }
}
