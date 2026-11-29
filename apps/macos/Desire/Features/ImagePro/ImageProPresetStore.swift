import Combine
import Foundation

/// 调整预设（v0.8.88 批 2 件 2）：保存一组调整参数（可带滤镜），一键落成
/// 调整图层。全局（用户级），DiskStore 持久化；JSON 导入导出。
struct ImageAdjustPreset: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var params: ImageAdjustParams
    /// 滤镜 rawValue（nil = 无）。
    var filterRaw: String?
    var createdAt: Date = Date()
}

@MainActor
final class ImageAdjustPresetStore: ObservableObject {
    static let shared = ImageAdjustPresetStore()
    static let storeKey = "imagepro.adjustPresets"

    @Published var presets: [ImageAdjustPreset] {
        didSet { DiskStore.save(presets, key: Self.storeKey) }
    }

    private init() {
        presets = DiskStore.load([ImageAdjustPreset].self, key: Self.storeKey) ?? []
    }

    @discardableResult
    func save(name: String, params: ImageAdjustParams,
              filter: ImageFilterPreset?) -> ImageAdjustPreset {
        let preset = ImageAdjustPreset(name: name, params: params,
                                       filterRaw: filter?.rawValue)
        if let index = presets.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
            presets[index] = preset
        } else {
            presets.insert(preset, at: 0)
        }
        return preset
    }

    func delete(id: UUID) {
        presets.removeAll { $0.id == id }
    }

    func preset(named name: String) -> ImageAdjustPreset? {
        presets.first { $0.name.lowercased() == name.lowercased() }
    }
}
