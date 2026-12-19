import Foundation

/// ImagePro 图像工程链接源批量重链纯逻辑（v0.9.41 I-12，Foundation-only）。
///
/// 只读分类/校验：匹配同名候选并按尺寸/哈希判定 matched/changed/ambiguous 等；
/// 不读写图像文件、不改文档（Service/Document 负责）。
nonisolated enum ImageSourceRelinkCore {
    static let maxScanFiles = 3000
    static let maxScanDepth = 4
    static let maxCandidates = 8
    static let maxPlanAge: TimeInterval = 600
    static let maxPreviewRows = 200
    static let allowedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "tif", "tiff", "webp", "bmp", "gif",
    ]

    struct SourceRef: Equatable, Sendable {
        var layerID: UUID
        var layerName: String
        var fileName: String
        var kind: String
        var linkedPath: String?
        var sha256: String
        var pixelWidth: Int
        var pixelHeight: Int
        var currentStatus: String = "linked"
        var unsupported: Bool = false

        init(layerID: UUID, layerName: String, fileName: String, kind: String,
             linkedPath: String?, sha256: String, pixelWidth: Int, pixelHeight: Int,
             currentStatus: String = "linked", unsupported: Bool = false) {
            self.layerID = layerID
            self.layerName = layerName
            self.fileName = fileName
            self.kind = kind
            self.linkedPath = linkedPath
            self.sha256 = sha256
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.currentStatus = currentStatus
            self.unsupported = unsupported
        }
    }

    struct Candidate: Equatable, Sendable {
        var relativePath: String
        var path: String
        var width: Int
        var height: Int
        var sha256: String
        var bytes: Int
        var readable: Bool = true

        init(relativePath: String, path: String, width: Int, height: Int,
             sha256: String, bytes: Int, readable: Bool = true) {
            self.relativePath = relativePath
            self.path = path
            self.width = width
            self.height = height
            self.sha256 = sha256
            self.bytes = bytes
            self.readable = readable
        }
    }

    enum MatchState: String, Codable, Sendable {
        case matched, changed, ambiguous, missing, invalid, unreadable, unsupportedLayer
    }

    struct Row: Identifiable, Equatable, Sendable {
        var id: String { layerID.uuidString }
        var layerID: UUID
        var layerName: String
        var fileName: String
        var currentStatus: String
        var state: MatchState
        var candidates: [Candidate]
        var messageCode: String?
    }

    struct Plan: Equatable, Sendable {
        var id: UUID
        var createdAt: Date
        var expiresAt: Date
        var folder: String
        var rows: [Row]
        var truncated: Bool
    }

    enum ScanError: String, Error, Equatable, Sendable {
        case invalidFolder = "folder-not-found"
        case notDirectory = "not-directory"
    }

    private static func normalizedName(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.lowercased()
    }

    static func sameFileName(_ path: String, _ fileName: String) -> Bool {
        let candidate = URL(fileURLWithPath: path).lastPathComponent
        return normalizedName(candidate) == normalizedName(fileName)
    }

    private static func sortedCandidates(_ candidates: [Candidate]) -> [Candidate] {
        candidates.sorted { a, b in
            if a.relativePath != b.relativePath { return a.relativePath < b.relativePath }
            return a.path < b.path
        }
    }

    static func classify(source: SourceRef, candidates: [Candidate]) -> (MatchState, Candidate?, String?) {
        if source.unsupported { return (.unsupportedLayer, nil, "unsupported-layer") }
        let matching = sortedCandidates(candidates.filter {
            sameFileName($0.path, source.fileName)
        })
        if matching.isEmpty { return (.missing, nil, "no-candidate") }
        let readable = matching.filter { $0.readable && $0.width > 0 && $0.height > 0 && !$0.sha256.isEmpty }
        if readable.isEmpty { return (.unreadable, matching.first, "unreadable-candidate") }
        let exact = readable.filter {
            $0.sha256 == source.sha256
                && $0.width == source.pixelWidth && $0.height == source.pixelHeight
        }
        if let first = exact.first {
            return (.matched, first, exact.count > 1 ? "multiple-identical-copies" : nil)
        }
        if readable.count == 1 {
            let only = readable[0]
            if only.width == source.pixelWidth && only.height == source.pixelHeight {
                return (.changed, only, nil)
            }
            return (.invalid, only, "dimension-mismatch")
        }
        return (.ambiguous, readable.first, "multiple-candidates")
    }

    static func buildPlan(folder: URL, sources: [SourceRef], candidates: [Candidate],
                          acceptChanged: Bool, now: Date = Date()) -> Plan {
        var rows: [Row] = []
        for source in sources {
            if source.kind == "embedded" { continue }
            if source.unsupported {
                rows.append(Row(layerID: source.layerID, layerName: source.layerName,
                                fileName: source.fileName, currentStatus: source.currentStatus,
                                state: .unsupportedLayer, candidates: [], messageCode: "unsupported-layer"))
                continue
            }
            if source.kind != "linked" && source.kind != "missing" { continue }
            if source.currentStatus == "unchanged" { continue }
            let matching = sortedCandidates(candidates.filter {
                sameFileName($0.path, source.fileName)
            })
            if matching.count > maxCandidates {
                rows.append(Row(layerID: source.layerID, layerName: source.layerName,
                                fileName: source.fileName, currentStatus: source.currentStatus,
                                state: .ambiguous, candidates: Array(matching.prefix(maxCandidates)),
                                messageCode: "too-many-candidates"))
                continue
            }
            let (state, _, code) = classify(source: source, candidates: matching)
            rows.append(Row(layerID: source.layerID, layerName: source.layerName,
                            fileName: source.fileName, currentStatus: source.currentStatus,
                            state: state, candidates: Array(matching.prefix(maxCandidates)),
                            messageCode: code))
        }
        let truncated = rows.count > maxPreviewRows
        return Plan(id: UUID(), createdAt: now,
                    expiresAt: now.addingTimeInterval(maxPlanAge),
                    folder: folder.path, rows: Array(rows.prefix(maxPreviewRows)),
                    truncated: truncated)
    }

    static func scan(folder: URL, sources: [SourceRef], candidates: [Candidate],
                     acceptChanged: Bool, now: Date = Date()) -> Result<Plan, ScanError> {
        guard !folder.path.isEmpty else { return .failure(.invalidFolder) }
        return .success(buildPlan(folder: folder, sources: sources, candidates: candidates,
                                  acceptChanged: acceptChanged, now: now))
    }

    static func validateMapping(layerID: UUID, path: String, source: SourceRef,
                                acceptChanged: Bool, files: [Candidate]) -> (ok: Bool, code: String?) {
        if source.unsupported { return (false, "unsupported-layer") }
        guard let candidate = files.first(where: { $0.path == path }) else {
            return (false, "candidate-not-in-plan")
        }
        guard sameFileName(candidate.path, source.fileName) else {
            return (false, "candidate-not-in-plan")
        }
        guard candidate.readable else { return (false, "file-unreadable") }
        guard candidate.width == source.pixelWidth, candidate.height == source.pixelHeight else {
            return (false, "dimension-mismatch")
        }
        if candidate.sha256 == source.sha256 { return (true, nil) }
        return acceptChanged ? (true, nil) : (false, "changed-not-accepted")
    }
}
