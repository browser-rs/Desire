import Foundation
import ImageIO

/// ImagePro 统一预设包 v2 IO 服务（v0.9.50 I-21）：导出/预览/应用/撤销/校验。
/// 兼容 v1 通用 JSON 与 v1 水印目录包；五类 Store 应用失败全量回滚。
@MainActor
enum ImagePresetPackV2Service {
    private static let fm = FileManager.default
    private static let planTTL: TimeInterval = 600

    struct Failure: Error, Equatable, LocalizedError {
        var code: String
        var message: String
        var errorDescription: String? { message }

        init(_ code: String, _ message: String) {
            self.code = code
            self.message = message
        }

        init(_ failure: ImagePresetPackV2Core.Failure, code override: String? = nil) {
            let text: String
            switch failure {
            case .invalidPack: text = String(localized: "The preset pack is invalid or changed.")
            case .unsupportedSchema: text = String(localized: "The preset pack schema is not supported.")
            case .fileTooLarge: text = String(localized: "A file in the preset pack is too large.")
            case .tooManyItems: text = String(localized: "The preset count exceeds the pack limit.")
            case .tooManyPresets: text = String(localized: "The pack contains too many watermark presets.")
            case .tooManyAssets: text = String(localized: "The pack contains too many image assets.")
            case .invalidPreset: text = String(localized: "The pack contains an invalid preset.")
            case .duplicateName: text = String(localized: "The pack contains duplicate preset names.")
            case .imageAssetMissing: text = String(localized: "A watermark image asset is missing from the pack.")
            case .imageAssetMismatch: text = String(localized: "A watermark image asset failed its integrity check.")
            case .invalidAsset: text = String(localized: "The pack contains an invalid image asset.")
            case .assetsTooLarge: text = String(localized: "The pack's image assets exceed the total size limit.")
            case .imageAssetTooLarge: text = String(localized: "A watermark image asset exceeds the 2 MB limit.")
            case .presetLimit: text = String(localized: "Importing these presets would exceed a preset limit.")
            case .noPresets: text = String(localized: "No presets selected for export.")
            case .invalidName: text = String(localized: "A preset name is invalid.")
            }
            self.code = override ?? failure.code
            self.message = text
        }
    }

    struct PreviewItem: Equatable {
        var section: String
        var index: Int
        var name: String
        var finalName: String
        var action: String
        var reason: String?
    }

    struct PreviewIssue: Equatable {
        var section: String
        var index: Int
        var name: String
        var reason: String
    }

    struct Preview: Equatable {
        var planID: UUID
        var planHash: String
        var policy: ImagePresetPackV2Core.ConflictPolicy
        var sourceSchema: String
        var contentHash: String
        var counts: ImagePresetPackV2Core.Counts
        var resultingCounts: ImagePresetPackV2Core.Counts
        var items: [PreviewItem]
        var issues: [PreviewIssue]
        var requiresConfirmReplace: Bool
        var assetCount: Int
        var sourcePath: String
    }

    struct ApplyResult: Equatable {
        var preview: Preview
        var appliedCount: Int
        var skippedCount: Int
        var undoAvailable: Bool
    }

    private enum SourceKind: Equatable {
        case v1JSON
        case v2Directory
        case watermarkV1Directory
    }

    private struct LoadedSource {
        var kind: SourceKind
        var sourceSchema: String
        var sections: ImagePresetPackV2Core.Sections
        var assets: [String: Data]
        var assetRefs: [ImagePresetPackV2Core.AssetRef]
        var contentHash: String
        var url: URL
    }

    private struct StoredPlan {
        var preview: Preview
        var sourceURL: URL
        var sourceKind: SourceKind
        var contentHash: String
        var existingFingerprint: String
        var sections: ImagePresetPackV2Core.Sections
        var assets: [String: Data]
        var genericPlan: ImagePresetPackCore.Plan
        var watermarkPlan: ImageWatermarkPresetPackCore.Plan?
        /// v0.9.53 I-24：batch 段冲突计划。
        var batchPlan: [ImageBatchEditPresetCore.PlanItem]
        var createdAt: Date
    }

    private struct UndoSnapshot {
        var adjust: [ImageAdjustPreset]
        var export: [ImageExportPreset]
        var text: [ImageTextPreset]
        var brush: [ImageBrushPreset]
        var watermark: [ImageBatchWatermarkStore.Preset]
        var batch: [ImageBatchEditPresetCore.BatchPreset]
        var newAssetURLs: [URL]
    }

    private static var plans: [UUID: StoredPlan] = [:]
    private static var undoSnapshot: UndoSnapshot?

    // MARK: - Helpers

    private static func failure(_ code: String, _ message: String) -> Failure { Failure(code, message) }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }

    private static func normalizedPath(_ raw: String) -> URL? {
        let expanded = (raw as NSString).expandingTildeInPath
        guard !expanded.isEmpty, expanded.hasPrefix("/"), !expanded.contains("\0") else { return nil }
        return URL(fileURLWithPath: expanded).standardizedFileURL
    }

    private static func readLimited(_ url: URL, maxBytes: Int) -> Data? {
        guard !isSymlink(url),
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true,
              let size = values.fileSize, size > 0, size <= maxBytes,
              let data = try? Data(contentsOf: url), data.count <= maxBytes else { return nil }
        return data
    }

    private static func decodeImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 0 && CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
    }

    private static func existingGeneric() -> ImagePresetPackCore.Existing {
        ImagePresetPackCore.Existing(
            adjust: ImageAdjustPresetStore.shared.presets.map { .init(id: $0.id, name: $0.name) },
            export: ImageExportPresetStore.shared.presets.map { .init(id: $0.id, name: $0.name) },
            text: ImageTextPresetStore.shared.presets.map { .init(id: $0.id, name: $0.name) },
            brush: ImageBrushPresetStore.shared.presets.map { .init(id: $0.id, name: $0.name) })
    }

    private static func storeSections() -> ImagePresetPackV2Core.Sections {
        let adjust = ImageAdjustPresetStore.shared.presets.map {
            ImagePresetPackCore.AdjustEntry(name: $0.name, params: $0.params, filterRaw: $0.filterRaw)
        }
        let export = ImageExportPresetStore.shared.presets.map {
            ImagePresetPackCore.ExportEntry(name: $0.name, format: $0.format, quality: $0.quality,
                                            scale: $0.scale, profile: $0.profile, bitDepth: $0.bitDepth,
                                            dpi: $0.dpi, outputSharpen: $0.outputSharpen)
        }
        let text: [ImagePresetPackCore.TextEntry] = ImageTextPresetStore.shared.presets.map {
            var entry = ImagePresetPackCore.TextEntry(name: $0.name)
            entry.fontName = $0.fontName
            entry.weight = $0.weight
            entry.fontSize = $0.fontSize
            entry.colorHex = $0.colorHex
            entry.alignment = $0.alignment
            entry.lineSpacing = $0.lineSpacing
            entry.strokeWidth = $0.strokeWidth
            entry.strokeColorHex = $0.strokeColorHex
            entry.shadow = $0.shadow
            entry.backgroundHex = $0.backgroundHex
            entry.maxWidth = $0.maxWidth
            entry.tracking = $0.tracking
            entry.vertical = $0.vertical
            return entry
        }
        let brush = ImageBrushPresetStore.shared.presets.map {
            ImagePresetPackCore.BrushEntry(name: $0.name, settings: $0.settings)
        }
        let batch = ImageBatchEditPresetStore.shared.presets.map {
            ImageBatchEditPresetCore.entry(from: $0)
        }
        return ImagePresetPackV2Core.Sections(adjust: adjust, export: export, text: text, brush: brush,
                                              watermark: [], batch: batch)
    }

    private static func currentFingerprint() -> String {
        ImagePresetPackV2Core.existingFingerprint(
            generic: existingGeneric(),
            watermarkNames: ImageBatchWatermarkStore.shared.presets.map(\.name),
            batchNames: ImageBatchEditPresetStore.shared.presets.map(\.name))
    }

    private static func managedAssetsDirectory() -> URL {
        ImageWatermarkPresetPackService.assetsDirectory
    }

    // MARK: - Export

    static func export(parent rawParent: String) -> Result<[String: Any], Failure> {
        guard let parent = normalizedPath(rawParent) else {
            return .failure(failure("invalid-input", String(localized: "Choose an existing parent folder.")))
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue,
              !isSymlink(parent) else {
            return .failure(failure("invalid-input", String(localized: "Choose an existing parent folder.")))
        }
        var sections = storeSections()
        // Watermark presets + content-addressed assets
        var assetData: [String: Data] = [:]
        var assetExt: [String: String] = [:]
        var assetRefs: [String: ImagePresetPackV2Core.AssetRef] = [:]
        var waterPresets: [ImageWatermarkPresetPackCore.PackPreset] = []
        for preset in ImageBatchWatermarkStore.shared.presets {
            var ref: ImageWatermarkPresetPackCore.AssetRef? = nil
            if preset.params.kind == .image {
                let raw = preset.params.imagePath.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else {
                    return .failure(failure("invalid-preset", String(localized: "A watermark image preset has no image file.")))
                }
                let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardizedFileURL
                guard !isSymlink(url),
                      let values = try? url.resourceValues(forKeys: [.isRegularFileKey]),
                      values.isRegularFile == true else {
                    return .failure(failure("image-asset-missing", String(localized: "A watermark image asset is missing.")))
                }
                guard let data = try? Data(contentsOf: url), !data.isEmpty else {
                    return .failure(failure("image-asset-missing", String(localized: "A watermark image asset is missing.")))
                }
                guard data.count <= ImagePresetPackV2Core.maxAssetBytes else {
                    return .failure(failure("image-asset-too-large", String(localized: "A watermark image asset exceeds the 2 MB limit.")))
                }
                guard decodeImage(data) else {
                    return .failure(failure("invalid-asset", String(localized: "A watermark image asset cannot be decoded.")))
                }
                let ext = url.pathExtension.lowercased()
                guard let validExt = ImagePresetPackV2Core.validExtension(ext) else {
                    return .failure(failure("invalid-asset", String(localized: "A watermark image asset format is not supported.")))
                }
                let sha = ImagePresetPackV2Core.sha256Hex(data)
                if let oldExt = assetExt[sha], oldExt != validExt {
                    return .failure(failure("invalid-asset", String(localized: "Duplicate image content has conflicting extensions.")))
                }
                assetData[sha] = data
                assetExt[sha] = validExt
                assetRefs[sha] = ImagePresetPackV2Core.AssetRef(sha256: sha, bytes: data.count, ext: validExt)
                ref = ImageWatermarkPresetPackCore.AssetRef(sha256: sha, ext: validExt)
            }
            waterPresets.append(ImageWatermarkPresetPackCore.PackPreset(
                name: preset.name, params: preset.params, imageAsset: ref))
        }
        sections.watermark = waterPresets
        let c = ImagePresetPackV2Core.counts(sections)
        guard c.total > 0 else {
            return .failure(ImagePresetPackV2Service.Failure(ImagePresetPackV2Core.Failure.noPresets))
        }
        guard c.adjust <= ImagePresetPackV2Core.maxAdjust, c.export <= ImagePresetPackV2Core.maxExport,
              c.text <= ImagePresetPackV2Core.maxText, c.brush <= ImagePresetPackV2Core.maxBrush,
              c.watermark <= ImagePresetPackV2Core.maxWatermark, c.batch <= ImagePresetPackV2Core.maxBatch,
              c.total <= ImagePresetPackV2Core.maxTotal else {
            return .failure(ImagePresetPackV2Service.Failure(.tooManyItems))
        }
        guard let presetsData = ImagePresetPackV2Core.encodePresets(sections) else {
            return .failure(failure("write-failed", String(localized: "Could not encode the preset pack.")))
        }
        let refs = assetRefs.values.sorted { $0.sha256 < $1.sha256 }
        let totalAssets = refs.reduce(0) { $0 + $1.bytes }
        guard refs.count <= ImagePresetPackV2Core.maxAssets else {
            return .failure(failure("too-many-assets", String(localized: "The pack contains too many image assets.")))
        }
        guard totalAssets <= ImagePresetPackV2Core.maxTotalAssetBytes else {
            return .failure(failure("assets-too-large", String(localized: "The pack's image assets exceed the total size limit.")))
        }
        let presetsSHA = ImagePresetPackV2Core.sha256Hex(presetsData)
        let manifest = ImagePresetPackV2Core.Manifest(
            exportedAt: ISO8601DateFormatter().string(from: Date()),
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
            counts: c, presetsSHA256: presetsSHA,
            packHash: ImagePresetPackV2Core.packHash(presetsSHA256: presetsSHA, assets: refs, counts: c),
            assets: refs)
        guard let manifestData = ImagePresetPackV2Core.encodeManifest(manifest),
              manifestData.count <= ImagePresetPackV2Core.maxManifestBytes,
              presetsData.count <= ImagePresetPackV2Core.maxPresetsJSONBytes else {
            return .failure(failure("file-too-large", String(localized: "A file in the preset pack is too large.")))
        }
        let totalPackBytes = presetsData.count + manifestData.count + totalAssets
        guard totalPackBytes <= ImagePresetPackV2Core.maxPackBytes else {
            return .failure(failure("file-too-large", String(localized: "The preset pack exceeds the size limit.")))
        }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        let base = "DesireImagePresetPack-\(fmt.string(from: Date()))"
        var dir = parent.appendingPathComponent(base, isDirectory: true)
        if fm.fileExists(atPath: dir.path) {
            dir = parent.appendingPathComponent("\(base)-\(UUID().uuidString.prefix(4))", isDirectory: true)
        }
        do {
            try fm.createDirectory(at: dir.appendingPathComponent("images", isDirectory: true),
                                   withIntermediateDirectories: true)
            try presetsData.write(to: dir.appendingPathComponent("presets.json"), options: .atomic)
            try manifestData.write(to: dir.appendingPathComponent("manifest.json"), options: .atomic)
            for ref in refs {
                guard let data = assetData[ref.sha256] else { continue }
                try data.write(to: dir.appendingPathComponent("images/\(ref.sha256).\(ref.ext)"),
                               options: .atomic)
            }
        } catch {
            try? fm.removeItem(at: dir)
            return .failure(failure("write-failed", String(localized: "Could not write the preset pack.")))
        }
        return .success([
            "ok": true,
            "path": dir.path,
            "schema": ImagePresetPackV2Core.schema,
            "counts": countsJSON(c),
            "assetCount": refs.count,
            "packHash": manifest.packHash,
            "presetsSHA256": presetsSHA,
            "bytes": totalPackBytes,
        ])
    }

    // MARK: - Loading sources

    private static func loadSource(at url: URL) -> Result<LoadedSource, Failure> {
        guard fm.fileExists(atPath: url.path), !isSymlink(url) else {
            return .failure(failure("invalid-input", String(localized: "The preset pack path is invalid.")))
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return .failure(failure("invalid-input", String(localized: "The preset pack path is invalid.")))
        }
        if !isDir.boolValue {
            guard let data = try? Data(contentsOf: url),
                  data.count <= ImagePresetPackCore.maxFileBytes else {
                return .failure(failure("file-too-large", String(localized: "A file in the preset pack is too large.")))
            }
            switch ImagePresetPackCore.decodePack(data) {
            case .failure(let failure):
                let code: String = {
                    switch failure {
                    case .invalidPack: return "invalid-pack"
                    case .unsupportedSchema: return "unsupported-schema"
                    case .fileTooLarge: return "file-too-large"
                    case .tooManyItems: return "too-many-items"
                    }
                }()
                return .failure(ImagePresetPackV2Service.failure(code, String(localized: "The preset pack is invalid or changed.")))
            case .success(let pack):
                let sections = ImagePresetPackV2Core.legacySections(pack)
                return .success(LoadedSource(kind: .v1JSON, sourceSchema: ImagePresetPackCore.schemaName,
                                             sections: sections, assets: [:], assetRefs: [],
                                             contentHash: ImagePresetPackV2Core.sha256Hex(data), url: url))
            }
        }
        // Directory: inspect manifest schema
        let manifestURL = url.appendingPathComponent("manifest.json")
        guard !isSymlink(manifestURL),
              let manifestData = readLimited(manifestURL, maxBytes: ImagePresetPackV2Core.maxManifestBytes),
              let rawObj = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
              let schema = rawObj["schema"] as? String else {
            return .failure(failure("invalid-pack", String(localized: "The preset pack is invalid or changed.")))
        }
        if schema == ImagePresetPackV2Core.schema {
            return loadV2Directory(url: url, manifestData: manifestData)
        }
        if schema == ImageWatermarkPresetPackCore.schema {
            return loadWatermarkV1Directory(url: url, manifestData: manifestData)
        }
        return .failure(failure("unsupported-schema", String(localized: "The preset pack schema is not supported.")))
    }

    private static func listImageFiles(in imagesDir: URL) -> Result<[(name: String, data: Data)], Failure> {
        guard !isSymlink(imagesDir) else {
            return .failure(failure("invalid-pack", String(localized: "The preset pack is invalid or changed.")))
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: imagesDir.path, isDirectory: &isDir), isDir.boolValue,
              let names = try? fm.contentsOfDirectory(atPath: imagesDir.path) else {
            return .failure(failure("invalid-pack", String(localized: "The preset pack is invalid or changed.")))
        }
        var total = 0
        var out: [(String, Data)] = []
        for name in names.sorted() where name != ".DS_Store" {
            let file = imagesDir.appendingPathComponent(name)
            guard !isSymlink(file), let data = readLimited(file, maxBytes: ImagePresetPackV2Core.maxAssetBytes) else {
                return .failure(failure("invalid-asset", String(localized: "The pack contains an invalid image asset.")))
            }
            total += data.count
            guard total <= ImagePresetPackV2Core.maxTotalAssetBytes else {
                return .failure(failure("assets-too-large", String(localized: "The pack's image assets exceed the total size limit.")))
            }
            out.append((name, data))
        }
        return .success(out)
    }

    private static func loadV2Directory(url: URL, manifestData: Data) -> Result<LoadedSource, Failure> {
        let manifest: ImagePresetPackV2Core.Manifest
        switch ImagePresetPackV2Core.decodeManifest(manifestData) {
        case .failure(let failure): return .failure(Failure(failure))
        case .success(let value): manifest = value
        }
        // Extra top-level files are rejected (strict pack container)
        if let names = try? fm.contentsOfDirectory(atPath: url.path) {
            for name in names where name != ".DS_Store" {
                guard ["manifest.json", "presets.json", "images"].contains(name) else {
                    return .failure(failure("invalid-pack", String(localized: "The preset pack contains unexpected files.")))
                }
            }
        }
        let presetsURL = url.appendingPathComponent("presets.json")
        guard !isSymlink(presetsURL),
              let presetsData = readLimited(presetsURL, maxBytes: ImagePresetPackV2Core.maxPresetsJSONBytes) else {
            return .failure(failure("invalid-pack", String(localized: "The preset pack is invalid or changed.")))
        }
        let sections: ImagePresetPackV2Core.Sections
        switch ImagePresetPackV2Core.decodePresets(presetsData) {
        case .failure(let failure): return .failure(Failure(failure))
        case .success(let value): sections = value
        }
        var assets: [String: Data] = [:]
        let imageFiles: [(name: String, data: Data)]
        switch listImageFiles(in: url.appendingPathComponent("images")) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): imageFiles = value
        }
        var expectedByName: [String: ImagePresetPackV2Core.AssetRef] = [:]
        for ref in manifest.assets {
            expectedByName["\(ref.sha256).\(ref.ext)"] = ref
        }
        for file in imageFiles {
            guard let ref = expectedByName[file.name] else {
                return .failure(failure("invalid-pack", String(localized: "The preset pack contains unexpected image assets.")))
            }
            assets[ref.sha256] = file.data
        }
        guard assets.count == manifest.assets.count else {
            return .failure(failure("image-asset-missing", String(localized: "A watermark image asset is missing from the pack.")))
        }
        for ref in manifest.assets {
            guard let data = assets[ref.sha256], decodeImage(data) else {
                return .failure(failure("invalid-asset", String(localized: "A watermark image asset cannot be decoded.")))
            }
        }
        if let failure = ImagePresetPackV2Core.validate(manifest: manifest, sections: sections,
                                                         assets: assets, presetsData: presetsData) {
            return .failure(Failure(failure))
        }
        return .success(LoadedSource(kind: .v2Directory, sourceSchema: ImagePresetPackV2Core.schema,
                                     sections: sections, assets: assets, assetRefs: manifest.assets,
                                     contentHash: manifest.packHash, url: url))
    }

    private static func loadWatermarkV1Directory(url: URL, manifestData: Data) -> Result<LoadedSource, Failure> {
        let manifest: ImageWatermarkPresetPackCore.Manifest
        switch ImageWatermarkPresetPackCore.decodeManifest(manifestData) {
        case .failure(let failure):
            return .failure(Failure(ImagePresetPackV2Core.mapWatermarkFailure(failure)))
        case .success(let value): manifest = value
        }
        let presetsURL = url.appendingPathComponent("presets.json")
        guard !isSymlink(presetsURL),
              let presetsData = readLimited(presetsURL, maxBytes: ImagePresetPackV2Core.maxPresetsJSONBytes) else {
            return .failure(failure("invalid-pack", String(localized: "The preset pack is invalid or changed.")))
        }
        let presets: [ImageWatermarkPresetPackCore.PackPreset]
        switch ImageWatermarkPresetPackCore.decodePresets(presetsData) {
        case .failure(let failure):
            return .failure(Failure(ImagePresetPackV2Core.mapWatermarkFailure(failure)))
        case .success(let value): presets = value
        }
        var assets: [String: Data] = [:]
        switch listImageFiles(in: url.appendingPathComponent("images")) {
        case .failure(let failure): return .failure(failure)
        case .success(let files):
            for file in files {
                let sha = (file.name as NSString).deletingPathExtension
                assets[sha] = file.data
            }
        }
        if let failure = ImageWatermarkPresetPackCore.validate(presets: presets, manifest: manifest, assets: assets) {
            return .failure(Failure(ImagePresetPackV2Core.mapWatermarkFailure(failure)))
        }
        let refs = ImagePresetPackV2Core.legacyAssetRefs(manifest.imageAssets)
        return .success(LoadedSource(kind: .watermarkV1Directory,
                                     sourceSchema: ImageWatermarkPresetPackCore.schema,
                                     sections: ImagePresetPackV2Core.legacyWatermarkSections(presets),
                                     assets: assets, assetRefs: refs,
                                     contentHash: manifest.contentHash, url: url))
    }

    // MARK: - Preview

    static func preview(path rawPath: String, policyRaw: String? = nil) -> Result<Preview, Failure> {
        guard let url = normalizedPath(rawPath) else {
            return .failure(failure("invalid-input", String(localized: "The preset pack path is invalid.")))
        }
        let policy: ImagePresetPackV2Core.ConflictPolicy
        if let policyRaw {
            guard let parsed = ImagePresetPackV2Core.ConflictPolicy(
                rawValue: policyRaw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else {
                return .failure(failure("invalid-input", String(localized: "Unknown conflict policy.")))
            }
            policy = parsed
        } else {
            policy = .rename
        }
        let source: LoadedSource
        switch loadSource(at: url) {
        case .failure(let failure): return .failure(failure)
        case .success(let value): source = value
        }
        let legacyPolicy: ImagePresetPackCore.ConflictPolicy = policy == .skip ? .skip
            : (policy == .replace ? .replace : .rename)
        let waterPolicy: ImageWatermarkPresetPackCore.ConflictPolicy = policy == .skip ? .skip
            : (policy == .replace ? .replace : .rename)
        let genericPlan = ImagePresetPackCore.plan(
            imported: source.sections.generic, existing: existingGeneric(), policy: legacyPolicy)
        var watermarkPlan: ImageWatermarkPresetPackCore.Plan? = nil
        if !source.sections.watermark.isEmpty {
            let assetInfos = source.assetRefs.map {
                ImageWatermarkPresetPackCore.AssetInfo(sha256: $0.sha256, ext: $0.ext, bytes: $0.bytes)
            }
            guard let waterData = ImageWatermarkPresetPackCore.encodePresets(source.sections.watermark) else {
                return .failure(failure("invalid-pack", String(localized: "The preset pack is invalid or changed.")))
            }
            let waterHash = ImageWatermarkPresetPackCore.contentHash(presetsData: waterData, assets: assetInfos)
            switch ImageWatermarkPresetPackCore.makePlan(
                presets: source.sections.watermark,
                existingNames: ImageBatchWatermarkStore.shared.presets.map(\.name),
                policy: waterPolicy, contentHash: waterHash) {
            case .failure(let failure):
                return .failure(Failure(ImagePresetPackV2Core.mapWatermarkFailure(failure)))
            case .success(let plan): watermarkPlan = plan
            }
        }
        let existing = existingGeneric()
        var resulting = ImagePresetPackV2Core.Counts()
        resulting.adjust = existing.adjust.count
        resulting.export = existing.export.count
        resulting.text = existing.text.count
        resulting.brush = existing.brush.count
        resulting.watermark = ImageBatchWatermarkStore.shared.presets.count
        resulting.batch = ImageBatchEditPresetStore.shared.presets.count
        resulting.total = resulting.adjust + resulting.export + resulting.text
            + resulting.brush + resulting.watermark + resulting.batch
        var items: [PreviewItem] = []
        var issues: [PreviewIssue] = []
        for item in genericPlan.items {
            items.append(PreviewItem(section: item.section.rawValue, index: item.sourceIndex,
                                     name: item.name, finalName: item.finalName,
                                     action: item.action, reason: nil))
            if item.action == "add" {
                switch item.section {
                case .adjust: resulting.adjust += 1
                case .export: resulting.export += 1
                case .text: resulting.text += 1
                case .brush: resulting.brush += 1
                }
            }
        }
        for issue in genericPlan.issues {
            issues.append(PreviewIssue(section: issue.section.rawValue, index: issue.index,
                                       name: issue.name, reason: issue.reason))
        }
        if let watermarkPlan {
            for item in watermarkPlan.items {
                items.append(PreviewItem(section: "watermark", index: item.index, name: item.name,
                                         finalName: item.finalName, action: item.action, reason: nil))
            }
            resulting.watermark = watermarkPlan.resultingCount
        }
        // v0.9.53 I-24：batch 段冲突计划（同 rename/skip/replace 语义）。
        var batchPlan: [ImageBatchEditPresetCore.PlanItem] = []
        if !source.sections.batch.isEmpty {
            switch ImageBatchEditPresetCore.makePlan(
                incoming: source.sections.batch,
                existingNames: ImageBatchEditPresetStore.shared.presets.map(\.name),
                policy: policy.rawValue) {
            case .failure(let failure):
                return .failure(Failure(ImagePresetPackV2Core.mapBatchFailure(failure)))
            case .success(let plan): batchPlan = plan
            }
        }
        for item in batchPlan {
            items.append(PreviewItem(section: "batch", index: item.index, name: item.name,
                                     finalName: item.finalName, action: item.action,
                                     reason: item.reason))
            if item.action == "add" || item.action == "rename" { resulting.batch += 1 }
        }
        resulting.total = resulting.adjust + resulting.export + resulting.text
            + resulting.brush + resulting.watermark + resulting.batch
        guard resulting.adjust <= ImagePresetPackV2Core.maxAdjust,
              resulting.export <= ImagePresetPackV2Core.maxExport,
              resulting.text <= ImagePresetPackV2Core.maxText,
              resulting.brush <= ImagePresetPackV2Core.maxBrush,
              resulting.watermark <= ImagePresetPackV2Core.maxWatermark,
              resulting.batch <= ImagePresetPackV2Core.maxBatch,
              resulting.total <= ImagePresetPackV2Core.maxTotal else {
            return .failure(failure("preset-limit", String(localized: "Importing these presets would exceed a preset limit.")))
        }
        let canonicalItems = items.map { "\($0.section)|\($0.index)|\($0.name)|\($0.finalName)|\($0.action)" }
        let fp = currentFingerprint()
        let hash = ImagePresetPackV2Core.planHash(policy: policy.rawValue,
                                                  contentHash: source.contentHash,
                                                  existingFingerprint: fp,
                                                  items: canonicalItems)
        let requiresConfirm = items.contains(where: { $0.action == "replace" })
        let preview = Preview(planID: UUID(), planHash: hash, policy: policy,
                              sourceSchema: source.sourceSchema, contentHash: source.contentHash,
                              counts: ImagePresetPackV2Core.counts(source.sections),
                              resultingCounts: resulting, items: items, issues: issues,
                              requiresConfirmReplace: requiresConfirm,
                              assetCount: source.assets.count, sourcePath: url.path)
        let now = Date()
        plans = plans.filter { now.timeIntervalSince($0.value.createdAt) < planTTL }
        plans[preview.planID] = StoredPlan(preview: preview, sourceURL: source.url,
                                           sourceKind: source.kind,
                                           contentHash: source.contentHash,
                                           existingFingerprint: fp, sections: source.sections,
                                           assets: source.assets, genericPlan: genericPlan,
                                           watermarkPlan: watermarkPlan,
                                           batchPlan: batchPlan, createdAt: now)
        return .success(preview)
    }

    // MARK: - Apply / Undo

    private static func applyText(_ entry: ImagePresetPackCore.TextEntry, to preset: inout ImageTextPreset) {
        preset.fontName = entry.fontName
        preset.weight = entry.weight
        preset.fontSize = entry.fontSize
        preset.colorHex = entry.colorHex
        preset.alignment = entry.alignment
        preset.lineSpacing = entry.lineSpacing
        preset.strokeWidth = entry.strokeWidth
        preset.strokeColorHex = entry.strokeColorHex
        preset.shadow = entry.shadow
        preset.backgroundHex = entry.backgroundHex
        preset.maxWidth = entry.maxWidth
        preset.tracking = entry.tracking
        preset.vertical = entry.vertical
    }

    private static func genericNext(_ plan: ImagePresetPackCore.Plan)
        -> (adjust: [ImageAdjustPreset], export: [ImageExportPreset],
            text: [ImageTextPreset], brush: [ImageBrushPreset]) {
        var nextAdjust = ImageAdjustPresetStore.shared.presets
        var nextExport = ImageExportPresetStore.shared.presets
        var nextText = ImageTextPresetStore.shared.presets
        var nextBrush = ImageBrushPresetStore.shared.presets
        var addedAdjust: [ImageAdjustPreset] = []
        var addedExport: [ImageExportPreset] = []
        var addedText: [ImageTextPreset] = []
        var addedBrush: [ImageBrushPreset] = []
        for item in plan.items {
            switch (item.section, item.payload) {
            case (.adjust, .adjust(let entry)?):
                if item.action == "replace", let id = item.existingID,
                   let idx = nextAdjust.firstIndex(where: { $0.id == id }) {
                    var preset = nextAdjust[idx]
                    preset.name = item.finalName
                    preset.params = entry.params
                    preset.filterRaw = entry.filterRaw
                    nextAdjust[idx] = preset
                } else if item.action == "add" {
                    addedAdjust.append(ImageAdjustPreset(name: item.finalName, params: entry.params,
                                                         filterRaw: entry.filterRaw))
                }
            case (.export, .export(let entry)?):
                if item.action == "replace", let id = item.existingID,
                   let idx = nextExport.firstIndex(where: { $0.id == id }) {
                    var preset = nextExport[idx]
                    preset.name = item.finalName
                    preset.format = entry.format
                    preset.quality = entry.quality
                    preset.scale = entry.scale
                    preset.profile = entry.profile
                    preset.bitDepth = entry.bitDepth
                    preset.dpi = entry.dpi
                    preset.outputSharpen = entry.outputSharpen
                    nextExport[idx] = preset
                } else if item.action == "add" {
                    addedExport.append(ImageExportPreset(name: item.finalName, format: entry.format,
                                                         quality: entry.quality, scale: entry.scale,
                                                         profile: entry.profile, bitDepth: entry.bitDepth,
                                                         dpi: entry.dpi, outputSharpen: entry.outputSharpen))
                }
            case (.text, .text(let entry)?):
                if item.action == "replace", let id = item.existingID,
                   let idx = nextText.firstIndex(where: { $0.id == id }) {
                    var preset = nextText[idx]
                    preset.name = item.finalName
                    applyText(entry, to: &preset)
                    nextText[idx] = preset
                } else if item.action == "add" {
                    var preset = ImageTextPreset(name: item.finalName)
                    applyText(entry, to: &preset)
                    addedText.append(preset)
                }
            case (.brush, .brush(let entry)?):
                if item.action == "replace", let id = item.existingID,
                   let idx = nextBrush.firstIndex(where: { $0.id == id }) {
                    var preset = nextBrush[idx]
                    preset.name = item.finalName
                    preset.settings = entry.settings
                    nextBrush[idx] = preset
                } else if item.action == "add" {
                    addedBrush.append(ImageBrushPreset(name: item.finalName, settings: entry.settings))
                }
            default:
                continue
            }
        }
        return (addedAdjust + nextAdjust, addedExport + nextExport,
                addedText + nextText, addedBrush + nextBrush)
    }

    static func apply(planID: UUID, planHash: String, confirmReplace: Bool,
                      now: Date = Date()) -> Result<ApplyResult, Failure> {
        guard let stored = plans[planID] else {
            return .failure(failure("plan-not-found", String(localized: "The preset pack preview expired; preview it again.")))
        }
        guard now.timeIntervalSince(stored.createdAt) < planTTL else {
            plans.removeValue(forKey: planID)
            return .failure(failure("plan-expired", String(localized: "The preset pack preview expired; preview it again.")))
        }
        guard stored.preview.planHash == planHash else {
            return .failure(failure("plan-stale", String(localized: "The preset pack plan changed after preview.")))
        }
        guard !stored.preview.requiresConfirmReplace || confirmReplace else {
            return .failure(failure("confirm-required", String(localized: "Confirm replacing existing presets before applying.")))
        }
        guard currentFingerprint() == stored.existingFingerprint else {
            return .failure(failure("plan-changed", String(localized: "Presets changed after preview; preview again.")))
        }
        // Re-read source and verify unchanged content hash before any write.
        switch loadSource(at: stored.sourceURL) {
        case .failure(let failure): return .failure(failure)
        case .success(let fresh):
            guard fresh.contentHash == stored.contentHash else {
                return .failure(failure("plan-changed", String(localized: "The preset pack contents changed after preview.")))
            }
        }
        let previous = UndoSnapshot(adjust: ImageAdjustPresetStore.shared.presets,
                                    export: ImageExportPresetStore.shared.presets,
                                    text: ImageTextPresetStore.shared.presets,
                                    brush: ImageBrushPresetStore.shared.presets,
                                    watermark: ImageBatchWatermarkStore.shared.presets,
                                    batch: ImageBatchEditPresetStore.shared.presets,
                                    newAssetURLs: [])
        let nextGeneric = genericNext(stored.genericPlan)
        let nextBatch = batchNext(stored.batchPlan, incoming: stored.sections.batch,
                                  existing: previous.batch, now: now)
        var writtenAssets: [URL] = []
        var nextWater = previous.watermark
        if let waterPlan = stored.watermarkPlan {
            let assetsDir = managedAssetsDirectory()
            do {
                try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
            } catch {
                return .failure(failure("write-failed", String(localized: "Could not create the watermark asset folder.")))
            }
            var extBySHA: [String: String] = [:]
            for preset in stored.sections.watermark {
                if let ref = preset.imageAsset { extBySHA[ref.sha256] = ref.ext }
            }
            do {
                for (sha, data) in stored.assets.sorted(by: { $0.key < $1.key }) {
                    guard let ext = extBySHA[sha] else { continue }
                    let target = assetsDir.appendingPathComponent("\(sha).\(ext)")
                    if fm.fileExists(atPath: target.path) {
                        if let existing = try? Data(contentsOf: target),
                           existing.count == data.count,
                           ImagePresetPackV2Core.sha256Hex(existing) == sha { continue }
                    }
                    let temp = assetsDir.appendingPathComponent(".\(sha).tmp-\(UUID().uuidString)")
                    try data.write(to: temp, options: .atomic)
                    guard let readback = try? Data(contentsOf: temp), readback == data else {
                        try? fm.removeItem(at: temp)
                        throw CocoaError(.fileWriteUnknown)
                    }
                    if fm.fileExists(atPath: target.path) {
                        _ = try fm.replaceItemAt(target, withItemAt: temp)
                    } else {
                        try fm.moveItem(at: temp, to: target)
                    }
                    writtenAssets.append(target)
                }
            } catch {
                for url in writtenAssets { try? fm.removeItem(at: url) }
                return .failure(failure("write-failed", String(localized: "Could not copy watermark image assets.")))
            }
            let existingValues = previous.watermark.map {
                ImageWatermarkPresetPackCore.PresetValue(id: $0.id, name: $0.name,
                                                         params: $0.params, updatedAt: $0.updatedAt)
            }
            switch ImageWatermarkPresetPackCore.applyPlan(
                waterPlan, existing: existingValues,
                incoming: stored.sections.watermark, assets: stored.assets,
                managedPath: { sha, ext in assetsDir.appendingPathComponent("\(sha).\(ext)") },
                now: now) {
            case .failure(let failure):
                for url in writtenAssets { try? fm.removeItem(at: url) }
                return .failure(Failure(ImagePresetPackV2Core.mapWatermarkFailure(failure)))
            case .success(let applied):
                nextWater = applied.map { value in
                    var p = ImageBatchWatermarkStore.Preset(name: value.name, params: value.params)
                    p.id = value.id
                    p.updatedAt = value.updatedAt
                    return p
                }
            }
        }
        // Apply all five stores; assignments are in-memory then persisted by each store.
        if nextGeneric.adjust != previous.adjust {
            ImageAdjustPresetStore.shared.presets = nextGeneric.adjust
        }
        if nextGeneric.export != previous.export {
            ImageExportPresetStore.shared.presets = nextGeneric.export
        }
        if nextGeneric.text != previous.text {
            ImageTextPresetStore.shared.applyImported(nextGeneric.text)
        }
        if nextGeneric.brush != previous.brush {
            ImageBrushPresetStore.shared.applyImported(nextGeneric.brush)
        }
        if nextWater != previous.watermark {
            ImageBatchWatermarkStore.shared.replacePresetsForPackApply(nextWater)
        }
        if nextBatch != previous.batch {
            ImageBatchEditPresetStore.shared.applyImported(nextBatch)
        }
        var undo = previous
        undo.newAssetURLs = writtenAssets
        undoSnapshot = undo
        plans.removeValue(forKey: planID)
        let appliedCount = stored.genericPlan.items.filter { $0.action == "add" || $0.action == "replace" }.count
            + (stored.watermarkPlan?.items.filter { $0.action != "skip" }.count ?? 0)
            + stored.batchPlan.filter { $0.action != "skip" }.count
        let skippedCount = stored.genericPlan.items.filter { $0.action == "skip" }.count
            + (stored.watermarkPlan?.items.filter { $0.action == "skip" }.count ?? 0)
            + stored.batchPlan.filter { $0.action == "skip" }.count
        let result = ApplyResult(preview: stored.preview, appliedCount: appliedCount,
                                 skippedCount: skippedCount, undoAvailable: true)
        return .success(result)
    }

    static func undo() -> Result<(restored: Int, removedAssets: Int), Failure> {
        guard let undo = undoSnapshot else {
            return .failure(failure("undo-missing", String(localized: "There is no recent preset pack import to undo.")))
        }
        var removed = 0
        let previousPaths = Set(undo.watermark.map { $0.params.imagePath })
        for url in undo.newAssetURLs {
            if !previousPaths.contains(url.path) {
                if fm.fileExists(atPath: url.path) {
                    try? fm.removeItem(at: url)
                    removed += 1
                }
            }
        }
        if ImageAdjustPresetStore.shared.presets != undo.adjust {
            ImageAdjustPresetStore.shared.presets = undo.adjust
        }
        if ImageExportPresetStore.shared.presets != undo.export {
            ImageExportPresetStore.shared.presets = undo.export
        }
        if ImageTextPresetStore.shared.presets != undo.text {
            ImageTextPresetStore.shared.applyImported(undo.text)
        }
        if ImageBrushPresetStore.shared.presets != undo.brush {
            ImageBrushPresetStore.shared.applyImported(undo.brush)
        }
        if ImageBatchWatermarkStore.shared.presets != undo.watermark {
            ImageBatchWatermarkStore.shared.replacePresetsForPackApply(undo.watermark)
        }
        if ImageBatchEditPresetStore.shared.presets != undo.batch {
            ImageBatchEditPresetStore.shared.applyImported(undo.batch)
        }
        undoSnapshot = nil
        let restored = undo.adjust.count + undo.export.count + undo.text.count + undo.brush.count
            + undo.watermark.count + undo.batch.count
        return .success((restored, removed))
    }

    static func verify(path rawPath: String) -> Result<[String: Any], Failure> {
        guard let url = normalizedPath(rawPath) else {
            return .failure(failure("invalid-input", String(localized: "The preset pack path is invalid.")))
        }
        switch loadSource(at: url) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let source):
            return .success([
                "ok": true,
                "valid": true,
                "sourceSchema": source.sourceSchema,
                "normalizedSchema": ImagePresetPackV2Core.schema,
                "counts": countsJSON(ImagePresetPackV2Core.counts(source.sections)),
                "assetCount": source.assets.count,
                "contentHash": source.contentHash,
                "sourcePath": url.path,
            ])
        }
    }

    // MARK: - Payload helpers

    static func countsJSON(_ counts: ImagePresetPackV2Core.Counts) -> [String: Any] {
        ["adjust": counts.adjust, "export": counts.export, "text": counts.text,
         "brush": counts.brush, "watermark": counts.watermark, "batch": counts.batch,
         "total": counts.total]
    }

    /// v0.9.53 I-24：batch 段下一状态（replace 保留 id/createdAt；add 新建）。
    private static func batchNext(_ plan: [ImageBatchEditPresetCore.PlanItem],
                                  incoming: [ImageBatchEditPresetCore.BatchEntry],
                                  existing: [ImageBatchEditPresetCore.BatchPreset],
                                  now: Date) -> [ImageBatchEditPresetCore.BatchPreset] {
        guard !plan.isEmpty else { return existing }
        var next = existing
        var added: [ImageBatchEditPresetCore.BatchPreset] = []
        for item in plan {
            guard incoming.indices.contains(item.index) else { continue }
            let entry = incoming[item.index]
            switch item.action {
            case "replace":
                if let idx = next.firstIndex(where: { $0.name.lowercased() == item.name.lowercased() }) {
                    var preset = ImageBatchEditPresetCore.preset(from: entry, id: next[idx].id,
                                                                 createdAt: next[idx].createdAt)
                    preset.name = item.finalName
                    next[idx] = preset
                }
            case "add", "rename":
                var preset = ImageBatchEditPresetCore.preset(from: entry, createdAt: now)
                preset.name = item.finalName
                added.append(preset)
            default:
                continue
            }
        }
        return added + next
    }

    static func previewJSON(_ preview: Preview) -> [String: Any] {
        [
            "ok": true,
            "planID": preview.planID.uuidString,
            "planHash": preview.planHash,
            "policy": preview.policy.rawValue,
            "sourceSchema": preview.sourceSchema,
            "contentHash": preview.contentHash,
            "counts": countsJSON(preview.counts),
            "resultingCounts": countsJSON(preview.resultingCounts),
            "items": preview.items.map {
                var row: [String: Any] = ["section": $0.section, "index": $0.index,
                                          "name": $0.name, "finalName": $0.finalName,
                                          "action": $0.action]
                if let reason = $0.reason { row["reason"] = reason }
                return row
            },
            "issues": preview.issues.map {
                ["section": $0.section, "index": $0.index, "name": $0.name, "reason": $0.reason]
            },
            "requiresConfirmReplace": preview.requiresConfirmReplace,
            "assetCount": preview.assetCount,
            "sourcePath": preview.sourcePath,
        ]
    }
}
