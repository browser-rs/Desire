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

    private static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private static func relativeFiles(in root: URL) -> Set<String> {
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

    private static func inspectPackage(_ root: URL, exact: Bool) -> (valid: Bool, code: String?) {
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
                if fm.fileExists(atPath: backup.path) {
                    do { try fm.removeItem(at: backup) }
                    catch {
                        try? fm.removeItem(at: temp)
                        return SaveOutcome(ok: false, code: "backup-failed",
                                           message: error.localizedDescription,
                                           backupPath: nil, fileCount: fileCount, bytes: bytes)
                    }
                }
                do {
                    try fm.moveItem(at: target, to: backup)
                } catch {
                    try? fm.removeItem(at: temp)
                    return SaveOutcome(ok: false, code: "backup-failed",
                                       message: error.localizedDescription,
                                       backupPath: nil, fileCount: fileCount, bytes: bytes)
                }
                do {
                    try fm.moveItem(at: temp, to: target)
                } catch {
                    try? fm.moveItem(at: backup, to: target)
                    try? fm.removeItem(at: temp)
                    return SaveOutcome(ok: false, code: "swap-failed",
                                       message: error.localizedDescription,
                                       backupPath: nil, fileCount: fileCount, bytes: bytes)
                }
                backupPath = backup.path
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

    static func backupStatus(path rawPath: String) -> [String: Any] {
        let target = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            .standardizedFileURL
        let backup = ImageProjectSaveCore.backupURL(for: target)
        let available = FileManager.default.fileExists(atPath: backup.path)
        let valid = available ? inspectPackage(backup, exact: false).valid : false
        return ["available": available, "valid": valid, "path": backup.path]
    }

    static func recover(path rawPath: String, confirm: Bool) -> [String: Any] {
        let fm = FileManager.default
        let target = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
            .standardizedFileURL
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
}
