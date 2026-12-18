import Foundation

/// 办公文档多代保存备份历史服务（v0.9.39 O-12）。
///
/// `beginBackup` 把旧 `.bak` 轮换进 `.<name>.history/backup-…/` 再复制当前文件为 `.bak`；
/// 成功 `commitBackup` 裁剪到 3 份；失败 `rollbackBackup` 恢复保存前 `.bak`/历史。
/// `listHistory`/`restore` 用 `unzip -t` 校验 OOXML；restore 需 confirm、先快照当前、临时文件
/// 校验后原子替换，失败回滚；选中历史条目保留；不改 `.docx/.pptx/.xlsx` 之外的历史。
nonisolated enum OfficeBackupHistoryService {
    struct BackupReceipt: Equatable, Sendable {
        var target: URL
        var backup: URL
        var rotatedID: String?
        var createdBackup: Bool
        var supported: Bool

        init(target: URL, backup: URL, rotatedID: String?,
             createdBackup: Bool, supported: Bool) {
            self.target = target
            self.backup = backup
            self.rotatedID = rotatedID
            self.createdBackup = createdBackup
            self.supported = supported
        }
    }

    enum BackupError: String, Error, Equatable, Sendable {
        case backupFailed = "backup-failed"
        case backupHistoryFailed = "backup-history-failed"
    }

    static func failure(_ code: String, _ message: String = "") -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code,
                                  "error": "Error: \(code)"]
        if !message.isEmpty { out["message"] = message }
        return out
    }

    static func errorPayload(_ error: BackupError) -> [String: Any] {
        switch error {
        case .backupFailed:
            return failure(error.rawValue, "Could not create the .bak backup.")
        case .backupHistoryFailed:
            return failure(error.rawValue, "Could not rotate the previous .bak into history.")
        }
    }

    private static func normalizedPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\u{0}") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    private static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private static func fileSize(_ url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let number = attrs[.size] as? NSNumber else { return nil }
        return number.int64Value
    }

    private static func isValidOOXML(_ url: URL) -> Bool {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue, !isSymlink(url) else { return false }
        guard let output = try? ProcessTimeout.run(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-t", "-q", url.path],
            timeout: 10, discardStdout: true) else { return false }
        return output.status == 0
    }

    /// 写前备份：旧 `.bak` 轮换进历史（支持扩展），再复制当前文件为 `.bak`。
    /// 失败返回错误且调用方不应继续写补丁；支持扩展的失败会尽量恢复原 `.bak`/历史。
    static func beginBackup(for target: URL, now: Date = Date()) -> Result<BackupReceipt, BackupError> {
        let fm = FileManager.default
        let backup = OfficeBackupHistoryCore.backupURL(for: target)
        let supported = OfficeBackupHistoryCore.isSupported(url: target)
        var isDirectory: ObjCBool = false
        let exists = fm.fileExists(atPath: target.path, isDirectory: &isDirectory)
        if !exists || isDirectory.boolValue {
            return .success(BackupReceipt(target: target, backup: backup, rotatedID: nil,
                                          createdBackup: false, supported: supported))
        }

        if supported {
            var rotatedID: String?
            if fm.fileExists(atPath: backup.path) {
                let id = OfficeBackupHistoryCore.entryID(date: now)
                guard let entryDir = OfficeBackupHistoryCore.entryDirectory(target: target, id: id),
                      let entryFile = OfficeBackupHistoryCore.entryFileURL(target: target, id: id) else {
                    return .failure(.backupHistoryFailed)
                }
                do {
                    try fm.createDirectory(at: entryDir, withIntermediateDirectories: true)
                    try fm.moveItem(at: backup, to: entryFile)
                    rotatedID = id
                } catch {
                    if fm.fileExists(atPath: entryFile.path)
                        && !fm.fileExists(atPath: backup.path) {
                        try? fm.moveItem(at: entryFile, to: backup)
                    }
                    try? fm.removeItem(at: entryDir)
                    return .failure(.backupHistoryFailed)
                }
            }
            let temp = target.deletingLastPathComponent()
                .appendingPathComponent(".desire-office-backup-\(UUID().uuidString).tmp")
            do {
                try fm.copyItem(at: target, to: temp)
                if fm.fileExists(atPath: backup.path) {
                    try fm.removeItem(at: backup)
                }
                try fm.moveItem(at: temp, to: backup)
                return .success(BackupReceipt(target: target, backup: backup,
                                              rotatedID: rotatedID, createdBackup: true,
                                              supported: true))
            } catch {
                try? fm.removeItem(at: temp)
                if let rotatedID,
                   let entryDir = OfficeBackupHistoryCore.entryDirectory(target: target, id: rotatedID),
                   let entryFile = OfficeBackupHistoryCore.entryFileURL(target: target, id: rotatedID) {
                    if fm.fileExists(atPath: backup.path) {
                        try? fm.removeItem(at: backup)
                    }
                    if fm.fileExists(atPath: entryFile.path) {
                        try? fm.moveItem(at: entryFile, to: backup)
                    }
                    try? fm.removeItem(at: entryDir)
                } else if !fm.fileExists(atPath: backup.path) {
                    // 没有旧 .bak 可轮换时，备份未写成，无需清理。
                }
                return .failure(.backupFailed)
            }
        }

        // 非 docx/pptx/xlsx：保持旧 .bak 行为，不创建历史。
        do {
            if fm.fileExists(atPath: backup.path) {
                try fm.removeItem(at: backup)
            }
            try fm.copyItem(at: target, to: backup)
            return .success(BackupReceipt(target: target, backup: backup, rotatedID: nil,
                                          createdBackup: true, supported: false))
        } catch {
            return .failure(.backupFailed)
        }
    }

    enum BeginResult {
        case success(BackupReceipt)
        case failure([String: Any])
    }

    /// 桥/工具入口便捷包装：失败时直接返回可写入 JSON 响应的错误字典。
    static func beginResult(for target: URL) -> BeginResult {
        switch beginBackup(for: target) {
        case .success(let receipt): return .success(receipt)
        case .failure(let error): return .failure(errorPayload(error))
        }
    }

    /// 保存成功后调用：历史裁剪到最近 3 份（`protecting` 条目永不删除）；失败 best-effort。
    static func commitBackup(_ receipt: BackupReceipt,
                             protecting: Set<String> = []) {
        guard receipt.supported, receipt.createdBackup else { return }
        let fm = FileManager.default
        let dir = OfficeBackupHistoryCore.historyDirectory(for: receipt.target)
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        var entries: [(id: String, savedAt: Date)] = []
        for name in names where OfficeBackupHistoryCore.validateEntryID(name) {
            var isDirectory: ObjCBool = false
            let path = dir.appendingPathComponent(name).path
            guard fm.fileExists(atPath: path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            let mtime = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            let date = OfficeBackupHistoryCore.parseDate(name) ?? mtime ?? Date.distantPast
            entries.append((name, date))
        }
        for stale in OfficeBackupHistoryCore.pruned(
            entries, keep: OfficeBackupHistoryCore.maxHistory, protecting: protecting) {
            try? fm.removeItem(at: dir.appendingPathComponent(stale, isDirectory: true))
        }
    }

    /// 保存失败时调用：删除新 `.bak` 并把轮换的历史条目移回 `.bak`，清理空 entry 目录。
    static func rollbackBackup(_ receipt: BackupReceipt) {
        guard receipt.createdBackup else { return }
        let fm = FileManager.default
        if receipt.supported,
           let rotatedID = receipt.rotatedID,
           let entryDir = OfficeBackupHistoryCore.entryDirectory(target: receipt.target, id: rotatedID),
           let entryFile = OfficeBackupHistoryCore.entryFileURL(target: receipt.target, id: rotatedID) {
            try? fm.removeItem(at: receipt.backup)
            if fm.fileExists(atPath: entryFile.path) {
                try? fm.moveItem(at: entryFile, to: receipt.backup)
            }
            try? fm.removeItem(at: entryDir)
        } else {
            try? fm.removeItem(at: receipt.backup)
        }
    }

    private static func listHistorySync(path rawPath: String) -> [String: Any] {
        guard let path = normalizedPath(rawPath) else {
            return failure("invalid-input", "path is required")
        }
        let target = URL(fileURLWithPath: path)
        let supported = OfficeBackupHistoryCore.isSupported(url: target)
        let backup = OfficeBackupHistoryCore.backupURL(for: target)
        let fm = FileManager.default
        let backupAvailable = fm.fileExists(atPath: backup.path)
        if !supported {
            var out: [String: Any] = [
                "ok": true, "path": path, "supported": false,
                "backupAvailable": backupAvailable, "backupValid": false,
                "history": [], "invalidCount": 0, "totalBytes": 0,
                "maxHistory": OfficeBackupHistoryCore.maxHistory,
            ]
            if backupAvailable, let bytes = fileSize(backup) { out["backupBytes"] = bytes }
            return out
        }
        let backupValid = backupAvailable && isValidOOXML(backup)
        let dir = OfficeBackupHistoryCore.historyDirectory(for: target)
        var infos: [OfficeBackupHistoryCore.EntryInfo] = []
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        for name in names where OfficeBackupHistoryCore.validateEntryID(name) {
            var isDirectory: ObjCBool = false
            let dirPath = dir.appendingPathComponent(name).path
            guard fm.fileExists(atPath: dirPath, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            guard let entryFile = OfficeBackupHistoryCore.entryFileURL(target: target, id: name) else {
                continue
            }
            let mtime = (try? fm.attributesOfItem(atPath: dirPath))?[.modificationDate] as? Date
            let savedAt = OfficeBackupHistoryCore.parseDate(name) ?? mtime ?? Date.distantPast
            let exists = fm.fileExists(atPath: entryFile.path)
            let bytes = exists ? (fileSize(entryFile) ?? 0) : 0
            let valid = exists && isValidOOXML(entryFile)
            infos.append(OfficeBackupHistoryCore.EntryInfo(
                id: name, savedAt: savedAt, valid: valid, bytes: bytes))
        }
        infos.sort { a, b in
            if a.savedAt != b.savedAt { return a.savedAt > b.savedAt }
            return a.id > b.id
        }
        let summary = OfficeBackupHistoryCore.summary(infos)
        var out: [String: Any] = [
            "ok": true, "path": path, "supported": true,
            "backupAvailable": backupAvailable, "backupValid": backupValid,
            "history": infos.map(\.bridgeJSON),
            "invalidCount": summary.invalidCount,
            "totalBytes": summary.totalBytes,
            "maxHistory": OfficeBackupHistoryCore.maxHistory,
        ]
        if backupAvailable, let bytes = fileSize(backup) { out["backupBytes"] = bytes }
        return out
    }

    /// 只读列出 `.bak` 状态与历史条目（后台 detached 做磁盘/unzip 校验）。
    static func listHistory(path rawPath: String) async -> [String: Any] {
        let task = Task.detached(priority: .userInitiated) {
            listHistorySync(path: rawPath)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private static func restoreSync(path rawPath: String, backupID: String,
                                    confirm: Bool) -> [String: Any] {
        guard confirm else {
            return failure("confirm-required", "confirm=true is required to restore a backup")
        }
        guard let path = normalizedPath(rawPath) else {
            return failure("invalid-input", "path is required")
        }
        let target = URL(fileURLWithPath: path)
        guard OfficeBackupHistoryCore.isSupported(url: target) else {
            return failure("unsupported-type", "Backup history only supports .docx, .pptx and .xlsx")
        }
        guard OfficeBackupHistoryCore.validateEntryID(backupID) else {
            return failure("invalid-input", "invalid backup id")
        }
        let fm = FileManager.default
        guard let entryDir = OfficeBackupHistoryCore.entryDirectory(target: target, id: backupID),
              fm.fileExists(atPath: entryDir.path) else {
            return failure("history-not-found", "Backup version not found")
        }
        guard let entryFile = OfficeBackupHistoryCore.entryFileURL(target: target, id: backupID) else {
            return failure("invalid-input", "invalid backup id")
        }
        let historyRoot = OfficeBackupHistoryCore.historyDirectory(for: target)
            .standardizedFileURL.path
        let entryPath = entryFile.standardizedFileURL.path
        guard entryPath.hasPrefix(historyRoot + "/"),
              fm.fileExists(atPath: entryFile.path) else {
            return failure("invalid-backup", "Backup file is missing or outside history")
        }
        if isSymlink(target) {
            return failure("write-failed", "Target path is a symbolic link")
        }
        var targetIsDirectory: ObjCBool = false
        let targetExists = fm.fileExists(atPath: target.path, isDirectory: &targetIsDirectory)
        if targetExists && targetIsDirectory.boolValue {
            return failure("write-failed", "Target path is a directory")
        }
        guard isValidOOXML(entryFile) else {
            return failure("invalid-backup", "Backup file is corrupted or not a valid OOXML package")
        }

        var receipt: BackupReceipt?
        if targetExists {
            switch beginBackup(for: target) {
            case .failure(let error):
                return errorPayload(error)
            case .success(let value):
                receipt = value
            }
        }

        let ext = target.pathExtension.isEmpty ? "office" : target.pathExtension
        let temp = target.deletingLastPathComponent()
            .appendingPathComponent(".desire-office-restore-\(UUID().uuidString).\(ext)")
        do {
            try fm.copyItem(at: entryFile, to: temp)
        } catch {
            if let receipt { rollbackBackup(receipt) }
            return failure("restore-failed", "Could not stage the restored backup")
        }
        guard isValidOOXML(temp) else {
            try? fm.removeItem(at: temp)
            if let receipt { rollbackBackup(receipt) }
            return failure("invalid-backup", "Staged backup failed validation")
        }
        do {
            if fm.fileExists(atPath: target.path) {
                _ = try fm.replaceItemAt(target, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: target)
            }
        } catch {
            try? fm.removeItem(at: temp)
            if let receipt { rollbackBackup(receipt) }
            return failure("restore-failed", "Could not write the restored backup")
        }
        if let receipt {
            commitBackup(receipt, protecting: [backupID])
        }
        let backupPath = receipt?.backup.path ?? OfficeBackupHistoryCore.backupURL(for: target).path
        return [
            "ok": true,
            "restored": true,
            "path": path,
            "historyID": backupID,
            "backupPath": backupPath,
        ]
    }

    /// 恢复指定历史版本：需 confirm；当前文件进 `.bak`；选中条目保留；失败回滚。
    static func restore(path rawPath: String, backupID: String, confirm: Bool) async -> [String: Any] {
        let task = Task.detached(priority: .userInitiated) {
            restoreSync(path: rawPath, backupID: backupID, confirm: confirm)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - History management (v0.9.40 O-13)

    private static func failureWith(_ code: String, _ message: String,
                                    extra: [String: Any] = [:]) -> [String: Any] {
        var out = failure(code, message)
        for (key, value) in extra { out[key] = value }
        return out
    }

    private static func historyEntryDirectories(target: URL) -> [String: URL] {
        let fm = FileManager.default
        let dir = OfficeBackupHistoryCore.historyDirectory(for: target)
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        var result: [String: URL] = [:]
        for name in names where OfficeBackupHistoryCore.validateEntryID(name) {
            let url = dir.appendingPathComponent(name, isDirectory: true)
            guard let attrs = try? fm.attributesOfItem(atPath: url.path),
                  (attrs[.type] as? FileAttributeType) == .typeDirectory else { continue }
            result[name] = url
        }
        return result
    }

    private static func deleteHistorySync(path rawPath: String, backupID: String,
                                          confirm: Bool) -> [String: Any] {
        guard confirm else {
            return failure("confirm-required", "confirm=true is required to delete a backup")
        }
        guard let path = normalizedPath(rawPath) else {
            return failure("invalid-input", "path is required")
        }
        let target = URL(fileURLWithPath: path)
        guard OfficeBackupHistoryCore.isSupported(url: target) else {
            return failure("unsupported-type", "Backup history only supports .docx, .pptx and .xlsx")
        }
        guard OfficeBackupHistoryCore.validateEntryID(backupID) else {
            return failure("invalid-input", "invalid backup id")
        }
        let fm = FileManager.default
        let historyDir = OfficeBackupHistoryCore.historyDirectory(for: target)
            .standardizedFileURL
        guard let entryDir = OfficeBackupHistoryCore.entryDirectory(target: target, id: backupID) else {
            return failure("invalid-input", "invalid backup id")
        }
        let entryPath = entryDir.standardizedFileURL.path
        let historyPath = historyDir.path
        guard entryPath.hasPrefix(historyPath + "/"),
              entryDir.standardizedFileURL.deletingLastPathComponent().path == historyPath else {
            return failure("invalid-input", "invalid backup path")
        }
        guard let attrs = try? fm.attributesOfItem(atPath: entryPath) else {
            return failure("history-not-found", "Backup version not found")
        }
        guard (attrs[.type] as? FileAttributeType) == .typeDirectory else {
            return failure("invalid-input", "backup entry is not a directory")
        }
        do {
            try fm.removeItem(at: entryDir.standardizedFileURL)
        } catch {
            return failure("write-failed", "Could not delete the backup version")
        }
        let remaining = historyEntryDirectories(target: target).count
        return [
            "ok": true,
            "deleted": true,
            "historyID": backupID,
            "removed": 1,
            "remaining": remaining,
        ]
    }

    /// 删除一条历史版本（需 confirm；只删历史目录内该直接子目录，不碰当前文件/.bak）。
    static func deleteHistory(path rawPath: String, backupID: String,
                              confirm: Bool) async -> [String: Any] {
        let task = Task.detached(priority: .userInitiated) {
            deleteHistorySync(path: rawPath, backupID: backupID, confirm: confirm)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private static func clearInvalidHistorySync(path rawPath: String,
                                                confirm: Bool) -> [String: Any] {
        guard confirm else {
            return failure("confirm-required", "confirm=true is required to clear invalid backups")
        }
        guard let path = normalizedPath(rawPath) else {
            return failure("invalid-input", "path is required")
        }
        let target = URL(fileURLWithPath: path)
        guard OfficeBackupHistoryCore.isSupported(url: target) else {
            return failure("unsupported-type", "Backup history only supports .docx, .pptx and .xlsx")
        }
        let fm = FileManager.default
        let dirs = historyEntryDirectories(target: target)
        let total = dirs.count
        var invalid: [(String, URL)] = []
        for (id, url) in dirs {
            guard let entryFile = OfficeBackupHistoryCore.entryFileURL(target: target, id: id) else {
                continue
            }
            if !isValidOOXML(entryFile) {
                invalid.append((id, url))
            }
        }
        invalid.sort { $0.0 < $1.0 }
        var removedIDs: [String] = []
        for (id, url) in invalid {
            do {
                try fm.removeItem(at: url)
                removedIDs.append(id)
            } catch {
                let remaining = total - removedIDs.count
                return failureWith("write-failed", "Could not clear invalid backups", extra: [
                    "removed": removedIDs.count,
                    "removedIDs": removedIDs,
                    "remaining": remaining,
                    "invalidRemaining": invalid.count - removedIDs.count,
                ])
            }
        }
        let remaining = total - removedIDs.count
        return [
            "ok": true,
            "removed": removedIDs.count,
            "removedIDs": removedIDs,
            "remaining": remaining,
            "invalidRemaining": 0,
        ]
    }

    /// 清除所有无效历史条目（需 confirm；只碰合法 entryID 的历史子目录，不碰有效条目/当前文件/.bak）。
    static func clearInvalidHistory(path rawPath: String, confirm: Bool) async -> [String: Any] {
        let task = Task.detached(priority: .userInitiated) {
            clearInvalidHistorySync(path: rawPath, confirm: confirm)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private static func exportHistorySync(path rawPath: String, backupID: String,
                                          output rawOutput: String,
                                          overwrite: Bool) -> [String: Any] {
        guard let path = normalizedPath(rawPath) else {
            return failure("invalid-input", "path is required")
        }
        let target = URL(fileURLWithPath: path)
        guard OfficeBackupHistoryCore.isSupported(url: target) else {
            return failure("unsupported-type", "Backup history only supports .docx, .pptx and .xlsx")
        }
        guard OfficeBackupHistoryCore.validateEntryID(backupID) else {
            return failure("invalid-input", "invalid backup id")
        }
        let fm = FileManager.default
        let historyDir = OfficeBackupHistoryCore.historyDirectory(for: target)
            .standardizedFileURL
        guard let entryDir = OfficeBackupHistoryCore.entryDirectory(target: target, id: backupID) else {
            return failure("invalid-input", "invalid backup id")
        }
        let entryPath = entryDir.standardizedFileURL.path
        guard entryPath.hasPrefix(historyDir.path + "/"),
              entryDir.standardizedFileURL.deletingLastPathComponent().path == historyDir.path,
              let attrs = try? fm.attributesOfItem(atPath: entryPath) else {
            return failure("history-not-found", "Backup version not found")
        }
        guard (attrs[.type] as? FileAttributeType) == .typeDirectory else {
            return failure("invalid-input", "backup entry is not a directory")
        }
        guard let entryFile = OfficeBackupHistoryCore.entryFileURL(target: target, id: backupID),
              entryFile.standardizedFileURL.path.hasPrefix(entryPath + "/"),
              let fileAttrs = try? fm.attributesOfItem(atPath: entryFile.path),
              (fileAttrs[.type] as? FileAttributeType) == .typeRegular,
              let sourceSize = fileSize(entryFile) else {
            return failure("invalid-backup", "Backup file is missing or unreadable")
        }
        guard isValidOOXML(entryFile) else {
            return failure("invalid-backup", "Backup file is corrupted or not a valid OOXML package")
        }
        let outputPath: String
        switch OfficeBackupHistoryCore.validateOutputPath(rawOutput, target: target) {
        case .failure(let error):
            return failure(error.rawValue, "The output path must be a new file with the same extension")
        case .success(let normalized):
            outputPath = normalized
        }
        let outputURL = URL(fileURLWithPath: outputPath)
        var isDirectory: ObjCBool = false
        let exists = fm.fileExists(atPath: outputPath, isDirectory: &isDirectory)
        if exists {
            if isDirectory.boolValue || isSymlink(outputURL) {
                return failure("invalid-output", "The output path must be a new file")
            }
            if !overwrite { return failure("output-exists", "The output file already exists") }
        }
        let parent = outputURL.deletingLastPathComponent()
        let temp = parent.appendingPathComponent(
            ".\(outputURL.lastPathComponent).desire-export-\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: temp.path, contents: nil) else {
            return failure("write-failed", "Could not stage the exported backup")
        }
        do {
            let input = try FileHandle(forReadingFrom: entryFile)
            let output = try FileHandle(forWritingTo: temp)
            do {
                while let data = try input.read(upToCount: 1_048_576), !data.isEmpty {
                    try output.write(contentsOf: data)
                }
                try output.synchronize()
                try input.close()
                try output.close()
            } catch {
                try? input.close()
                try? output.close()
                try? fm.removeItem(at: temp)
                return failure("write-failed", "Could not copy the backup version")
            }
        } catch {
            try? fm.removeItem(at: temp)
            return failure("write-failed", "Could not stage the exported backup")
        }
        guard fileSize(temp) == sourceSize, isValidOOXML(temp) else {
            try? fm.removeItem(at: temp)
            return failure("write-failed", "Exported backup failed validation")
        }
        if fm.fileExists(atPath: outputPath) {
            guard overwrite else {
                try? fm.removeItem(at: temp)
                return failure("output-exists", "The output file already exists")
            }
            if isSymlink(outputURL) {
                try? fm.removeItem(at: temp)
                return failure("invalid-output", "The output path must be a new file")
            }
            do {
                _ = try fm.replaceItemAt(outputURL, withItemAt: temp)
            } catch {
                try? fm.removeItem(at: temp)
                return failure("write-failed", "Could not replace the output file")
            }
        } else {
            do {
                try fm.moveItem(at: temp, to: outputURL)
            } catch {
                try? fm.removeItem(at: temp)
                if fm.fileExists(atPath: outputPath) {
                    return failure("output-exists", "The output file already exists")
                }
                return failure("write-failed", "Could not write the exported backup")
            }
        }
        return [
            "ok": true,
            "historyID": backupID,
            "output": outputPath,
            "filename": outputURL.lastPathComponent,
            "bytes": sourceSize,
        ]
    }

    /// 把有效历史版本另存为新文件（流式复制→回读校验→原子换入；不碰 target/.bak/history）。
    static func exportHistory(path rawPath: String, backupID: String,
                              output rawOutput: String,
                              overwrite: Bool = false) async -> [String: Any] {
        let task = Task.detached(priority: .userInitiated) {
            exportHistorySync(path: rawPath, backupID: backupID,
                              output: rawOutput, overwrite: overwrite)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
