import CryptoKit
import Foundation

/// ImagePro 统一预设包 schema v2（v0.9.50 I-21）：五类预设 + 受管水印图片资产。
/// Foundation-only 进 harness；读取兼容 v1 通用 JSON 与 v1 水印目录包（归一化由服务层喂入）。
nonisolated enum ImagePresetPackV2Core {
    static let schema = "desire-image-presets/2"
    static let schemaV1 = "desire-image-presets/1"
    static let schemaWatermarkV1 = "desire-image-watermark-presets/1"

    static let maxAdjust = 100
    static let maxExport = 100
    static let maxText = 100
    static let maxBrush = 50
    static let maxWatermark = 30
    /// v0.9.53 I-24：新增 batch 段（批量修图预设）。
    static let maxBatch = 50
    static let maxTotal = 430

    static let maxManifestBytes = 65_536
    static let maxPresetsJSONBytes = 2_000_000
    static let maxPackBytes = 12_000_000
    static let maxAssets = 10
    static let maxAssetBytes = 2_000_000
    static let maxTotalAssetBytes = 8_000_000
    static let allowedExtensions: Set<String> = ["png", "jpg", "jpeg", "tiff", "tif", "heic", "webp"]

    enum ConflictPolicy: String, Codable, CaseIterable, Sendable {
        case rename, skip, replace
    }

    struct AssetRef: Codable, Equatable, Sendable {
        var sha256: String
        var bytes: Int
        var ext: String
    }

    struct Counts: Codable, Equatable, Sendable {
        var adjust: Int = 0
        var export: Int = 0
        var text: Int = 0
        var brush: Int = 0
        var watermark: Int = 0
        /// v0.9.53 I-24：旧 manifest 缺键 → 0。
        var batch: Int = 0
        var total: Int = 0

        private enum CodingKeys: String, CodingKey {
            case adjust, export, text, brush, watermark, batch, total
        }

        init() {}

        init(sections: Sections) {
            adjust = sections.adjust.count
            export = sections.export.count
            text = sections.text.count
            brush = sections.brush.count
            watermark = sections.watermark.count
            batch = sections.batch.count
            total = adjust + export + text + brush + watermark + batch
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            adjust = (try? c.decodeIfPresent(Int.self, forKey: .adjust)) ?? 0
            export = (try? c.decodeIfPresent(Int.self, forKey: .export)) ?? 0
            text = (try? c.decodeIfPresent(Int.self, forKey: .text)) ?? 0
            brush = (try? c.decodeIfPresent(Int.self, forKey: .brush)) ?? 0
            watermark = (try? c.decodeIfPresent(Int.self, forKey: .watermark)) ?? 0
            batch = (try? c.decodeIfPresent(Int.self, forKey: .batch)) ?? 0
            total = (try? c.decodeIfPresent(Int.self, forKey: .total))
                ?? (adjust + export + text + brush + watermark + batch)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(adjust, forKey: .adjust)
            try c.encode(export, forKey: .export)
            try c.encode(text, forKey: .text)
            try c.encode(brush, forKey: .brush)
            try c.encode(watermark, forKey: .watermark)
            try c.encode(batch, forKey: .batch)
            try c.encode(total, forKey: .total)
        }
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: String
        var appVersion: String
        var counts: Counts
        var presetsSHA256: String
        var packHash: String
        var assets: [AssetRef]

        private enum CodingKeys: String, CodingKey {
            case schema, exportedAt, appVersion, counts, presetsSHA256, packHash, assets
        }

        init(schema: String = ImagePresetPackV2Core.schema,
             exportedAt: String, appVersion: String, counts: Counts,
             presetsSHA256: String, packHash: String, assets: [AssetRef]) {
            self.schema = schema
            self.exportedAt = exportedAt
            self.appVersion = appVersion
            self.counts = counts
            self.presetsSHA256 = presetsSHA256
            self.packHash = packHash
            self.assets = assets
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schema = (try? c.decodeIfPresent(String.self, forKey: .schema)) ?? ""
            exportedAt = (try? c.decodeIfPresent(String.self, forKey: .exportedAt)) ?? ""
            appVersion = (try? c.decodeIfPresent(String.self, forKey: .appVersion)) ?? ""
            counts = (try? c.decodeIfPresent(Counts.self, forKey: .counts)) ?? Counts()
            presetsSHA256 = (try? c.decodeIfPresent(String.self, forKey: .presetsSHA256)) ?? ""
            packHash = (try? c.decodeIfPresent(String.self, forKey: .packHash)) ?? ""
            assets = (try? c.decodeIfPresent([AssetRef].self, forKey: .assets)) ?? []
        }
    }

    struct Sections: Codable, Equatable, Sendable {
        var adjust: [ImagePresetPackCore.AdjustEntry]
        var export: [ImagePresetPackCore.ExportEntry]
        var text: [ImagePresetPackCore.TextEntry]
        var brush: [ImagePresetPackCore.BrushEntry]
        var watermark: [ImageWatermarkPresetPackCore.PackPreset]
        /// v0.9.53 I-24：批量修图预设段（旧包缺键 → []）。
        var batch: [ImageBatchEditPresetCore.BatchEntry]

        init(adjust: [ImagePresetPackCore.AdjustEntry] = [],
             export: [ImagePresetPackCore.ExportEntry] = [],
             text: [ImagePresetPackCore.TextEntry] = [],
             brush: [ImagePresetPackCore.BrushEntry] = [],
             watermark: [ImageWatermarkPresetPackCore.PackPreset] = [],
             batch: [ImageBatchEditPresetCore.BatchEntry] = []) {
            self.adjust = adjust
            self.export = export
            self.text = text
            self.brush = brush
            self.watermark = watermark
            self.batch = batch
        }

        private enum CodingKeys: String, CodingKey {
            case adjust, export, text, brush, watermark, batch
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            adjust = (try? c.decodeIfPresent([ImagePresetPackCore.AdjustEntry].self, forKey: .adjust)) ?? []
            export = (try? c.decodeIfPresent([ImagePresetPackCore.ExportEntry].self, forKey: .export)) ?? []
            text = (try? c.decodeIfPresent([ImagePresetPackCore.TextEntry].self, forKey: .text)) ?? []
            brush = (try? c.decodeIfPresent([ImagePresetPackCore.BrushEntry].self, forKey: .brush)) ?? []
            watermark = (try? c.decodeIfPresent([ImageWatermarkPresetPackCore.PackPreset].self, forKey: .watermark)) ?? []
            batch = (try? c.decodeIfPresent([ImageBatchEditPresetCore.BatchEntry].self, forKey: .batch)) ?? []
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(adjust, forKey: .adjust)
            try c.encode(export, forKey: .export)
            try c.encode(text, forKey: .text)
            try c.encode(brush, forKey: .brush)
            try c.encode(watermark, forKey: .watermark)
            try c.encode(batch, forKey: .batch)
        }

        var total: Int { adjust.count + export.count + text.count + brush.count + watermark.count + batch.count }
        var generic: ImagePresetPackCore.Sections {
            ImagePresetPackCore.Sections(adjust: adjust, export: export, text: text, brush: brush)
        }
    }

    enum Failure: Error, Equatable, Sendable {
        case invalidPack
        case unsupportedSchema
        case fileTooLarge
        case tooManyItems
        case tooManyPresets
        case tooManyAssets
        case invalidPreset
        case duplicateName
        case imageAssetMissing
        case imageAssetMismatch
        case invalidAsset
        case assetsTooLarge
        case imageAssetTooLarge
        case presetLimit
        case noPresets
        case invalidName

        var code: String {
            switch self {
            case .invalidPack: return "invalid-pack"
            case .unsupportedSchema: return "unsupported-schema"
            case .fileTooLarge: return "file-too-large"
            case .tooManyItems: return "too-many-items"
            case .tooManyPresets: return "too-many-presets"
            case .tooManyAssets: return "too-many-assets"
            case .invalidPreset: return "invalid-preset"
            case .duplicateName: return "duplicate-name"
            case .imageAssetMissing: return "image-asset-missing"
            case .imageAssetMismatch: return "image-asset-mismatch"
            case .invalidAsset: return "invalid-asset"
            case .assetsTooLarge: return "assets-too-large"
            case .imageAssetTooLarge: return "image-asset-too-large"
            case .presetLimit: return "preset-limit"
            case .noPresets: return "no-presets"
            case .invalidName: return "invalid-name"
            }
        }
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func validExtension(_ raw: String) -> String? {
        let ext = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allowedExtensions.contains(ext) ? ext : nil
    }

    static func counts(_ sections: Sections) -> Counts {
        Counts(sections: sections)
    }

    static func encodePresets(_ sections: Sections) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(sections)
    }

    static func decodePresets(_ data: Data) -> Result<Sections, Failure> {
        guard data.count <= maxPresetsJSONBytes else { return .failure(.fileTooLarge) }
        guard let sections = try? JSONDecoder().decode(Sections.self, from: data) else {
            return .failure(.invalidPack)
        }
        return .success(sections)
    }

    static func encodeManifest(_ manifest: Manifest) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(manifest)
    }

    static func decodeManifest(_ data: Data) -> Result<Manifest, Failure> {
        guard data.count <= maxManifestBytes else { return .failure(.fileTooLarge) }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
            return .failure(.invalidPack)
        }
        guard manifest.schema == schema else { return .failure(.unsupportedSchema) }
        return .success(manifest)
    }

    static func contentHash(presetsData: Data, assets: [AssetRef]) -> String {
        var hasher = SHA256()
        hasher.update(data: presetsData)
        for asset in assets.sorted(by: { $0.sha256 < $1.sha256 }) {
            hasher.update(data: Data("\n\(asset.sha256)|\(asset.bytes)|\(asset.ext)".utf8))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func packHash(presetsSHA256: String, assets: [AssetRef], counts: Counts) -> String {
        let assetLine = assets.sorted { $0.sha256 < $1.sha256 }
            .map { "\($0.sha256)|\($0.bytes)|\($0.ext)" }.joined(separator: "\n")
        let countLine = "\(counts.adjust)|\(counts.export)|\(counts.text)|\(counts.brush)|\(counts.watermark)|\(counts.total)"
        return sha256Hex(Data("\(schema)\n\(presetsSHA256)\n\(countLine)\n\(assetLine)".utf8))
    }

    static func existingFingerprint(generic: ImagePresetPackCore.Existing,
                                    watermarkNames: [String],
                                    batchNames: [String] = []) -> String {
        var parts: [String] = []
        func add(_ tag: String, _ values: [ImagePresetPackCore.ExistingName]) {
            for item in values.sorted(by: { $0.name.lowercased() < $1.name.lowercased() }) {
                parts.append("\(tag)|\(item.id.uuidString)|\(item.name.lowercased())")
            }
        }
        add("adjust", generic.adjust)
        add("export", generic.export)
        add("text", generic.text)
        add("brush", generic.brush)
        for name in watermarkNames.map({ $0.lowercased() }).sorted() {
            parts.append("watermark|\(name)")
        }
        // v0.9.53 I-24：batch 预设名纳入指纹（旧调用默认空 → 相同旧值）。
        for name in batchNames.map({ $0.lowercased() }).sorted() {
            parts.append("batch|\(name)")
        }
        return sha256Hex(Data(parts.joined(separator: "\n").utf8))
    }

    static func planHash(policy: String, contentHash: String,
                         existingFingerprint: String, items: [String]) -> String {
        let canonical = ([policy, contentHash, existingFingerprint] + items).joined(separator: "\n")
        return sha256Hex(Data(canonical.utf8))
    }

    static func legacySections(_ pack: ImagePresetPackCore.Pack) -> Sections {
        Sections(adjust: pack.presets.adjust, export: pack.presets.export,
                 text: pack.presets.text, brush: pack.presets.brush)
    }

    static func legacyWatermarkSections(_ presets: [ImageWatermarkPresetPackCore.PackPreset]) -> Sections {
        Sections(watermark: presets)
    }

    static func legacyAssetRefs(_ infos: [ImageWatermarkPresetPackCore.AssetInfo]) -> [AssetRef] {
        infos.map { AssetRef(sha256: $0.sha256, bytes: $0.bytes, ext: $0.ext) }
    }

    /// v0.9.53 I-24：batch 条目校验失败 → v2 Failure 映射。
    static func mapBatchFailure(_ failure: ImageBatchEditPresetCore.Failure) -> Failure {
        switch failure {
        case .presetLimit: return .presetLimit
        case .duplicateName: return .duplicateName
        case .invalidName: return .invalidName
        default: return .invalidPreset
        }
    }

    static func mapWatermarkFailure(_ failure: ImageWatermarkPresetPackCore.Failure) -> Failure {
        switch failure {
        case .invalidPack: return .invalidPack
        case .unsupportedSchema: return .unsupportedSchema
        case .fileTooLarge: return .fileTooLarge
        case .tooManyPresets: return .tooManyPresets
        case .tooManyAssets: return .tooManyAssets
        case .invalidPreset: return .invalidPreset
        case .duplicateName: return .duplicateName
        case .imageAssetMissing: return .imageAssetMissing
        case .imageAssetMismatch: return .imageAssetMismatch
        case .imageAssetTooLarge: return .imageAssetTooLarge
        case .assetsTooLarge: return .assetsTooLarge
        case .presetLimit: return .presetLimit
        case .noPresets: return .noPresets
        }
    }

    /// 校验 manifest/counts/资产/水印段与请求的 presetsData 一致性。
    static func validate(manifest: Manifest, sections: Sections,
                         assets: [String: Data], presetsData: Data) -> Failure? {
        guard manifest.schema == schema else { return .unsupportedSchema }
        let c = counts(sections)
        guard manifest.counts == c else { return .invalidPack }
        guard c.adjust <= maxAdjust, c.export <= maxExport, c.text <= maxText,
              c.brush <= maxBrush, c.watermark <= maxWatermark,
              c.batch <= maxBatch,
              c.total <= maxTotal else { return .tooManyItems }
        if !sections.batch.isEmpty,
           let failure = ImageBatchEditPresetCore.validateEntryList(sections.batch) {
            switch failure {
            case .duplicateName: return .duplicateName
            default: return .invalidPreset
            }
        }
        guard presetsData.count <= maxPresetsJSONBytes else { return .fileTooLarge }
        guard manifest.presetsSHA256 == sha256Hex(presetsData) else { return .invalidPack }
        guard manifest.assets.count <= maxAssets else { return .tooManyAssets }
        guard assets.count <= maxAssets else { return .tooManyAssets }
        let total = manifest.assets.reduce(0) { $0 + $1.bytes }
        guard total <= maxTotalAssetBytes else { return .assetsTooLarge }
        var assetRefs = Set<String>()
        for asset in manifest.assets {
            guard asset.bytes > 0, asset.bytes <= maxAssetBytes else { return .imageAssetTooLarge }
            guard let ext = validExtension(asset.ext), ext == asset.ext else { return .invalidAsset }
            guard assetRefs.insert(asset.sha256).inserted else { return .invalidAsset }
            guard let data = assets[asset.sha256], data.count == asset.bytes,
                  sha256Hex(data) == asset.sha256 else { return .imageAssetMismatch }
        }
        guard assetRefs == Set(assets.keys) else { return .imageAssetMissing }
        if !sections.watermark.isEmpty {
            guard sections.watermark.count <= maxWatermark else { return .tooManyPresets }
            let assetInfos = manifest.assets.map {
                ImageWatermarkPresetPackCore.AssetInfo(sha256: $0.sha256, ext: $0.ext, bytes: $0.bytes)
            }
            guard let waterData = ImageWatermarkPresetPackCore.encodePresets(sections.watermark) else {
                return .invalidPack
            }
            let waterHash = ImageWatermarkPresetPackCore.contentHash(presetsData: waterData, assets: assetInfos)
            let waterManifest = ImageWatermarkPresetPackCore.Manifest(
                exportedAt: manifest.exportedAt, appVersion: manifest.appVersion,
                presetCount: sections.watermark.count,
                imageAssets: assetInfos, contentHash: waterHash)
            if let failure = ImageWatermarkPresetPackCore.validate(
                presets: sections.watermark, manifest: waterManifest, assets: assets) {
                return mapWatermarkFailure(failure)
            }
            var referenced = Set<String>()
            for preset in sections.watermark {
                if let ref = preset.imageAsset { referenced.insert(ref.sha256) }
            }
            guard referenced == assetRefs else { return .invalidAsset }
        } else {
            guard assetRefs.isEmpty else { return .invalidAsset }
        }
        let expectedHash = packHash(presetsSHA256: manifest.presetsSHA256,
                                    assets: manifest.assets, counts: c)
        guard manifest.packHash == expectedHash else { return .invalidPack }
        return nil
    }
}
