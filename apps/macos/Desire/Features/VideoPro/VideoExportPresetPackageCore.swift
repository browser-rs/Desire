import CryptoKit
import Foundation

/// VideoPro 导出预设迁移包纯逻辑（v0.9.44 V-16，Foundation-only 进 harness）。
///
/// 目录包只含 `presets.json`（字段白名单：name/codec/height/frameRate/
/// videoBitrateKbps/audioBitrateKbps）与 `manifest.json`（字节数/SHA256/条目数），
/// 不含用户 id、路径、媒体或密钥。导入先全量校验再预览冲突（rename/skip/replace），
/// 内置预设名保留只能 rename/skip；verify 只读校验 manifest/字节/SHA/count 与额外文件。
nonisolated enum VideoExportPresetPackageCore {
    static let schema = "desire-video-export-presets/1"
    static let manifestSchema = "desire-video-export-presets-pack/1"
    static let presetsFileName = "presets.json"
    static let manifestFileName = "manifest.json"
    static let maxPresets = 100
    static let maxPackBytes = 1_000_000
    static let maxNameLength = 60

    enum Failure: String, Swift.Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidPack = "invalid-pack"
        case invalidPreset = "invalid-preset"
        case invalidCodec = "invalid-codec"
        case invalidRange = "invalid-range"
        case duplicateName = "duplicate-name"
        case packTooLarge = "pack-too-large"
        case tooManyPresets = "too-many-presets"
        case unsupportedSchema = "unsupported-schema"
        case builtinNameReserved = "builtin-name-reserved"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case confirmRequired = "confirm-required"
        case packChanged = "pack-changed"
        case verificationFailed = "verification-failed"
        case missingFile = "missing-file"
        case bytesMismatch = "bytes-mismatch"
        case shaMismatch = "sha-mismatch"
        case countMismatch = "count-mismatch"
        case invalidManifest = "invalid-manifest"
    }

    enum ConflictPolicy: String, Codable, CaseIterable, Sendable {
        case rename, skip, replace
    }

    struct PackPreset: Codable, Equatable, Sendable {
        var name: String
        var codec: String
        var height: Int
        var frameRate: Int
        var videoBitrateKbps: Int
        var audioBitrateKbps: Int
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: Date
        var presets: [PackPreset]
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var createdAt: Date
        var presetsFile: String
        var bytes: Int
        var sha256: String
        var count: Int
    }

    struct NormalizedPreset: Equatable, Sendable {
        var index: Int
        var name: String
        var codec: VideoExportPreset.Codec
        var height: Int
        var frameRate: Int
        var videoBitrateKbps: Int
        var audioBitrateKbps: Int
        var normalized: Bool

        var packPreset: PackPreset {
            PackPreset(name: name, codec: codec.rawValue, height: height,
                       frameRate: frameRate, videoBitrateKbps: videoBitrateKbps,
                       audioBitrateKbps: audioBitrateKbps)
        }
    }

    struct ValidatedPack: Equatable, Sendable {
        var pack: Pack
        var normalized: [NormalizedPreset]
    }

    enum ItemState: String, Equatable, Sendable {
        case new, conflict, builtin
    }

    enum ItemAction: String, Equatable, Sendable {
        case add, rename, skip, replace, blocked
    }

    struct PlanItem: Equatable, Sendable {
        var index: Int
        var original: PackPreset
        var normalizedPreset: PackPreset
        var state: ItemState
        var action: ItemAction
        var finalName: String
        var existingPreset: VideoExportPreset?
        var normalized: Bool
    }

    struct PlanCounts: Equatable, Sendable {
        var total: Int = 0
        var add: Int = 0
        var rename: Int = 0
        var skip: Int = 0
        var replace: Int = 0
        var blocked: Int = 0
        var conflicts: Int = 0
        var builtinConflicts: Int = 0
        var normalized: Int = 0
    }

    struct Plan: Equatable, Sendable {
        var policy: ConflictPolicy
        var items: [PlanItem]
        var counts: PlanCounts

        var requiresConfirm: Bool { counts.replace > 0 }
        var blocked: Bool { counts.blocked > 0 }
    }

    struct VerifyResult: Equatable, Sendable {
        var errors: [Failure] = []
        var warnings: [String] = []
        var extraFiles: [String] = []
        var manifest: Manifest?
        var pack: Pack?
        var validated: [NormalizedPreset]?
        var manifestSchema: String?
        var packSchema: String?
        var count: Int?
        var bytes: Int?
        var sha256: String?

        var ok: Bool { errors.isEmpty }
        var primaryError: Failure? { errors.first }
    }

    // MARK: - Hashing / codec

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

    /// UTC 包目录名：`VideoPresetPack-yyyyMMdd-HHmmssZ`。
    static func packageDirectoryName(now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss'Z'"
        return "VideoPresetPack-\(formatter.string(from: now))"
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let string = try? container.decode(String.self) {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = formatter.date(from: string) { return date }
                formatter.formatOptions = [.withInternetDateTime]
                if let date = formatter.date(from: string) { return date }
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Invalid ISO8601 date")
            }
            if let seconds = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: seconds)
            }
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Invalid date")
        }
        return decoder
    }

    // MARK: - Validation

    static func isBuiltinName(_ raw: String) -> Bool {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        return VideoExportPreset.builtins.contains {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    /// 全量校验（字段白名单 + enum/范围与 `clamped()` 的固定点一致 + 名称唯一）。
    /// 允许值域：height `0` 或 144...8192；frameRate 0...120；audioBitrate 32...512；
    /// videoBitrate 0 或 500...200000（ProRes 4444 强制 0，非 0 拒绝）。
    static func validatedPresets(_ presets: [PackPreset])
        -> Result<[NormalizedPreset], Failure> {
        guard !presets.isEmpty else { return .failure(.invalidPack) }
        guard presets.count <= maxPresets else { return .failure(.tooManyPresets) }
        var seen = Set<String>()
        var out: [NormalizedPreset] = []
        out.reserveCapacity(presets.count)
        for (index, raw) in presets.enumerated() {
            let trimmed = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= maxNameLength else {
                return .failure(.invalidPreset)
            }
            if trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
                return .failure(.invalidPreset)
            }
            guard let codec = VideoExportPreset.Codec(rawValue: raw.codec) else {
                return .failure(.invalidCodec)
            }
            guard raw.height == 0 || (144...8192).contains(raw.height) else {
                return .failure(.invalidRange)
            }
            guard (0...120).contains(raw.frameRate) else {
                return .failure(.invalidRange)
            }
            guard (32...512).contains(raw.audioBitrateKbps) else {
                return .failure(.invalidRange)
            }
            if codec == .prores4444 {
                guard raw.videoBitrateKbps == 0 else { return .failure(.invalidRange) }
            } else {
                guard raw.videoBitrateKbps == 0
                    || (500...200_000).contains(raw.videoBitrateKbps) else {
                    return .failure(.invalidRange)
                }
            }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { return .failure(.duplicateName) }
            out.append(NormalizedPreset(
                index: index, name: trimmed, codec: codec,
                height: raw.height, frameRate: raw.frameRate,
                videoBitrateKbps: raw.videoBitrateKbps,
                audioBitrateKbps: raw.audioBitrateKbps,
                normalized: trimmed != raw.name))
        }
        return .success(out)
    }

    static func packPreset(from preset: VideoExportPreset) -> PackPreset {
        let clamped = preset.clamped()
        return PackPreset(
            name: clamped.name, codec: clamped.codec.rawValue,
            height: clamped.height, frameRate: clamped.frameRate,
            videoBitrateKbps: clamped.videoBitrateKbps,
            audioBitrateKbps: clamped.audioBitrateKbps)
    }

    // MARK: - Pack / Manifest codec

    static func encodePack(_ presets: [PackPreset], exportedAt: Date = Date()) -> Data? {
        let pack = Pack(schema: schema, exportedAt: exportedAt, presets: presets)
        return try? makeEncoder().encode(pack)
    }

    static func decodePack(_ data: Data) -> Result<Pack, Failure> {
        guard data.count <= maxPackBytes else { return .failure(.packTooLarge) }
        guard let pack = try? makeDecoder().decode(Pack.self, from: data) else {
            return .failure(.invalidPack)
        }
        guard pack.schema == schema else { return .failure(.unsupportedSchema) }
        guard !pack.presets.isEmpty else { return .failure(.invalidPack) }
        guard pack.presets.count <= maxPresets else { return .failure(.tooManyPresets) }
        return .success(pack)
    }

    static func decodeAndValidatePack(_ data: Data) -> Result<ValidatedPack, Failure> {
        switch decodePack(data) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let pack):
            switch validatedPresets(pack.presets) {
            case .failure(let failure):
                return .failure(failure)
            case .success(let normalized):
                return .success(ValidatedPack(pack: pack, normalized: normalized))
            }
        }
    }

    static func encodeManifest(_ manifest: Manifest) -> Data? {
        try? makeEncoder().encode(manifest)
    }

    static func decodeManifest(_ data: Data) -> Result<Manifest, Failure> {
        guard data.count <= 64 * 1024 else { return .failure(.invalidManifest) }
        guard let manifest = try? makeDecoder().decode(Manifest.self, from: data) else {
            return .failure(.invalidManifest)
        }
        guard manifest.schema == manifestSchema else { return .failure(.unsupportedSchema) }
        guard manifest.presetsFile == presetsFileName else {
            return .failure(.invalidManifest)
        }
        guard manifest.bytes >= 0, manifest.count >= 0,
              normalizedDigest(manifest.sha256) != nil else {
            return .failure(.invalidManifest)
        }
        return .success(manifest)
    }

    // MARK: - Verify (read-only)

    private static func appendUnique(_ failure: Failure, to list: inout [Failure]) {
        if !list.contains(failure) { list.append(failure) }
    }

    /// 只读校验：manifest schema/字段、presets 字节数/SHA/条目数/字段范围，
    /// 目录内其它文件只记 warning（`extra-file: <name>`），绝不修复或写回。
    static func verify(manifestData: Data?, presetsData: Data?,
                       extraFiles: [String], presetsOversize: Bool = false) -> VerifyResult {
        var result = VerifyResult()
        result.extraFiles = extraFiles.sorted()
        for file in result.extraFiles {
            result.warnings.append("extra-file: \(file)")
        }

        if let manifestData {
            switch decodeManifest(manifestData) {
            case .failure(let failure):
                appendUnique(failure, to: &result.errors)
            case .success(let manifest):
                result.manifest = manifest
                result.manifestSchema = manifest.schema
            }
        } else {
            appendUnique(.missingFile, to: &result.errors)
        }

        if presetsOversize {
            appendUnique(.packTooLarge, to: &result.errors)
        } else if let presetsData {
            result.bytes = presetsData.count
            result.sha256 = sha256Hex(presetsData)
            if presetsData.count > maxPackBytes {
                appendUnique(.packTooLarge, to: &result.errors)
            } else {
                if let manifest = result.manifest {
                    if manifest.bytes != presetsData.count {
                        appendUnique(.bytesMismatch, to: &result.errors)
                    }
                    if manifest.sha256 != result.sha256 {
                        appendUnique(.shaMismatch, to: &result.errors)
                    }
                }
                switch decodeAndValidatePack(presetsData) {
                case .failure(let failure):
                    appendUnique(failure, to: &result.errors)
                case .success(let validated):
                    result.pack = validated.pack
                    result.validated = validated.normalized
                    result.packSchema = validated.pack.schema
                    result.count = validated.pack.presets.count
                    if let manifest = result.manifest,
                       manifest.count != validated.pack.presets.count {
                        appendUnique(.countMismatch, to: &result.errors)
                    }
                }
            }
        } else {
            appendUnique(.missingFile, to: &result.errors)
        }
        return result
    }

    // MARK: - Conflict plan

    /// 生成唯一的新名称（`name 2`、`name 3`…），始终 ≤60 字符且大小写不敏感唯一。
    static func uniqueName(base: String, avoiding avoid: Set<String>) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeBase = trimmed.isEmpty ? "Preset" : trimmed
        let avoidLower = Set(avoid.map { $0.lowercased() })
        var number = 2
        while number < 10_000 {
            let suffix = " \(number)"
            let maxBase = max(1, maxNameLength - suffix.count)
            let head = String(safeBase.prefix(maxBase))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = (head.isEmpty ? "Preset" : head) + suffix
            if candidate.count <= maxNameLength,
               !avoidLower.contains(candidate.lowercased()) {
                return candidate
            }
            number += 1
        }
        return String(safeBase.prefix(maxNameLength))
    }

    /// 只读冲突计划：不改变 Store；内置名冲突只能 rename/skip，replace 标记 blocked。
    static func conflictPlan(existing: [VideoExportPreset],
                             incoming: [PackPreset],
                             policy: ConflictPolicy) -> Result<Plan, Failure> {
        let normalized: [NormalizedPreset]
        switch validatedPresets(incoming) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): normalized = value
        }
        let builtinNames = Set(VideoExportPreset.builtins.map { $0.name.lowercased() })
        var existingByName: [String: VideoExportPreset] = [:]
        for preset in existing where existingByName[preset.name.lowercased()] == nil {
            existingByName[preset.name.lowercased()] = preset
        }
        var avoid = Set<String>()
        avoid.formUnion(builtinNames)
        avoid.formUnion(existingByName.keys)
        for item in normalized { avoid.insert(item.name.lowercased()) }

        var items: [PlanItem] = []
        var counts = PlanCounts()
        counts.total = normalized.count
        for item in normalized {
            let key = item.name.lowercased()
            let match = existingByName[key]
            let isBuiltin = builtinNames.contains(key)
            var state = ItemState.new
            var action = ItemAction.add
            var finalName = item.name
            if isBuiltin {
                state = .builtin
                counts.conflicts += 1
                counts.builtinConflicts += 1
                switch policy {
                case .rename:
                    action = .rename
                    finalName = uniqueName(base: item.name, avoiding: avoid)
                    avoid.insert(finalName.lowercased())
                    counts.rename += 1
                case .skip:
                    action = .skip
                    counts.skip += 1
                case .replace:
                    action = .blocked
                    counts.blocked += 1
                }
            } else if let match {
                state = .conflict
                counts.conflicts += 1
                switch policy {
                case .rename:
                    action = .rename
                    finalName = uniqueName(base: item.name, avoiding: avoid)
                    avoid.insert(finalName.lowercased())
                    counts.rename += 1
                case .skip:
                    action = .skip
                    counts.skip += 1
                case .replace:
                    action = .replace
                    finalName = match.name
                    counts.replace += 1
                }
            } else {
                counts.add += 1
            }
            if item.normalized { counts.normalized += 1 }
            items.append(PlanItem(
                index: item.index, original: incoming[item.index],
                normalizedPreset: item.packPreset, state: state, action: action,
                finalName: finalName, existingPreset: match,
                normalized: item.normalized))
        }
        return .success(Plan(policy: policy, items: items, counts: counts))
    }

    /// 把计划应用到现有预设数组：保留现有顺序与 id，replace 原地替换参数并保留
    /// existing id/name，新增/改名项追加在末尾（新 UUID）。
    static func applyPlan(existing: [VideoExportPreset], plan: Plan,
                          newID: () -> UUID = { UUID() })
        -> Result<[VideoExportPreset], Failure> {
        if plan.blocked { return .failure(.builtinNameReserved) }
        var finalNames = Set<String>()
        for item in plan.items
            where item.action != .skip && item.action != .blocked {
            guard finalNames.insert(item.finalName.lowercased()).inserted else {
                return .failure(.duplicateName)
            }
        }
        var working = existing
        var appended: [VideoExportPreset] = []
        for item in plan.items {
            let p = item.normalizedPreset
            guard let codec = VideoExportPreset.Codec(rawValue: p.codec) else {
                return .failure(.invalidCodec)
            }
            switch item.action {
            case .add, .rename:
                appended.append(VideoExportPreset(
                    id: newID(), name: item.finalName, codec: codec,
                    height: p.height, frameRate: p.frameRate,
                    videoBitrateKbps: p.videoBitrateKbps,
                    audioBitrateKbps: p.audioBitrateKbps))
            case .replace:
                guard let targetID = item.existingPreset?.id,
                      let index = working.firstIndex(where: { $0.id == targetID }) else {
                    return .failure(.invalidPreset)
                }
                var updated = working[index]
                updated.name = item.finalName
                updated.codec = codec
                updated.height = p.height
                updated.frameRate = p.frameRate
                updated.videoBitrateKbps = p.videoBitrateKbps
                updated.audioBitrateKbps = p.audioBitrateKbps
                working[index] = updated
            case .skip, .blocked:
                continue
            }
        }
        return .success(working + appended)
    }
}
