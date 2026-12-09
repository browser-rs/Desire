import CryptoKit
import Foundation

/// 更新回滚的纯逻辑（v0.9.7 件 R2，Foundation + CryptoKit）。
///
/// 更新替换前把当前 `.app` 整包复制到 `<存储根>/updates/previous/Desire.app`，
/// 并写一份记录（版本/build/来源/树哈希）。只保留一份（上一版）；恢复由用户
/// 显式触发，**绝不自动回滚**（避免更新↔回滚循环）。
///
/// 目录哈希用于"备份是否被改动"的审计；真正的身份校验在 `UpdateChecker`
/// （codesign --verify + 与运行中证书绑定）。
nonisolated enum UpdateRollbackCore {
    struct BackupRecord: Codable, Equatable, Sendable {
        var version: String
        var build: String
        var createdAt: Date
        var sourcePath: String
        var treeHash: String
    }

    static func updatesDirectory(root: URL) -> URL {
        root.appendingPathComponent("updates", isDirectory: true)
    }

    static func previousDirectory(root: URL) -> URL {
        updatesDirectory(root: root).appendingPathComponent("previous", isDirectory: true)
    }

    static func backupAppURL(root: URL) -> URL {
        previousDirectory(root: root).appendingPathComponent("Desire.app", isDirectory: true)
    }

    static func recordURL(root: URL) -> URL {
        previousDirectory(root: root).appendingPathComponent("backup.json")
    }

    /// 目录树哈希：相对路径排序 + 路径/内容累积（与插件包同一套判定）。
    /// 跳过 `.DS_Store` 与符号链接，结果不受遍历顺序影响。
    static func treeHash(of directory: URL) throws -> String {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]) else {
            throw RollbackError.unreadable(directory.path)
        }
        var files: [(String, URL)] = []
        for case let fileURL as URL in enumerator {
            guard fileURL.lastPathComponent != ".DS_Store" else { continue }
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            let relative = fileURL.path.replacingOccurrences(of: directory.path + "/", with: "")
            files.append((relative, fileURL))
        }
        files.sort { $0.0 < $1.0 }
        var hasher = SHA256()
        for (relative, fileURL) in files {
            guard let data = try? Data(contentsOf: fileURL) else {
                throw RollbackError.unreadable(relative)
            }
            hasher.update(data: Data(relative.utf8))
            hasher.update(data: Data([0]))
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func encode(_ record: BackupRecord) throws -> Data {
        try JSONEncoder().encode(record)
    }

    static func decode(_ data: Data) throws -> BackupRecord {
        try JSONDecoder().decode(BackupRecord.self, from: data)
    }

    /// 备份是否可用（应用层还应再做 codesign 校验）。
    static func validate(backupApp: URL, record: BackupRecord?) -> Bool {
        guard let record else { return false }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: backupApp.path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        let executable = backupApp.appendingPathComponent("Contents/MacOS/Desire")
        guard fm.fileExists(atPath: executable.path) else { return false }
        guard let data = try? Data(contentsOf: backupApp.appendingPathComponent("Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil) as? [String: Any] else {
            return false
        }
        let version = plist["CFBundleShortVersionString"] as? String ?? ""
        let build = plist["CFBundleVersion"] as? String ?? ""
        return version == record.version && build == record.build
    }

    enum RollbackError: LocalizedError {
        case unreadable(String)
        case noBackup
        case invalidBackup(String)
        case backupFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadable(let path): "Couldn't read \(path)"
            case .noBackup: "No previous version is available to restore."
            case .invalidBackup(let detail): "The previous version backup is invalid: \(detail)"
            case .backupFailed(let detail): "Couldn't back up the current version: \(detail)"
            }
        }
    }
}
