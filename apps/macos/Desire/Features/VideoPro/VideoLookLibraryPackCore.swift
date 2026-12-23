import CryptoKit
import Foundation

/// VideoPro 全局 Look 库导入/导出包纯逻辑（v0.9.51 V-23，Foundation-only）。
/// 与工程 Look 迁移包（`desire-video-color-look/1`）完全独立：独立 schema、
/// 独立 Manifest/PackLook/预览与 apply 计划；导出不包含绝对路径或工程数据。
nonisolated enum VideoLookLibraryPackCore {
    static let schema = "desire-video-look-library-pack/1"
    static let maxLooks = 100
    static let maxNameChars = 40
    static let maxLutBytes = 4_000_000
    static let maxTotalLutBytes = 16_000_000
    static let maxManifestBytes = 65_536
    static let maxLooksJSONBytes = 1_000_000
    static let maxLuts = 100

    enum Failure: Error, Equatable, Sendable {
        case invalidSchema
        case unsupportedVersion
        case invalidManifest
        case packTooLarge
        case looksTooLarge
        case tooManyLooks
        case packHashMismatch
        case looksHashMismatch
        case duplicateInPack
        case invalidName
        case neutralGrade
        case invalidGrade
        case lutMissing
        case lutInvalid
        case lutTooLarge
        case totalLutTooLarge
        case pathTraversal
        case symlinkRejected
        case emptyLibrary
        case fileExists
        case readFailed
        case writeFailed
        case capacityExceeded
        case confirmRequired
        case replaceConfirmRequired
        case planNotFound
        case stalePlan
        case nothingToImport
        case undoUnavailable
        case undoStale
        case pathInvalid
        case invalidResolution
        case invalidInput

        var code: String {
            switch self {
            case .invalidSchema: return "invalid-schema"
            case .unsupportedVersion: return "unsupported-version"
            case .invalidManifest: return "invalid-manifest"
            case .packTooLarge: return "pack-too-large"
            case .looksTooLarge: return "looks-too-large"
            case .tooManyLooks: return "too-many-looks"
            case .packHashMismatch: return "pack-hash-mismatch"
            case .looksHashMismatch: return "looks-hash-mismatch"
            case .duplicateInPack: return "duplicate-in-pack"
            case .invalidName: return "invalid-name"
            case .neutralGrade: return "neutral-grade"
            case .invalidGrade: return "invalid-grade"
            case .lutMissing: return "lut-missing"
            case .lutInvalid: return "lut-invalid"
            case .lutTooLarge: return "lut-too-large"
            case .totalLutTooLarge: return "total-lut-too-large"
            case .pathTraversal: return "path-traversal"
            case .symlinkRejected: return "symlink-rejected"
            case .emptyLibrary: return "empty-library"
            case .fileExists: return "file-exists"
            case .readFailed: return "read-failed"
            case .writeFailed: return "write-failed"
            case .capacityExceeded: return "capacity-exceeded"
            case .confirmRequired: return "confirm-required"
            case .replaceConfirmRequired: return "replace-confirm-required"
            case .planNotFound: return "plan-not-found"
            case .stalePlan: return "stale-plan"
            case .nothingToImport: return "nothing-to-import"
            case .undoUnavailable: return "undo-unavailable"
            case .undoStale: return "undo-stale"
            case .pathInvalid: return "path-invalid"
            case .invalidResolution: return "invalid-resolution"
            case .invalidInput: return "invalid-input"
            }
        }
    }

    struct LutRef: Codable, Equatable, Sendable {
        var sha256: String
        var fileName: String
        var bytes: Int
    }

    struct PackLook: Codable, Equatable, Sendable {
        var name: String
        var grade: TimelineCore.ColorGrade
        var lutSHA256: String? = nil
        var lutFileName: String? = nil
        var lutBytes: Int? = nil

        private enum CodingKeys: String, CodingKey {
            case name, grade, lutSHA256, lutFileName, lutBytes
        }

        init(name: String, grade: TimelineCore.ColorGrade, lutSHA256: String? = nil,
             lutFileName: String? = nil, lutBytes: Int? = nil) {
            self.name = name
            self.grade = grade
            self.lutSHA256 = lutSHA256
            self.lutFileName = lutFileName
            self.lutBytes = lutBytes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            grade = try c.decode(TimelineCore.ColorGrade.self, forKey: .grade)
            lutSHA256 = try c.decodeIfPresent(String.self, forKey: .lutSHA256)
            lutFileName = try c.decodeIfPresent(String.self, forKey: .lutFileName)
            lutBytes = try c.decodeIfPresent(Int.self, forKey: .lutBytes)
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var createdAt: Date
        var appVersion: String
        var lookCount: Int
        var looksSHA256: String
        var luts: [LutRef]
        var packHash: String
    }

    struct ExistingLook: Equatable, Sendable {
        var id: UUID
        var name: String
        var grade: TimelineCore.ColorGrade
        var lutSHA256: String?

        init(id: UUID, name: String, grade: TimelineCore.ColorGrade, lutSHA256: String? = nil) {
            self.id = id
            self.name = name
            self.grade = grade
            self.lutSHA256 = lutSHA256
        }
    }

    enum PreviewStatus: String, Codable, Equatable, Sendable {
        case new, identical, conflict, invalid
    }

    struct PreviewEntry: Equatable, Sendable {
        var index: Int
        var name: String
        var status: PreviewStatus
        var code: String? = nil
        var existingLookName: String? = nil
        var lutSHA256: String? = nil
    }

    struct PreviewCounts: Equatable, Sendable {
        var new = 0
        var identical = 0
        var conflict = 0
        var invalid = 0
    }

    struct Preview: Equatable, Sendable {
        var planID: UUID
        var packHash: String
        var libraryFingerprint: String
        var createdAt: Date
        var entries: [PreviewEntry]
        var counts: PreviewCounts
        var capacityRemaining: Int
        var canApply: Bool
    }

    struct ApplyItem: Equatable, Sendable {
        var index: Int
        var action: String // add | rename | replace
        var finalName: String
        var look: PackLook
        var existingID: UUID?
    }

    struct ApplyPlan: Equatable, Sendable {
        var items: [ApplyItem]
        var added: Int
        var renamed: Int
        var replaced: Int
        var skipped: Int
        var identical: Int
        var invalid: Int
        var lutSHAsToInstall: [String]
    }

    // MARK: - Hashing / coding

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func encode<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    static func canonicalGradeJSON(_ grade: TimelineCore.ColorGrade) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(grade) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func filteredGrade(_ grade: TimelineCore.ColorGrade) -> TimelineCore.ColorGrade {
        var copy = grade.clamped()
        copy.lutPath = ""
        return copy
    }

    static func gradeIsFinite(_ grade: TimelineCore.ColorGrade) -> Bool {
        [grade.exposure, grade.contrast, grade.saturation, grade.warmth, grade.tint,
         grade.highlights, grade.shadows, grade.sharpen, grade.vignette, grade.lutIntensity]
            .allSatisfy { $0.isFinite }
    }

    static func packHash(schema: String, looksSHA256: String, luts: [LutRef]) -> String {
        let lutLines = luts.sorted { $0.sha256 < $1.sha256 }
            .map { "\($0.sha256)|\($0.bytes)|\($0.fileName)" }
            .joined(separator: "\n")
        return sha256Hex(Data("\(schema)\n\(looksSHA256)\n\(lutLines)".utf8))
    }

    static func validName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= maxNameChars else { return nil }
        return name
    }

    static func uniqueName(_ base: String, existing: Set<String>) -> String {
        let lower = Set(existing.map { $0.lowercased() })
        let clean = validName(base) ?? "Look"
        if !lower.contains(clean.lowercased()) { return clean }
        var n = 2
        while true {
            let suffix = " (\(n))"
            let room = max(1, maxNameChars - suffix.count)
            let candidate = String(clean.prefix(room)) + suffix
            if !lower.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }

    // MARK: - LUT asset validation / path safety

    static func validateLutFileName(_ name: String, sha256: String) -> Failure? {
        if name.contains("/") || name.contains("\\") || name.contains("..")
            || name.hasPrefix(".") || name.hasPrefix("/") {
            return .pathTraversal
        }
        guard name == "\(sha256.lowercased()).cube" else { return .invalidManifest }
        return nil
    }

    /// Validates `.cube` bytes against the expected SHA/byte count (same parser
    /// as the library's LUT health gate). Returns nil on success.
    static func validateLut(data: Data, sha256 expectedSHA: String, expectedBytes: Int) -> Failure? {
        let sha = expectedSHA.lowercased()
        guard data.count == expectedBytes else { return .invalidManifest }
        guard data.count > 0 else { return .lutMissing }
        guard data.count <= maxLutBytes else { return .lutTooLarge }
        guard let text = String(data: data, encoding: .utf8),
              case .success = TimelineCore.ColorLUT.parse(text) else { return .lutInvalid }
        guard sha256Hex(data) == sha else { return .lutInvalid }
        return nil
    }

    // MARK: - Pack build / decode

    /// Builds a pack from global library looks. `lutData` maps old absolute LUT
    /// path -> bytes; Service reads files and passes them in so this stays pure.
    static func makePack(looks: [TimelineCore.ColorLook], appVersion: String,
                         lutData: [String: Data], now: Date = Date()) -> Result<(Manifest, [PackLook], [String: Data]), Failure> {
        guard !looks.isEmpty else { return .failure(.emptyLibrary) }
        guard looks.count <= maxLooks else { return .failure(.tooManyLooks) }
        var packLooks: [PackLook] = []
        var lutRefs: [String: LutRef] = [:]
        var packedLutData: [String: Data] = [:]
        var totalLutBytes = 0
        var seenNames = Set<String>()
        for look in looks {
            guard let name = validName(look.name) else { return .failure(.invalidName) }
            guard seenNames.insert(name.lowercased()).inserted else { return .failure(.duplicateInPack) }
            guard gradeIsFinite(look.grade) else { return .failure(.invalidGrade) }
            var grade = filteredGrade(look.grade)
            guard !grade.isNeutral || !look.grade.lutPath.isEmpty else { return .failure(.neutralGrade) }
            var packLook = PackLook(name: name, grade: grade)
            let path = look.grade.lutPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !path.isEmpty {
                guard let data = lutData[path] ?? lutData[(path as NSString).expandingTildeInPath] else {
                    return .failure(.lutMissing)
                }
                guard !data.isEmpty else { return .failure(.lutMissing) }
                guard data.count <= maxLutBytes else { return .failure(.lutTooLarge) }
                guard let text = String(data: data, encoding: .utf8),
                      case .success = TimelineCore.ColorLUT.parse(text) else { return .failure(.lutInvalid) }
                let sha = sha256Hex(data)
                let fileName = "\(sha).cube"
                if lutRefs[sha] != nil {
                    guard let ref = lutRefs[sha], ref.bytes == data.count else {
                        return .failure(.invalidManifest)
                    }
                } else {
                    guard lutRefs.count < maxLuts else { return .failure(.tooManyLooks) }
                    lutRefs[sha] = LutRef(sha256: sha, fileName: fileName, bytes: data.count)
                    packedLutData[sha] = data
                    totalLutBytes += data.count
                    guard totalLutBytes <= maxTotalLutBytes else { return .failure(.totalLutTooLarge) }
                }
                packLook.lutSHA256 = sha
                packLook.lutFileName = fileName
                packLook.lutBytes = data.count
            }
            grade.lutPath = ""
            packLook.grade = grade
            packLooks.append(packLook)
        }
        guard let looksData = encode(packLooks), looksData.count <= maxLooksJSONBytes else {
            return .failure(.looksTooLarge)
        }
        let looksSHA = sha256Hex(looksData)
        let refs = Array(lutRefs.values).sorted { $0.sha256 < $1.sha256 }
        let manifest = Manifest(schema: schema, createdAt: now, appVersion: appVersion,
                                lookCount: packLooks.count, looksSHA256: looksSHA,
                                luts: refs,
                                packHash: packHash(schema: schema, looksSHA256: looksSHA, luts: refs))
        guard let manifestData = encode(manifest), manifestData.count <= maxManifestBytes else {
            return .failure(.packTooLarge)
        }
        return .success((manifest, packLooks, packedLutData))
    }

    // MARK: - Preview

    static func fingerprint(_ existing: [ExistingLook]) -> String {
        let lines = existing
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { look in
                let grade = canonicalGradeJSON(filteredGrade(look.grade)) ?? ""
                return "\(look.id.uuidString)|\(look.name)|\(grade)|\(look.lutSHA256 ?? "-")"
            }
            .joined(separator: "\n")
        return sha256Hex(Data(lines.utf8))
    }

    static func makePreview(manifest: Manifest, looksData: Data, lutData: [String: Data],
                            existing: [ExistingLook], now: Date = Date()) -> Result<Preview, Failure> {
        guard manifest.schema == schema else {
            if manifest.schema.hasPrefix("desire-video-look-library-pack/") {
                return .failure(.unsupportedVersion)
            }
            return .failure(.invalidSchema)
        }
        guard manifest.appVersion.count <= 64, manifest.lookCount >= 0,
              manifest.lookCount <= maxLooks, manifest.luts.count <= maxLuts else {
            return .failure(.invalidManifest)
        }
        guard looksData.count <= maxLooksJSONBytes else { return .failure(.looksTooLarge) }
        guard sha256Hex(looksData) == manifest.looksSHA256 else { return .failure(.looksHashMismatch) }
        guard manifest.packHash == packHash(schema: manifest.schema,
                                            looksSHA256: manifest.looksSHA256,
                                            luts: manifest.luts) else { return .failure(.packHashMismatch) }
        guard let looks = decode([PackLook].self, from: looksData),
              looks.count == manifest.lookCount else { return .failure(.invalidManifest) }
        var lutBySHA: [String: LutRef] = [:]
        for ref in manifest.luts {
            if let failure = validateLutFileName(ref.fileName, sha256: ref.sha256) {
                return .failure(failure)
            }
            guard ref.bytes > 0, ref.bytes <= maxLutBytes else { return .failure(.lutTooLarge) }
            guard lutBySHA[ref.sha256] == nil else { return .failure(.invalidManifest) }
            lutBySHA[ref.sha256] = ref
        }
        let lutBytesTotal = lutBySHA.values.reduce(0) { $0 + $1.bytes }
        guard lutBytesTotal <= maxTotalLutBytes else { return .failure(.totalLutTooLarge) }

        let existingByName: [String: ExistingLook] = Dictionary(
            existing.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var seenNames = Set<String>()
        var entries: [PreviewEntry] = []
        var counts = PreviewCounts()
        for (index, look) in looks.enumerated() {
            let trimmed = look.name.trimmingCharacters(in: .whitespacesAndNewlines)
            var failure: Failure?
            if let name = validName(look.name), name == trimmed {
                if !seenNames.insert(name.lowercased()).inserted { failure = .duplicateInPack }
            } else {
                failure = .invalidName
            }
            if failure == nil {
                if !gradeIsFinite(look.grade) { failure = .invalidGrade }
            }
            if failure == nil {
                let hasLut = look.lutSHA256 != nil
                if hasLut {
                    guard let sha = look.lutSHA256, let ref = lutBySHA[sha],
                          let data = lutData[sha] else {
                        failure = .lutMissing
                        entries.append(invalidEntry(index: index, name: look.name,
                                                    code: failure!.code,
                                                    lutSHA: look.lutSHA256))
                        counts.invalid += 1
                        continue
                    }
                    if let f = validateLutFileName(look.lutFileName ?? "", sha256: sha) {
                        failure = f
                    } else if ref.bytes != (look.lutBytes ?? -1) || ref.fileName != look.lutFileName {
                        failure = .invalidManifest
                    } else if let f = validateLut(data: data, sha256: sha, expectedBytes: ref.bytes) {
                        failure = f
                    }
                }
                let filtered = filteredGrade(look.grade)
                if failure == nil {
                    if filtered.isNeutral && !hasLut { failure = .neutralGrade }
                }
            }
            if let failure {
                entries.append(invalidEntry(index: index, name: look.name,
                                            code: failure.code, lutSHA: look.lutSHA256))
                counts.invalid += 1
                continue
            }
            let key = trimmed.lowercased()
            if let match = existingByName[key] {
                let sameGrade = filteredGrade(match.grade) == filteredGrade(look.grade)
                let sameLut = normalizedSHA(match.lutSHA256) == normalizedSHA(look.lutSHA256)
                if sameGrade && sameLut {
                    entries.append(PreviewEntry(index: index, name: trimmed, status: .identical,
                                                existingLookName: match.name, lutSHA256: look.lutSHA256))
                    counts.identical += 1
                } else {
                    entries.append(PreviewEntry(index: index, name: trimmed, status: .conflict,
                                                existingLookName: match.name, lutSHA256: look.lutSHA256))
                    counts.conflict += 1
                }
            } else {
                entries.append(PreviewEntry(index: index, name: trimmed, status: .new,
                                            existingLookName: nil, lutSHA256: look.lutSHA256))
                counts.new += 1
            }
        }
        let remaining = max(0, maxLooks - existing.count)
        let canApply = counts.new <= remaining && (counts.new > 0 || counts.conflict > 0)
        return .success(Preview(planID: UUID(), packHash: manifest.packHash,
                                libraryFingerprint: fingerprint(existing), createdAt: now,
                                entries: entries, counts: counts,
                                capacityRemaining: remaining, canApply: canApply))
    }

    private static func normalizedSHA(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return s.isEmpty ? nil : s
    }

    private static func invalidEntry(index: Int, name: String, code: String,
                                     lutSHA: String?) -> PreviewEntry {
        PreviewEntry(index: index, name: name, status: .invalid, code: code,
                     existingLookName: nil, lutSHA256: lutSHA)
    }

    // MARK: - Apply plan

    static func makeApplyPlan(preview: Preview, looks: [PackLook], existing: [ExistingLook],
                              decisions: [Int: String], now: Date = Date()) -> Result<ApplyPlan, Failure> {
        guard preview.entries.count == looks.count else { return .failure(.stalePlan) }
        guard preview.libraryFingerprint == fingerprint(existing) else { return .failure(.stalePlan) }
        for (index, raw) in decisions {
            guard preview.entries.contains(where: { $0.index == index }),
                  ["skip", "rename", "replace"].contains(raw) else { return .failure(.invalidResolution) }
        }
        let existingByName: [String: ExistingLook] = Dictionary(
            existing.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var usedNames = Set(existing.map { $0.name.lowercased() })
        var items: [ApplyItem] = []
        var added = 0, renamed = 0, replaced = 0, skipped = 0, identical = 0, invalid = 0
        var lutSHAs = Set<String>()
        for entry in preview.entries {
            guard looks.indices.contains(entry.index) else { return .failure(.stalePlan) }
            let look = looks[entry.index]
            switch entry.status {
            case .invalid:
                invalid += 1
                continue
            case .identical:
                identical += 1
                continue
            case .new:
                let decision = decisions[entry.index] ?? "add"
                if decision == "skip" {
                    skipped += 1
                    continue
                }
                guard decision == "add" else { return .failure(.invalidResolution) }
                let name = entry.name
                usedNames.insert(name.lowercased())
                items.append(ApplyItem(index: entry.index, action: "add", finalName: name,
                                       look: look, existingID: nil))
                added += 1
                if let sha = look.lutSHA256 { lutSHAs.insert(sha) }
            case .conflict:
                let decision = decisions[entry.index] ?? "skip"
                switch decision {
                case "skip":
                    skipped += 1
                case "rename":
                    let existingName = entry.existingLookName ?? entry.name
                    guard existingByName[existingName.lowercased()] != nil else {
                        return .failure(.stalePlan)
                    }
                    let final = uniqueName(entry.name, existing: usedNames)
                    usedNames.insert(final.lowercased())
                    items.append(ApplyItem(index: entry.index, action: "rename", finalName: final,
                                           look: look, existingID: nil))
                    renamed += 1
                    added += 1
                    if let sha = look.lutSHA256 { lutSHAs.insert(sha) }
                case "replace":
                    let existingName = entry.existingLookName ?? entry.name
                    guard let match = existingByName[existingName.lowercased()] else {
                        return .failure(.stalePlan)
                    }
                    usedNames.insert(entry.name.lowercased())
                    items.append(ApplyItem(index: entry.index, action: "replace",
                                           finalName: entry.name, look: look, existingID: match.id))
                    replaced += 1
                    if let sha = look.lutSHA256 { lutSHAs.insert(sha) }
                default:
                    return .failure(.invalidResolution)
                }
            }
        }
        guard !items.isEmpty else { return .failure(.nothingToImport) }
        let resultCount = existing.count - replaced + added
        guard resultCount <= maxLooks else { return .failure(.capacityExceeded) }
        return .success(ApplyPlan(items: items, added: added, renamed: renamed, replaced: replaced,
                                  skipped: skipped, identical: identical, invalid: invalid,
                                  lutSHAsToInstall: lutSHAs.sorted()))
    }
}
