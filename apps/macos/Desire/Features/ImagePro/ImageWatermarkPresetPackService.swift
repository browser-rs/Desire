import CryptoKit
import Foundation
import ImageIO

/// 批量水印预设目录包服务（v0.9.49 I-20）：本地目录包导出/校验/预览/应用/一步撤销；
/// 不联网、不覆盖源图片、不导出绝对路径或 base64。
@MainActor
enum ImageWatermarkPresetPackService {
    struct ExportReceipt: Equatable {
        var url: URL
        var presetCount: Int
        var assetCount: Int
        var contentHash: String
    }

    struct Preview: Equatable {
        var packURL: URL
        var policy: ImageWatermarkPresetPackCore.ConflictPolicy
        var planID: UUID
        var planHash: String
        var contentHash: String
        var items: [ImageWatermarkPresetPackCore.PlanItem]
        var counts: [String: Int]
        var resultingCount: Int
        var requiresConfirmReplace: Bool
        var presetCount: Int
        var assetCount: Int
    }

    struct ApplyReceipt: Equatable {
        var preview: Preview
        var presetCount: Int
        var undoAvailable: Bool
    }

    struct UndoReceipt: Equatable {
        var restoredCount: Int
        var removedAssetCount: Int
    }

    struct Failure: LocalizedError {
        var code: String
        var message: String
        var errorDescription: String? { message }
        init(_ code: String, _ message: String) {
            self.code = code
            self.message = message
        }
    }

    private struct Pack {
        var manifest: ImageWatermarkPresetPackCore.Manifest
        var presets: [ImageWatermarkPresetPackCore.PackPreset]
        var assets: [String: Data]
    }

    private struct StoredPlan {
        var plan: ImageWatermarkPresetPackCore.Plan
        var packURL: URL
        var createdAt: Date
    }

    private struct UndoSnapshot {
        var previous: [ImageBatchWatermarkStore.Preset]
        var newAssetURLs: [URL]
    }

    private static var plans: [UUID: StoredPlan] = [:]
    private static var undoSnapshot: UndoSnapshot?
    private static let planTTL: TimeInterval = 600
    static let assetsDirectory = StorageRoot.directory.appendingPathComponent("ImageWatermarkPresets/assets", isDirectory: true)

    // MARK: - Helpers

    private static func failure(_ code: String, _ message: String) -> Failure {
        Failure(code, message)
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func decodeImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        guard CGImageSourceGetCount(source) > 0,
              CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else { return false }
        return true
    }

    private static func normalizedDirectory(_ raw: String) -> URL? {
        let path = (raw as NSString).expandingTildeInPath
        guard !path.isEmpty, path.hasPrefix("/"), !path.contains("\0") else { return nil }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        return url
    }

    private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
    }

    private static func existingFingerprint(_ presets: [ImageBatchWatermarkStore.Preset]) -> String {
        ImageWatermarkPresetPackCore.stableFingerprint(names: presets.map(\.name))
    }

    private static func storeFailure(_ failure: ImageWatermarkPresetPackCore.Failure) -> Failure {
        switch failure {
        case .noPresets: return Failure("no-presets", String(localized: "No watermark presets to export."))
        case .presetLimit: return Failure("preset-limit", String(localized: "Importing these presets would exceed the 30-preset limit."))
        case .imageAssetMissing: return Failure("image-asset-missing", String(localized: "A watermark image asset is missing from the pack."))
        case .imageAssetMismatch: return Failure("image-asset-mismatch", String(localized: "A watermark image asset failed its integrity check."))
        case .imageAssetTooLarge: return Failure("image-asset-too-large", String(localized: "A watermark image asset exceeds the 2 MB limit."))
        case .assetsTooLarge: return Failure("assets-too-large", String(localized: "The pack's watermark image assets exceed the 8 MB total limit."))
        case .tooManyPresets: return Failure("too-many-presets", String(localized: "The pack exceeds the 30-preset limit."))
        case .tooManyAssets: return Failure("too-many-assets", String(localized: "The pack exceeds the 10-image-asset limit."))
        case .fileTooLarge: return Failure("file-too-large", String(localized: "A file in the preset pack is too large."))
        case .unsupportedSchema: return Failure("unsupported-schema", String(localized: "The watermark preset pack schema is not supported."))
        case .duplicateName: return Failure("duplicate-name", String(localized: "The pack contains duplicate preset names."))
        case .invalidPreset: return Failure("invalid-preset", String(localized: "The pack contains an invalid watermark preset."))
        case .invalidPack: return packInvalid()
        }
    }

    private static func packInvalid() -> Failure {
        Failure("invalid-pack", String(localized: "The watermark preset pack is invalid or was modified."))
    }

    // MARK: - Export

    static func export(toParent rawParent: String) -> Result<ExportReceipt, Failure> {
        guard let parent = normalizedDirectory(rawParent) else {
            return .failure(Failure("invalid-input", String(localized: "Choose a valid destination folder.")))
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue,
              !isSymlink(parent) else {
            return .failure(Failure("invalid-input", String(localized: "Choose an existing destination folder.")))
        }
        let store = ImageBatchWatermarkStore.shared
        let source = store.presets
        guard !source.isEmpty else { return .failure(storeFailure(.noPresets)) }
        guard source.count <= ImageWatermarkPresetPackCore.maxPresets else {
            return .failure(storeFailure(.tooManyPresets))
        }
        var assets: [String: Data] = [:]
        var assetInfos: [String: ImageWatermarkPresetPackCore.AssetInfo] = [:]
        var packPresets: [ImageWatermarkPresetPackCore.PackPreset] = []
        var names = Set<String>()
        let fm = FileManager.default
        for preset in source {
            let name = ImageWatermarkPresetPackCore.cleanName(preset.name)
            guard ImageWatermarkPresetPackCore.validName(name),
                  names.insert(name.lowercased()).inserted,
                  ImageWatermarkValidation.code(preset.params) == nil else {
                return .failure(storeFailure(.invalidPreset))
            }
            if preset.params.kind == .image {
                let path = (preset.params.imagePath as NSString).expandingTildeInPath
                let url = URL(fileURLWithPath: path)
                guard fm.fileExists(atPath: path), !isSymlink(url) else {
                    return .failure(Failure("watermark-image-unavailable", String(localized: "A watermark image is missing or unreadable.")))
                }
                guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                      values.isRegularFile == true, let size = values.fileSize, size > 0 else {
                    return .failure(Failure("watermark-image-unavailable", String(localized: "A watermark image is missing or unreadable.")))
                }
                guard size <= ImageWatermarkPresetPackCore.maxImageBytes else {
                    return .failure(storeFailure(.imageAssetTooLarge))
                }
                guard let data = try? Data(contentsOf: url), data.count <= ImageWatermarkPresetPackCore.maxImageBytes,
                      decodeImage(data) else {
                    return .failure(storeFailure(.imageAssetTooLarge))
                }
                guard let ext = ImageWatermarkPresetPackCore.validExtension(url.pathExtension) else {
                    return .failure(Failure("image-asset-missing", String(localized: "A watermark image uses an unsupported file format.")))
                }
                let sha = sha256(data)
                if assets[sha] == nil {
                    guard assets.count < ImageWatermarkPresetPackCore.maxAssets else {
                        return .failure(storeFailure(.tooManyAssets))
                    }
                    assets[sha] = data
                    assetInfos[sha] = .init(sha256: sha, ext: ext, bytes: data.count)
                }
                let total = assetInfos.values.reduce(0) { $0 + $1.bytes }
                guard total <= ImageWatermarkPresetPackCore.maxTotalAssetBytes else {
                    return .failure(storeFailure(.assetsTooLarge))
                }
                packPresets.append(.init(name: name, params: preset.params,
                                         imageAsset: .init(sha256: sha, ext: ext)))
            } else {
                packPresets.append(.init(name: name, params: preset.params, imageAsset: nil))
            }
        }
        guard let presetsData = ImageWatermarkPresetPackCore.encodePresets(packPresets) else {
            return .failure(storeFailure(.invalidPreset))
        }
        let sortedInfos = assetInfos.values.sorted { $0.sha256 < $1.sha256 }
        let contentHash = ImageWatermarkPresetPackCore.contentHash(presetsData: presetsData, assets: sortedInfos)
        let formatter = ISO8601DateFormatter()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let manifest = ImageWatermarkPresetPackCore.Manifest(
            exportedAt: formatter.string(from: Date()), appVersion: version,
            presetCount: packPresets.count, imageAssets: sortedInfos, contentHash: contentHash)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let manifestData = try? encoder.encode(manifest) else {
            return .failure(Failure("write-failed", String(localized: "Could not encode the preset pack manifest.")))
        }
        let stampFormatter = DateFormatter()
        stampFormatter.locale = Locale(identifier: "en_US_POSIX")
        stampFormatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = "DesireWatermarkPresetPack-\(stampFormatter.string(from: Date()))"
        var folder = parent.appendingPathComponent(base, isDirectory: true)
        var suffix = 2
        while fm.fileExists(atPath: folder.path) {
            folder = parent.appendingPathComponent("\(base)-\(suffix)", isDirectory: true)
            suffix += 1
        }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            defer {
                if !fm.fileExists(atPath: folder.appendingPathComponent("manifest.json").path) {
                    try? fm.removeItem(at: folder)
                }
            }
            let images = folder.appendingPathComponent("images", isDirectory: true)
            if !assets.isEmpty { try fm.createDirectory(at: images, withIntermediateDirectories: true) }
            for info in sortedInfos {
                guard let data = assets[info.sha256] else { throw CocoaError(.fileWriteUnknown) }
                let out = images.appendingPathComponent("\(info.sha256).\(info.ext)")
                try data.write(to: out, options: .atomic)
            }
            try presetsData.write(to: folder.appendingPathComponent("presets.json"), options: .atomic)
            try manifestData.write(to: folder.appendingPathComponent("manifest.json"), options: .atomic)
            switch loadPack(at: folder) {
            case .failure(let failure):
                try? fm.removeItem(at: folder)
                return .failure(failure)
            case .success:
                return .success(ExportReceipt(url: folder, presetCount: packPresets.count,
                                              assetCount: sortedInfos.count, contentHash: contentHash))
            }
        } catch {
            try? fm.removeItem(at: folder)
            return .failure(Failure("write-failed", String(localized: "Could not write the watermark preset pack.")))
        }
    }

    // MARK: - Load / Validate

    private static func readBounded(_ url: URL, maxBytes: Int) -> Data? {
        guard !isSymlink(url) else { return nil }
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize,
              size > 0, size <= maxBytes else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func loadPack(at rawURL: URL) -> Result<Pack, Failure> {
        let fm = FileManager.default
        let url = rawURL.standardizedFileURL
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue, !isSymlink(url) else {
            return .failure(Failure("invalid-input", String(localized: "Choose a watermark preset pack folder.")))
        }
        guard let manifestData = readBounded(url.appendingPathComponent("manifest.json"),
                                             maxBytes: ImageWatermarkPresetPackCore.maxManifestBytes),
              let presetsData = readBounded(url.appendingPathComponent("presets.json"),
                                            maxBytes: ImageWatermarkPresetPackCore.maxPresetsJSONBytes) else {
            return .failure(packInvalid())
        }
        let manifest: ImageWatermarkPresetPackCore.Manifest
        switch ImageWatermarkPresetPackCore.decodeManifest(manifestData) {
        case .failure(let failure): return .failure(storeFailure(failure))
        case .success(let m): manifest = m
        }
        let presets: [ImageWatermarkPresetPackCore.PackPreset]
        switch ImageWatermarkPresetPackCore.decodePresets(presetsData) {
        case .failure(let failure): return .failure(storeFailure(failure))
        case .success(let p): presets = p
        }
        guard manifest.presetCount == presets.count else { return .failure(packInvalid()) }
        guard manifest.imageAssets.count <= ImageWatermarkPresetPackCore.maxAssets else {
            return .failure(storeFailure(.tooManyAssets))
        }
        var assets: [String: Data] = [:]
        let imagesDir = url.appendingPathComponent("images", isDirectory: true)
        let fmContents = (try? fm.contentsOfDirectory(at: imagesDir, includingPropertiesForKeys: nil)) ?? []
        let expectedFiles = Set(manifest.imageAssets.map { "\($0.sha256).\($0.ext)" })
        if fmContents.contains(where: { !expectedFiles.contains($0.lastPathComponent) || isSymlink($0) }) {
            return .failure(packInvalid())
        }
        for info in manifest.imageAssets {
            guard ImageWatermarkPresetPackCore.validExtension(info.ext) != nil else {
                return .failure(packInvalid())
            }
            guard info.bytes > 0 else { return .failure(storeFailure(.imageAssetMismatch)) }
            guard info.bytes <= ImageWatermarkPresetPackCore.maxImageBytes else {
                return .failure(storeFailure(.imageAssetTooLarge))
            }
            let assetURL = imagesDir.appendingPathComponent("\(info.sha256).\(info.ext)")
            guard let data = readBounded(assetURL, maxBytes: ImageWatermarkPresetPackCore.maxImageBytes) else {
                return .failure(storeFailure(.imageAssetMissing))
            }
            guard data.count == info.bytes, sha256(data) == info.sha256 else {
                return .failure(storeFailure(.imageAssetMismatch))
            }
            guard decodeImage(data) else { return .failure(storeFailure(.imageAssetMismatch)) }
            assets[info.sha256] = data
        }
        if let failure = ImageWatermarkPresetPackCore.validate(presets: presets, manifest: manifest, assets: assets) {
            return .failure(storeFailure(failure))
        }
        return .success(Pack(manifest: manifest, presets: presets, assets: assets))
    }

    // MARK: - Preview / Apply / Undo

    static func preview(packURL rawURL: URL, policy: ImageWatermarkPresetPackCore.ConflictPolicy) -> Result<Preview, Failure> {
        let pack: Pack
        switch loadPack(at: rawURL) {
        case .failure(let failure): return .failure(failure)
        case .success(let p): pack = p
        }
        let store = ImageBatchWatermarkStore.shared
        let existing = store.presets
        let result: ImageWatermarkPresetPackCore.Plan
        switch ImageWatermarkPresetPackCore.makePlan(
            presets: pack.presets, existingNames: existing.map(\.name),
            policy: policy, contentHash: pack.manifest.contentHash) {
        case .failure(let failure): return .failure(storeFailure(failure))
        case .success(let plan): result = plan
        }
        let now = Date()
        plans = plans.filter { now.timeIntervalSince($0.value.createdAt) < planTTL }
        plans[result.planID] = StoredPlan(plan: result, packURL: rawURL.standardizedFileURL, createdAt: now)
        return .success(Preview(packURL: rawURL.standardizedFileURL, policy: policy,
                                planID: result.planID, planHash: result.planHash,
                                contentHash: result.contentHash, items: result.items,
                                counts: result.counts, resultingCount: result.resultingCount,
                                requiresConfirmReplace: result.requiresConfirmReplace,
                                presetCount: pack.presets.count,
                                assetCount: pack.manifest.imageAssets.count))
    }

    static func apply(planID: UUID, planHash: String, confirmReplace: Bool) -> Result<ApplyReceipt, Failure> {
        guard let stored = plans[planID] else {
            return .failure(Failure("plan-not-found", String(localized: "The preset pack preview expired; preview it again.")))
        }
        let now = Date()
        guard now.timeIntervalSince(stored.createdAt) < planTTL else {
            plans.removeValue(forKey: planID)
            return .failure(Failure("plan-expired", String(localized: "The preset pack preview expired; preview it again.")))
        }
        guard stored.plan.planHash == planHash else {
            return .failure(Failure("plan-changed", String(localized: "The preset pack changed after preview.")))
        }
        if stored.plan.requiresConfirmReplace && !confirmReplace {
            return .failure(Failure("confirm-required", String(localized: "Confirm replacing existing presets before applying.")))
        }
        let store = ImageBatchWatermarkStore.shared
        let previous = store.presets
        guard existingFingerprint(previous) == stored.plan.existingFingerprint else {
            return .failure(Failure("plan-changed", String(localized: "Presets changed after preview; preview again.")))
        }
        let pack: Pack
        switch loadPack(at: stored.packURL) {
        case .failure(let failure): return .failure(failure)
        case .success(let p): pack = p
        }
        guard pack.manifest.contentHash == stored.plan.contentHash else {
            return .failure(Failure("plan-changed", String(localized: "The preset pack contents changed after preview.")))
        }
        let fm = FileManager.default
        var writtenAssets: [URL] = []
        do {
            try fm.createDirectory(at: Self.assetsDirectory, withIntermediateDirectories: true)
        } catch {
            return .failure(Failure("write-failed", String(localized: "Could not create the managed asset folder.")))
        }
        func cleanupNewAssets() {
            for url in writtenAssets.reversed() where !previous.contains(where: { $0.params.imagePath == url.path }) {
                try? fm.removeItem(at: url)
            }
        }
        do {
            for info in pack.manifest.imageAssets {
                guard let data = pack.assets[info.sha256] else { throw CocoaError(.fileReadCorruptFile) }
                let target = Self.assetsDirectory.appendingPathComponent("\(info.sha256).\(info.ext)")
                if fm.fileExists(atPath: target.path) {
                    if let existing = try? Data(contentsOf: target), existing.count == info.bytes,
                       sha256(existing) == info.sha256 { continue }
                }
                let temp = Self.assetsDirectory.appendingPathComponent(".\(info.sha256).tmp-\(UUID().uuidString)")
                try data.write(to: temp, options: .atomic)
                let readBack = try Data(contentsOf: temp)
                guard readBack == data else {
                    try? fm.removeItem(at: temp)
                    throw CocoaError(.fileWriteUnknown)
                }
                _ = try fm.replaceItemAt(target, withItemAt: temp)
                writtenAssets.append(target)
            }
        } catch {
            cleanupNewAssets()
            return .failure(Failure("write-failed", String(localized: "Could not copy watermark image assets.")))
        }
        let existingValues = previous.map {
            ImageWatermarkPresetPackCore.PresetValue(id: $0.id, name: $0.name,
                                                     params: $0.params, updatedAt: $0.updatedAt)
        }
        let applied: [ImageWatermarkPresetPackCore.PresetValue]
        switch ImageWatermarkPresetPackCore.applyPlan(
            stored.plan, existing: existingValues, incoming: pack.presets,
            assets: pack.assets, managedPath: { sha, ext in
                Self.assetsDirectory.appendingPathComponent("\(sha).\(ext)")
            }, now: now) {
        case .failure(let failure):
            cleanupNewAssets()
            return .failure(storeFailure(failure))
        case .success(let next): applied = next
        }
        let nextStore = applied.map { value -> ImageBatchWatermarkStore.Preset in
            var p = ImageBatchWatermarkStore.Preset(name: value.name, params: value.params)
            p.id = value.id
            p.updatedAt = value.updatedAt
            return p
        }
        store.replacePresetsForPackApply(nextStore)
        undoSnapshot = UndoSnapshot(previous: previous, newAssetURLs: writtenAssets)
        plans.removeValue(forKey: planID)
        return .success(ApplyReceipt(preview: Preview(packURL: stored.packURL, policy: stored.plan.policy,
                                                      planID: planID, planHash: planHash,
                                                      contentHash: stored.plan.contentHash,
                                                      items: stored.plan.items, counts: stored.plan.counts,
                                                      resultingCount: stored.plan.resultingCount,
                                                      requiresConfirmReplace: stored.plan.requiresConfirmReplace,
                                                      presetCount: pack.presets.count,
                                                      assetCount: pack.manifest.imageAssets.count),
                                     presetCount: nextStore.count, undoAvailable: true))
    }

    static func undoLastApply() -> Result<UndoReceipt, Failure> {
        guard let snapshot = undoSnapshot else {
            return .failure(Failure("no-undo", String(localized: "Nothing to undo.")))
        }
        let restored = snapshot.previous
        ImageBatchWatermarkStore.shared.replacePresetsForPackApply(restored)
        let fm = FileManager.default
        var removed = 0
        for url in snapshot.newAssetURLs.reversed() {
            if !restored.contains(where: { $0.params.imagePath == url.path }) {
                try? fm.removeItem(at: url)
                removed += 1
            }
        }
        undoSnapshot = nil
        return .success(UndoReceipt(restoredCount: restored.count, removedAssetCount: removed))
    }

    static var undoAvailable: Bool { undoSnapshot != nil }
    static func clearPlansForTesting() { plans.removeAll(); undoSnapshot = nil }
}
