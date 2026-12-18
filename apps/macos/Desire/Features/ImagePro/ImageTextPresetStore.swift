import Combine
import Foundation

/// 文字样式预设仓库（v0.9.8 件 ⑥-1）：全应用共享，DiskStore 持久化。
@MainActor
final class ImageTextPresetStore: ObservableObject {
    static let shared = ImageTextPresetStore()
    static let storeKey = "imagepro.textPresets"

    @Published private(set) var presets: [ImageTextPreset] = [] {
        didSet { DiskStore.save(presets, key: Self.storeKey) }
    }

    private init() {
        presets = DiskStore.load([ImageTextPreset].self, key: Self.storeKey) ?? []
    }

    func preset(named name: String) -> ImageTextPreset? {
        presets.first { $0.name.lowercased() == name.lowercased() }
    }

    /// 同名覆盖（保留原 id），否则插入到最前。空名字返回 nil。
    @discardableResult
    func save(name: String, from spec: ImageTextSpec) -> ImageTextPreset? {
        guard var preset = ImageTextPresetCore.make(name: name, from: spec) else { return nil }
        if let index = presets.firstIndex(where: {
            $0.name.lowercased() == preset.name.lowercased()
        }) {
            preset.id = presets[index].id
            presets[index] = preset
        } else {
            presets.insert(preset, at: 0)
        }
        return preset
    }

    func delete(id: UUID) {
        presets.removeAll { $0.id == id }
    }

    func delete(name: String) {
        presets.removeAll { $0.name.lowercased() == name.lowercased() }
    }

    /// 统一迁移包导入：全量校验/计划完成后一次赋值（一次持久化）。
    func applyImported(_ next: [ImageTextPreset]) {
        presets = next
    }
}
