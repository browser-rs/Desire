import Combine
import Foundation

/// 批量修图预设仓库（v0.9.53 I-24）：全应用共享，DiskStore 持久化。
/// 命名预设 = 名称 + `ImageBatchEditManifestCore.Operation`（adjust 参数内联进
/// adjustJSON，跨机自包含）+ recursive；同名（不区分大小写）覆盖并保留 id/createdAt。
@MainActor
final class ImageBatchEditPresetStore: ObservableObject {
    static let shared = ImageBatchEditPresetStore()
    static let storeKey = "imagepro.batchEditPresets"

    @Published private(set) var presets: [ImageBatchEditPresetCore.BatchPreset] = [] {
        didSet { DiskStore.save(presets, key: Self.storeKey) }
    }

    private init() {
        let loaded = DiskStore.load([ImageBatchEditPresetCore.BatchPreset].self, key: Self.storeKey) ?? []
        presets = Array(loaded.prefix(ImageBatchEditPresetCore.maxPresets))
    }

    var limit: Int { ImageBatchEditPresetCore.maxPresets }

    func preset(named name: String) -> ImageBatchEditPresetCore.BatchPreset? {
        ImageBatchEditPresetCore.preset(named: name, in: presets)
    }

    func preset(id: UUID) -> ImageBatchEditPresetCore.BatchPreset? {
        presets.first { $0.id == id }
    }

    @discardableResult
    func save(name: String, operation: ImageBatchEditManifestCore.Operation,
              recursive: Bool) -> Result<ImageBatchEditPresetCore.BatchPreset,
                                           ImageBatchEditPresetCore.Failure> {
        var next = presets
        switch ImageBatchEditPresetCore.upsert(&next, name: name, operation: operation,
                                                recursive: recursive) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let saved):
            presets = next
            return .success(saved)
        }
    }

    @discardableResult
    func delete(id: UUID) -> Result<Int, ImageBatchEditPresetCore.Failure> {
        var next = presets
        switch ImageBatchEditPresetCore.delete(&next, id: id) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let count):
            presets = next
            return .success(count)
        }
    }

    /// 统一预设包 v2 导入/撤销：全量替换（一次持久化）。
    func applyImported(_ next: [ImageBatchEditPresetCore.BatchPreset]) {
        presets = Array(next.prefix(ImageBatchEditPresetCore.maxPresets))
    }
}
