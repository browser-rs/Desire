import Combine
import Foundation

/// 用户画笔预设仓库（v0.9.9 件 ⑥-1）：全应用共享，DiskStore 持久化。
/// 坏 JSON/旧版本无键都回落空列表——不会因为一份坏预设挡住编辑器。
@MainActor
final class ImageBrushPresetStore: ObservableObject {
    static let shared = ImageBrushPresetStore()
    static let storeKey = "imagepro.brushPresets"

    @Published private(set) var presets: [ImageBrushPreset] = [] {
        didSet { DiskStore.save(presets, key: Self.storeKey) }
    }

    private init() {
        presets = DiskStore.load([ImageBrushPreset].self, key: Self.storeKey) ?? []
    }

    func matching(_ query: String) -> ImageBrushPreset? {
        ImageBrushPresetCore.matching(presets, query: query)
    }

    @discardableResult
    func save(name: String, settings: ImageBrushSettings) -> ImageBrushPresetCore.SaveOutcome {
        let outcome = ImageBrushPresetCore.save(presets, name: name, settings: settings)
        if case .saved(_, let next) = outcome {
            presets = next
        }
        return outcome
    }

    func delete(id: UUID) {
        presets = ImageBrushPresetCore.deleting(presets, id: id)
    }

    func delete(name: String) {
        presets = ImageBrushPresetCore.deleting(presets, name: name)
    }

    /// 统一迁移包导入：全量校验/计划完成后一次赋值（一次持久化）。
    func applyImported(_ next: [ImageBrushPreset]) {
        presets = next
    }
}
