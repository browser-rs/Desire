import CoreGraphics
import Foundation

nonisolated enum ImageEditorBlend: String, CaseIterable, Sendable {
    // 基础
    case normal
    // 加深
    case darken, multiply, colorBurn
    // 提亮
    case lighten, screen, colorDodge
    // 对比
    case overlay, softLight, hardLight
    // 差值
    case difference, exclusion
    // 色彩
    case hue, saturation, color, luminosity
    // 旧版别名（数据兼容；映射到 plusLighter）
    case add
    // v0.8.85 批 1 件 7：CGBlendMode 表达不了的 7 种专业模式（CI 合成滤镜）
    case linearBurn, subtract, divide
    case vividLight, linearLight, pinLight, hardMix

    /// 分组标题（混合模式选择器的段落头，专业编辑器惯例）。
    static let groups: [(title: String, modes: [ImageEditorBlend])] = [
        ("Basic", [.normal]),
        ("Darken", [.darken, .multiply, .colorBurn, .linearBurn]),
        ("Lighten", [.lighten, .screen, .colorDodge]),
        ("Contrast", [.overlay, .softLight, .hardLight,
                      .vividLight, .linearLight, .pinLight, .hardMix]),
        ("Difference", [.difference, .exclusion, .subtract, .divide]),
        ("Color", [.hue, .saturation, .color, .luminosity]),
    ]

    var localizedTitle: String {
        switch self {
        case .normal: return String(localized: "Normal")
        case .darken: return String(localized: "Darken")
        case .multiply: return String(localized: "Multiply")
        case .colorBurn: return String(localized: "Color Burn")
        case .lighten: return String(localized: "Lighten")
        case .screen: return String(localized: "Screen")
        case .colorDodge: return String(localized: "Color Dodge")
        case .overlay: return String(localized: "Overlay")
        case .softLight: return String(localized: "Soft Light")
        case .hardLight: return String(localized: "Hard Light")
        case .difference: return String(localized: "Difference")
        case .exclusion: return String(localized: "Exclusion")
        case .hue: return String(localized: "Hue")
        case .saturation: return String(localized: "Saturation")
        case .color: return String(localized: "Color")
        case .luminosity: return String(localized: "Luminosity")
        case .add: return String(localized: "Add")
        case .linearBurn: return String(localized: "Linear Burn")
        case .subtract: return String(localized: "Subtract")
        case .divide: return String(localized: "Divide")
        case .vividLight: return String(localized: "Vivid Light")
        case .linearLight: return String(localized: "Linear Light")
        case .pinLight: return String(localized: "Pin Light")
        case .hardMix: return String(localized: "Hard Mix")
        }
    }

    var cgBlendMode: CGBlendMode {
        switch self {
        case .normal: return .normal
        case .darken: return .darken
        case .multiply: return .multiply
        case .colorBurn: return .colorBurn
        case .lighten: return .lighten
        case .screen: return .screen
        case .colorDodge: return .colorDodge
        case .overlay: return .overlay
        case .softLight: return .softLight
        case .hardLight: return .hardLight
        case .difference: return .difference
        case .exclusion: return .exclusion
        case .hue: return .hue
        case .saturation: return .saturation
        case .color: return .color
        case .luminosity: return .luminosity
        case .add: return .plusLighter
        // CI-only 模式在 CG 绘制路径上回落 normal；合成走 ciFilterName。
        case .linearBurn, .subtract, .divide,
             .vividLight, .linearLight, .pinLight, .hardMix:
            return .normal
        }
    }

    /// CGBlendMode 表达不了的模式（v0.8.85 批 1 件 7）：合成时改走 CI 滤镜。
    var ciFilterName: String? {
        switch self {
        case .linearBurn: return "CILinearBurnBlendMode"
        case .subtract: return "CISubtractBlendMode"
        case .divide: return "CIDivideBlendMode"
        case .vividLight: return "CIVividLightBlendMode"
        case .linearLight: return "CILinearLightBlendMode"
        case .pinLight: return "CIPinLightBlendMode"
        case .hardMix: return "CIHardMixBlendMode"
        default: return nil
        }
    }

    var usesCIBlend: Bool { ciFilterName != nil }
}
