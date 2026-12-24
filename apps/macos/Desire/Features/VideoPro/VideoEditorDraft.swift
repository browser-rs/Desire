import Foundation

/// VideoPro 工程草稿（`Application Support/Desire/VideoProDrafts`）。
/// 编辑后 3s 防抖落盘（`VideoEditorStore.scheduleDraftSave`），崩溃/强杀后
/// 重开可恢复；显式保存或放弃时清掉。
///
/// 键 = 工程文件路径；未保存工程 = `untitled-<sessionID>`（v0.9.52 V-24 起每
/// 会话独立，旧版本遗留的全局 `"untitled"` 由 `migrateLegacyUntitled` 一次性迁移）。
nonisolated enum VideoEditorDraft {

    static var directory: URL {
        let base = StorageRoot.directory
            .appendingPathComponent("VideoProDrafts", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func url(for sourceKey: String) -> URL {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in sourceKey.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return directory.appendingPathComponent(String(format: "%016llx.dtl", hash))
    }

    @discardableResult
    static func save(_ project: TimelineCore.Project, for sourceKey: String) -> Bool {
        guard let data = try? JSONEncoder().encode(project) else { return false }
        return (try? data.write(to: url(for: sourceKey), options: .atomic)) != nil
    }

    static func load(for sourceKey: String) -> TimelineCore.Project? {
        guard let data = try? Data(contentsOf: url(for: sourceKey)) else { return nil }
        return try? JSONDecoder().decode(TimelineCore.Project.self, from: data)
    }

    static func remove(for sourceKey: String) {
        try? FileManager.default.removeItem(at: url(for: sourceKey))
    }

    static func exists(for sourceKey: String) -> Bool {
        FileManager.default.fileExists(atPath: url(for: sourceKey).path)
    }

    static func modified(for sourceKey: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url(for: sourceKey).path))?[.modificationDate] as? Date
    }

    /// 旧全局 `"untitled"` 草稿的一次性迁移（v0.9.52 V-24，对齐 ImagePro I-16）：
    /// 仅当目标键没有草稿且旧文件存在时，读旧工程 → 写目标键 → 删旧文件。
    /// 返回 true 表示已接管（调用方应显示恢复提示）。
    @discardableResult
    static func migrateLegacyUntitled(to sourceKey: String) -> Bool {
        guard sourceKey != "untitled", !sourceKey.isEmpty else { return false }
        guard !exists(for: sourceKey) else { return false }
        guard let data = try? Data(contentsOf: url(for: "untitled")),
              (try? JSONDecoder().decode(TimelineCore.Project.self, from: data)) != nil else {
            return false
        }
        let target = url(for: sourceKey)
        do {
            try data.write(to: target, options: .atomic)
        } catch {
            return false
        }
        try? FileManager.default.removeItem(at: url(for: "untitled"))
        return true
    }
}
