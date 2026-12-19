import CryptoKit
import Foundation

/// 结构化崩溃草稿纯逻辑（v0.9.45 I-16，Foundation-only 进 harness）。
///
/// 只描述 `draft.json` envelope、图层位图/蒙版资产清单、canonical hash、校验与
/// 路径安全、旧 FNV 像素草稿键；不读写文件、不接触 `CGImage`（IO 在
/// `ImageEditorDraft.swift`，恢复/快照在 `ImageEditorSession.swift`）。
///
/// 目录布局：`StorageRoot/ImageEditorDrafts/<hash>.draft/`
///   draft.json
///   layers/<uuid>.png
///   masks/<uuid>.png
/// 旧像素草稿仍是 `ImageEditorDrafts/<hash>.png`（同一 FNV-1a 64 位键），
/// 结构化缺失/损坏/超限时回退读取，绝不阻止编辑或删除损坏草稿。
nonisolated enum ImageEditorDraftCore {
    static let currentVersion = 1
    static let maxSourceKeyLength = 4096
    /// D8 明确上限 120 层；工程模型没有统一图层上限（OpenRasterCore.maxLayers=100
    /// 只用于 OpenRaster 导入），草稿 envelope 在这里做硬上限，防止异常 manifest
    /// 在恢复时撑爆内存/解码。
    static let maxLayers = 120
    /// 单文件与总字节沿用工程/智能对象限额（LayerSourceCore）。
    static let maxFileBytes = LayerSourceCore.maxObjectBytes
    static let maxDraftBytes = LayerSourceCore.maxProjectBytes
    static let directoryName = "ImageEditorDrafts"
    static let structuredExtension = ".draft"
    static let manifestFileName = "draft.json"
    static let layersDirectoryName = "layers"
    static let masksDirectoryName = "masks"
    static let legacyExtension = "png"

    enum Failure: String, Error, Equatable, Sendable {
        case draftInvalid = "draft-invalid"
        case draftTooLarge = "draft-too-large"
        case draftFallbackPixel = "draft-fallback-pixel"
        case draftWriteFailed = "draft-write-failed"

        var code: String { rawValue }

        var message: String {
            switch self {
            case .draftInvalid: return "structured draft is invalid"
            case .draftTooLarge: return "structured draft exceeds size or layer limits"
            case .draftFallbackPixel: return "recovered flattened pixel draft instead"
            case .draftWriteFailed: return "draft could not be written"
            }
        }
    }

    enum DraftKind: String, Equatable, Sendable {
        case structured
        case pixel
        case none
    }

    struct Selection: Equatable, Sendable {
        var kind: DraftKind
        var code: String?

        init(kind: DraftKind, code: String? = nil) {
            self.kind = kind
            self.code = code
        }
    }

    /// 图层位图/蒙版的独立文件登记（JSON 只放元数据，位图单独落 PNG）。
    struct LayerAsset: Codable, Equatable, Sendable {
        var layerID: UUID
        var fileName: String
        var bytes: Int
        var sha256: String

        init(layerID: UUID, fileName: String, bytes: Int, sha256: String) {
            self.layerID = layerID
            self.fileName = fileName
            self.bytes = bytes
            self.sha256 = sha256
        }

        static func bitmap(layerID: UUID, bytes: Int, sha256: String) -> LayerAsset {
            LayerAsset(layerID: layerID,
                       fileName: ImageEditorDraftCore.layerFileName(for: layerID),
                       bytes: bytes, sha256: sha256)
        }

        static func mask(layerID: UUID, bytes: Int, sha256: String) -> LayerAsset {
            LayerAsset(layerID: layerID,
                       fileName: ImageEditorDraftCore.maskFileName(for: layerID),
                       bytes: bytes, sha256: sha256)
        }
    }

    /// 草稿清单：manifest 原样保留图层/组/文字/形状/调整/滤镜/裁切字段；
    /// 位图/蒙版只列资产，不编码进 JSON。
    struct Envelope: Codable, Equatable, Sendable {
        var version: Int
        var sourceKey: String
        var savedAt: Date
        var manifest: ImageEditorProjectManifest
        var bitmaps: [LayerAsset]
        var masks: [LayerAsset]
        var contentHash: String?

        init(version: Int = ImageEditorDraftCore.currentVersion,
             sourceKey: String,
             savedAt: Date = Date(),
             manifest: ImageEditorProjectManifest,
             bitmaps: [LayerAsset] = [],
             masks: [LayerAsset] = [],
             contentHash: String? = nil) {
            self.version = version
            self.sourceKey = sourceKey
            self.savedAt = savedAt
            self.manifest = manifest
            self.bitmaps = bitmaps
            self.masks = masks
            self.contentHash = contentHash
        }
    }

    // MARK: - 旧像素草稿键（FNV-1a 64 位，沿用 v0.8.46 迭代 15b 的写法）

    /// 与原 `ImageEditorDraft.url(for:)` 逐字节一致：旧 `<hash>.png` 与新
    /// `<hash>.draft/` 目录共用同一键，升级后仍能找回旧像素草稿。
    static func draftHash(for sourceKey: String) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in sourceKey.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return String(format: "%016llx", hash)
    }

    static func legacyFileName(for sourceKey: String) -> String {
        draftHash(for: sourceKey) + "." + legacyExtension
    }

    static func structuredDirectoryName(for sourceKey: String) -> String {
        draftHash(for: sourceKey) + structuredExtension
    }

    // MARK: - 路径安全

    /// 仅接受相对路径；拒绝绝对路径、反斜杠、NUL、空组件与 `.`/`..` 组件。
    static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/"),
              !path.contains("\\"), !path.contains("\0") else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return false }
        for part in parts where part.isEmpty || part == "." || part == ".." {
            return false
        }
        return true
    }

    static func layerFileName(for layerID: UUID) -> String {
        "\(layersDirectoryName)/\(layerID.uuidString).png"
    }

    static func maskFileName(for layerID: UUID) -> String {
        "\(masksDirectoryName)/\(layerID.uuidString).png"
    }

    // MARK: - 哈希

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ string: String) -> String {
        sha256Hex(Data(string.utf8))
    }

    static func isValidSHA256(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy { $0.isHexDigit }
    }

    private static func canonicalEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    /// canonical hash = SHA-256(排序键 JSON，排除 contentHash)。资产清单里的
    /// bytes/sha256 已在 envelope 中，因此文件哈希一并被覆盖。
    static func canonicalHash(for envelope: Envelope) throws -> String {
        var copy = envelope
        copy.contentHash = nil
        let data = try canonicalEncoder().encode(copy)
        return sha256Hex(data)
    }

    /// 写入全量 contentHash 的副本；canonicalHash 不受 contentHash 本身影响。
    static func seal(_ envelope: Envelope) throws -> Envelope {
        var copy = envelope
        copy.contentHash = try canonicalHash(for: envelope)
        return copy
    }

    // MARK: - 校验

    static func validate(manifest: ImageEditorProjectManifest) -> Failure? {
        if manifest.layers.count > maxLayers { return .draftTooLarge }
        if ImageProjectSaveCore.validateManifest(manifest) != nil { return .draftInvalid }
        return nil
    }

    /// 校验 envelope 结构与资产清单（不读文件）。`manifestBytes` 是磁盘上
    /// draft.json 的字节数（计入总字节上限）；`expectedSourceKey` 用于防止把
    /// 其它文档的草稿目录错配到当前会话。
    ///
    /// 通过返回 nil；失败返回 `.draftInvalid` / `.draftTooLarge`。
    static func validate(_ envelope: Envelope,
                         manifestBytes: Int = 0,
                         expectedSourceKey: String? = nil) -> Failure? {
        guard envelope.version == currentVersion else { return .draftInvalid }
        guard !envelope.sourceKey.isEmpty,
              envelope.sourceKey.utf8.count <= maxSourceKeyLength else { return .draftInvalid }
        if let expectedSourceKey, expectedSourceKey != envelope.sourceKey {
            return .draftInvalid
        }
        if let failure = validate(manifest: envelope.manifest) { return failure }
        let layers = envelope.manifest.layers
        if layers.count > maxLayers { return .draftTooLarge }
        if layers.contains(where: { $0.isAdjustment && $0.hasBitmap }) {
            return .draftInvalid
        }
        let expectedBitmapIDs = layers.filter { $0.hasBitmap && !$0.isAdjustment }.map(\.id)
        let expectedMaskIDs = layers.filter(\.hasMask).map(\.id)
        if let failure = validateAssets(envelope.bitmaps, expectedIDs: expectedBitmapIDs,
                                        kind: .bitmap) {
            return failure
        }
        if let failure = validateAssets(envelope.masks, expectedIDs: expectedMaskIDs,
                                        kind: .mask) {
            return failure
        }
        let assetBytes = totalAssetBytes(envelope)
        if manifestBytes < 0 || assetBytes > maxDraftBytes
            || manifestBytes > maxDraftBytes - assetBytes {
            return .draftTooLarge
        }
        if let hash = envelope.contentHash {
            guard isValidSHA256(hash), let computed = try? canonicalHash(for: envelope),
                  hash == computed else { return .draftInvalid }
        }
        return nil
    }

    private enum AssetKind {
        case bitmap
        case mask
    }

    private static func validateAssets(_ assets: [LayerAsset], expectedIDs: [UUID],
                                       kind: AssetKind) -> Failure? {
        let expectedSet = Set(expectedIDs)
        guard expectedSet.count == expectedIDs.count else { return .draftInvalid }
        var seenIDs = Set<UUID>()
        var seenFiles = Set<String>()
        for asset in assets {
            guard expectedSet.contains(asset.layerID) else { return .draftInvalid }
            guard seenIDs.insert(asset.layerID).inserted else { return .draftInvalid }
            let expectedName: String
            switch kind {
            case .bitmap: expectedName = layerFileName(for: asset.layerID)
            case .mask: expectedName = maskFileName(for: asset.layerID)
            }
            guard asset.fileName == expectedName,
                  isSafeRelativePath(asset.fileName) else { return .draftInvalid }
            guard seenFiles.insert(asset.fileName).inserted else { return .draftInvalid }
            guard asset.bytes > 0 else { return .draftInvalid }
            if asset.bytes > maxFileBytes { return .draftTooLarge }
            guard isValidSHA256(asset.sha256) else { return .draftInvalid }
        }
        guard seenIDs == expectedSet else { return .draftInvalid }
        return nil
    }

    // MARK: - 派生辅助

    static func totalAssetBytes(_ envelope: Envelope) -> Int {
        envelope.bitmaps.reduce(0) { $0 + $1.bytes }
            + envelope.masks.reduce(0) { $0 + $1.bytes }
    }

    static func bitmapIDs(for manifest: ImageEditorProjectManifest) -> [UUID] {
        manifest.layers.filter { $0.hasBitmap && !$0.isAdjustment }.map(\.id)
    }

    static func maskIDs(for manifest: ImageEditorProjectManifest) -> [UUID] {
        manifest.layers.filter(\.hasMask).map(\.id)
    }

    /// 选择恢复来源：有效结构化优先；否则旧像素（带 fallback 提示码）；都无则 none。
    /// Service 只在结构化缺失/损坏/超限时走到这里，且从不删除损坏的结构化目录。
    static func preferStructuredIfValid(structuredValid: Bool,
                                        legacyExists: Bool) -> Selection {
        if structuredValid { return Selection(kind: .structured, code: nil) }
        if legacyExists {
            return Selection(kind: .pixel, code: Failure.draftFallbackPixel.rawValue)
        }
        return Selection(kind: .none, code: nil)
    }

    static func decodeEnvelope(_ data: Data) throws -> Envelope {
        try JSONDecoder().decode(Envelope.self, from: data)
    }

    static func encodeEnvelope(_ envelope: Envelope) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(envelope)
    }
}

// MARK: - 宽松解码（可选字段默认值；旧/部分草稿缺键不整份拒绝，交给 validate 判定）

nonisolated extension ImageEditorDraftCore.Envelope {
    init(from decoder: Decoder) throws {
        let raw = try decoder.container(keyedBy: AnyCodingKey.self)
        func string(_ key: String, _ fallback: String) -> String {
            ((try? raw.decodeIfPresent(String.self, forKey: AnyCodingKey(key))) ?? nil)
                ?? fallback
        }
        version = ((try? raw.decodeIfPresent(Int.self, forKey: AnyCodingKey("version"))) ?? nil)
            ?? 0
        sourceKey = string("sourceKey", "")
        savedAt = ((try? raw.decodeIfPresent(Date.self, forKey: AnyCodingKey("savedAt"))) ?? nil)
            ?? Date(timeIntervalSince1970: 0)
        manifest = try raw.decode(ImageEditorProjectManifest.self,
                                  forKey: AnyCodingKey("manifest"))
        bitmaps = ((try? raw.decodeIfPresent(
            [ImageEditorDraftCore.LayerAsset].self, forKey: AnyCodingKey("bitmaps"))) ?? nil)
            ?? []
        masks = ((try? raw.decodeIfPresent(
            [ImageEditorDraftCore.LayerAsset].self, forKey: AnyCodingKey("masks"))) ?? nil)
            ?? []
        contentHash = (try? raw.decodeIfPresent(
            String.self, forKey: AnyCodingKey("contentHash"))) ?? nil
    }
}
