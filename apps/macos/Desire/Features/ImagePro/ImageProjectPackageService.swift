import CoreGraphics
import Foundation
import os

/// `.desimage` 原子保存、独立回读校验、备份与恢复服务（v0.9.37 I-08）。
///
/// 保存只写新临时包，验证通过后才备份旧包并换入；失败保留旧目标。
/// 恢复必须显式 `confirm=true`，损坏目标保留为 `.corrupt-*`，不自动删除用户数据。
@MainActor
enum ImageProjectPackageService {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "image-project-save")

    struct SaveOutcome: Equatable, Sendable {
        var ok: Bool
        var code: String?
        var message: String
        var backupPath: String?
        var fileCount: Int
        var bytes: Int

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = ["ok": ok, "verified": ok,
                                      "fileCount": fileCount, "bytes": bytes]
            if let backupPath { out["backupPath"] = backupPath }
            if let code {
                out["code"] = code
                out["error"] = "Error: \(code)"
            }
            if !message.isEmpty { out["message"] = message }
            return out
        }
    }

    private nonisolated static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private nonisolated static func relativeFiles(in root: URL) -> Set<String> {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return [] }
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        guard let enumerator = fm.enumerator(
            at: base,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]) else { return [] }
        var out = Set<String>()
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            let path = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard path.hasPrefix(base.path + "/") else { continue }
            out.insert(String(path.dropFirst(base.path.count + 1)))
        }
        return out
    }

    /// 供保存与整理副本共用：校验 manifest/期望集合/位图与蒙版可解码。
    nonisolated static func inspectPackage(_ root: URL, exact: Bool) -> (valid: Bool, code: String?) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            return (false, "project-not-found")
        }
        let manifestURL = root.appendingPathComponent(ImageEditorProjectManifest.FileLayout.manifest)
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(ImageEditorProjectManifest.self, from: data) else {
            return (false, "invalid-package")
        }
        if ImageProjectSaveCore.validateManifest(manifest) != nil {
            return (false, "verification-failed")
        }
        let present = relativeFiles(in: root)
        let expected = ImageProjectSaveCore.expectedSet(for: manifest)
        if !ImageProjectSaveCore.missingFiles(expected: expected, present: present).isEmpty {
            return (false, "verification-failed")
        }
        if exact, !ImageProjectSaveCore.extraFiles(expected: expected, present: present).isEmpty {
            return (false, "verification-failed")
        }
        for layer in manifest.layers {
            if layer.hasBitmap && !layer.isAdjustment {
                let url = root.appendingPathComponent(
                    ImageEditorProjectManifest.FileLayout.layer(layer.id))
                guard !isSymlink(url), ImageTransforms.load(from: url) != nil else {
                    return (false, "verification-failed")
                }
            }
            if layer.hasMask {
                let url = root.appendingPathComponent(
                    ImageEditorProjectManifest.FileLayout.mask(layer.id))
                guard !isSymlink(url), ImageTransforms.load(from: url) != nil else {
                    return (false, "verification-failed")
                }
            }
        }
        return (true, nil)
    }

    @discardableResult
    static func save(manifest: ImageEditorProjectManifest,
                     bitmaps: [UUID: CGImage], masks: [UUID: CGImage],
                     to rawTarget: URL) -> SaveOutcome {
        let fm = FileManager.default
        let target = rawTarget.standardizedFileURL
        if isSymlink(target) {
            return SaveOutcome(ok: false, code: "target-symlink",
                               message: "Target project is a symlink", backupPath: nil,
                               fileCount: 0, bytes: 0)
        }
        if let error = ImageProjectSaveCore.validateManifest(manifest) {
            return SaveOutcome(ok: false, code: "invalid-input",
                               message: error, backupPath: nil, fileCount: 0, bytes: 0)
        }
        var parentIsDir: ObjCBool = false
        let parent = target.deletingLastPathComponent()
        guard fm.fileExists(atPath: parent.path, isDirectory: &parentIsDir),
              parentIsDir.boolValue else {
            return SaveOutcome(ok: false, code: "invalid-input",
                               message: "Parent directory does not exist",
                               backupPath: nil, fileCount: 0, bytes: 0)
        }
        let temp = ImageProjectSaveCore.tempURL(for: target)
        do {
            if fm.fileExists(atPath: temp.path) { try? fm.removeItem(at: temp) }
            try fm.createDirectory(at: temp.appendingPathComponent("layers"),
                                   withIntermediateDirectories: true)
            try fm.createDirectory(at: temp.appendingPathComponent("masks"),
                                   withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(manifest).write(
                to: temp.appendingPathComponent(
                    ImageEditorProjectManifest.FileLayout.manifest))
            for layer in manifest.layers {
                if layer.hasBitmap && !layer.isAdjustment {
                    guard let bitmap = bitmaps[layer.id] else {
                        throw NSError(domain: "imageProjectSave", code: 1, userInfo: [
                            NSLocalizedDescriptionKey: "missing layer bitmap"])
                    }
                    try ImageTransforms.save(
                        bitmap,
                        to: temp.appendingPathComponent(
                            ImageEditorProjectManifest.FileLayout.layer(layer.id)),
                        options: .default, sourceProperties: nil)
                }
                if layer.hasMask {
                    guard let mask = masks[layer.id] else {
                        throw NSError(domain: "imageProjectSave", code: 2, userInfo: [
                            NSLocalizedDescriptionKey: "missing layer mask"])
                    }
                    try ImageTransforms.save(
                        mask,
                        to: temp.appendingPathComponent(
                            ImageEditorProjectManifest.FileLayout.mask(layer.id)),
                        options: .default, sourceProperties: nil)
                }
            }
            let verification = inspectPackage(temp, exact: true)
            guard verification.valid else {
                try? fm.removeItem(at: temp)
                return SaveOutcome(ok: false, code: verification.code ?? "verification-failed",
                                   message: "Staged project did not verify",
                                   backupPath: nil, fileCount: 0, bytes: 0)
            }
            let expected = ImageProjectSaveCore.expectedSet(for: manifest)
            let fileCount = expected.files.count
            let bytes = relativeFiles(in: temp).reduce(0) { total, rel in
                let values = try? temp.appendingPathComponent(rel)
                    .resourceValues(forKeys: [.fileSizeKey])
                return total + (values?.fileSize ?? 0)
            }
            var backupPath: String?
            if fm.fileExists(atPath: target.path) {
                let backup = ImageProjectSaveCore.backupURL(for: target)
                var rotatedBackupURL: URL?
                if fm.fileExists(atPath: backup.path) {
                    do {
                        rotatedBackupURL = try rotateBackupToHistory(backup, target: target)
                    } catch {
                        try? fm.removeItem(at: temp)
                        return SaveOutcome(ok: false, code: "backup-failed",
                                           message: error.localizedDescription,
                                           backupPath: nil, fileCount: fileCount, bytes: bytes)
                    }
                }
                do {
                    try fm.moveItem(at: target, to: backup)
                } catch {
                    restoreRotatedBackup(rotatedBackupURL, target: target)
                    try? fm.removeItem(at: temp)
                    return SaveOutcome(ok: false, code: "backup-failed",
                                       message: error.localizedDescription,
                                       backupPath: nil, fileCount: fileCount, bytes: bytes)
                }
                do {
                    try fm.moveItem(at: temp, to: target)
                } catch {
                    try? fm.moveItem(at: backup, to: target)
                    restoreRotatedBackup(rotatedBackupURL, target: target)
                    try? fm.removeItem(at: temp)
                    return SaveOutcome(ok: false, code: "swap-failed",
                                       message: error.localizedDescription,
                                       backupPath: nil, fileCount: fileCount, bytes: bytes)
                }
                backupPath = backup.path
                pruneHistory(for: target)
            } else {
                do {
                    try fm.moveItem(at: temp, to: target)
                } catch {
                    try? fm.removeItem(at: temp)
                    return SaveOutcome(ok: false, code: "save-failed",
                                       message: error.localizedDescription,
                                       backupPath: nil, fileCount: fileCount, bytes: bytes)
                }
            }
            try? fm.removeItem(at: temp)
            return SaveOutcome(ok: true, code: nil, message: "", backupPath: backupPath,
                               fileCount: fileCount, bytes: bytes)
        } catch {
            try? fm.removeItem(at: temp)
            let message = error.localizedDescription
            return SaveOutcome(ok: false,
                               code: message.contains("missing layer") ? "verification-failed" : "save-failed",
                               message: message, backupPath: nil, fileCount: 0, bytes: 0)
        }
    }

    // MARK: - Backup history (v0.9.38 I-09)

    private static func rotateBackupToHistory(_ backup: URL, target: URL) throws -> URL {
        let fm = FileManager.default
        let historyDir = ImageProjectBackupHistoryCore.historyDirectory(for: target)
        try fm.createDirectory(at: historyDir, withIntermediateDirectories: true)
        var id = ImageProjectBackupHistoryCore.entryID()
        while fm.fileExists(atPath: historyDir.appendingPathComponent(id).path) {
            id = ImageProjectBackupHistoryCore.entryID()
        }
        let destination = historyDir.appendingPathComponent(id, isDirectory: true)
        try fm.moveItem(at: backup, to: destination)
        return destination
    }

    private static func restoreRotatedBackup(_ rotated: URL?, target: URL) {
        guard let rotated else { return }
        let fm = FileManager.default
        let backup = ImageProjectSaveCore.backupURL(for: target)
        try? fm.removeItem(at: backup)
        try? fm.moveItem(at: rotated, to: backup)
    }

    private static func pruneHistory(for target: URL) {
        let fm = FileManager.default
        let dir = ImageProjectBackupHistoryCore.historyDirectory(for: target)
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        let entries: [(id: String, date: Date)] = names.compactMap { name in
            guard ImageProjectBackupHistoryCore.validateEntryID(name) else { return nil }
            let url = dir.appendingPathComponent(name)
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let mtime = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
            return (name, ImageProjectBackupHistoryCore.parseDate(name) ?? mtime)
        }
        for stale in ImageProjectBackupHistoryCore.pruned(entries) {
            try? fm.removeItem(at: dir.appendingPathComponent(stale, isDirectory: true))
        }
    }

    private static func packageSummary(_ root: URL) -> (valid: Bool, bytes: Int?, fileCount: Int?, layerCount: Int?) {
        let valid = inspectPackage(root, exact: false).valid
        let files = relativeFiles(in: root)
        var bytes = 0
        for rel in files {
            let values = try? root.appendingPathComponent(rel).resourceValues(forKeys: [.fileSizeKey])
            bytes += values?.fileSize ?? 0
        }
        let manifestURL = root.appendingPathComponent(ImageEditorProjectManifest.FileLayout.manifest)
        let manifest = (try? Data(contentsOf: manifestURL))
            .flatMap { try? JSONDecoder().decode(ImageEditorProjectManifest.self, from: $0) }
        return (valid, valid ? bytes : nil, valid ? files.count : nil, valid ? manifest?.layers.count : nil)
    }

    private static func historyEntries(for target: URL) -> [ImageProjectBackupHistoryCore.EntryInfo] {
        let fm = FileManager.default
        let dir = ImageProjectBackupHistoryCore.historyDirectory(for: target)
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        var entries: [ImageProjectBackupHistoryCore.EntryInfo] = []
        for name in names where ImageProjectBackupHistoryCore.validateEntryID(name) {
            let url = dir.appendingPathComponent(name, isDirectory: true)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let mtime = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
            let savedAt = ImageProjectBackupHistoryCore.parseDate(name) ?? mtime
            let summary = packageSummary(url)
            entries.append(.init(id: name, savedAt: savedAt, valid: summary.valid,
                                 bytes: summary.bytes, fileCount: summary.fileCount,
                                 layerCount: summary.layerCount))
        }
        return entries.sorted { a, b in
            a.savedAt != b.savedAt ? a.savedAt > b.savedAt : a.id > b.id
        }
    }

    private static func entryBridgeJSON(_ entry: ImageProjectBackupHistoryCore.EntryInfo) -> [String: Any] {
        var out: [String: Any] = [
            "id": entry.id,
            "savedAt": entry.savedAt.timeIntervalSince1970,
            "savedAtISO": ISO8601DateFormatter().string(from: entry.savedAt),
            "valid": entry.valid,
        ]
        if let bytes = entry.bytes { out["bytes"] = bytes }
        if let fileCount = entry.fileCount { out["fileCount"] = fileCount }
        if let layerCount = entry.layerCount { out["layerCount"] = layerCount }
        return out
    }

    static func backupHistory(path rawPath: String) -> [String: Any] {
        let target = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            .standardizedFileURL
        let backup = ImageProjectSaveCore.backupURL(for: target)
        let available = FileManager.default.fileExists(atPath: backup.path)
        let valid = available ? inspectPackage(backup, exact: false).valid : false
        let entries = historyEntries(for: target)
        let invalid = entries.filter { !$0.valid }.count
        return ["ok": true, "path": target.path,
                "backupAvailable": available, "backupValid": valid,
                "history": entries.map(entryBridgeJSON),
                "invalidHistoryCount": invalid]
    }

    static func backupStatus(path rawPath: String) -> [String: Any] {
        let target = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            .standardizedFileURL
        let backup = ImageProjectSaveCore.backupURL(for: target)
        let available = FileManager.default.fileExists(atPath: backup.path)
        let valid = available ? inspectPackage(backup, exact: false).valid : false
        let entries = historyEntries(for: target)
        return ["available": available, "valid": valid, "path": backup.path,
                "historyCount": entries.count,
                "historyInvalidCount": entries.filter { !$0.valid }.count]
    }

    static func recover(path rawPath: String, confirm: Bool,
                        backupID: String? = nil) -> [String: Any] {
        let fm = FileManager.default
        let target = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            .standardizedFileURL
        if let backupID {
            return recoverHistory(target: target, backupID: backupID, confirm: confirm)
        }
        let backup = ImageProjectSaveCore.backupURL(for: target)
        let targetValid = inspectPackage(target, exact: false).valid
        let backupExists = fm.fileExists(atPath: backup.path)
        let backupValid = backupExists ? inspectPackage(backup, exact: false).valid : false
        let state = ImageProjectSaveCore.recoveryState(
            targetValid: targetValid, backupValid: backupValid, tempNames: [])
        switch state.action {
        case .clean:
            return ["ok": true, "recovered": false, "state": "clean",
                    "targetValid": true, "backupAvailable": backupExists,
                    "backupValid": backupValid]
        case .unrecoverable:
            let code = backupExists ? "backup-invalid" : "recovery-unavailable"
            return ["ok": false, "code": code, "error": "Error: \(code)",
                    "state": "unrecoverable", "targetValid": false,
                    "backupAvailable": backupExists, "backupValid": false]
        case .restoreBackupAvailable:
            guard confirm else {
                return ["ok": false, "code": "confirm-required",
                        "error": "Error: confirm-required",
                        "state": "restore-backup-available",
                        "targetValid": false, "backupAvailable": true,
                        "backupValid": true]
            }
            var corruptPath: String?
            if fm.fileExists(atPath: target.path) {
                let corrupt = ImageProjectSaveCore.corruptURL(for: target)
                do { try fm.moveItem(at: target, to: corrupt); corruptPath = corrupt.path }
                catch {
                    return ["ok": false, "code": "recover-failed",
                            "error": "Error: recover-failed",
                            "message": error.localizedDescription]
                }
            }
            do {
                try fm.moveItem(at: backup, to: target)
            } catch {
                if let corruptPath { try? fm.moveItem(atPath: corruptPath, toPath: target.path) }
                return ["ok": false, "code": "recover-failed",
                        "error": "Error: recover-failed",
                        "message": error.localizedDescription]
            }
            guard inspectPackage(target, exact: false).valid else {
                if let corruptPath {
                    try? fm.removeItem(at: target)
                    try? fm.moveItem(atPath: corruptPath, toPath: target.path)
                }
                return ["ok": false, "code": "recover-failed",
                        "error": "Error: recover-failed",
                        "message": "Restored package did not verify"]
            }
            log.info("image project restored from backup")
            var out: [String: Any] = [
                "ok": true, "recovered": true, "backupUsed": true,
                "state": "restored", "path": target.path,
            ]
            if let corruptPath { out["corruptPath"] = corruptPath }
            return out
        }
    }

    private static func recoverHistory(target: URL, backupID: String,
                                       confirm: Bool) -> [String: Any] {
        let fm = FileManager.default
        guard let entryURL = ImageProjectBackupHistoryCore.entryURL(target: target, id: backupID) else {
            return ["ok": false, "code": "backup-not-found", "error": "Error: backup-not-found"]
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: entryURL.path, isDirectory: &isDir), isDir.boolValue else {
            return ["ok": false, "code": "backup-not-found", "error": "Error: backup-not-found"]
        }
        guard inspectPackage(entryURL, exact: false).valid else {
            return ["ok": false, "code": "backup-invalid", "error": "Error: backup-invalid",
                    "historyID": backupID]
        }
        guard confirm else {
            return ["ok": false, "code": "confirm-required", "error": "Error: confirm-required",
                    "state": "restore-backup-available", "historyID": backupID]
        }
        let parent = target.deletingLastPathComponent()
        let temp = parent.appendingPathComponent(".\(target.lastPathComponent).restore-\(UUID().uuidString)",
                                                  isDirectory: true)
        do {
            try fm.copyItem(at: entryURL, to: temp)
        } catch {
            return ["ok": false, "code": "restore-failed", "error": "Error: restore-failed",
                    "message": error.localizedDescription]
        }
        guard inspectPackage(temp, exact: false).valid else {
            try? fm.removeItem(at: temp)
            return ["ok": false, "code": "backup-invalid", "error": "Error: backup-invalid"]
        }
        let backup = ImageProjectSaveCore.backupURL(for: target)
        var rotatedBackupURL: URL?
        if fm.fileExists(atPath: target.path) {
            if fm.fileExists(atPath: backup.path) {
                do {
                    rotatedBackupURL = try rotateBackupToHistory(backup, target: target)
                } catch {
                    try? fm.removeItem(at: temp)
                    return ["ok": false, "code": "backup-failed", "error": "Error: backup-failed",
                            "message": error.localizedDescription]
                }
            }
            do {
                try fm.moveItem(at: target, to: backup)
            } catch {
                restoreRotatedBackup(rotatedBackupURL, target: target)
                try? fm.removeItem(at: temp)
                return ["ok": false, "code": "restore-failed", "error": "Error: restore-failed",
                        "message": error.localizedDescription]
            }
            do {
                try fm.moveItem(at: temp, to: target)
            } catch {
                try? fm.moveItem(at: backup, to: target)
                restoreRotatedBackup(rotatedBackupURL, target: target)
                try? fm.removeItem(at: temp)
                return ["ok": false, "code": "restore-failed", "error": "Error: restore-failed",
                        "message": error.localizedDescription]
            }
            guard inspectPackage(target, exact: false).valid else {
                try? fm.removeItem(at: target)
                try? fm.moveItem(at: backup, to: target)
                restoreRotatedBackup(rotatedBackupURL, target: target)
                return ["ok": false, "code": "restore-failed", "error": "Error: restore-failed"]
            }
        } else {
            do {
                try fm.moveItem(at: temp, to: target)
            } catch {
                try? fm.removeItem(at: temp)
                return ["ok": false, "code": "restore-failed", "error": "Error: restore-failed",
                        "message": error.localizedDescription]
            }
            guard inspectPackage(target, exact: false).valid else {
                try? fm.removeItem(at: target)
                return ["ok": false, "code": "restore-failed", "error": "Error: restore-failed"]
            }
        }
        log.info("image project restored from backup history")
        return ["ok": true, "recovered": true, "backupUsed": true,
                "source": "history", "historyID": backupID,
                "backupPath": backup.path, "state": "restored", "path": target.path]
    }

    // MARK: - Backup history management (v0.9.39 I-10)

    private static func historyFailure(_ code: String, _ extra: [String: Any] = [:]) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code, "error": "Error: \(code)"]
        for (key, value) in extra { out[key] = value }
        return out
    }

    static func deleteHistory(path rawPath: String, backupID: String,
                              confirm: Bool) -> [String: Any] {
        let target = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            .standardizedFileURL
        guard ImageProjectBackupHistoryCore.validateEntryID(backupID) else {
            return historyFailure("invalid-input")
        }
        guard confirm else { return historyFailure("confirm-required") }
        guard let entry = ImageProjectBackupHistoryCore.entryURL(target: target, id: backupID) else {
            return historyFailure("invalid-input")
        }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else {
            return historyFailure("history-not-found")
        }
        do {
            try fm.removeItem(at: entry)
        } catch {
            return historyFailure("delete-failed", ["message": error.localizedDescription])
        }
        let remaining = historyEntries(for: target).count
        return ["ok": true, "deleted": backupID, "remaining": remaining]
    }

    static func clearInvalidHistory(path rawPath: String, confirm: Bool) -> [String: Any] {
        let target = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            .standardizedFileURL
        guard confirm else { return historyFailure("confirm-required") }
        let entries = historyEntries(for: target)
        let invalid = ImageProjectBackupHistoryCore.invalidEntries(entries)
        let fm = FileManager.default
        var removed = 0
        for entry in invalid {
            guard let url = ImageProjectBackupHistoryCore.entryURL(target: target, id: entry.id) else {
                continue
            }
            do {
                try fm.removeItem(at: url)
                removed += 1
            } catch {
                return historyFailure("delete-failed", [
                    "removed": removed, "message": error.localizedDescription,
                ])
            }
        }
        return ["ok": true, "removed": removed, "kept": entries.count - removed,
                "remaining": entries.count - removed]
    }

    static func exportHistory(path rawPath: String, backupID: String,
                              output rawOutput: String, overwrite: Bool = false) async -> [String: Any] {
        let fm = FileManager.default
        let target = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            .standardizedFileURL
        guard ImageProjectBackupHistoryCore.validateEntryID(backupID) else {
            return historyFailure("invalid-input")
        }
        guard let entry = ImageProjectBackupHistoryCore.entryURL(target: target, id: backupID) else {
            return historyFailure("invalid-input")
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else {
            return historyFailure("history-not-found")
        }
        guard inspectPackage(entry, exact: false).valid else {
            return historyFailure("invalid-backup")
        }
        let backup = ImageProjectSaveCore.backupURL(for: target)
        let historyDir = ImageProjectBackupHistoryCore.historyDirectory(for: target)
        if let invalid = ImageProjectBackupHistoryCore.validateOutputPath(
            target: target, backup: backup, historyDirectory: historyDir, output: rawOutput) {
            return historyFailure(invalid)
        }
        let trimmed = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let output = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
            .standardizedFileURL
        let parent = output.deletingLastPathComponent()
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue else {
            return historyFailure("invalid-input")
        }
        if fm.fileExists(atPath: output.path) && !overwrite {
            return historyFailure("output-exists")
        }
        let summary = packageSummary(entry)
        let temp = parent.appendingPathComponent(".desire-history-export-\(UUID().uuidString)",
                                                 isDirectory: true)
        let copied: Bool = await Task.detached(priority: .utility) {
            do {
                try FileManager.default.copyItem(at: entry, to: temp)
                return true
            } catch {
                try? FileManager.default.removeItem(at: temp)
                return false
            }
        }.value
        guard copied else { return historyFailure("copy-failed") }
        guard inspectPackage(temp, exact: false).valid else {
            try? fm.removeItem(at: temp)
            return historyFailure("copy-failed")
        }
        do {
            if fm.fileExists(atPath: output.path) {
                _ = try fm.replaceItemAt(output, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: output)
            }
        } catch {
            try? fm.removeItem(at: temp)
            return historyFailure("write-failed", ["message": error.localizedDescription])
        }
        var out: [String: Any] = ["ok": true, "output": output.path,
                                  "bytes": summary.bytes ?? 0,
                                  "fileCount": summary.fileCount ?? 0]
        if let layers = summary.layerCount { out["layerCount"] = layers }
        return out
    }

}
