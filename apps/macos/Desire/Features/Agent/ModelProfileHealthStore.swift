import Combine
import Foundation
import os

/// 模型服务健康结果本机存储（v0.9.42 A-13）。
///
/// `StorageRoot/model-health.json`：仅非密钥配置指纹/分类/HTTP 状态/延迟/时间；
/// 原子写 + `.bak`；坏文件只告警（`corrupt-model-health`），不阻断设置/聊天。
@MainActor
final class ModelProfileHealthStore: ObservableObject {
    static let shared = ModelProfileHealthStore()

    @Published private(set) var snapshots: [ModelProfileHealthCore.ProfileSnapshot] = []
    @Published private(set) var loadWarning: String?

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "model-profile-health")

    private static var fileURL: URL {
        StorageRoot.directory.appendingPathComponent("model-health.json", isDirectory: false)
    }

    private init() {
        load()
    }

    private func load() {
        let url = Self.fileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            snapshots = []
            loadWarning = nil
            return
        }
        guard let data = try? Data(contentsOf: url),
              data.count <= ModelProfileHealthCore.maxFileBytes,
              let file = ModelProfileHealthCore.decode(data),
              file.version == ModelProfileHealthCore.schemaVersion else {
            snapshots = []
            loadWarning = "corrupt-model-health"
            return
        }
        snapshots = ModelProfileHealthCore.prune(file.profiles)
        loadWarning = nil
    }

    @discardableResult
    func replace(_ list: [ModelProfileHealthCore.ProfileSnapshot],
                 existingIDs: Set<UUID>? = nil) -> Bool {
        let pruned = ModelProfileHealthCore.prune(list, existingIDs: existingIDs)
        let file = ModelProfileHealthCore.File(
            version: ModelProfileHealthCore.schemaVersion, profiles: pruned)
        guard let data = ModelProfileHealthCore.encode(file),
              data.count <= ModelProfileHealthCore.maxFileBytes else { return false }
        let fm = FileManager.default
        let url = Self.fileURL
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            if fm.fileExists(atPath: url.path) {
                let bak = url.appendingPathExtension("bak")
                try? fm.removeItem(at: bak)
                try? fm.copyItem(at: url, to: bak)
            }
            try data.write(to: url, options: .atomic)
            snapshots = pruned
            loadWarning = nil
            return true
        } catch {
            Self.log.error("model health persist failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func remove(profileID: UUID) {
        let remaining = snapshots.filter { $0.profileID != profileID }
        guard remaining.count != snapshots.count else { return }
        _ = replace(remaining)
    }
}
