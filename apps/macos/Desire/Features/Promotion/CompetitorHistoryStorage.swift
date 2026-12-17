import Foundation
import os

/// 竞品历史本机文件存储（v0.9.37 P-08）：只写本地 `StorageRoot/promotion/`，
/// 不进 promotion 同步域；写前保留 `.bak`，读取损坏时回退空 map 并告知调用方。
@MainActor
enum CompetitorHistoryStorage {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "competitor-history")

    static var fileURL: URL {
        StorageRoot.directory
            .appendingPathComponent("promotion", isDirectory: true)
            .appendingPathComponent("competitorHistory.json")
    }

    static func load() -> (entries: [UUID: [CompetitorHistoryCore.ChangeRecord]], warning: String?) {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return ([:], nil) }
        guard let data = try? Data(contentsOf: url),
              let map = CompetitorHistoryCore.decode(data) else {
            log.warning("competitor history unreadable; starting empty")
            return ([:], "corrupt-history-file")
        }
        return (map, nil)
    }

    @discardableResult
    static func save(_ entries: [UUID: [CompetitorHistoryCore.ChangeRecord]]) -> Bool {
        guard let data = CompetitorHistoryCore.encode(entries) else { return false }
        let fm = FileManager.default
        let url = fileURL
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            if fm.fileExists(atPath: url.path) {
                let backup = url.appendingPathExtension("bak")
                try? fm.removeItem(at: backup)
                try? fm.copyItem(at: url, to: backup)
            }
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            log.error("competitor history save failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
