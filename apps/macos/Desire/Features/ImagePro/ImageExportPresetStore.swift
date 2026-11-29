import Combine
import Foundation

/// 导出预设（v0.8.88 批 2 件 8）：格式/质量/缩放/配置/位深/DPI/锐化的组合，
/// 导出面板一键套用。全局持久化，JSON 导入导出。
struct ImageExportPreset: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var format: String = "png"
    var quality: Double = 0.92
    var scale: Double = 1
    var profile: String = "preserve"
    var bitDepth: Int = 0
    var dpi: Double = 0
    var outputSharpen: Double = 0
}

@MainActor
final class ImageExportPresetStore: ObservableObject {
    static let shared = ImageExportPresetStore()
    static let storeKey = "imagepro.exportPresets"

    @Published var presets: [ImageExportPreset] {
        didSet { DiskStore.save(presets, key: Self.storeKey) }
    }

    private init() {
        presets = DiskStore.load([ImageExportPreset].self, key: Self.storeKey) ?? []
    }

    @discardableResult
    func save(_ preset: ImageExportPreset) -> ImageExportPreset {
        if let index = presets.firstIndex(where: {
            $0.name.lowercased() == preset.name.lowercased()
        }) {
            presets[index] = preset
        } else {
            presets.insert(preset, at: 0)
        }
        return preset
    }

    func delete(id: UUID) { presets.removeAll { $0.id == id } }
}
