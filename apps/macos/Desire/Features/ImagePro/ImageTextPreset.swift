import Foundation

/// ImagePro 文字样式预设（v0.9.8 件 ⑥-1）：只存可复用的样式字段，不含文字
/// 内容/锚点/图层 id/路径附着——套用时这些保持目标文字自己的值。
nonisolated struct ImageTextPreset: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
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
    var maxWidth: Double = 0
    var tracking: Double = 0
    var vertical: Bool = false

    init(name: String) {
        self.name = name
    }

    /// 宽松解码：以后新增样式字段时旧预设仍可用（缺键取默认）。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        fontName = try c.decodeIfPresent(String.self, forKey: .fontName)
        weight = try c.decodeIfPresent(String.self, forKey: .weight) ?? "semibold"
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 32
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "#FFFFFF"
        alignment = try c.decodeIfPresent(String.self, forKey: .alignment) ?? "left"
        lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 1.2
        strokeWidth = try c.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? 0
        strokeColorHex = try c.decodeIfPresent(String.self, forKey: .strokeColorHex) ?? "#000000"
        shadow = try c.decodeIfPresent(Bool.self, forKey: .shadow) ?? false
        backgroundHex = try c.decodeIfPresent(String.self, forKey: .backgroundHex)
        maxWidth = try c.decodeIfPresent(Double.self, forKey: .maxWidth) ?? 0
        tracking = try c.decodeIfPresent(Double.self, forKey: .tracking) ?? 0
        vertical = try c.decodeIfPresent(Bool.self, forKey: .vertical) ?? false
    }
}
