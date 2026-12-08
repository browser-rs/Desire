import Combine
import Foundation

/// 命名数据集规格（v0.8.20 融合 12）：保存过的采集配置（start URL/字段/
/// 翻页），供定时采集与复用。DiskStore 持久化；id 由生成方赋值。
@MainActor
final class DatasetSpecStore: ObservableObject {

    struct NamedSpec: Codable, Identifiable, Equatable {
        let id: UUID
        var name: String
        var spec: DatasetSpec
    }

    static let shared = DatasetSpecStore()

    private static let storeKey = "dataset-named-specs"
    private static let snapshotKey = "dataset-snapshots"

    @Published private(set) var specs: [NamedSpec] = []   // 新在前
    /// 每个命名规格上一次采集的身份集合与差异（v0.9.3 件 4-1）。
    @Published private(set) var snapshots: [String: DatasetDiffCore.Snapshot] = [:]

    private init() {
        specs = DiskStore.load([NamedSpec].self, key: Self.storeKey) ?? []
        snapshots = DiskStore.load([String: DatasetDiffCore.Snapshot].self,
                                   key: Self.snapshotKey) ?? [:]
    }

    func snapshot(for id: UUID) -> DatasetDiffCore.Snapshot? {
        snapshots[id.uuidString]
    }

    func record(_ snapshot: DatasetDiffCore.Snapshot, for id: UUID) {
        snapshots[id.uuidString] = snapshot
        DiskStore.save(snapshots, key: Self.snapshotKey)
    }

    func clearSnapshot(for id: UUID) {
        guard snapshots.removeValue(forKey: id.uuidString) != nil else { return }
        DiskStore.save(snapshots, key: Self.snapshotKey)
    }

    private func save() {
        DiskStore.save(specs, key: Self.storeKey)
    }

    @discardableResult
    func save(name: String, spec: DatasetSpec) -> NamedSpec {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let named: NamedSpec
        if let existing = specs.first(where: { $0.name == trimmed }) {
            named = NamedSpec(id: existing.id, name: trimmed, spec: spec)
            if let idx = specs.firstIndex(where: { $0.id == existing.id }) {
                specs[idx] = named
            }
        } else {
            named = NamedSpec(id: UUID(), name: trimmed, spec: spec)
            specs.insert(named, at: 0)
        }
        save()
        return named
    }

    func remove(id: UUID) {
        specs.removeAll { $0.id == id }
        clearSnapshot(for: id)
        save()
    }

    func spec(id: UUID) -> NamedSpec? {
        specs.first { $0.id == id }
    }
}
