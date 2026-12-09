import Foundation

/// 文字预设纯逻辑（v0.9.8 件 ⑥-1，Foundation-only）：从文字规格抓样式、
/// 把预设套回规格。文字内容/锚点/路径附着/inkBox 一律保持目标自己的值。
nonisolated enum ImageTextPresetCore {
    static func make(name: String, from spec: ImageTextSpec) -> ImageTextPreset? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var preset = ImageTextPreset(name: trimmed)
        preset.fontName = spec.fontName
        preset.weight = spec.weight
        preset.fontSize = spec.fontSize
        preset.colorHex = spec.colorHex
        preset.alignment = spec.alignment
        preset.lineSpacing = spec.lineSpacing
        preset.strokeWidth = spec.strokeWidth
        preset.strokeColorHex = spec.strokeColorHex
        preset.shadow = spec.shadow
        preset.backgroundHex = spec.backgroundHex
        preset.maxWidth = spec.maxWidth
        preset.tracking = spec.tracking
        preset.vertical = spec.vertical
        return preset
    }

    static func applying(_ preset: ImageTextPreset, to spec: ImageTextSpec) -> ImageTextSpec {
        var updated = spec
        updated.fontName = preset.fontName
        updated.weight = preset.weight
        updated.fontSize = preset.fontSize
        updated.colorHex = preset.colorHex
        updated.alignment = preset.alignment
        updated.lineSpacing = preset.lineSpacing
        updated.strokeWidth = preset.strokeWidth
        updated.strokeColorHex = preset.strokeColorHex
        updated.shadow = preset.shadow
        updated.backgroundHex = preset.backgroundHex
        updated.maxWidth = preset.maxWidth
        updated.tracking = preset.tracking
        updated.vertical = preset.vertical
        return updated
    }
}
