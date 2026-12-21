import CryptoKit
import Foundation

/// VideoPro 工程素材自包含收集包纯逻辑（v0.9.38 V-10，Foundation-only 进 harness）。
///
/// 收集工程引用的本地素材与 LUT（sources/clips/multicam angles/LUT），
/// 以内容寻址 `files/<sha256>.<ext>` 存包；manifest 记录原路径映射与哈希，
/// 校验只读不改包。
nonisolated enum VideoProjectPackCore {
    static let schema = "video-project-pack/1"
    static let maxReferences = 5000

    struct ReferenceInput: Equatable, Sendable {
        var kind: String        // media | lut
        var originalPath: String
    }

    struct PackedFile: Codable, Equatable, Sendable {
        var kind: String
        var originalPath: String
        var packedPath: String
        var bytes: Int64
        var sha256: String
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var createdAt: Date
        var appVersion: String
        var projectTitle: String
        var projectSHA256: String
        var totalBytes: Int64
        var files: [PackedFile]
    }

    struct FileObservation: Equatable, Sendable {
        var exists: Bool
        var bytes: Int64?
        var sha256: String?
        var unsafe: Bool
    }

    enum Severity: String, Codable, Equatable, Sendable { case error, warning }

    struct Issue: Codable, Equatable, Sendable {
        var severity: Severity
        var code: String
        var path: String
        var detail: String

        var bridgeJSON: [String: Any] {
            ["severity": severity.rawValue, "code": code, "path": path, "detail": detail]
        }
    }

    struct VerifyReport: Equatable, Sendable {
        var ok: Bool
        var schema: String?
        var checkedFiles: Int
        var missingCount: Int
        var sizeMismatchCount: Int
        var hashMismatchCount: Int
        var unsafePathCount: Int
        var warningCount: Int
        var errorCount: Int
        var issues: [Issue]

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "checkedFiles": checkedFiles,
                "missingCount": missingCount,
                "sizeMismatchCount": sizeMismatchCount,
                "hashMismatchCount": hashMismatchCount,
                "unsafePathCount": unsafePathCount,
                "warningCount": warningCount,
                "errorCount": errorCount,
                "issues": issues.map(\.bridgeJSON),
            ]
            if let schema { out["schema"] = schema }
            if let first = issues.first(where: { $0.severity == .error }) {
                out["code"] = first.code
                out["error"] = "Error: \(first.code)"
            }
            return out
        }
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func normalizedDigest(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard value.count == 64,
              value.unicodeScalars.allSatisfy({ scalar in
                  (scalar.value >= 48 && scalar.value <= 57)
                      || (scalar.value >= 97 && scalar.value <= 102)
              }) else { return nil }
        return value
    }

    static func normalizedPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    static func gatherReferences(project: TimelineCore.Project) -> [ReferenceInput] {
        var map: [String: ReferenceInput] = [:]
        func add(raw: String, kind: String) {
            guard let path = normalizedPath(raw) else { return }
            if var existing = map[path] {
                if kind == "media" && existing.kind != "media" {
                    existing.kind = "media"
                    map[path] = existing
                }
            } else {
                map[path] = ReferenceInput(kind: kind, originalPath: path)
            }
        }
        for source in project.sources ?? [] {
            add(raw: source.path, kind: "media")
        }
        for track in project.tracks {
            for clip in track.clips {
                if let url = clip.sourceURL {
                    add(raw: url.path, kind: "media")
                }
                if let grade = clip.colorGrade, !grade.lutPath.isEmpty {
                    add(raw: grade.lutPath, kind: "lut")
                }
            }
        }
        if let multicam = project.multicam {
            for angle in multicam.angles {
                add(raw: angle.sourcePath, kind: "media")
            }
        }
        // v0.9.47 V-19：工程内自定义 Look 的 LUT 引用同 clips 一样随包迁移。
        for look in project.colorLooks ?? [] {
            if !look.grade.lutPath.isEmpty {
                add(raw: look.grade.lutPath, kind: "lut")
            }
        }
        return map.values.sorted { $0.originalPath < $1.originalPath }
    }

    static func packedPath(sha256 raw: String, originalPath: String) -> String {
        let digest = normalizedDigest(raw) ?? sha256Hex(Data(raw.utf8))
        let rawExt = (originalPath as NSString).pathExtension.lowercased()
        let safeExt = (!rawExt.isEmpty && rawExt.count <= 10
                       && rawExt.unicodeScalars.allSatisfy({ scalar in
                           (scalar.value >= 48 && scalar.value <= 57)
                               || (scalar.value >= 97 && scalar.value <= 122)
                       })) ? rawExt : "bin"
        return "files/\(digest).\(safeExt)"
    }

    static func validatePackedPath(_ raw: String) -> Bool {
        guard raw.hasPrefix("files/") else { return false }
        let name = String(raw.dropFirst("files/".count))
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\") else { return false }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let digest = String(parts[0])
        let ext = String(parts[1])
        guard normalizedDigest(digest) == digest else { return false }
        guard !ext.isEmpty, ext.count <= 10,
              ext.unicodeScalars.allSatisfy({ scalar in
                  (scalar.value >= 48 && scalar.value <= 57)
                      || (scalar.value >= 97 && scalar.value <= 122)
              }) else { return false }
        return true
    }

    static func validateManifest(_ manifest: Manifest) -> String? {
        guard manifest.schema == schema else { return "unsupported-schema" }
        guard normalizedDigest(manifest.projectSHA256) == manifest.projectSHA256 else {
            return "manifest-invalid"
        }
        guard manifest.files.count <= maxReferences else { return "too-many-references" }
        var originals = Set<String>()
        var packedDims: [String: (bytes: Int64, sha: String)] = [:]
        for file in manifest.files {
            guard file.kind == "media" || file.kind == "lut" else { return "invalid-manifest-entry" }
            guard !file.originalPath.isEmpty, originals.insert(file.originalPath).inserted else {
                return "invalid-manifest-entry"
            }
            guard validatePackedPath(file.packedPath) else { return "unsafe-path" }
            guard normalizedDigest(file.sha256) == file.sha256, file.bytes >= 0 else {
                return "invalid-manifest-entry"
            }
            if let prior = packedDims[file.packedPath] {
                guard prior.bytes == file.bytes, prior.sha == file.sha256 else {
                    return "invalid-manifest-entry"
                }
            }
            if packedDims[file.packedPath] == nil {
                // 内容寻址 basename 必须匹配 sha256
                let base = (file.packedPath as NSString).lastPathComponent
                guard base.hasPrefix(file.sha256 + ".") else { return "invalid-manifest-entry" }
                packedDims[file.packedPath] = (file.bytes, file.sha256)
            }
        }
        let total = packedDims.values.reduce(Int64(0)) { $0 + $1.bytes }
        guard total == manifest.totalBytes else { return "manifest-invalid" }
        return nil
    }

    static func encodeManifest(_ manifest: Manifest) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .secondsSince1970
        return try? encoder.encode(manifest)
    }

    static func decodeManifest(_ data: Data) -> Manifest? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(Manifest.self, from: data)
    }

    /// 将工程中的 sources/clip sourceURL/LUT/multicam sourcePath 全部映射到包内绝对路径；
    /// 任一引用缺失则返回 nil（不部分改写）。
    static func remap(project: TimelineCore.Project, manifest: Manifest,
                      packRoot: URL) -> TimelineCore.Project? {
        var map: [String: String] = [:]
        for file in manifest.files {
            guard let original = normalizedPath(file.originalPath),
                  validatePackedPath(file.packedPath) else { return nil }
            map[original] = packRoot.appendingPathComponent(file.packedPath).path
        }
        func mapped(_ raw: String) -> String? {
            guard let normalized = normalizedPath(raw) else { return nil }
            return map[normalized]
        }
        var copy = project
        if let sources = project.sources {
            var updated = sources
            for index in updated.indices {
                guard let path = mapped(updated[index].path) else { return nil }
                updated[index].path = path
            }
            copy.sources = updated
        }
        for trackIndex in copy.tracks.indices {
            for clipIndex in copy.tracks[trackIndex].clips.indices {
                if let url = copy.tracks[trackIndex].clips[clipIndex].sourceURL {
                    guard let path = mapped(url.path) else { return nil }
                    copy.tracks[trackIndex].clips[clipIndex].sourceURL = URL(fileURLWithPath: path)
                }
                if var grade = copy.tracks[trackIndex].clips[clipIndex].colorGrade,
                   !grade.lutPath.isEmpty {
                    guard let path = mapped(grade.lutPath) else { return nil }
                    grade.lutPath = path
                    copy.tracks[trackIndex].clips[clipIndex].colorGrade = grade
                }
            }
        }
        if var multicam = copy.multicam {
            for index in multicam.angles.indices {
                guard let path = mapped(multicam.angles[index].sourcePath) else { return nil }
                multicam.angles[index].sourcePath = path
            }
            copy.multicam = multicam
        }
        if var looks = copy.colorLooks {
            for index in looks.indices where !looks[index].grade.lutPath.isEmpty {
                guard let path = mapped(looks[index].grade.lutPath) else { return nil }
                looks[index].grade.lutPath = path
            }
            copy.colorLooks = looks
        }
        return copy
    }

    static func makeReport(issues rawIssues: [Issue], schema: String? = nil,
                           checkedFiles: Int = 0) -> VerifyReport {
        let capped = Array(rawIssues.prefix(80))
        let errors = capped.filter { $0.severity == .error }
        func count(_ code: String) -> Int { capped.filter { $0.code == code }.count }
        return VerifyReport(
            ok: errors.isEmpty, schema: schema, checkedFiles: checkedFiles,
            missingCount: count("missing-file"),
            sizeMismatchCount: count("size-mismatch"),
            hashMismatchCount: count("hash-mismatch"),
            unsafePathCount: count("unsafe-path"),
            warningCount: capped.filter { $0.severity == .warning }.count,
            errorCount: errors.count, issues: capped)
    }

    static func verify(manifest: Manifest, projectData: Data,
                       observations: [String: FileObservation], deep: Bool,
                       extraPaths: [String] = []) -> VerifyReport {
        var issues: [Issue] = []
        if let code = validateManifest(manifest) {
            issues.append(.init(severity: .error, code: code, path: "manifest.json",
                                detail: "manifest validation failed: \(code)"))
            return makeReport(issues: issues, schema: manifest.schema,
                              checkedFiles: manifest.files.count)
        }
        if sha256Hex(projectData) != manifest.projectSHA256 {
            issues.append(.init(severity: .error, code: "project-mismatch", path: "project.dtl",
                                detail: "project.dtl SHA-256 does not match manifest"))
        }
        for file in manifest.files {
            guard let observation = observations[file.packedPath] else {
                issues.append(.init(severity: .error, code: "missing-file", path: file.packedPath,
                                    detail: "packed file is missing"))
                continue
            }
            if observation.unsafe {
                issues.append(.init(severity: .error, code: "unsafe-path", path: file.packedPath,
                                    detail: "packed path escapes root or is a symlink"))
                continue
            }
            guard observation.exists else {
                issues.append(.init(severity: .error, code: "missing-file", path: file.packedPath,
                                    detail: "packed file is missing"))
                continue
            }
            if let bytes = observation.bytes, bytes != file.bytes {
                issues.append(.init(severity: .error, code: "size-mismatch", path: file.packedPath,
                                    detail: "expected \(file.bytes) bytes, got \(bytes)"))
            }
            if deep {
                if let actual = observation.sha256,
                   normalizedDigest(actual) != file.sha256 {
                    issues.append(.init(severity: .error, code: "hash-mismatch", path: file.packedPath,
                                        detail: "file SHA-256 does not match manifest"))
                } else if observation.sha256 == nil {
                    issues.append(.init(severity: .error, code: "read-failed", path: file.packedPath,
                                        detail: "could not hash packed file"))
                }
            }
        }
        for extra in extraPaths.sorted() {
            issues.append(.init(severity: .warning, code: "unexpected-file", path: extra,
                                detail: "extra file is not referenced by manifest"))
        }
        return makeReport(issues: issues, schema: manifest.schema,
                          checkedFiles: manifest.files.count)
    }
}
