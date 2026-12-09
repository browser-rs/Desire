import Foundation

/// 用户画笔预设纯逻辑（v0.9.9 件 ⑥-1，Foundation-only）：命名/上限/保留名
/// 校验、同名覆盖保留 id、按 id 或名字查找。持久化在 Store。
nonisolated enum ImageBrushPresetCore {
    static let maxCount = 50

    enum SaveOutcome: Equatable {
        case saved(preset: ImageBrushPreset, presets: [ImageBrushPreset])
        case emptyName
        /// 内置预设的 id/名字只读，不能拿来当用户预设名（否则 apply 会歧义）。
        case reservedName
        case limitReached
    }

    static func normalizedName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isReservedName(_ name: String) -> Bool {
        let wanted = name.lowercased()
        return ImageBrushSettings.presets.contains {
            $0.id.lowercased() == wanted || $0.name.lowercased() == wanted
        }
    }

    /// 同名覆盖保留原 id（菜单 ForEach 稳定）；新预设放在最前。
    static func save(_ presets: [ImageBrushPreset], name: String,
                     settings: ImageBrushSettings) -> SaveOutcome {
        let trimmed = normalizedName(name)
        guard !trimmed.isEmpty else { return .emptyName }
        guard !isReservedName(trimmed) else { return .reservedName }
        let clamped = settings.clamped
        if let index = presets.firstIndex(where: {
            $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            var preset = presets[index]
            preset.name = trimmed
            preset.settings = clamped
            var next = presets
            next[index] = preset
            return .saved(preset: preset, presets: next)
        }
        guard presets.count < maxCount else { return .limitReached }
        let preset = ImageBrushPreset(name: trimmed, settings: clamped)
        return .saved(preset: preset, presets: [preset] + presets)
    }

    static func matching(_ presets: [ImageBrushPreset], query: String) -> ImageBrushPreset? {
        let trimmed = normalizedName(query)
        guard !trimmed.isEmpty else { return nil }
        if let id = UUID(uuidString: trimmed),
           let hit = presets.first(where: { $0.id == id }) {
            return hit
        }
        return presets.first { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    static func deleting(_ presets: [ImageBrushPreset], id: UUID) -> [ImageBrushPreset] {
        presets.filter { $0.id != id }
    }

    static func deleting(_ presets: [ImageBrushPreset], name: String) -> [ImageBrushPreset] {
        let trimmed = normalizedName(name)
        return presets.filter { $0.name.caseInsensitiveCompare(trimmed) != .orderedSame }
    }
}
