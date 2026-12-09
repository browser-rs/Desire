import Foundation

/// 用户画笔预设（v0.9.9 件 ⑥-1）：画笔参数快照，不含工具/颜色/图层。
/// 内置 8 个预设仍是只读；这里只存用户自己保存的笔刷。
nonisolated struct ImageBrushPreset: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
    var settings: ImageBrushSettings

    init(name: String, settings: ImageBrushSettings) {
        self.name = name
        self.settings = settings
    }
}
