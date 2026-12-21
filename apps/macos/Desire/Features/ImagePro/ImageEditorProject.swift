import CoreGraphics
import Foundation

/// `.desimage` 工程清单（v0.8.85 批 2 件 11a）：**纯数据**，Foundation-only
/// 进 harness。包结构（目录）：
///
///   <name>.desimage/
///     manifest.json           ← 本清单（版本/画布/格式/图层/组）
///     layers/<uuid>.png       ← 每个有像素的图层（保留文档位深与 ICC）
///     masks/<uuid>.png        ← 图层蒙版（灰度）
///
/// 规矩：版本字段只接受 ≤ currentVersion（未来版本明确拒绝，不猜）；
/// 位图不进 JSON——10MB 级位图塞 JSON 既慢又毁 diff。
nonisolated struct ImageEditorProjectManifest: Codable, Equatable, Sendable {
    static let currentVersion = 1
    static let packageExtension = "desimage"

    var version: Int = ImageEditorProjectManifest.currentVersion
    var canvasWidth: Double
    var canvasHeight: Double
    /// 非破坏裁剪（v0.9.22 ⑥-1）：内容坐标；四项全空 = 全图。旧工程缺键安全。
    var cropX: Double? = nil
    var cropY: Double? = nil
    var cropWidth: Double? = nil
    var cropHeight: Double? = nil
    var workingSpace: String = "sRGB"
    var bitDepth: Int = 8
    var sourceProfileName: String?
    var activeLayerID: UUID
    var layers: [LayerRecord]
    var groups: [GroupRecord]
    /// 帧序列 / 逐帧延时（v0.9.46 I-17）：Optional；旧工程缺键 = nil，无帧项目不写键。
    var frameSequence: [UUID]? = nil
    var frameDelays: [Double]? = nil

    nonisolated struct LayerRecord: Codable, Equatable, Sendable {
        var id: UUID
        var name: String
        var visible: Bool = true
        var opacity: Double = 1
        var fillOpacity: Double = 1
        var blend: String = "normal"
        var offsetX: Double = 0
        var offsetY: Double = 0
        var scale: Double = 1
        var rotation: Double = 0
        var skewX: Double = 0
        var skewY: Double = 0
        var locked: Bool = false
        var isAdjustment: Bool = false
        var hasMask: Bool = false
        var maskInverted: Bool = false
        /// 矢量路径蒙版（v0.9.18 ⑥-1）；旧工程缺键 = nil。
        var vectorMask: VectorMaskCore.Mask? = nil
        var groupID: UUID?
        var textSpec: ImageTextSpec?
        var shapeSpec: ImageShapeSpec?
        var adjust: ImageAdjustParams?
        var filter: String?
        /// 专业滤镜栈（v0.9.19 ⑥-1；旧工程只有单值 `proFilter` 键）。
        var proFilters: [ImageProFilter]?
        var style: ImageLayerStyle?
        /// 剪贴蒙版（v0.9.6 件 ⑥）：true = 用同组下方可见像素层的 alpha。
        var clipsToLayerBelow: Bool? = nil
        /// 该层是否有像素文件（调整图层没有）。
        var hasBitmap: Bool = true
        /// 智能对象来源（v0.9.13 ⑥-2）：嵌入 PNG；旧工程缺键 = 普通位图。
        var source: LayerSource? = nil
        /// PSD 调整层参数（v0.9.16 ⑥-1）；旧工程缺键 = nil。
        var psdAdjustment: PSDAdjustmentCore.Adjustment? = nil
    }

    nonisolated struct GroupRecord: Codable, Equatable, Sendable {
        var id: UUID
        var name: String
        var collapsed: Bool = false
        var visible: Bool = true
    }

    /// 非破坏裁剪矩形（四项齐全且有效才返回）。
    var cropRect: CGRect? {
        guard let cropX, let cropY, let cropWidth, let cropHeight,
              cropWidth >= 1, cropHeight >= 1 else { return nil }
        return CGRect(x: cropX, y: cropY, width: cropWidth, height: cropHeight)
    }

    /// 校验：版本过新 / 空图层 / 画布非法 → 错误文案；nil = 可打开。
    func validationError() -> String? {
        guard version <= Self.currentVersion else {
            return "Project format v\(version) is newer than this app supports (v\(Self.currentVersion))."
        }
        guard version >= 1 else { return "Invalid project version." }
        guard canvasWidth >= 1, canvasHeight >= 1 else { return "Invalid canvas size." }
        guard layers.isEmpty == false else { return "Project has no layers." }
        guard layers.contains(where: { $0.id == activeLayerID }) else {
            return "Active layer is missing from the project."
        }
        return nil
    }

    /// 图层位图/蒙版在包内的相对路径。
    nonisolated enum FileLayout {
        static let manifest = "manifest.json"
        static func layer(_ id: UUID) -> String { "layers/\(id.uuidString).png" }
        static func mask(_ id: UUID) -> String { "masks/\(id.uuidString).png" }
    }
}

// MARK: - 宽松解码（前向兼容）
//
// 工程由本应用写出、字段齐全；但**旧工程缺新字段**（v2 读 v1）必须可解：
// 合成 Codable 缺键即抛（同 ImageAdjustParams 的教训）。解码放 extension
// 里，不压制 memberwise init。

nonisolated extension ImageEditorProjectManifest {
    init(from decoder: Decoder) throws {
        let raw = try decoder.container(keyedBy: AnyCodingKey.self)
        func double(_ key: String, _ fallback: Double) -> Double {
            ((try? raw.decodeIfPresent(Double.self, forKey: AnyCodingKey(key))) ?? nil)
                ?? fallback
        }
        func string(_ key: String, _ fallback: String) -> String {
            ((try? raw.decodeIfPresent(String.self, forKey: AnyCodingKey(key))) ?? nil)
                ?? fallback
        }
        version = ((try? raw.decodeIfPresent(Int.self, forKey: AnyCodingKey("version"))) ?? nil)
            ?? Self.currentVersion
        canvasWidth = double("canvasWidth", 0)
        canvasHeight = double("canvasHeight", 0)
        cropX = (try? raw.decodeIfPresent(Double.self, forKey: AnyCodingKey("cropX"))) ?? nil
        cropY = (try? raw.decodeIfPresent(Double.self, forKey: AnyCodingKey("cropY"))) ?? nil
        cropWidth = (try? raw.decodeIfPresent(Double.self, forKey: AnyCodingKey("cropWidth"))) ?? nil
        cropHeight = (try? raw.decodeIfPresent(Double.self, forKey: AnyCodingKey("cropHeight"))) ?? nil
        workingSpace = string("workingSpace", "sRGB")
        bitDepth = ((try? raw.decodeIfPresent(Int.self, forKey: AnyCodingKey("bitDepth"))) ?? nil)
            ?? 8
        sourceProfileName = (try? raw.decodeIfPresent(
            String.self, forKey: AnyCodingKey("sourceProfileName"))) ?? nil
        activeLayerID = ((try? raw.decodeIfPresent(
            UUID.self, forKey: AnyCodingKey("activeLayerID"))) ?? nil) ?? UUID()
        layers = ((try? raw.decodeIfPresent(
            [LayerRecord].self, forKey: AnyCodingKey("layers"))) ?? nil) ?? []
        groups = ((try? raw.decodeIfPresent(
            [GroupRecord].self, forKey: AnyCodingKey("groups"))) ?? nil) ?? []
        frameSequence = (try? raw.decodeIfPresent(
            [UUID].self, forKey: AnyCodingKey("frameSequence"))) ?? nil
        frameDelays = (try? raw.decodeIfPresent(
            [Double].self, forKey: AnyCodingKey("frameDelays"))) ?? nil
    }

    /// 显式编码（v0.9.46 I-17）：nil 的可选字段不写键（旧项目/无帧项目字节不新增键），
    /// 避免合成行为差异。
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyCodingKey.self)
        try c.encode(version, forKey: AnyCodingKey("version"))
        try c.encode(canvasWidth, forKey: AnyCodingKey("canvasWidth"))
        try c.encode(canvasHeight, forKey: AnyCodingKey("canvasHeight"))
        try c.encodeIfPresent(cropX, forKey: AnyCodingKey("cropX"))
        try c.encodeIfPresent(cropY, forKey: AnyCodingKey("cropY"))
        try c.encodeIfPresent(cropWidth, forKey: AnyCodingKey("cropWidth"))
        try c.encodeIfPresent(cropHeight, forKey: AnyCodingKey("cropHeight"))
        try c.encode(workingSpace, forKey: AnyCodingKey("workingSpace"))
        try c.encode(bitDepth, forKey: AnyCodingKey("bitDepth"))
        try c.encodeIfPresent(sourceProfileName, forKey: AnyCodingKey("sourceProfileName"))
        try c.encode(activeLayerID, forKey: AnyCodingKey("activeLayerID"))
        try c.encode(layers, forKey: AnyCodingKey("layers"))
        try c.encode(groups, forKey: AnyCodingKey("groups"))
        try c.encodeIfPresent(frameSequence, forKey: AnyCodingKey("frameSequence"))
        try c.encodeIfPresent(frameDelays, forKey: AnyCodingKey("frameDelays"))
    }
}

nonisolated extension ImageEditorProjectManifest.LayerRecord {
    init(from decoder: Decoder) throws {
        let raw = try decoder.container(keyedBy: AnyCodingKey.self)
        func double(_ key: String, _ fallback: Double) -> Double {
            ((try? raw.decodeIfPresent(Double.self, forKey: AnyCodingKey(key))) ?? nil)
                ?? fallback
        }
        func bool(_ key: String, _ fallback: Bool) -> Bool {
            ((try? raw.decodeIfPresent(Bool.self, forKey: AnyCodingKey(key))) ?? nil)
                ?? fallback
        }
        id = ((try? raw.decodeIfPresent(UUID.self, forKey: AnyCodingKey("id"))) ?? nil) ?? UUID()
        name = ((try? raw.decodeIfPresent(String.self, forKey: AnyCodingKey("name"))) ?? nil)
            ?? "Layer"
        visible = bool("visible", true)
        opacity = double("opacity", 1)
        fillOpacity = double("fillOpacity", 1)
        blend = ((try? raw.decodeIfPresent(String.self, forKey: AnyCodingKey("blend"))) ?? nil)
            ?? "normal"
        offsetX = double("offsetX", 0)
        offsetY = double("offsetY", 0)
        scale = double("scale", 1)
        rotation = double("rotation", 0)
        skewX = double("skewX", 0)
        skewY = double("skewY", 0)
        locked = bool("locked", false)
        isAdjustment = bool("isAdjustment", false)
        hasMask = bool("hasMask", false)
        maskInverted = bool("maskInverted", false)
        groupID = (try? raw.decodeIfPresent(UUID.self, forKey: AnyCodingKey("groupID"))) ?? nil
        textSpec = (try? raw.decodeIfPresent(
            ImageTextSpec.self, forKey: AnyCodingKey("textSpec"))) ?? nil
        shapeSpec = (try? raw.decodeIfPresent(
            ImageShapeSpec.self, forKey: AnyCodingKey("shapeSpec"))) ?? nil
        adjust = (try? raw.decodeIfPresent(
            ImageAdjustParams.self, forKey: AnyCodingKey("adjust"))) ?? nil
        filter = (try? raw.decodeIfPresent(String.self, forKey: AnyCodingKey("filter"))) ?? nil
        proFilters = (try? raw.decodeIfPresent(
            [ImageProFilter].self, forKey: AnyCodingKey("proFilters"))) ?? nil
        if proFilters == nil {
            proFilters = FilterStackCore.stack(legacy: (try? raw.decodeIfPresent(
                ImageProFilter.self, forKey: AnyCodingKey("proFilter"))) ?? nil)
        }
        style = (try? raw.decodeIfPresent(
            ImageLayerStyle.self, forKey: AnyCodingKey("style"))) ?? nil
        clipsToLayerBelow = bool("clipsToLayerBelow", false) ? true : nil
        hasBitmap = bool("hasBitmap", !isAdjustment)
        source = (try? raw.decodeIfPresent(
            LayerSource.self, forKey: AnyCodingKey("source"))) ?? nil
        // v0.9.34 I-03：这两项早已写出但读取漏解，重开后丢失。
        vectorMask = (try? raw.decodeIfPresent(
            VectorMaskCore.Mask.self, forKey: AnyCodingKey("vectorMask"))) ?? nil
        psdAdjustment = (try? raw.decodeIfPresent(
            PSDAdjustmentCore.Adjustment.self, forKey: AnyCodingKey("psdAdjustment"))) ?? nil
    }
}

nonisolated extension ImageEditorProjectManifest.GroupRecord {
    init(from decoder: Decoder) throws {
        let raw = try decoder.container(keyedBy: AnyCodingKey.self)
        id = ((try? raw.decodeIfPresent(UUID.self, forKey: AnyCodingKey("id"))) ?? nil) ?? UUID()
        name = ((try? raw.decodeIfPresent(String.self, forKey: AnyCodingKey("name"))) ?? nil)
            ?? "Group"
        collapsed = ((try? raw.decodeIfPresent(Bool.self, forKey: AnyCodingKey("collapsed")))
            ?? nil) ?? false
        visible = ((try? raw.decodeIfPresent(Bool.self, forKey: AnyCodingKey("visible")))
            ?? nil) ?? true
    }
}

