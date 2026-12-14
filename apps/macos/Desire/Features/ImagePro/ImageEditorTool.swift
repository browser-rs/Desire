import CoreGraphics
import Foundation

/// 工具集（v0.8.46 重写，对齐 Photoshop 的最小可用集）。
nonisolated enum ImageEditorTool: String, CaseIterable, Sendable {
    case move
    case marquee      // 矩形/椭圆选框
    case lasso
    case wand
    case crop
    case perspective  // 四角透视校正（v0.9.5 件 6-1）
    case brush
    case eraser
    case text
    case shape
    case retouch
    case liquify     // 液化变形（v0.8.54 批 7）
    case gradient
    case eyedropper
    case hand
    case zoom

    var hotKey: String? {
        switch self {
        case .move: return "v"
        case .marquee: return "m"
        case .lasso: return "l"
        case .wand: return "w"
        case .crop: return "c"
        case .perspective: return nil
        case .brush: return "b"
        case .eraser: return "e"
        case .text: return "t"
        case .shape: return "u"
        case .retouch: return "j"
        case .liquify: return nil
        case .gradient: return "g"
        case .eyedropper: return "i"
        case .hand: return "h"
        case .zoom: return "z"
        }
    }

    var localizedTitle: String {
        switch self {
        case .move: return String(localized: "Move")
        case .marquee: return String(localized: "Marquee")
        case .lasso: return String(localized: "Lasso Tool")
        case .wand: return String(localized: "Magic Wand Tool")
        case .crop: return String(localized: "Crop")
        case .perspective: return String(localized: "Perspective")
        case .brush: return String(localized: "Brush")
        case .eraser: return String(localized: "Eraser")
        case .text: return String(localized: "Text Tool")
        case .shape: return String(localized: "Shape")
        case .retouch: return String(localized: "Retouch")
        case .liquify: return String(localized: "Liquify Tool")
        case .gradient: return String(localized: "Gradient")
        case .eyedropper: return String(localized: "Eyedropper Tool")
        case .hand: return String(localized: "Hand")
        case .zoom: return String(localized: "Zoom")
        }
    }

    var symbol: String {
        switch self {
        case .move: return "arrow.up.and.down.and.arrow.left.and.right"
        case .marquee: return "rectangle.dashed"
        case .lasso: return "lasso"
        case .wand: return "wand.and.stars"
        case .crop: return "crop"
        case .perspective: return "perspective"
        case .brush: return "paintbrush.pointed"
        case .eraser: return "eraser"
        case .text: return "character.textbox"
        case .shape: return "square.on.circle"
        case .retouch: return "bandage"
        case .liquify: return "tornado"
        case .gradient: return "circle.lefthalf.filled"
        case .eyedropper: return "eyedropper"
        case .hand: return "hand.raised"
        case .zoom: return "magnifyingglass"
        }
    }
}

/// 形状工具的子类型。
nonisolated enum ImageEditorShape: String, CaseIterable, Sendable {
    case rectangle, ellipse, line, arrow

    var localizedTitle: String {
        switch self {
        case .rectangle: return String(localized: "Rectangle")
        case .ellipse: return String(localized: "Ellipse")
        case .line: return String(localized: "Line")
        case .arrow: return String(localized: "Arrow")
        }
    }
}

/// 图层混合模式（v0.8.54 扩展到 CG 原生支持的 17 种，按专业编辑器惯例分组）。
/// CGBlendMode 没有 linearBurn/darkerColor/vividLight/pinLight/subtract/divide
/// 等变体——那些需要 CIFilter 级实现，暂不纳入。
/// 图层样式（迭代 9）：投影 / 描边 / 发光，非破坏，合成时应用。
nonisolated struct ImageLayerStyle: Codable, Equatable, Sendable {
    var shadowEnabled = false
    var shadowRadius: Double = 10
    var shadowOpacity: Double = 0.6
    var shadowOffsetX: Double = 0
    var shadowOffsetY: Double = 6
    var shadowColor: String = "#000000"
    var strokeEnabled = false
    var strokeWidth: Double = 2
    var strokeColor: String = "#FFFFFF"
    var glowEnabled = false
    var glowRadius: Double = 14
    var glowOpacity: Double = 0.6
    var glowColor: String = "#FF4245"
    var innerShadowEnabled = false
    var innerShadowRadius: Double = 8
    var innerShadowOpacity: Double = 0.5
    var innerShadowOffsetX: Double = 0
    var innerShadowOffsetY: Double = 2
    var innerShadowColor: String = "#000000"
    var colorOverlayEnabled = false
    var colorOverlayColor: String = "#FF4245"
    var colorOverlayOpacity: Double = 0.5
    var colorOverlayBlend: String = "normal"
    var bevelEnabled = false
    var bevelSize: Double = 6
    var bevelDepth: Double = 3
    var bevelAngle: Double = 45
    var bevelHighlightColor: String = "#FFFFFF"
    var bevelShadowColor: String = "#000000"

    var isActive: Bool {
        shadowEnabled || strokeEnabled || glowEnabled
            || innerShadowEnabled || colorOverlayEnabled || bevelEnabled
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case shadowEnabled, shadowRadius, shadowOpacity, shadowOffsetX, shadowOffsetY, shadowColor
        case strokeEnabled, strokeWidth, strokeColor
        case glowEnabled, glowRadius, glowOpacity, glowColor
        case innerShadowEnabled, innerShadowRadius, innerShadowOpacity
        case innerShadowOffsetX, innerShadowOffsetY, innerShadowColor
        case colorOverlayEnabled, colorOverlayColor, colorOverlayOpacity, colorOverlayBlend
        case bevelEnabled, bevelSize, bevelDepth, bevelAngle
        case bevelHighlightColor, bevelShadowColor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shadowEnabled = try c.decodeIfPresent(Bool.self, forKey: .shadowEnabled) ?? false
        shadowRadius = try c.decodeIfPresent(Double.self, forKey: .shadowRadius) ?? 10
        shadowOpacity = try c.decodeIfPresent(Double.self, forKey: .shadowOpacity) ?? 0.6
        shadowOffsetX = try c.decodeIfPresent(Double.self, forKey: .shadowOffsetX) ?? 0
        shadowOffsetY = try c.decodeIfPresent(Double.self, forKey: .shadowOffsetY) ?? 6
        shadowColor = try c.decodeIfPresent(String.self, forKey: .shadowColor) ?? "#000000"
        strokeEnabled = try c.decodeIfPresent(Bool.self, forKey: .strokeEnabled) ?? false
        strokeWidth = try c.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? 2
        strokeColor = try c.decodeIfPresent(String.self, forKey: .strokeColor) ?? "#FFFFFF"
        glowEnabled = try c.decodeIfPresent(Bool.self, forKey: .glowEnabled) ?? false
        glowRadius = try c.decodeIfPresent(Double.self, forKey: .glowRadius) ?? 14
        glowOpacity = try c.decodeIfPresent(Double.self, forKey: .glowOpacity) ?? 0.6
        glowColor = try c.decodeIfPresent(String.self, forKey: .glowColor) ?? "#FF4245"
        innerShadowEnabled = try c.decodeIfPresent(Bool.self, forKey: .innerShadowEnabled) ?? false
        innerShadowRadius = try c.decodeIfPresent(Double.self, forKey: .innerShadowRadius) ?? 8
        innerShadowOpacity = try c.decodeIfPresent(Double.self, forKey: .innerShadowOpacity) ?? 0.5
        innerShadowOffsetX = try c.decodeIfPresent(Double.self, forKey: .innerShadowOffsetX) ?? 0
        innerShadowOffsetY = try c.decodeIfPresent(Double.self, forKey: .innerShadowOffsetY) ?? 2
        innerShadowColor = try c.decodeIfPresent(String.self, forKey: .innerShadowColor) ?? "#000000"
        colorOverlayEnabled = try c.decodeIfPresent(Bool.self, forKey: .colorOverlayEnabled) ?? false
        colorOverlayColor = try c.decodeIfPresent(String.self, forKey: .colorOverlayColor) ?? "#FF4245"
        colorOverlayOpacity = try c.decodeIfPresent(Double.self, forKey: .colorOverlayOpacity) ?? 0.5
        colorOverlayBlend = try c.decodeIfPresent(String.self, forKey: .colorOverlayBlend) ?? "normal"
        bevelEnabled = try c.decodeIfPresent(Bool.self, forKey: .bevelEnabled) ?? false
        bevelSize = try c.decodeIfPresent(Double.self, forKey: .bevelSize) ?? 6
        bevelDepth = try c.decodeIfPresent(Double.self, forKey: .bevelDepth) ?? 3
        bevelAngle = try c.decodeIfPresent(Double.self, forKey: .bevelAngle) ?? 45
        bevelHighlightColor = try c.decodeIfPresent(String.self, forKey: .bevelHighlightColor) ?? "#FFFFFF"
        bevelShadowColor = try c.decodeIfPresent(String.self, forKey: .bevelShadowColor) ?? "#000000"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(shadowEnabled, forKey: .shadowEnabled)
        try c.encode(shadowRadius, forKey: .shadowRadius)
        try c.encode(shadowOpacity, forKey: .shadowOpacity)
        try c.encode(shadowOffsetX, forKey: .shadowOffsetX)
        try c.encode(shadowOffsetY, forKey: .shadowOffsetY)
        try c.encode(shadowColor, forKey: .shadowColor)
        try c.encode(strokeEnabled, forKey: .strokeEnabled)
        try c.encode(strokeWidth, forKey: .strokeWidth)
        try c.encode(strokeColor, forKey: .strokeColor)
        try c.encode(glowEnabled, forKey: .glowEnabled)
        try c.encode(glowRadius, forKey: .glowRadius)
        try c.encode(glowOpacity, forKey: .glowOpacity)
        try c.encode(glowColor, forKey: .glowColor)
        try c.encode(innerShadowEnabled, forKey: .innerShadowEnabled)
        try c.encode(innerShadowRadius, forKey: .innerShadowRadius)
        try c.encode(innerShadowOpacity, forKey: .innerShadowOpacity)
        try c.encode(innerShadowOffsetX, forKey: .innerShadowOffsetX)
        try c.encode(innerShadowOffsetY, forKey: .innerShadowOffsetY)
        try c.encode(innerShadowColor, forKey: .innerShadowColor)
        try c.encode(colorOverlayEnabled, forKey: .colorOverlayEnabled)
        try c.encode(colorOverlayColor, forKey: .colorOverlayColor)
        try c.encode(colorOverlayOpacity, forKey: .colorOverlayOpacity)
        try c.encode(colorOverlayBlend, forKey: .colorOverlayBlend)
        try c.encode(bevelEnabled, forKey: .bevelEnabled)
        try c.encode(bevelSize, forKey: .bevelSize)
        try c.encode(bevelDepth, forKey: .bevelDepth)
        try c.encode(bevelAngle, forKey: .bevelAngle)
        try c.encode(bevelHighlightColor, forKey: .bevelHighlightColor)
        try c.encode(bevelShadowColor, forKey: .bevelShadowColor)
    }
}

/// 文字规格（可再编辑）：文字提交为自己的图层，规格存图层上，文字工具
/// 点回该层即重新打开编辑卡。颜色存 hex 字符串（CGColor 非 Sendable，
/// 模型层不能持有）；渲染时经 `textStyle()` 转换。
/// 矢量形状规格（v0.8.85 批 2）：形状层存规格、位图是渲染结果——
/// 改规格即重渲染，可反复编辑（与文字层同等待遇）。
nonisolated struct ImageShapeSpec: Codable, Equatable, Sendable {
    var kind: String = "rectangle"
    var fromX: Double
    var fromY: Double
    var toX: Double
    var toY: Double
    var strokeHex: String = "#FFFFFF"
    var fillHex: String?
    var lineWidth: Double = 4
    var cornerRadius: Double = 0
    var dashed: Bool = false
    /// 布尔结果路径（v0.9.23 ⑥-1）：kind == "path" 时的闭合折线（0…1 归一化到
    /// 画布；even-odd 填充）。nil = 非 path 形状（旧工程缺键安全）。
    var pathContours: [[ShapeBooleanCore.Point]]? = nil
}

nonisolated struct ImageTextSpec: Codable, Equatable, Sendable {
    var text: String
    var anchorX: Double
    var anchorY: Double
    var fontName: String?
    var weight: String = "semibold"
    var fontSize: Double = 32
    var colorHex: String = "#FFFFFF"
    var alignment: String = "left"
    var lineSpacing: Double = 1.2
    var strokeWidth: Double = 0
    var strokeColorHex: String = "#000000"
    var shadow: Bool = false
    var backgroundHex: String?
    /// 文本框宽度（0 = 跟随画布剩余宽度；v0.8.88）。
    var maxWidth: Double = 0
    /// 字距（pt；v0.8.88）。
    var tracking: Double = 0
    /// 竖排（CJK 逐字一列；v0.8.88）。
    var vertical: Bool = false
    /// 路径文字（v0.9.4 件 6-2）：附着的形状层 id 与解析后的几何快照。
    /// 形状被编辑/删除时由文档同步更新/清空；geometry 缺失回退锚点文字。
    var pathLayerID: UUID?
    var pathGeometry: ImagePathGeometry?
    var pathStartAngle: Double = -90
    var pathClockwise: Bool = true
    var pathOffset: Double = 0
    var pathRadiusPadding: Double = 0
    /// 渲染后的文字包围盒（图层像素；提交/重渲染时扫描一次，命中测试用，
    /// 避免每次点击全图扫描）。
    var inkBoxX: Double = 0
    var inkBoxY: Double = 0
    var inkBoxW: Double = 0
    var inkBoxH: Double = 0

    var anchor: CGPoint { CGPoint(x: anchorX, y: anchorY) }
}

nonisolated extension ImageTextSpec {
    /// 宽松解码：旧工程/旧动作流没有新字段时取默认，不因缺键整份解码失败。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = try container.decode(String.self, forKey: .text)
        anchorX = try container.decode(Double.self, forKey: .anchorX)
        anchorY = try container.decode(Double.self, forKey: .anchorY)
        fontName = try container.decodeIfPresent(String.self, forKey: .fontName)
        weight = try container.decodeIfPresent(String.self, forKey: .weight) ?? "semibold"
        fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? 32
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex) ?? "#FFFFFF"
        alignment = try container.decodeIfPresent(String.self, forKey: .alignment) ?? "left"
        lineSpacing = try container.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 1.2
        strokeWidth = try container.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? 0
        strokeColorHex = try container.decodeIfPresent(String.self, forKey: .strokeColorHex) ?? "#000000"
        shadow = try container.decodeIfPresent(Bool.self, forKey: .shadow) ?? false
        backgroundHex = try container.decodeIfPresent(String.self, forKey: .backgroundHex)
        maxWidth = try container.decodeIfPresent(Double.self, forKey: .maxWidth) ?? 0
        tracking = try container.decodeIfPresent(Double.self, forKey: .tracking) ?? 0
        vertical = try container.decodeIfPresent(Bool.self, forKey: .vertical) ?? false
        pathLayerID = try container.decodeIfPresent(UUID.self, forKey: .pathLayerID)
        pathGeometry = try container.decodeIfPresent(ImagePathGeometry.self, forKey: .pathGeometry)
        pathStartAngle = try container.decodeIfPresent(Double.self, forKey: .pathStartAngle) ?? -90
        pathClockwise = try container.decodeIfPresent(Bool.self, forKey: .pathClockwise) ?? true
        pathOffset = try container.decodeIfPresent(Double.self, forKey: .pathOffset) ?? 0
        pathRadiusPadding = try container.decodeIfPresent(Double.self, forKey: .pathRadiusPadding) ?? 0
        inkBoxX = try container.decodeIfPresent(Double.self, forKey: .inkBoxX) ?? 0
        inkBoxY = try container.decodeIfPresent(Double.self, forKey: .inkBoxY) ?? 0
        inkBoxW = try container.decodeIfPresent(Double.self, forKey: .inkBoxW) ?? 0
        inkBoxH = try container.decodeIfPresent(Double.self, forKey: .inkBoxH) ?? 0
    }
}

/// 图层（账本；像素在 ImageEditorDocument.bitmaps）。
nonisolated struct ImageEditorLayer: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var isVisible: Bool = true
    var opacity: Double = 1
    var blend: ImageEditorBlend = .normal
    /// 内容偏移（图片像素，x 右 / y 下）。移动工具只改它，位图不重采样。
    var offset: CGSize = .zero
    /// 图层变换（非破坏）：均匀缩放 + 旋转角度（度，顺时针为正）。
    var scale: Double = 1
    var rotation: Double = 0
    var isLocked: Bool = false
    var style: ImageLayerStyle?
    /// 非空 = 文字层（规格可再编辑）。位图被其它工具改写或几何带缩放/旋转
    /// 烘焙后置空（降级为普通像素层，规格无法复现视觉）。
    var textSpec: ImageTextSpec?
    /// 非破坏调整参数（合成时现算；nil/neutral = 无）。落像素工具前烘焙。
    var adjust: ImageAdjustParams?
    /// 非破坏滤镜预设（nil/.none = 无）。
    var filter: ImageFilterPreset?
    /// 专业滤镜栈（v0.9.19 ⑥-1）：数组顺序 = 应用顺序，nil/空 = 无。
    /// 与预设 filter 叠加（先 preset 后滤镜栈）。
    var proFilters: [ImageProFilter]?
    /// 图层蒙版（v0.8.54 批 2）：非 nil = 该层有蒙版。蒙版位图存在
    /// `ImageEditorDocument.masks[layer.id]`（灰度图，白 = 显示、黑 = 隐藏），
    /// 非破坏——画笔在蒙版上画黑/白不碰内容位图。
    var hasMask: Bool = false
    var maskInverted: Bool = false
    /// 矢量路径蒙版（v0.9.18 ⑥-1）：非 nil = 按路径裁剪（可再编辑）。
    /// Optional 保证旧文档缺键解码安全。
    var vectorMask: VectorMaskCore.Mask? = nil
    /// 斜切角度（度）：X 斜切 = 水平倾斜，Y 斜切 = 垂直倾斜（v0.8.54 变换增强）。
    var skewX: Double = 0
    var skewY: Double = 0
    /// 图层组（v0.8.54 批 3）：非 nil = 该层属于此组。组元数据（名称/折叠/
    /// 可见）存在 `ImageEditorDocument.groups[groupID]`。
    var groupID: UUID?
    /// 调整图层（v0.8.85 批 2）：无内容像素——`adjust`/`filter` 作用于
    /// **其下全部可见层**的合成结果，蒙版限定范围（选区转蒙版）。参数可
    /// 随时改、不烙像素。
    var isAdjustment: Bool = false
    /// 形状层（v0.8.85 批 2）：非空 = 矢量形状可再编辑（改圆角/描边/颜色
    /// 重渲染）；位图被落像素工具改写或几何烘焙后清空（降级为像素层）。
    var shapeSpec: ImageShapeSpec?
    /// 填充不透明度（v0.8.85 批 2）：只作用于**内容**（样式之前），与
    /// opacity（整层）分离。
    var fillOpacity: Double = 1
    /// 剪贴蒙版（v0.9.6 件 ⑥）：true = 用同组下一个可见像素层（基底）的 alpha
    /// 作为蒙版；基底本身照常显示。Optional 保证旧工程/旧文档缺键解码安全。
    var clipsToLayerBelow: Bool? = nil
    var isClipped: Bool { clipsToLayerBelow == true }
    /// 智能对象来源（v0.9.13 ⑥-2）：非 nil = 嵌入光栅源；替换源保留图层
    /// 变换/效果/蒙版。Optional 保证旧工程/旧文档缺键解码安全。
    var source: LayerSource? = nil
    var isSmartObject: Bool { source != nil }
    /// PSD 调整层参数（v0.9.16 ⑥-1）：非 nil = 无像素的调整层，导出 PSD 时写回。
    var psdAdjustment: PSDAdjustmentCore.Adjustment? = nil
}


/// 修饰模式（迭代 7）。
nonisolated enum ImageRetouchMode: String, CaseIterable, Sendable {
    case clone, heal, dodge, burn, blur, sharpen
    /// 涂抹（v0.8.87）：把上一落章位置的内容沿笔画拖到当前落章。
    case smudge

    var localizedTitle: String {
        switch self {
        case .clone: return String(localized: "Clone Stamp")
        case .heal: return String(localized: "Heal")
        case .dodge: return String(localized: "Dodge Tool")
        case .burn: return String(localized: "Burn Tool")
        case .blur: return String(localized: "Blur Tool")
        case .sharpen: return String(localized: "Sharpen Tool")
        case .smudge: return String(localized: "Smudge")
        }
    }
}

/// 液化变形模式（v0.8.54 批 7）：推挤沿拖拽方向位移；膨胀/收缩径向位移。
nonisolated enum ImageLiquifyMode: String, CaseIterable, Sendable {
    case push, expand, pinch

    var localizedTitle: String {
        switch self {
        case .push: return String(localized: "Push")
        case .expand: return String(localized: "Expand")
        case .pinch: return String(localized: "Pinch")
        }
    }
}
