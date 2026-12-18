import Combine
import CryptoKit
import Foundation
import os

/// Web App manifest 更新/恢复的本地历史（v0.9.41 B-12）。
///
/// 路径 `StorageRoot/WebApps/manifest-history/<appID>/manifest.json` +
/// `icon-<entryID>.png`；最多 3 条，临时文件+回读+原子替换，旧文件留 `.bak`。
/// 单条损坏解码失败跳过并计入 invalidCount，不阻断其余历史；不进同步。
@MainActor
final class WebAppManifestHistoryStore: ObservableObject {
    static let shared = WebAppManifestHistoryStore()

    struct Loaded: Equatable {
        var entries: [WebAppManifestUpdateCore.HistoryEntry]
        var invalidCount: Int
    }

    enum StoreError: String, Error, Equatable {
        case writeFailed = "history-write-failed"
    }

    struct SaveResult {
        var entry: WebAppManifestUpdateCore.HistoryEntry
        var droppedEntries: [WebAppManifestUpdateCore.HistoryEntry]
    }

    @Published private(set) var revision = 0
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "webapp-manifest-history")
    private static let maxFileBytes = 262_144

    private init() {}

    private var root: URL {
        StorageRoot.directory.appendingPathComponent("WebApps/manifest-history", isDirectory: true)
    }

    func directory(for appID: UUID) -> URL {
        root.appendingPathComponent(appID.uuidString, isDirectory: true)
    }

    private func manifestURL(_ appID: UUID) -> URL {
        directory(for: appID).appendingPathComponent("manifest.json")
    }

    private func backupURL(_ appID: UUID) -> URL {
        directory(for: appID).appendingPathComponent("manifest.json.bak")
    }

    private func iconFileName(_ entryID: UUID) -> String {
        "icon-\(entryID.uuidString).png"
    }

    private func isSafeIconName(_ name: String) -> Bool {
        name.hasPrefix("icon-") && name.hasSuffix(".png")
            && !name.contains("/") && !name.contains("\\") && !name.contains("..")
            && name == (name as NSString).lastPathComponent
    }

    private func iconURL(appID: UUID, fileName: String) -> URL? {
        guard isSafeIconName(fileName) else { return nil }
        let dir = directory(for: appID)
        let url = dir.appendingPathComponent(fileName)
        guard url.standardizedFileURL.path.hasPrefix(dir.standardizedFileURL.path + "/") else {
            return nil
        }
        return url
    }

    /// 读主文件；损坏条目跳过并计数。整个文件不可解析 → 空列表 + invalidCount=1。
    func load(appID: UUID) -> Loaded {
        let url = manifestURL(appID)
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return Loaded(entries: [], invalidCount: 0) }
        guard let data = try? Data(contentsOf: url), data.count <= Self.maxFileBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["version"] as? Int) == 1,
              let rawEntries = object["entries"] as? [Any] else {
            return Loaded(entries: [], invalidCount: 1)
        }
        var entries: [WebAppManifestUpdateCore.HistoryEntry] = []
        var invalid = 0
        for raw in rawEntries {
            guard JSONSerialization.isValidJSONObject(raw),
                  let rowData = try? JSONSerialization.data(withJSONObject: raw),
                  let entry = try? JSONDecoder().decode(WebAppManifestUpdateCore.HistoryEntry.self,
                                                         from: rowData),
                  WebAppManifestUpdateCore.validateSnapshot(entry.snapshot) == nil,
                  entry.iconPath.map(isSafeIconName) ?? true else {
                invalid += 1
                continue
            }
            entries.append(entry)
        }
        return Loaded(entries: entries, invalidCount: invalid)
    }

    func hasHistory(appID: UUID) -> Bool {
        let loaded = load(appID: appID)
        return !loaded.entries.isEmpty || loaded.invalidCount > 0
    }

    func iconAvailable(appID: UUID, entry: WebAppManifestUpdateCore.HistoryEntry) -> Bool {
        guard let name = entry.iconPath, let url = iconURL(appID: appID, fileName: name),
              let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]),
              values.isSymbolicLink != true, values.isRegularFile == true,
              let data = try? Data(contentsOf: url) else { return false }
        return data.count > 0 && data.count <= WebAppManifestUpdateCore.maxIconBytes
            && data.starts(with: [0x89, 0x50, 0x4E, 0x47])
    }

    /// 读取历史图标字节；缺文件/符号链接/非法名/损坏返回 nil。
    func iconData(appID: UUID, entry: WebAppManifestUpdateCore.HistoryEntry) -> Data? {
        guard let name = entry.iconPath, let url = iconURL(appID: appID, fileName: name),
              let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]),
              values.isSymbolicLink != true, values.isRegularFile == true,
              let data = try? Data(contentsOf: url),
              data.count > 0, data.count <= WebAppManifestUpdateCore.maxIconBytes,
              data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
        return data
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 新增强制一条历史（调用方负责传入当前图片 PNG 字节；无图标传 nil）。
    func append(appID: UUID, snapshot: WebAppManifestUpdateCore.Snapshot,
                reason: String, iconData: Data?, savedAt: Date = Date()) -> Result<SaveResult, StoreError> {
        let fm = FileManager.default
        let dir = directory(for: appID)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return .failure(.writeFailed)
        }
        let safeIcon: Data? = {
            guard let iconData, !iconData.isEmpty,
                  iconData.count <= WebAppManifestUpdateCore.maxIconBytes,
                  iconData.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
            return iconData
        }()
        let entryID = UUID()
        let fileName = safeIcon == nil ? nil : iconFileName(entryID)
        let entry = WebAppManifestUpdateCore.HistoryEntry(
            id: entryID, savedAt: savedAt, reason: reason, snapshot: snapshot,
            iconPath: fileName, iconSHA256: safeIcon.map(sha256))
        let existing = load(appID: appID).entries
        let all = existing + [entry]
        let kept = WebAppManifestUpdateCore.prunedHistory(all, keep: WebAppManifestUpdateCore.historyCap)
        let dropped = all.filter { candidate in !kept.contains(where: { $0.id == candidate.id }) }
        if let fileName, let safeIcon {
            let target = dir.appendingPathComponent(fileName)
            do {
                try safeIcon.write(to: target, options: .atomic)
            } catch {
                return .failure(.writeFailed)
            }
        }
        if persist(appID: appID, entries: kept) != nil {
            if let fileName { try? fm.removeItem(at: dir.appendingPathComponent(fileName)) }
            return .failure(.writeFailed)
        }
        pruneIcons(appID: appID, kept: kept)
        revision += 1
        return .success(SaveResult(entry: entry, droppedEntries: dropped))
    }

    private func persist(appID: UUID, entries: [WebAppManifestUpdateCore.HistoryEntry]) -> StoreError? {
        struct File: Codable {
            var version: Int
            var entries: [WebAppManifestUpdateCore.HistoryEntry]
        }
        let fm = FileManager.default
        let dir = directory(for: appID)
        let dest = manifestURL(appID)
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(File(version: 1, entries: entries)),
              data.count <= Self.maxFileBytes else { return .writeFailed }
        let temp = dir.appendingPathComponent(".manifest-\(UUID().uuidString).tmp")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: temp, options: .atomic)
            guard let verify = try? Data(contentsOf: temp),
                  (try? JSONDecoder().decode(File.self, from: verify)) != nil else {
                try? fm.removeItem(at: temp)
                return .writeFailed
            }
            if fm.fileExists(atPath: dest.path) {
                let backup = backupURL(appID)
                try? fm.removeItem(at: backup)
                try? fm.copyItem(at: dest, to: backup)
                _ = try fm.replaceItemAt(dest, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: dest)
            }
            return nil
        } catch {
            try? fm.removeItem(at: temp)
            Self.log.error("manifest history write failed: \(error.localizedDescription, privacy: .public)")
            return .writeFailed
        }
    }

    private func pruneIcons(appID: UUID, kept: [WebAppManifestUpdateCore.HistoryEntry]) {
        let fm = FileManager.default
        let dir = directory(for: appID)
        let keep = Set(kept.compactMap(\.iconPath))
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names where name.hasPrefix("icon-") && name.hasSuffix(".png") {
            if !keep.contains(name) {
                try? fm.removeItem(at: dir.appendingPathComponent(name))
            }
        }
    }

    func removeAll(appID: UUID) {
        try? FileManager.default.removeItem(at: directory(for: appID))
        revision += 1
    }
}
