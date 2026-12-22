import CryptoKit
import Foundation

/// 批量水印预设目录包纯逻辑（v0.9.49 I-20，Foundation-only 进 harness）。
nonisolated enum ImageWatermarkPresetPackCore {
    static let schema = "desire-image-watermark-presets/1"
    static let maxPresets = 30
    static let maxNameChars = 40
    static let maxImageBytes = 2_000_000
    static let maxTotalAssetBytes = 8_000_000
    static let maxAssets = 10
    static let maxPresetsJSONBytes = 1_000_000
    static let maxManifestBytes = 65_536
    static let allowedExtensions: Set<String> = ["png", "jpg", "jpeg", "tiff", "tif", "heic", "webp"]

    enum ConflictPolicy: String, Codable, CaseIterable, Equatable, Sendable {
        case rename, skip, replace
    }

    struct AssetRef: Codable, Equatable, Sendable {
        var sha256: String
        var ext: String
    }

    struct AssetInfo: Codable, Equatable, Sendable {
        var sha256: String
        var ext: String
        var bytes: Int
    }

    /// 导出格式（不含绝对路径/ID/时间戳）；name 唯一（case-insensitive）。
    struct PackPreset: Codable, Equatable, Sendable {
        var name: String
        var kind: ImageWatermarkParams.Kind
        var text: String = ""
        var imageAsset: AssetRef? = nil
        var position: Int = 8
        var opacity: Double = 0.6
        var scale: Double = 0.04
        var rotation: Double = 0
        var tile: Bool = false
        var tileSpacing: Double = 0.25
        var colorHex: String = "#FFFFFF"

        private enum CodingKeys: String, CodingKey {
            case name, kind, text, imageAsset, position, opacity, scale, rotation, tile, tileSpacing, colorHex
        }

        init(name: String, params: ImageWatermarkParams, imageAsset: AssetRef?) {
            self.name = name
            kind = params.kind
            text = params.kind == .text ? params.text : ""
            self.imageAsset = params.kind == .image ? imageAsset : nil
            position = params.position
            opacity = params.opacity
            scale = params.scale
            rotation = params.rotation
            tile = params.tile
            tileSpacing = params.tileSpacing
            colorHex = params.colorHex
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            kind = (try? c.decodeIfPresent(ImageWatermarkParams.Kind.self, forKey: .kind)) ?? .text
            text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
            imageAsset = try? c.decodeIfPresent(AssetRef.self, forKey: .imageAsset)
            position = (try? c.decodeIfPresent(Int.self, forKey: .position)) ?? 8
            opacity = (try? c.decodeIfPresent(Double.self, forKey: .opacity)) ?? 0.6
            scale = (try? c.decodeIfPresent(Double.self, forKey: .scale)) ?? 0.04
            rotation = (try? c.decodeIfPresent(Double.self, forKey: .rotation)) ?? 0
            tile = (try? c.decodeIfPresent(Bool.self, forKey: .tile)) ?? false
            tileSpacing = (try? c.decodeIfPresent(Double.self, forKey: .tileSpacing)) ?? 0.25
            colorHex = (try? c.decodeIfPresent(String.self, forKey: .colorHex)) ?? "#FFFFFF"
        }

        func params(imagePath: String) -> ImageWatermarkParams {
            ImageWatermarkParams(kind: kind, text: kind == .text ? text : "",
                                 imagePath: kind == .image ? imagePath : "",
                                 position: position, opacity: opacity, scale: scale,
                                 rotation: rotation, tile: tile, tileSpacing: tileSpacing,
                                 colorHex: colorHex)
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: String
        var appVersion: String
        var presetCount: Int
        var imageAssets: [AssetInfo]
        var contentHash: String

        private enum CodingKeys: String, CodingKey {
            case schema, exportedAt, appVersion, presetCount, imageAssets, contentHash
        }

        init(schema: String = ImageWatermarkPresetPackCore.schema,
             exportedAt: String, appVersion: String, presetCount: Int,
             imageAssets: [AssetInfo], contentHash: String) {
            self.schema = schema
            self.exportedAt = exportedAt
            self.appVersion = appVersion
            self.presetCount = presetCount
            self.imageAssets = imageAssets
            self.contentHash = contentHash
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = (try? c.decodeIfPresent(String.self, forKey: .schema)) ?? ""
            exportedAt = (try? c.decodeIfPresent(String.self, forKey: .exportedAt)) ?? ""
            appVersion = (try? c.decodeIfPresent(String.self, forKey: .appVersion)) ?? ""
            presetCount = (try? c.decodeIfPresent(Int.self, forKey: .presetCount)) ?? 0
            imageAssets = (try? c.decodeIfPresent([AssetInfo].self, forKey: .imageAssets)) ?? []
            contentHash = (try? c.decodeIfPresent(String.self, forKey: .contentHash)) ?? ""
        }
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidPack
        case unsupportedSchema
        case fileTooLarge
        case tooManyPresets
        case tooManyAssets
        case invalidPreset
        case duplicateName
        case imageAssetMissing
        case imageAssetMismatch
        case imageAssetTooLarge
        case assetsTooLarge
        case presetLimit
        case noPresets

        var code: String {
            switch self {
            case .invalidPack: return "invalid-pack"
            case .unsupportedSchema: return "unsupported-schema"
            case .fileTooLarge: return "file-too-large"
            case .tooManyPresets: return "too-many-presets"
            case .tooManyAssets: return "too-many-assets"
            case .invalidPreset: return "invalid-preset"
            case .duplicateName: return "duplicate-name"
            case .imageAssetMissing: return "image-asset-missing"
            case .imageAssetMismatch: return "image-asset-mismatch"
            case .imageAssetTooLarge: return "image-asset-too-large"
            case .assetsTooLarge: return "assets-too-large"
            case .presetLimit: return "preset-limit"
            case .noPresets: return "no-presets"
            }
        }
    }

    struct PresetValue: Equatable, Sendable {
        var id: UUID
        var name: String
        var params: ImageWatermarkParams
        var updatedAt: Date
    }

    struct PlanItem: Equatable, Sendable {
        var index: Int
        var name: String
        var finalName: String
        var action: String // add | rename | replace | skip
        var existingName: String?
        var assetSHA: String?
        var assetExt: String?
    }

    struct Plan: Equatable, Sendable {
        var planID: UUID
        var planHash: String
        var policy: ConflictPolicy
        var contentHash: String
        var items: [PlanItem]
        var counts: [String: Int]
        var resultingCount: Int
        var requiresConfirmReplace: Bool
        var existingFingerprint: String
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func cleanName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func validName(_ raw: String) -> Bool {
        let n = cleanName(raw)
        return !n.isEmpty && n.count <= maxNameChars && n == raw
    }

    static func validExtension(_ raw: String) -> String? {
        let ext = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allowedExtensions.contains(ext) ? ext : nil
    }

    static func contentHash(presetsData: Data, assets: [AssetInfo]) -> String {
        var hasher = SHA256()
        hasher.update(data: presetsData)
        for asset in assets.sorted(by: { $0.sha256 < $1.sha256 }) {
            let line = "\n\(asset.sha256)|\(asset.bytes)|\(asset.ext)"
            hasher.update(data: Data(line.utf8))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func encodePresets(_ presets: [PackPreset]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(presets)
    }

    static func decodePresets(_ data: Data) -> Result<[PackPreset], Failure> {
        guard data.count <= maxPresetsJSONBytes else { return .failure(.fileTooLarge) }
        guard let presets = try? JSONDecoder().decode([PackPreset].self, from: data) else {
            return .failure(.invalidPack)
        }
        return .success(presets)
    }

    static func decodeManifest(_ data: Data) -> Result<Manifest, Failure> {
        guard data.count <= maxManifestBytes else { return .failure(.fileTooLarge) }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
            return .failure(.invalidPack)
        }
        guard manifest.schema == schema else { return .failure(.unsupportedSchema) }
        return .success(manifest)
    }

    static func validate(presets: [PackPreset], manifest: Manifest,
                         assets: [String: Data]) -> Failure? {
        guard manifest.schema == schema else { return .unsupportedSchema }
        guard !presets.isEmpty else { return .noPresets }
        guard presets.count <= maxPresets, manifest.presetCount == presets.count else {
            return presets.count > maxPresets ? .tooManyPresets : .invalidPack
        }
        guard manifest.imageAssets.count <= maxAssets else { return .tooManyAssets }
        guard assets.count <= maxAssets else { return .tooManyAssets }
        var names = Set<String>()
        var referenced = Set<String>()
        for p in presets {
            guard validName(p.name) else { return .invalidPreset }
            guard names.insert(p.name.lowercased()).inserted else { return .duplicateName }
            if p.kind == .text {
                guard p.imageAsset == nil, !p.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return .invalidPreset
                }
                if ImageWatermarkValidation.code(p.params(imagePath: "")) != nil { return .invalidPreset }
            } else {
                guard let ref = p.imageAsset, !ref.ext.isEmpty,
                      validExtension(ref.ext) != nil,
                      let asset = manifest.imageAssets.first(where: { $0.sha256 == ref.sha256 && $0.ext == ref.ext }) else {
                    return .imageAssetMissing
                }
                guard let data = assets[ref.sha256] else { return .imageAssetMissing }
                if data.count > maxImageBytes { return .imageAssetTooLarge }
                guard data.count == asset.bytes, sha256(data) == ref.sha256 else {
                    return .imageAssetMismatch
                }
                referenced.insert(ref.sha256)
            }
        }
        guard referenced == Set(manifest.imageAssets.map(\.sha256)) else { return .imageAssetMissing }
        let total = manifest.imageAssets.reduce(0) { $0 + $1.bytes }
        guard total <= maxTotalAssetBytes else { return .assetsTooLarge }
        for a in manifest.imageAssets {
            guard a.bytes > 0, a.bytes <= maxImageBytes else { return .imageAssetTooLarge }
            guard validExtension(a.ext) != nil, let data = assets[a.sha256],
                  data.count == a.bytes, sha256(data) == a.sha256 else { return .imageAssetMismatch }
        }
        guard let presetsData = encodePresets(presets),
              contentHash(presetsData: presetsData, assets: manifest.imageAssets) == manifest.contentHash else {
            return .invalidPack
        }
        return nil
    }

    static func uniqueName(_ raw: String, existing: Set<String>) -> String {
        let base = cleanName(raw)
        let lower = Set(existing.map { $0.lowercased() })
        let imported = String((base + " (Imported)").prefix(maxNameChars))
        if !lower.contains(imported.lowercased()) { return imported }
        var n = 2
        while true {
            let suffix = " (\(n))"
            let room = max(1, maxNameChars - suffix.count)
            let candidate = String(base.prefix(room)) + suffix
            if !lower.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }

    static func stableFingerprint(names: [String]) -> String {
        sha256(Data(names.map { $0.lowercased() }.sorted().joined(separator: "\n").utf8))
    }

    static func planHash(policy: ConflictPolicy, contentHash: String,
                         existingFingerprint: String, items: [PlanItem]) -> String {
        let canonical = ([policy.rawValue, contentHash, existingFingerprint]
            + items.map { "\($0.index)|\($0.name)|\($0.finalName)|\($0.action)" })
            .joined(separator: "\n")
        return sha256(Data(canonical.utf8))
    }

    static func makePlan(presets: [PackPreset], existingNames: [String],
                         policy: ConflictPolicy, contentHash: String) -> Result<Plan, Failure> {
        guard !presets.isEmpty else { return .failure(.noPresets) }
        guard presets.count <= maxPresets else { return .failure(.tooManyPresets) }
        var seen = Set<String>()
        for p in presets {
            guard validName(p.name), validExtension(p.imageAsset?.ext ?? "png") != nil else {
                return .failure(.invalidPreset)
            }
            guard seen.insert(p.name.lowercased()).inserted else { return .failure(.duplicateName) }
        }
        let existingLower = Set(existingNames.map { $0.lowercased() })
        var working = existingLower
        var items: [PlanItem] = []
        var counts: [String: Int] = ["add": 0, "rename": 0, "replace": 0, "skip": 0]
        var resulting = existingNames.count
        for (idx, p) in presets.enumerated() {
            let key = p.name.lowercased()
            let existingName = existingNames.first(where: { $0.lowercased() == key })
            let action: String
            let finalName: String
            if existingLower.contains(key) {
                switch policy {
                case .skip:
                    action = "skip"; finalName = p.name
                    counts["skip", default: 0] += 1
                case .replace:
                    action = "replace"; finalName = p.name
                    counts["replace", default: 0] += 1
                case .rename:
                    let unique = uniqueName(p.name, existing: working)
                    finalName = unique
                    action = "rename"; counts["rename", default: 0] += 1
                    working.insert(unique.lowercased()); resulting += 1
                }
            } else {
                action = "add"; finalName = p.name
                counts["add", default: 0] += 1
                working.insert(key); resulting += 1
            }
            items.append(PlanItem(index: idx, name: p.name, finalName: finalName,
                                  action: action, existingName: existingName,
                                  assetSHA: p.imageAsset?.sha256, assetExt: p.imageAsset?.ext))
        }
        guard resulting <= maxPresets else { return .failure(.presetLimit) }
        let fp = stableFingerprint(names: existingNames)
        let hash = planHash(policy: policy, contentHash: contentHash,
                            existingFingerprint: fp, items: items)
        return .success(Plan(planID: UUID(), planHash: hash, policy: policy,
                             contentHash: contentHash, items: items, counts: counts,
                             resultingCount: resulting,
                             requiresConfirmReplace: policy == .replace,
                             existingFingerprint: fp))
    }

    private static func validPackParams(_ params: ImageWatermarkParams) -> Bool {
        guard params.opacity.isFinite, params.scale.isFinite,
              params.rotation.isFinite, params.tileSpacing.isFinite else { return false }
        let p = ImageWatermarkParams.clamped(params)
        switch p.kind {
        case .text: return !p.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .image: return !p.imagePath.isEmpty
        }
    }

    static func applyPlan(_ plan: Plan, existing: [PresetValue],
                          incoming: [PackPreset], assets: [String: Data],
                          managedPath: (String, String) -> URL, now: Date = Date()) -> Result<[PresetValue], Failure> {
        var next = existing
        // 从后往前插入维持包内顺序（只对新项/改名项）
        var newFront: [PresetValue] = []
        for item in plan.items {
            guard let incomingPreset = incoming.indices.contains(item.index) ? incoming[item.index] : nil else {
                return .failure(.invalidPreset)
            }
            if item.action == "skip" { continue }
            guard let ref = incomingPreset.imageAsset else {
                if incomingPreset.kind == .image { return .failure(.invalidPreset) }
                let params = incomingPreset.params(imagePath: "")
                guard validPackParams(params) else { return .failure(.invalidPreset) }
                let preset = PresetValue(id: UUID(), name: item.finalName, params: params, updatedAt: now)
                if item.action == "replace", let idx = next.firstIndex(where: { $0.name.lowercased() == item.name.lowercased() }) {
                    next[idx].params = params
                    next[idx].updatedAt = now
                } else { newFront.append(preset) }
                continue
            }
            guard assets[ref.sha256] != nil else { return .failure(.imageAssetMissing) }
            let path = managedPath(ref.sha256, ref.ext).path
            let params = incomingPreset.params(imagePath: path)
            guard validPackParams(params) else { return .failure(.invalidPreset) }
            let preset = PresetValue(id: UUID(), name: item.finalName, params: params, updatedAt: now)
            if item.action == "replace", let idx = next.firstIndex(where: { $0.name.lowercased() == item.name.lowercased() }) {
                next[idx].params = params
                next[idx].updatedAt = now
            } else {
                newFront.append(preset)
            }
        }
        let combined = newFront + next
        guard combined.count <= maxPresets else { return .failure(.presetLimit) }
        var names = Set<String>()
        for p in combined {
            guard validName(p.name), names.insert(p.name.lowercased()).inserted else {
                return .failure(.invalidPreset)
            }
        }
        return .success(combined)
    }
}
