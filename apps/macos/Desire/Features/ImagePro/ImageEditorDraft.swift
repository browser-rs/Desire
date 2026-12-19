import CoreGraphics
import Foundation
import ImageIO

/// 自动草稿（迭代 15b / v0.9.45 I-16）：编辑过程中把完整图层快照写进
/// `ImageEditorDrafts/<hash>.draft/`（draft.json + layers/<uuid>.png + masks/<uuid>.png），
/// 崩溃/强杀后可恢复完整图层/蒙版/文字/形状/调整/滤镜/裁切。旧 `<hash>.png` 像素
/// 草稿保持可读，仅在结构化缺失/损坏/超限时回退（不删损坏草稿）；正式保存/放弃/
/// 还原清除两代草稿，源文件与工程文件从不被草稿写入修改。
nonisolated enum ImageEditorDraft {
    typealias Core = ImageEditorDraftCore
    typealias Envelope = ImageEditorDraftCore.Envelope
    typealias LayerAsset = ImageEditorDraftCore.LayerAsset
    typealias Failure = ImageEditorDraftCore.Failure

    /// MainActor 上捕获的完整快照（manifest + 图层/蒙版位图 + 像素回退图），
    /// 捕获后交给 detached 写盘，避免后台任务读可变文档状态。
    struct Snapshot: @unchecked Sendable {
        var sourceKey: String
        var savedAt: Date
        var manifest: ImageEditorProjectManifest
        var bitmaps: [UUID: CGImage]
        var masks: [UUID: CGImage]
        var flattened: CGImage?

        init(sourceKey: String, savedAt: Date = Date(),
             manifest: ImageEditorProjectManifest,
             bitmaps: [UUID: CGImage], masks: [UUID: CGImage],
             flattened: CGImage?) {
            self.sourceKey = sourceKey
            self.savedAt = savedAt
            self.manifest = manifest
            self.bitmaps = bitmaps
            self.masks = masks
            self.flattened = flattened
        }
    }

    struct SaveOutcome: Equatable, Sendable {
        var ok: Bool
        var structured: Bool
        var legacy: Bool
        var layers: Int
        var bytes: Int
        var code: String?
        var reason: String?
        var path: String
        var structuredPath: String

        var kind: String {
            if structured { return Core.DraftKind.structured.rawValue }
            if legacy { return Core.DraftKind.pixel.rawValue }
            return Core.DraftKind.none.rawValue
        }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "structured": structured,
                "legacy": legacy,
                "layers": layers,
                "kind": kind,
                "bytes": bytes,
                "path": path,
                "structuredPath": structuredPath,
            ]
            if let code {
                out["code"] = code
                if !ok { out["error"] = "Error: \(code)" }
            }
            if let reason { out["reason"] = reason }
            return out
        }
    }

    struct StructuredSaveOutcome: Equatable, Sendable {
        var ok: Bool
        var bytes: Int
        var layers: Int
        var code: String?
        var message: String?
        var path: String
    }

    struct StructuredDraft: @unchecked Sendable {
        var envelope: Envelope
        var bitmaps: [UUID: CGImage]
        var masks: [UUID: CGImage]
        var totalBytes: Int
    }

    enum DraftLoad {
        case structured(StructuredDraft)
        case legacy(CGImage, code: String)
        case none(code: String?)
    }

    struct Status: Equatable, Sendable {
        var exists: Bool
        var structured: Bool
        var legacy: Bool
        var layers: Int
        var bytes: Int
        var kind: String
        var path: String
        var structuredPath: String
        var legacyPath: String
        var structuredExists: Bool
        var modified: Date?
        var code: String?
        var notice: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": true,
                "exists": exists,
                "modified": modified?.timeIntervalSince1970 ?? 0,
                "path": path,
                "structured": structured,
                "legacy": legacy,
                "layers": layers,
                "kind": kind,
                "bytes": bytes,
                "structuredPath": structuredPath,
                "legacyPath": legacyPath,
                "structuredExists": structuredExists,
            ]
            if let code { out["code"] = code }
            if let notice { out["notice"] = notice }
            return out
        }
    }

    // MARK: - 目录与旧像素草稿（兼容旧 API）

    static var directory: URL {
        let base = StorageRoot.directory
            .appendingPathComponent(Core.directoryName, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// 旧像素草稿文件：`<hash>.png`（旧版本唯一格式，保持可读）。
    static func url(for sourcePath: String) -> URL {
        directory.appendingPathComponent(Core.legacyFileName(for: sourcePath))
    }

    /// 结构化草稿目录：`<hash>.draft/`。
    static func structuredDirectory(for sourcePath: String) -> URL {
        directory.appendingPathComponent(Core.structuredDirectoryName(for: sourcePath),
                                         isDirectory: true)
    }

    static func tempDirectory(for sourcePath: String, id: UUID = UUID()) -> URL {
        let hash = Core.draftHash(for: sourcePath)
        return directory.appendingPathComponent(".\(hash).draft.tmp-\(id.uuidString)",
                                                isDirectory: true)
    }

    static func backupDirectory(for sourcePath: String, id: UUID = UUID()) -> URL {
        let hash = Core.draftHash(for: sourcePath)
        return directory.appendingPathComponent(".\(hash).draft.old-\(id.uuidString)",
                                                isDirectory: true)
    }

    /// 旧像素草稿保存（兼容旧调用与回退兜底）。
    static func save(_ image: CGImage, for sourcePath: String) -> Bool {
        do {
            try ImageTransforms.save(image, to: url(for: sourcePath))
            return true
        } catch {
            return false
        }
    }

    /// 旧像素草稿读取（不跟随符号链接）。
    static func load(for sourcePath: String) -> CGImage? {
        let path = url(for: sourcePath)
        guard isRegularFile(path), !isSymlink(path) else { return nil }
        return ImageTransforms.load(from: path)
    }

    /// 清除结构化 + 旧像素两代草稿与同 key 的临时/备份目录。
    static func remove(for sourcePath: String) {
        let fm = FileManager.default
        let legacy = url(for: sourcePath)
        if fm.fileExists(atPath: legacy.path) || isSymlink(legacy) {
            try? fm.removeItem(at: legacy)
        }
        let structured = structuredDirectory(for: sourcePath)
        if fm.fileExists(atPath: structured.path) || isSymlink(structured) {
            try? fm.removeItem(at: structured)
        }
        let hash = Core.draftHash(for: sourcePath)
        let base = directory
        if let names = try? fm.contentsOfDirectory(atPath: base.path) {
            for name in names where name.hasPrefix(".\(hash).draft.tmp-")
                || name.hasPrefix(".\(hash).draft.old-") {
                try? fm.removeItem(at: base.appendingPathComponent(name))
            }
        }
    }

    static func removeLegacy(for sourcePath: String) {
        let fm = FileManager.default
        let legacy = url(for: sourcePath)
        if fm.fileExists(atPath: legacy.path) || isSymlink(legacy) {
            try? fm.removeItem(at: legacy)
        }
    }

    static func exists(for sourcePath: String) -> Bool {
        let legacy = url(for: sourcePath)
        return isRegularFile(legacy) && !isSymlink(legacy)
    }

    static func modified(for sourcePath: String) -> Date? {
        let path = url(for: sourcePath)
        return (try? FileManager.default.attributesOfItem(atPath: path.path))?[.modificationDate]
            as? Date
    }

    static func structuredExists(for sourcePath: String) -> Bool {
        let dir = structuredDirectory(for: sourcePath)
        return FileManager.default.fileExists(atPath: dir.path) || isSymlink(dir)
    }

    // MARK: - 结构化保存

    /// 主保存入口：先写结构化草稿；失败/超限时用捕获的 flattened 写旧像素草稿兜底。
    /// 结构化成功移除同 key 旧 `.png`（避免损坏时误恢复过期旧图）；失败不删已有草稿。
    @discardableResult
    static func save(snapshot: Snapshot) -> SaveOutcome {
        let sourceKey = snapshot.sourceKey
        let structuredURL = structuredDirectory(for: sourceKey)
        let legacyURL = url(for: sourceKey)
        let structuredResult = saveStructured(
            manifest: snapshot.manifest, bitmaps: snapshot.bitmaps,
            masks: snapshot.masks, for: sourceKey, savedAt: snapshot.savedAt)
        if structuredResult.ok {
            if FileManager.default.fileExists(atPath: legacyURL.path) || isSymlink(legacyURL) {
                try? FileManager.default.removeItem(at: legacyURL)
            }
            return SaveOutcome(ok: true, structured: true, legacy: false,
                               layers: structuredResult.layers,
                               bytes: structuredResult.bytes, code: nil, reason: nil,
                               path: structuredResult.path,
                               structuredPath: structuredResult.path)
        }
        if let image = snapshot.flattened, save(image, for: sourceKey) {
            let bytes = fileSize(legacyURL) ?? 0
            return SaveOutcome(ok: true, structured: false, legacy: true,
                               layers: 1, bytes: bytes,
                               code: Failure.draftFallbackPixel.rawValue,
                               reason: structuredResult.code,
                               path: legacyURL.path, structuredPath: structuredURL.path)
        }
        let legacy = exists(for: sourceKey)
        return SaveOutcome(ok: false, structured: false, legacy: legacy,
                           layers: 0, bytes: legacy ? (fileSize(legacyURL) ?? 0) : 0,
                           code: Failure.draftWriteFailed.rawValue,
                           reason: structuredResult.code,
                           path: legacy ? legacyURL.path : structuredURL.path,
                           structuredPath: structuredURL.path)
    }

    /// 仅写结构化草稿（temp 目录 → 逐文件写/回读校验 → manifest 校验 → 原子改名）。
    /// 不写旧像素兜底；`save(snapshot:)` 负责失败回退。
    @discardableResult
    static func saveStructured(manifest: ImageEditorProjectManifest,
                               bitmaps: [UUID: CGImage],
                               masks: [UUID: CGImage],
                               for sourceKey: String,
                               savedAt: Date = Date()) -> StructuredSaveOutcome {
        let fm = FileManager.default
        let directoryURL = structuredDirectory(for: sourceKey)
        let target = directoryURL
        let temp = tempDirectory(for: sourceKey)
        let backup = backupDirectory(for: sourceKey)
        var committed = false
        defer {
            if !committed { try? fm.removeItem(at: temp) }
        }
        do {
            guard !sourceKey.isEmpty,
                  sourceKey.utf8.count <= Core.maxSourceKeyLength else {
                return failure(.draftInvalid, "invalid source key", path: target.path)
            }
            if manifest.layers.count > Core.maxLayers {
                return failure(.draftTooLarge, "too many layers", path: target.path)
            }
            if let error = ImageProjectSaveCore.validateManifest(manifest) {
                return failure(.draftInvalid, error, path: target.path)
            }
            _ = directory
            if fm.fileExists(atPath: target.path) || isSymlink(target) {
                if isSymlink(target) {
                    return failure(.draftInvalid, "draft target is a symlink",
                                   path: target.path)
                }
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: target.path, isDirectory: &isDir),
                      isDir.boolValue else {
                    return failure(.draftInvalid, "draft target is not a directory",
                                   path: target.path)
                }
            }
            if fm.fileExists(atPath: temp.path) { try? fm.removeItem(at: temp) }
            try fm.createDirectory(at: temp.appendingPathComponent(Core.layersDirectoryName,
                                                                   isDirectory: true),
                                   withIntermediateDirectories: true)
            try fm.createDirectory(at: temp.appendingPathComponent(Core.masksDirectoryName,
                                                                   isDirectory: true),
                                   withIntermediateDirectories: true)
            var bitmapAssets: [LayerAsset] = []
            var maskAssets: [LayerAsset] = []
            var totalAssetBytes = 0
            for layer in manifest.layers {
                if layer.hasBitmap && !layer.isAdjustment {
                    guard let image = bitmaps[layer.id] else {
                        return failure(.draftInvalid,
                                       "missing bitmap for layer \(layer.id.uuidString)",
                                       path: target.path)
                    }
                    let asset = try writeAsset(
                        image, layerID: layer.id,
                        fileName: Core.layerFileName(for: layer.id),
                        to: temp.appendingPathComponent(Core.layerFileName(for: layer.id)))
                    totalAssetBytes += asset.bytes
                    if totalAssetBytes > Core.maxDraftBytes {
                        return failure(.draftTooLarge, "draft bitmap bytes exceed limit",
                                       path: target.path)
                    }
                    bitmapAssets.append(asset)
                }
                if layer.hasMask {
                    guard let mask = masks[layer.id] else {
                        return failure(.draftInvalid,
                                       "missing mask for layer \(layer.id.uuidString)",
                                       path: target.path)
                    }
                    let asset = try writeAsset(
                        mask, layerID: layer.id,
                        fileName: Core.maskFileName(for: layer.id),
                        to: temp.appendingPathComponent(Core.maskFileName(for: layer.id)))
                    totalAssetBytes += asset.bytes
                    if totalAssetBytes > Core.maxDraftBytes {
                        return failure(.draftTooLarge, "draft mask bytes exceed limit",
                                       path: target.path)
                    }
                    maskAssets.append(asset)
                }
            }
            var envelope = Envelope(
                version: Core.currentVersion, sourceKey: sourceKey, savedAt: savedAt,
                manifest: manifest, bitmaps: bitmapAssets, masks: maskAssets,
                contentHash: nil)
            envelope.contentHash = try Core.canonicalHash(for: envelope)
            let jsonData = try Core.encodeEnvelope(envelope)
            if let validationFailure = Core.validate(
                envelope, manifestBytes: jsonData.count, expectedSourceKey: sourceKey) {
                return failure(validationFailure, validationFailure.message, path: target.path)
            }
            let jsonURL = temp.appendingPathComponent(Core.manifestFileName)
            try jsonData.write(to: jsonURL, options: .atomic)
            guard let readBack = try? Data(contentsOf: jsonURL),
                  let decoded = try? Core.decodeEnvelope(readBack),
                  decoded.sourceKey == sourceKey,
                  decoded.contentHash == envelope.contentHash,
                  Core.validate(decoded, manifestBytes: readBack.count,
                                expectedSourceKey: sourceKey) == nil,
                  (try? Core.canonicalHash(for: decoded)) == envelope.contentHash else {
                return failure(.draftInvalid, "draft.json readback verification failed",
                               path: target.path)
            }
            let totalBytes = totalAssetBytes + readBack.count
            if fm.fileExists(atPath: target.path) {
                let backupURL = backup
                if fm.fileExists(atPath: backupURL.path) || isSymlink(backupURL) {
                    try? fm.removeItem(at: backupURL)
                }
                try fm.moveItem(at: target, to: backupURL)
                do {
                    try fm.moveItem(at: temp, to: target)
                    committed = true
                    try? fm.removeItem(at: backupURL)
                } catch {
                    try? fm.moveItem(at: backupURL, to: target)
                    throw StagingError(failure: .draftWriteFailed,
                                       message: error.localizedDescription)
                }
            } else {
                do {
                    try fm.moveItem(at: temp, to: target)
                    committed = true
                } catch {
                    throw StagingError(failure: .draftWriteFailed,
                                       message: error.localizedDescription)
                }
            }
            return StructuredSaveOutcome(ok: true, bytes: totalBytes,
                                         layers: manifest.layers.count, code: nil,
                                         message: nil, path: target.path)
        } catch let staging as StagingError {
            return failure(staging.failure, staging.message, path: target.path)
        } catch {
            return failure(.draftWriteFailed, error.localizedDescription,
                           path: target.path)
        }
    }

    private static func failure(_ failure: Failure, _ message: String,
                                path: String) -> StructuredSaveOutcome {
        StructuredSaveOutcome(ok: false, bytes: 0, layers: 0,
                              code: failure.rawValue, message: message, path: path)
    }

    private static func writeAsset(_ image: CGImage, layerID: UUID, fileName: String,
                                   to url: URL) throws -> LayerAsset {
        do {
            try ImageTransforms.save(image, to: url, options: .default,
                                     sourceProperties: nil)
        } catch {
            throw StagingError(failure: .draftWriteFailed,
                               message: "encode \(fileName): \(error.localizedDescription)")
        }
        guard let data = try? Data(contentsOf: url) else {
            throw StagingError(failure: .draftWriteFailed,
                               message: "readback \(fileName) failed")
        }
        if data.count > Core.maxFileBytes {
            throw StagingError(failure: .draftTooLarge,
                               message: "\(fileName) exceeds single-file limit")
        }
        guard !data.isEmpty, data.count <= Core.maxFileBytes else {
            throw StagingError(failure: .draftInvalid,
                               message: "\(fileName) is empty or invalid")
        }
        guard isValidPNGData(data) else {
            throw StagingError(failure: .draftInvalid,
                               message: "\(fileName) is not a valid PNG")
        }
        return LayerAsset(layerID: layerID, fileName: fileName, bytes: data.count,
                          sha256: Core.sha256Hex(data))
    }

    // MARK: - 结构化读取/回退选择

    private enum StructuredInspection {
        case missing
        case valid(Envelope, Int)
        case invalid(Failure, String)
    }

    private enum StructuredLoad {
        case missing
        case loaded(StructuredDraft)
        case invalid(Failure, String)
    }

    private static func inspectStructured(for sourceKey: String) -> StructuredInspection {
        let fm = FileManager.default
        let target = structuredDirectory(for: sourceKey)
        if isSymlink(target) {
            return .invalid(.draftInvalid, "structured draft is a symlink")
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: target.path, isDirectory: &isDir) else {
            return .missing
        }
        guard isDir.boolValue else {
            return .invalid(.draftInvalid, "structured draft is not a directory")
        }
        let jsonURL = target.appendingPathComponent(Core.manifestFileName)
        if isSymlink(jsonURL) {
            return .invalid(.draftInvalid, "draft.json is a symlink")
        }
        guard isRegularFile(jsonURL) else {
            return .invalid(.draftInvalid, "draft.json is missing")
        }
        guard let jsonSize = fileSize(jsonURL) else {
            return .invalid(.draftInvalid, "draft.json is unreadable")
        }
        if jsonSize > Core.maxDraftBytes {
            return .invalid(.draftTooLarge, "draft.json exceeds draft byte limit")
        }
        guard let jsonData = try? Data(contentsOf: jsonURL) else {
            return .invalid(.draftInvalid, "draft.json is unreadable")
        }
        if jsonData.count > Core.maxDraftBytes {
            return .invalid(.draftTooLarge, "draft.json exceeds draft byte limit")
        }
        guard let envelope = try? Core.decodeEnvelope(jsonData) else {
            return .invalid(.draftInvalid, "draft.json cannot be decoded")
        }
        if let validationFailure = Core.validate(
            envelope, manifestBytes: jsonData.count, expectedSourceKey: sourceKey) {
            return .invalid(validationFailure, validationFailure.message)
        }
        let scanResult = scanDirectory(target)
        let files: [String: Int]
        switch scanResult {
        case .success(let scanned): files = scanned
        case .failure(let failure):
            return .invalid(failure, "structured draft scan failed")
        }
        var expected: Set<String> = [Core.manifestFileName]
        for asset in envelope.bitmaps + envelope.masks {
            expected.insert(asset.fileName)
        }
        if Set(files.keys) != expected {
            return .invalid(.draftInvalid, "draft file set mismatch")
        }
        var totalBytes = jsonData.count
        for asset in envelope.bitmaps + envelope.masks {
            guard let size = files[asset.fileName], size == asset.bytes else {
                return .invalid(.draftInvalid, "asset size mismatch: \(asset.fileName)")
            }
            if size > Core.maxFileBytes {
                return .invalid(.draftTooLarge, "asset exceeds single-file limit")
            }
            let assetURL = target.appendingPathComponent(asset.fileName)
            if isSymlink(assetURL) || !isRegularFile(assetURL) {
                return .invalid(.draftInvalid, "asset is not a regular file")
            }
            guard let data = try? Data(contentsOf: assetURL) else {
                return .invalid(.draftInvalid, "asset is unreadable")
            }
            guard data.count == size, Core.sha256Hex(data) == asset.sha256 else {
                return .invalid(.draftInvalid, "asset hash mismatch: \(asset.fileName)")
            }
            guard isValidPNGData(data) else {
                return .invalid(.draftInvalid, "asset is not a valid PNG")
            }
            totalBytes += size
            if totalBytes > Core.maxDraftBytes {
                return .invalid(.draftTooLarge, "draft exceeds total byte limit")
            }
        }
        return .valid(envelope, totalBytes)
    }

    private static func loadStructured(for sourceKey: String) -> StructuredLoad {
        switch inspectStructured(for: sourceKey) {
        case .missing:
            return .missing
        case .invalid(let failure, let message):
            return .invalid(failure, message)
        case .valid(let envelope, let totalBytes):
            let target = structuredDirectory(for: sourceKey)
            var bitmaps: [UUID: CGImage] = [:]
            var masks: [UUID: CGImage] = [:]
            for asset in envelope.bitmaps {
                guard let image = ImageTransforms.load(
                    from: target.appendingPathComponent(asset.fileName)) else {
                    return .invalid(.draftInvalid,
                                    "bitmap decode failed: \(asset.fileName)")
                }
                bitmaps[asset.layerID] = image
            }
            for asset in envelope.masks {
                guard let mask = ImageTransforms.load(
                    from: target.appendingPathComponent(asset.fileName)) else {
                    return .invalid(.draftInvalid,
                                    "mask decode failed: \(asset.fileName)")
                }
                masks[asset.layerID] = mask
            }
            return .loaded(StructuredDraft(envelope: envelope, bitmaps: bitmaps,
                                           masks: masks, totalBytes: totalBytes))
        }
    }

    /// 恢复选择：有效结构化优先；无/坏/超限则回退旧像素草稿（带提示码），
    /// 两者均无返回 `.none(code:)`；绝不删除损坏的结构化目录。
    static func loadDraft(for sourceKey: String) -> DraftLoad {
        var structuredFailure: Failure?
        switch loadStructured(for: sourceKey) {
        case .loaded(let draft):
            return .structured(draft)
        case .missing:
            break
        case .invalid(let failure, _):
            structuredFailure = failure
        }
        if let image = load(for: sourceKey) {
            return .legacy(image, code: Failure.draftFallbackPixel.rawValue)
        }
        return .none(code: structuredFailure?.rawValue)
    }

    /// 草稿状态（校验结构化目录同时不整图解码；只记录结构化错误码与回退提示）。
    static func status(for sourceKey: String) -> Status {
        let inspection = inspectStructured(for: sourceKey)
        let structuredPresent = structuredExists(for: sourceKey)
        let legacyPresent = exists(for: sourceKey)
        var structuredValid = false
        var structuredLayers = 0
        var structuredBytes = 0
        var structuredDate: Date?
        var structuredCode: String?
        switch inspection {
        case .missing:
            break
        case .valid(let envelope, let totalBytes):
            structuredValid = true
            structuredLayers = envelope.manifest.layers.count
            structuredBytes = totalBytes
            structuredDate = envelope.savedAt
        case .invalid(let failure, _):
            structuredCode = failure.rawValue
        }
        let selection = Core.preferStructuredIfValid(
            structuredValid: structuredValid, legacyExists: legacyPresent)
        let legacyURL = url(for: sourceKey)
        let legacyBytes = legacyPresent ? (fileSize(legacyURL) ?? 0) : 0
        let structuredURL = structuredDirectory(for: sourceKey)
        let modified: Date?
        if structuredValid {
            modified = structuredDate ?? modificationDate(structuredURL)
        } else if legacyPresent {
            modified = Self.modified(for: sourceKey)
        } else {
            modified = modificationDate(structuredURL)
        }
        let path: String
        if legacyPresent {
            path = legacyURL.path
        } else if structuredPresent || structuredValid {
            path = structuredURL.path
        } else {
            path = legacyURL.path
        }
        let layers = structuredValid ? structuredLayers : (legacyPresent ? 1 : 0)
        let bytes = structuredValid ? structuredBytes : legacyBytes
        let notice: String? = selection.kind == .pixel
            ? Failure.draftFallbackPixel.rawValue : nil
        return Status(
            exists: structuredValid || legacyPresent,
            structured: structuredValid,
            legacy: legacyPresent,
            layers: layers,
            bytes: bytes,
            kind: selection.kind.rawValue,
            path: path,
            structuredPath: structuredURL.path,
            legacyPath: legacyURL.path,
            structuredExists: structuredPresent,
            modified: modified,
            code: structuredCode,
            notice: notice)
    }

    /// 旧全局 `"untitled"` 像素草稿的一次性迁移：只在新会话 key 完全没有草稿时
    /// 使用；写入新 key 的旧像素草稿并移除全局旧文件，避免跨未命名会话重复恢复。
    static func migrateLegacyUntitled(to sourceKey: String) -> CGImage? {
        guard sourceKey != "untitled", let image = load(for: "untitled") else {
            return nil
        }
        if save(image, for: sourceKey) {
            removeLegacy(for: "untitled")
        }
        return image
    }

    // MARK: - 文件系统辅助

    private struct StagingError: Error {
        var failure: Failure
        var message: String
    }

    private static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink
            == true
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let type = attrs[.type] as? FileAttributeType else { return false }
        return type == .typeRegular
    }

    private static func fileSize(_ url: URL) -> Int? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }

    private static func modificationDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate]
            as? Date
    }

    private static var pngMagic: Data {
        Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }

    private static func isValidPNGData(_ data: Data) -> Bool {
        guard data.count >= 8, Data(data.prefix(8)) == pngMagic,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return false
        }
        return CGImageSourceGetCount(source) > 0
    }

    private static func scanDirectory(_ root: URL) -> Result<[String: Int], Failure> {
        let fm = FileManager.default
        guard !isSymlink(root) else { return .failure(.draftInvalid) }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey,
                                     .isDirectoryKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                             options: []) else {
            return .failure(.draftInvalid)
        }
        let base = root.standardizedFileURL.path
        var files: [String: Int] = [:]
        for case let url as URL in enumerator {
            if isSymlink(url) { return .failure(.draftInvalid) }
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(base + "/") else { return .failure(.draftInvalid) }
            let relative = String(path.dropFirst(base.count + 1))
            guard Core.isSafeRelativePath(relative) else { return .failure(.draftInvalid) }
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true { return .failure(.draftInvalid) }
            if values?.isDirectory == true {
                guard relative == Core.layersDirectoryName
                    || relative == Core.masksDirectoryName else {
                    return .failure(.draftInvalid)
                }
                continue
            }
            guard values?.isRegularFile == true else { return .failure(.draftInvalid) }
            files[relative] = values?.fileSize ?? 0
        }
        return .success(files)
    }
}
