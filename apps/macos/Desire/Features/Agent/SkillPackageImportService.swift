import CryptoKit
import Foundation
import os

/// 技能包安全导入/替换/恢复服务（v0.9.37 A-08）。
///
/// 预览只读；安装先 staging 校验、备份完整旧技能（最近 1 份）再原子替换；
/// 失败恢复旧目标；不执行包内任何脚本。
@MainActor
enum SkillPackageImportService {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "me.siwi.Desire",
                                    category: "skill-import")

    struct Failure: Error, Equatable {
        var code: String
        var message: String
    }

    private struct PackageError: Error {
        let code: String
        let message: String
    }

    struct BackupFile: Codable, Equatable, Sendable {
        var path: String
        var bytes: Int
        var sha256: String
    }

    struct BackupManifest: Codable, Equatable, Sendable {
        var schemaVersion: Int
        var name: String
        var kind: String
        var originalPath: String
        var isDirectory: Bool
        var savedAt: Date
        var files: [BackupFile]
    }

    private static var backupRoot: URL {
        StorageRoot.directory
            .appendingPathComponent("skill-backups", isDirectory: true)
            .appendingPathComponent("imports", isDirectory: true)
    }

    private static func failure(_ code: String, _ message: String = "",
                                preview: SkillPackageAuditCore.Preview? = nil,
                                extra: [String: Any] = [:]) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code,
                                  "error": "Error: \(code)",
                                  "message": message.isEmpty ? code : message]
        if let preview { out["preview"] = preview.bridgeJSON }
        for (key, value) in extra { out[key] = value }
        return out
    }

    private static func knownToolNames() -> Set<String> {
        var names = Set(BrowserToolProvider.toolDefs.map(\.function.name))
        names.formUnion(MCPStore.shared.toolDefs.map(\.function.name))
        names.insert("useTools")
        return names
    }

    private static func existingNames() -> Set<String> {
        var names = Set(SkillStore.shared.skills.map(\.name))
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(
            at: SkillStore.directory,
            includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for url in items {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true {
                names.insert(url.lastPathComponent)
            } else if url.pathExtension.lowercased() == "md" {
                names.insert(url.deletingPathExtension().lastPathComponent)
            }
        }
        return names
    }

    private static func existingTriggers() -> [String] {
        var out: [String] = []
        for skill in SkillStore.shared.skills {
            let text = SkillStore.shared.body(for: skill.name) ?? ""
            if let front = SkillVars.frontmatterBlock(text) {
                out.append(contentsOf: SkillVars.triggerPhrases(frontmatter: front))
            }
            out.append(contentsOf: (SkillStore.shared.usage[skill.name]?.triggers ?? []).map(\.text))
        }
        return Array(Set(out.map(SkillTrigger.normalize).filter { !$0.isEmpty })).sorted()
    }

    private static func isSymlink(_ url: URL) -> Bool {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return true
        }
        return (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    private static func directoryEntries(root: URL) -> [SkillPackageAuditCore.ArchiveEntry] {
        let fm = FileManager.default
        let base = root.standardizedFileURL
        let basePath = base.path.hasSuffix("/") ? String(base.path.dropLast()) : base.path
        guard let enumerator = fm.enumerator(
            at: base,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey,
                                         .isSymbolicLinkKey, .fileSizeKey],
            options: []) else { return [] }
        var out: [SkillPackageAuditCore.ArchiveEntry] = []
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [
                .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            if values?.isDirectory == true { continue }
            // enumerator 在 /var 路径下返回 /private/var/...；两边统一成
            // standardizedFileURL 后再取相对路径，避免把前缀算错。
            let standardized = url.standardizedFileURL.path
            guard standardized.hasPrefix(basePath + "/") else { continue }
            let path = String(standardized.dropFirst(basePath.count + 1))
            guard !path.isEmpty else { continue }
            let link = values?.isSymbolicLink == true || isSymlink(url)
            out.append(.init(path: path, bytes: link ? 0 : (values?.fileSize ?? 0),
                             isDirectory: false, isLink: link))
            if out.count > SkillPackageAuditCore.maxFiles + 20 { break }
        }
        return out
    }

    private static func candidateEntryPath(_ paths: [String]) -> String? {
        let skills = paths.filter { $0 == "SKILL.md" || $0.hasSuffix("/SKILL.md") }.sorted()
        if skills.count == 1 { return skills[0] }
        let topMD = paths.filter { !$0.contains("/") && $0.lowercased().hasSuffix(".md") }.sorted()
        if skills.isEmpty, topMD.count == 1 { return topMD[0] }
        return skills.first ?? topMD.first
    }

    private static func makePreview(path: String) throws -> SkillPackageAuditCore.Preview {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            .standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw PackageError(code: "not-found", message: "Path does not exist")
        }
        let entries: [SkillPackageAuditCore.ArchiveEntry]
        let kind: String
        var text: String?
        if isDir.boolValue {
            kind = "directory"
            entries = directoryEntries(root: url)
            if let candidate = candidateEntryPath(entries.map(\.path)) {
                let file = url.appendingPathComponent(candidate)
                if !isSymlink(file),
                   let values = try? file.resourceValues(forKeys: [.fileSizeKey]),
                   (values.fileSize ?? 0) <= SkillPackageAuditCore.maxFileBytes,
                   let data = try? Data(contentsOf: file) {
                    text = String(data: data, encoding: .utf8)
                }
            }
        } else {
            let ext = url.pathExtension.lowercased()
            if ext == "md" || ext == "markdown" || ext == "txt" {
                kind = "markdown"
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                if size > SkillPackageAuditCore.maxFileBytes {
                    entries = [.init(path: url.lastPathComponent, bytes: size,
                                     isDirectory: false, isLink: false)]
                } else {
                    let data = (try? Data(contentsOf: url)) ?? Data()
                    entries = [.init(path: url.lastPathComponent, bytes: data.count,
                                     isDirectory: false, isLink: false)]
                    text = String(data: data, encoding: .utf8)
                }
            } else if ext == "zip" || ext == "skill" {
                kind = ext
                guard let listed = ArchiveKit.listZip(archiveURL: url) else {
                    throw PackageError(code: "unsupported-package",
                                       message: "Could not read archive listing")
                }
                entries = listed.map {
                    .init(path: $0.path,
                          bytes: $0.sizeBytes > Int64(Int.max) ? Int.max : Int($0.sizeBytes),
                          isDirectory: $0.isDirectory, isLink: $0.isLink)
                }
                if let candidate = candidateEntryPath(entries.filter { !$0.isDirectory }.map(\.path)),
                   let entry = entries.first(where: { $0.path == candidate }),
                   entry.bytes <= SkillPackageAuditCore.maxFileBytes,
                   let data = ArchiveKit.read(archiveURL: url, entryPath: candidate) {
                    text = String(data: data, encoding: .utf8)
                }
            } else {
                throw PackageError(code: "unsupported-package",
                                   message: "Use .zip/.skill, a skill directory, or .md")
            }
        }
        let input = SkillPackageAuditCore.Input(
            kind: kind, entries: entries, text: text,
            existingNames: existingNames(), knownTools: knownToolNames(),
            conflictingTriggers: existingTriggers())
        var preview = SkillPackageAuditCore.inspect(input)
        preview.backupAvailable = !preview.proposedName.isEmpty
            && latestBackup(name: preview.proposedName) != nil
        return preview
    }

    static func previewForUI(path: String) -> Result<SkillPackageAuditCore.Preview, Failure> {
        do {
            return .success(try makePreview(path: path))
        } catch let error as PackageError {
            return .failure(Failure(code: error.code, message: error.message))
        } catch {
            return .failure(Failure(code: "unsupported-package",
                                    message: error.localizedDescription))
        }
    }

    static func previewPayload(path: String) -> [String: Any] {
        switch previewForUI(path: path) {
        case .success(let preview):
            return preview.bridgeJSON
        case .failure(let error):
            return failure(error.code, error.message)
        }
    }

    // MARK: - Install

    static func installPayload(path: String, confirmReplace: Bool,
                               allowWarnings: Bool) -> [String: Any] {
        do {
            let preview = try makePreview(path: path)
            if let blocker = preview.blockers.first {
                return failure(blocker, "Import blocked: \(blocker)", preview: preview)
            }
            if preview.existingSameName && !confirmReplace {
                return failure("skill-exists",
                               "A skill with this name already exists; pass confirmReplace=true",
                               preview: preview)
            }
            if !preview.warnings.isEmpty && !allowWarnings {
                return failure("warnings-require-confirmation",
                               "Preview has warnings; pass allowWarnings=true to continue",
                               preview: preview)
            }
            return try performInstall(path: path, preview: preview)
        } catch let error as PackageError {
            return failure(error.code, error.message)
        } catch {
            return failure("install-failed", error.localizedDescription)
        }
    }

    private static func performInstall(path: String, preview: SkillPackageAuditCore.Preview) throws -> [String: Any] {
        let fm = FileManager.default
        let sourceURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            .standardizedFileURL
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir) else {
            throw PackageError(code: "not-found", message: "Source disappeared")
        }
        var cleanupURLs: [URL] = []
        defer {
            for url in cleanupURLs { try? fm.removeItem(at: url) }
        }
        let name = preview.proposedName
        let isDirectorySkill = preview.shape == "directory-skill"
        let dirTarget = SkillStore.directory.appendingPathComponent(name, isDirectory: true)
        let mdTarget = SkillStore.directory.appendingPathComponent("\(name).md", isDirectory: false)
        var existingURL: URL?
        if fm.fileExists(atPath: dirTarget.path) { existingURL = dirTarget }
        else if fm.fileExists(atPath: mdTarget.path) { existingURL = mdTarget }
        if preview.existingSameName && existingURL == nil {
            return failure("skill-exists", "Existing skill target was not found", preview: preview)
        }
        let finalTarget = isDirectorySkill ? dirTarget : mdTarget
        if existingURL == nil, fm.fileExists(atPath: finalTarget.path) {
            return failure("skill-exists", "Target already exists", preview: preview)
        }
        let staging = SkillStore.directory.appendingPathComponent(
            ".import-\(UUID().uuidString)", isDirectory: isDirectorySkill)
        var stagingMoved = false
        do {
            if isDirectorySkill {
                try fm.createDirectory(at: staging, withIntermediateDirectories: true)
                let sourceRoot = try resolveSourceRoot(
                    sourceURL, isDir: isDir.boolValue, preview: preview, cleanup: &cleanupURLs)
                for row in preview.files {
                    guard let rel = SkillPackageAuditCore.normalizeRelativePath(row.path) else {
                        throw PackageError(code: "unsafe-package-path", message: "Unsafe file path")
                    }
                    let src = sourceRoot.appendingPathComponent(rel)
                    guard fm.fileExists(atPath: src.path), !isSymlink(src) else {
                        if isSymlink(src) {
                            throw PackageError(code: "archive-link-rejected",
                                               message: "Package contains a symlink")
                        }
                        throw PackageError(code: "ambiguous-package",
                                           message: "Package changed while importing")
                    }
                    let dst = staging.appendingPathComponent(rel)
                    try fm.createDirectory(at: dst.deletingLastPathComponent(),
                                           withIntermediateDirectories: true)
                    try fm.copyItem(at: src, to: dst)
                }
                let stagedFiles = directoryEntries(root: staging).filter { !$0.isLink }
                let expected = Set(preview.files.map(\.path))
                guard Set(stagedFiles.map(\.path)) == expected else {
                    throw PackageError(code: "ambiguous-package",
                                       message: "Staged files do not match preview")
                }
                guard fm.fileExists(atPath: staging.appendingPathComponent(preview.skillRelativePath).path) else {
                    throw PackageError(code: "missing-skill-file", message: "Skill file missing")
                }
            } else {
                let text = try readCandidateText(
                    sourceURL, isDir: isDir.boolValue, preview: preview, cleanup: &cleanupURLs)
                guard let data = text.data(using: .utf8),
                      data.count <= SkillPackageAuditCore.maxFileBytes else {
                    throw PackageError(code: "package-too-large", message: "Skill text is too large")
                }
                try data.write(to: staging, options: .atomic)
            }
            try fm.createDirectory(at: SkillStore.directory, withIntermediateDirectories: true)

            var backupPath: String?
            if let existingURL {
                if let oldSkill = SkillStore.shared.skills.first(where: { $0.name == name }) {
                    _ = SkillHistoryStore.shared.snapshotFile(skillName: name, url: oldSkill.url)
                }
                do {
                    let backup = try makeBackup(name: name, target: existingURL)
                    backupPath = backup.path
                } catch let error as PackageError {
                    throw error
                } catch {
                    throw PackageError(code: "backup-failed", message: error.localizedDescription)
                }
                let swap = SkillStore.directory.appendingPathComponent(".swap-\(UUID().uuidString)")
                do {
                    try fm.moveItem(at: existingURL, to: swap)
                    do {
                        try fm.moveItem(at: staging, to: finalTarget)
                        stagingMoved = true
                    } catch {
                        try? fm.moveItem(at: swap, to: existingURL)
                        throw PackageError(code: "install-failed", message: error.localizedDescription)
                    }
                    try? fm.removeItem(at: swap)
                } catch let error as PackageError {
                    throw error
                } catch {
                    throw PackageError(code: "install-failed", message: error.localizedDescription)
                }
            } else {
                do {
                    try fm.moveItem(at: staging, to: finalTarget)
                    stagingMoved = true
                } catch {
                    throw PackageError(code: "install-failed", message: error.localizedDescription)
                }
            }
            SkillStore.shared.reload()
            if let installed = SkillStore.shared.skills.first(where: { $0.name == name }) {
                _ = SkillHistoryStore.shared.snapshotFile(skillName: name, url: installed.url)
            }
            log.info("skill installed: \(name, privacy: .public) replaced=\(existingURL != nil, privacy: .public)")
            var out: [String: Any] = [
                "ok": true, "name": name,
                "multiFile": isDirectorySkill,
                "replaced": existingURL != nil,
                "warnings": preview.warnings,
            ]
            if let backupPath { out["backupPath"] = backupPath }
            return out
        } catch {
            if !stagingMoved { try? fm.removeItem(at: staging) }
            throw error
        }
    }

    private static func resolveSourceRoot(_ sourceURL: URL, isDir: Bool,
                                          preview: SkillPackageAuditCore.Preview,
                                          cleanup: inout [URL]) throws -> URL {
        if isDir {
            let skillFile = sourceURL.appendingPathComponent("SKILL.md")
            if !isSymlink(skillFile), FileManager.default.fileExists(atPath: skillFile.path) {
                return sourceURL
            }
            if !preview.rootPrefix.isEmpty {
                let relative = String(preview.rootPrefix.dropLast())
                if let safe = SkillPackageAuditCore.normalizeRelativePath(relative) {
                    let candidate = sourceURL.appendingPathComponent(safe, isDirectory: true)
                    if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
                }
            }
            return sourceURL
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(
            "skill-extract-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        cleanup.append(temp)
        let result: ProcessTimeout.Output
        do {
            result = try ProcessTimeout.run(
                executable: URL(fileURLWithPath: "/usr/bin/ditto"),
                arguments: ["-x", "-k", sourceURL.path, temp.path], timeout: 60)
        } catch {
            throw PackageError(code: "unsupported-package", message: error.localizedDescription)
        }
        guard result.status == 0 else {
            throw PackageError(code: "unsupported-package",
                               message: String(result.stderr.suffix(160)))
        }
        _ = ArchiveKit.removeEscapingLinks(in: temp)
        let root = preview.rootPrefix.isEmpty
            ? temp
            : temp.appendingPathComponent(String(preview.rootPrefix.dropLast()), isDirectory: true)
        guard FileManager.default.fileExists(atPath: root.path) else {
            throw PackageError(code: "ambiguous-package", message: "Archive root is missing")
        }
        return root
    }

    private static func readCandidateText(_ sourceURL: URL, isDir: Bool,
                                          preview: SkillPackageAuditCore.Preview,
                                          cleanup: inout [URL]) throws -> String {
        if isDir {
            let root = try resolveSourceRoot(
                sourceURL, isDir: true, preview: preview, cleanup: &cleanup)
            let skill = root.appendingPathComponent(preview.skillRelativePath)
            guard !isSymlink(skill),
                  let data = try? Data(contentsOf: skill),
                  data.count <= SkillPackageAuditCore.maxFileBytes,
                  let text = String(data: data, encoding: .utf8) else {
                throw PackageError(code: "package-too-large", message: "Skill text is unreadable")
            }
            return text
        }
        let ext = sourceURL.pathExtension.lowercased()
        if ext == "md" || ext == "markdown" || ext == "txt" {
            guard let data = try? Data(contentsOf: sourceURL),
                  data.count <= SkillPackageAuditCore.maxFileBytes,
                  let text = String(data: data, encoding: .utf8) else {
                throw PackageError(code: "package-too-large", message: "Skill text is unreadable")
            }
            return text
        }
        guard let entries = ArchiveKit.listZip(archiveURL: sourceURL) else {
            throw PackageError(code: "unsupported-package", message: "Could not read archive")
        }
        let paths = entries.filter { !$0.isDirectory }.map(\.path)
        guard let candidate = candidateEntryPath(paths) else {
            throw PackageError(code: "missing-skill-file", message: "No skill file in archive")
        }
        guard let data = ArchiveKit.read(archiveURL: sourceURL, entryPath: candidate),
              data.count <= SkillPackageAuditCore.maxFileBytes,
              let text = String(data: data, encoding: .utf8) else {
            throw PackageError(code: "package-too-large", message: "Skill text is unreadable")
        }
        return text
    }

    // MARK: - Backup / restore

    private static func sha256File(_ url: URL) throws -> (hex: String, bytes: Int) {
        let data = try Data(contentsOf: url)
        let hex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return (hex, data.count)
    }

    private static func backupRoot(for name: String) -> URL {
        backupRoot.appendingPathComponent(SkillHistoryCore.safeName(name), isDirectory: true)
    }

    private static func latestBackup(name: String) -> (url: URL, manifest: BackupManifest)? {
        let fm = FileManager.default
        let root = backupRoot(for: name)
        let dirs = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for dir in dirs {
            let manifestURL = dir.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(BackupManifest.self, from: data),
                  manifest.name == name else { continue }
            let filesRoot = dir.appendingPathComponent("files", isDirectory: true)
            var valid = true
            for file in manifest.files {
                guard let rel = SkillPackageAuditCore.normalizeRelativePath(file.path) else {
                    valid = false; break
                }
                let url = filesRoot.appendingPathComponent(rel)
                guard let meta = try? sha256File(url),
                      meta.bytes == file.bytes, meta.hex == file.sha256 else {
                    valid = false; break
                }
            }
            if valid { return (dir, manifest) }
        }
        return nil
    }

    private static func makeBackup(name: String, target: URL) throws -> URL {
        let fm = FileManager.default
        let root = backupRoot(for: name)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let stamp = timestamp(Date())
        let backupDir = root.appendingPathComponent("\(stamp)-\(UUID().uuidString.prefix(6))",
                                                    isDirectory: true)
        let filesRoot = backupDir.appendingPathComponent("files", isDirectory: true)
        try fm.createDirectory(at: filesRoot, withIntermediateDirectories: true)
        var files: [BackupFile] = []
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: target.path, isDirectory: &isDir) else {
            throw PackageError(code: "backup-failed", message: "Old skill path disappeared")
        }
        if isDir.boolValue {
            let entries = directoryEntries(root: target)
            for entry in entries where !entry.isLink {
                guard let rel = SkillPackageAuditCore.normalizeRelativePath(entry.path) else {
                    throw PackageError(code: "backup-failed", message: "Unsafe old file path")
                }
                let src = target.appendingPathComponent(rel)
                guard !isSymlink(src) else { continue }
                let dst = filesRoot.appendingPathComponent(rel)
                try fm.createDirectory(at: dst.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)
                try fm.copyItem(at: src, to: dst)
                let meta = try sha256File(dst)
                files.append(.init(path: rel, bytes: meta.bytes, sha256: meta.hex))
            }
        } else {
            let rel = target.lastPathComponent
            guard let safe = SkillPackageAuditCore.normalizeRelativePath(rel) else {
                throw PackageError(code: "backup-failed", message: "Unsafe old file name")
            }
            let dst = filesRoot.appendingPathComponent(safe)
            try fm.copyItem(at: target, to: dst)
            let meta = try sha256File(dst)
            files.append(.init(path: safe, bytes: meta.bytes, sha256: meta.hex))
        }
        let manifest = BackupManifest(
            schemaVersion: 1, name: name,
            kind: isDir.boolValue ? "directory-skill" : "single-markdown",
            originalPath: target.lastPathComponent, isDirectory: isDir.boolValue,
            savedAt: Date(), files: files)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        try data.write(to: backupDir.appendingPathComponent("manifest.json"), options: .atomic)
        let siblings = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent != backupDir.lastPathComponent }
        for old in siblings { try? fm.removeItem(at: old) }
        return backupDir
    }

    static func restoreLastPayload(name: String) -> [String: Any] {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return failure("invalid-input", "name is required")
        }
        guard let latest = latestBackup(name: name) else {
            return failure("backup-not-found", "No valid import backup for this skill")
        }
        let manifest = latest.manifest
        guard let safeOriginal = SkillPackageAuditCore.normalizeRelativePath(manifest.originalPath),
              !safeOriginal.contains("/") else {
            return failure("backup-invalid", "Backup manifest has an unsafe original path")
        }
        let fm = FileManager.default
        let filesRoot = latest.url.appendingPathComponent("files", isDirectory: true)
        let target = SkillStore.directory.appendingPathComponent(safeOriginal,
                                                                 isDirectory: manifest.isDirectory)
        let staging = SkillStore.directory.appendingPathComponent(
            ".restore-\(UUID().uuidString)", isDirectory: manifest.isDirectory)
        do {
            if manifest.isDirectory {
                try fm.createDirectory(at: staging, withIntermediateDirectories: true)
                for file in manifest.files {
                    guard let rel = SkillPackageAuditCore.normalizeRelativePath(file.path) else {
                        throw PackageError(code: "backup-invalid", message: "Unsafe backup path")
                    }
                    let src = filesRoot.appendingPathComponent(rel)
                    guard !isSymlink(src) else {
                        throw PackageError(code: "backup-invalid", message: "Backup contains symlink")
                    }
                    let meta = try sha256File(src)
                    guard meta.bytes == file.bytes, meta.hex == file.sha256 else {
                        throw PackageError(code: "backup-invalid", message: "Backup checksum mismatch")
                    }
                    let dst = staging.appendingPathComponent(rel)
                    try fm.createDirectory(at: dst.deletingLastPathComponent(),
                                           withIntermediateDirectories: true)
                    try fm.copyItem(at: src, to: dst)
                }
            } else {
                guard manifest.files.count == 1,
                      let file = manifest.files.first,
                      let rel = SkillPackageAuditCore.normalizeRelativePath(file.path) else {
                    throw PackageError(code: "backup-invalid", message: "Invalid single-file backup")
                }
                let src = filesRoot.appendingPathComponent(rel)
                let meta = try sha256File(src)
                guard meta.bytes == file.bytes, meta.hex == file.sha256 else {
                    throw PackageError(code: "backup-invalid", message: "Backup checksum mismatch")
                }
                try fm.copyItem(at: src, to: staging)
            }
            let swap = SkillStore.directory.appendingPathComponent(".restore-swap-\(UUID().uuidString)")
            let hadTarget = fm.fileExists(atPath: target.path)
            if hadTarget { try fm.moveItem(at: target, to: swap) }
            do {
                try fm.moveItem(at: staging, to: target)
            } catch {
                if hadTarget { try? fm.moveItem(at: swap, to: target) }
                throw PackageError(code: "restore-failed", message: error.localizedDescription)
            }
            if hadTarget { try? fm.removeItem(at: swap) }
            SkillStore.shared.reload()
            if let skill = SkillStore.shared.skills.first(where: { $0.name == name }) {
                _ = SkillHistoryStore.shared.snapshotFile(skillName: name, url: skill.url)
            }
            return ["ok": true, "name": name, "restored": true,
                    "path": target.path, "fromBackup": latest.url.path]
        } catch let error as PackageError {
            try? fm.removeItem(at: staging)
            return failure(error.code, error.message)
        } catch {
            try? fm.removeItem(at: staging)
            return failure("restore-failed", error.localizedDescription)
        }
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: date)
    }
}
