import Combine
import CryptoKit
import Foundation

/// 技能版本历史 Store（v0.9.25 ②-1；v0.9.38 A-09 增目录整树历史）。
///
/// 单文件 `.md` 技能沿用旧 `history/<safeName>/<stamp>.md`（最近 10 份）；
/// 目录技能使用 `tree-history/<safeName>/tree-<stamp>-<uuid>/`（`manifest.json`
/// + `files/` 镜像，含 companion 文件，最近 10 版，连续相同内容去重）。
/// 恢复树版本替换整个技能目录（先给当前树快照，失败回滚）；旧 `.md` 版本仍可读可恢复。
@MainActor
final class SkillHistoryStore: ObservableObject {
    static let shared = SkillHistoryStore()

    enum Kind: String, Equatable, Sendable {
        case legacy
        case tree
    }

    struct Version: Identifiable, Equatable, Sendable {
        let id: String
        let skillName: String
        let path: String
        let savedAt: Date
        let bytes: Int
        let sha256: String
        let kind: Kind
        let fileCount: Int
    }

    struct SnapshotOutcome: Equatable, Sendable {
        let version: Version
        let deduped: Bool
    }

    struct DiffOutcome: Equatable, Sendable {
        let version: Version
        let diff: SkillHistoryCore.DiffResult
        let files: [SkillTreeHistoryCore.FileChange]
    }

    private static var historyRoot: URL {
        StorageRoot.directory
            .appendingPathComponent("skill-backups", isDirectory: true)
            .appendingPathComponent("history", isDirectory: true)
    }

    private static var treeHistoryRoot: URL {
        StorageRoot.directory
            .appendingPathComponent("skill-backups", isDirectory: true)
            .appendingPathComponent("tree-history", isDirectory: true)
    }

    private init() {}

    private func directory(for skillName: String) -> URL {
        Self.historyRoot.appendingPathComponent(SkillHistoryCore.safeName(skillName), isDirectory: true)
    }

    private func treeDirectory(for skillName: String) -> URL {
        Self.treeHistoryRoot.appendingPathComponent(SkillHistoryCore.safeName(skillName), isDirectory: true)
    }

    // MARK: - Snapshot entry points

    /// 兼容旧调用：目录技能自动走整树快照；单文件/散 md 走旧 `.md` 快照。
    @discardableResult
    func snapshot(skillName: String, content: String) -> Version? {
        if let skill = SkillStore.shared.skills.first(where: { $0.name == skillName }),
           skill.directory != nil {
            if case .success(let outcome) = snapshotTree(skillName: skillName) {
                return outcome.version
            }
            return nil
        }
        return snapshotLegacy(skillName: skillName, content: content)
    }

    /// 落盘后的统一入口（读回文件内容再快照；调用方已 reload 也不影响）。
    @discardableResult
    func snapshotFile(skillName: String, url: URL) -> Version? {
        if let skill = SkillStore.shared.skills.first(where: { $0.name == skillName }),
           skill.directory != nil {
            if case .success(let outcome) = snapshotTree(skillName: skillName) {
                return outcome.version
            }
            return nil
        }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return snapshotLegacy(skillName: skillName, content: text)
    }

    /// 当前技能快照（目录→树，单文件→旧 `.md`）。
    @discardableResult
    func snapshotCurrent(skillName: String) -> Version? {
        if let skill = SkillStore.shared.skills.first(where: { $0.name == skillName }),
           skill.directory != nil {
            if case .success(let outcome) = snapshotTree(skillName: skillName) {
                return outcome.version
            }
            return nil
        }
        guard let content = currentContent(for: skillName) else { return nil }
        return snapshotLegacy(skillName: skillName, content: content)
    }

    /// 桥写相对路径后：目录技能任何文件（含 companion）都触发整树快照；
    /// 只有单文件 `.md` / 散 md 走旧 `.md` 快照。
    @discardableResult
    func snapshotIfSkillFile(relativePath path: String, content: String) -> Version? {
        let parts = path.split(separator: "/").map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ SkillTreeHistoryCore.validateRelativePath($0) }) else {
            return nil
        }
        if parts.count >= 2,
           let skill = SkillStore.shared.skills.first(where: { $0.name == parts[0] }),
           skill.directory != nil {
            if case .success(let outcome) = snapshotTree(skillName: skill.name) {
                return outcome.version
            }
            return nil
        }
        let file = parts.last ?? ""
        guard file.lowercased().hasSuffix(".md") else { return nil }
        if parts.count == 1 {
            return snapshotLegacy(skillName: (file as NSString).deletingPathExtension,
                                  content: content)
        }
        guard parts.count == 2, file == "SKILL.md" else { return nil }
        return snapshotLegacy(skillName: parts[0], content: content)
    }

    /// 文件删除等无正文变更后：若仍属目录技能则给删除后的树拍一份版本。
    @discardableResult
    func snapshotAfterPathMutation(relativePath path: String) -> Version? {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 2,
              let skill = SkillStore.shared.skills.first(where: { $0.name == parts[0] }),
              skill.directory != nil else { return nil }
        if case .success(let outcome) = snapshotTree(skillName: skill.name) {
            return outcome.version
        }
        return nil
    }

    @discardableResult
    private func snapshotLegacy(skillName: String, content: String) -> Version? {
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let fm = FileManager.default
        let dir = directory(for: skillName)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let existing = Set((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            let now = Date()
            let name = SkillHistoryCore.versionFileName(date: now, existing: existing)
            let url = dir.appendingPathComponent(name)
            try content.write(to: url, atomically: true, encoding: .utf8)
            pruneLegacy(dir)
            return Version(id: name, skillName: skillName, path: url.path,
                           savedAt: SkillHistoryCore.date(fromVersionFileName: name) ?? now,
                           bytes: content.utf8.count,
                           sha256: Self.hash(content),
                           kind: .legacy, fileCount: 1)
        } catch {
            return nil
        }
    }

    // MARK: - Tree snapshots

    private static func collectEntries(at directory: URL) -> Result<[SkillTreeHistoryCore.FileEntry],
                                                              SkillTreeHistoryCore.SnapshotError> {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            return .failure(.notDirectory)
        }
        let base = directory.resolvingSymlinksInPath().standardizedFileURL
        guard let enumerator = fm.enumerator(
            at: base,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return .failure(.ioFailed) }
        var files: [SkillTreeHistoryCore.FileEntry] = []
        var total = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]) else {
                return .failure(.ioFailed)
            }
            if values.isSymbolicLink == true { return .failure(.unsafeEntry) }
            guard values.isRegularFile == true else { continue }
            let absolute = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard absolute.hasPrefix(base.path + "/") else { return .failure(.unsafeEntry) }
            let rel = String(absolute.dropFirst(base.path.count + 1))
            guard SkillTreeHistoryCore.validateRelativePath(rel) else { return .failure(.unsafeEntry) }
            if let size = values.fileSize, size > SkillTreeHistoryCore.maxFileBytes {
                return .failure(.tooLarge)
            }
            guard let data = try? Data(contentsOf: url) else { return .failure(.ioFailed) }
            guard data.count <= SkillTreeHistoryCore.maxFileBytes else { return .failure(.tooLarge) }
            total += data.count
            guard total <= SkillTreeHistoryCore.maxTotalBytes else { return .failure(.tooLarge) }
            files.append(SkillTreeHistoryCore.FileEntry(
                path: rel, bytes: data.count, sha256: SkillTreeHistoryCore.sha256Hex(data)))
            guard files.count <= SkillTreeHistoryCore.maxFiles else { return .failure(.tooManyFiles) }
        }
        return .success(files.sorted { $0.path < $1.path })
    }

    private static func treeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func treeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    private func readTreeManifest(at dir: URL) -> SkillTreeHistoryCore.Manifest? {
        let url = dir.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: url),
              let manifest = try? Self.treeDecoder().decode(
                SkillTreeHistoryCore.Manifest.self, from: data),
              SkillTreeHistoryCore.validateManifest(manifest) == nil else { return nil }
        return manifest
    }

    private func verifiedTreeManifest(at dir: URL,
                                      skillName: String? = nil) -> SkillTreeHistoryCore.Manifest? {
        guard let manifest = readTreeManifest(at: dir) else { return nil }
        if let skillName, manifest.skillName != skillName { return nil }
        let filesRoot = dir.appendingPathComponent("files", isDirectory: true)
        guard case .success(let actual) = Self.collectEntries(at: filesRoot) else { return nil }
        guard actual == manifest.files.sorted(by: { $0.path < $1.path }) else { return nil }
        guard SkillTreeHistoryCore.contentHash(files: actual) == manifest.contentSHA256 else { return nil }
        return manifest
    }

    private func treeVersions(for skillName: String) -> [Version] {
        let fm = FileManager.default
        let dir = treeDirectory(for: skillName)
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.compactMap { name -> Version? in
            guard SkillTreeHistoryCore.validateVersionID(name) else { return nil }
            let url = dir.appendingPathComponent(name, isDirectory: true)
            guard let manifest = readTreeManifest(at: url) else { return nil }
            return Version(
                id: name, skillName: skillName, path: url.path,
                savedAt: manifest.savedAt,
                bytes: manifest.files.reduce(0) { $0 + $1.bytes },
                sha256: manifest.contentSHA256, kind: .tree,
                fileCount: manifest.files.count)
        }.sorted { a, b in
            a.savedAt != b.savedAt ? a.savedAt > b.savedAt : a.id > b.id
        }
    }

    @discardableResult
    func snapshotTree(skillName: String, force: Bool = false) -> Result<SnapshotOutcome, SkillTreeHistoryCore.SnapshotError> {
        guard let skill = SkillStore.shared.skills.first(where: { $0.name == skillName }),
              let source = skill.directory else {
            return .failure(.notDirectory)
        }
        let entries: [SkillTreeHistoryCore.FileEntry]
        switch Self.collectEntries(at: source) {
        case .failure(let error): return .failure(error)
        case .success(let value): entries = value
        }
        guard entries.contains(where: { $0.path == "SKILL.md" }) else {
            return .failure(.notDirectory)
        }
        let digest = SkillTreeHistoryCore.contentHash(files: entries)
        if !force, let latest = treeVersions(for: skillName).first,
           latest.sha256 == digest {
            return .success(SnapshotOutcome(version: latest, deduped: true))
        }
        let fm = FileManager.default
        let root = treeDirectory(for: skillName)
        let now = Date()
        let versionID = SkillTreeHistoryCore.versionID(date: now)
        let finalURL = root.appendingPathComponent(versionID, isDirectory: true)
        let tempURL = root.appendingPathComponent(
            ".\(versionID).tmp-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempURL.appendingPathComponent("files", isDirectory: true),
                                   withIntermediateDirectories: true)
            let filesRoot = tempURL.appendingPathComponent("files", isDirectory: true)
            for entry in entries {
                let src = source.appendingPathComponent(entry.path)
                let dst = filesRoot.appendingPathComponent(entry.path)
                try fm.createDirectory(at: dst.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)
                try fm.copyItem(at: src, to: dst)
                guard let copied = try? Data(contentsOf: dst),
                      copied.count == entry.bytes,
                      SkillTreeHistoryCore.sha256Hex(copied) == entry.sha256 else {
                    throw SkillTreeHistoryCore.SnapshotError.ioFailed
                }
            }
            let manifest = SkillTreeHistoryCore.Manifest(
                schemaVersion: SkillTreeHistoryCore.schemaVersion,
                skillName: skillName, savedAt: now, files: entries, contentSHA256: digest)
            let manifestData = try Self.treeEncoder().encode(manifest)
            try manifestData.write(to: tempURL.appendingPathComponent("manifest.json"),
                                   options: .atomic)
            guard let readBack = readTreeManifest(at: tempURL),
                  readBack.contentSHA256 == digest,
                  readBack.files == entries else {
                throw SkillTreeHistoryCore.SnapshotError.ioFailed
            }
            guard !fm.fileExists(atPath: finalURL.path) else {
                throw SkillTreeHistoryCore.SnapshotError.ioFailed
            }
            try fm.moveItem(at: tempURL, to: finalURL)
            pruneTree(for: skillName)
            let version = Version(
                id: versionID, skillName: skillName, path: finalURL.path,
                savedAt: now, bytes: entries.reduce(0) { $0 + $1.bytes },
                sha256: digest, kind: .tree, fileCount: entries.count)
            return .success(SnapshotOutcome(version: version, deduped: false))
        } catch let error as SkillTreeHistoryCore.SnapshotError {
            try? fm.removeItem(at: tempURL)
            return .failure(error)
        } catch {
            try? fm.removeItem(at: tempURL)
            return .failure(.ioFailed)
        }
    }

    private func pruneTree(for skillName: String) {
        let fm = FileManager.default
        let dir = treeDirectory(for: skillName)
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        let entries: [(id: String, date: Date)] = names.compactMap { name in
            guard SkillTreeHistoryCore.validateVersionID(name) else { return nil }
            let url = dir.appendingPathComponent(name, isDirectory: true)
            guard let manifest = readTreeManifest(at: url) else { return nil }
            return (name, manifest.savedAt)
        }
        for stale in SkillTreeHistoryCore.pruned(entries) {
            try? fm.removeItem(at: dir.appendingPathComponent(stale, isDirectory: true))
        }
    }

    // MARK: - List / diff / restore

    func versions(for skillName: String) -> [Version] {
        let fm = FileManager.default
        let dir = directory(for: skillName)
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        let legacy: [Version] = names.filter { $0.hasSuffix(".md") }.compactMap { name in
            let url = dir.appendingPathComponent(name)
            let data = (try? Data(contentsOf: url)) ?? Data()
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let mtime = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
            return Version(id: name, skillName: skillName, path: url.path,
                           savedAt: SkillHistoryCore.date(fromVersionFileName: name) ?? mtime,
                           bytes: data.count, sha256: Self.hash(data: data),
                           kind: .legacy, fileCount: 1)
        }
        return (legacy + treeVersions(for: skillName)).sorted { a, b in
            a.savedAt != b.savedAt ? a.savedAt > b.savedAt : a.id > b.id
        }
    }

    func currentContent(for skillName: String) -> String? {
        guard let skill = SkillStore.shared.skills.first(where: { $0.name == skillName }) else { return nil }
        return try? String(contentsOf: skill.url, encoding: .utf8)
    }

    func isCurrent(_ version: Version) -> Bool {
        switch version.kind {
        case .legacy:
            guard let current = currentContent(for: version.skillName),
                  let old = try? String(contentsOfFile: version.path, encoding: .utf8) else {
                return false
            }
            return old == current
        case .tree:
            guard let skill = SkillStore.shared.skills.first(where: { $0.name == version.skillName }),
                  let dir = skill.directory,
                  case .success(let entries) = Self.collectEntries(at: dir) else { return false }
            return SkillTreeHistoryCore.contentHash(files: entries) == version.sha256
        }
    }

    func diff(skillName: String, versionID: String) -> DiffOutcome? {
        guard let version = versions(for: skillName).first(where: { $0.id == versionID }) else {
            return nil
        }
        switch version.kind {
        case .legacy:
            guard let old = try? String(contentsOfFile: version.path, encoding: .utf8),
                  let current = currentContent(for: skillName) else { return nil }
            return DiffOutcome(version: version,
                               diff: SkillHistoryCore.lineDiff(old: old, new: current),
                               files: [])
        case .tree:
            let versionURL = URL(fileURLWithPath: version.path, isDirectory: true)
            guard let manifest = verifiedTreeManifest(at: versionURL, skillName: skillName),
                  let skill = SkillStore.shared.skills.first(where: { $0.name == skillName }),
                  let dir = skill.directory,
                  case .success(let currentEntries) = Self.collectEntries(at: dir) else {
                return nil
            }
            let changes = SkillTreeHistoryCore.diffFiles(
                previous: manifest.files, current: currentEntries)
            let oldSkillURL = versionURL.appendingPathComponent("files/SKILL.md")
            let newSkillURL = dir.appendingPathComponent("SKILL.md")
            let oldSkill = try? String(contentsOf: oldSkillURL, encoding: .utf8)
            let newSkill = try? String(contentsOf: newSkillURL, encoding: .utf8)
            let lineDiff: SkillHistoryCore.DiffResult
            if let oldSkill, let newSkill {
                lineDiff = SkillHistoryCore.lineDiff(old: oldSkill, new: newSkill)
            } else {
                lineDiff = SkillHistoryCore.DiffResult(lines: [], truncated: false,
                                                       added: 0, removed: 0)
            }
            return DiffOutcome(version: version, diff: lineDiff, files: changes)
        }
    }

    /// 恢复某版本：先给当前写快照，再恢复；树版本替换整个目录并失败回滚，
    /// 旧 `.md` 版本只写 SKILL.md 且保留 companion（当前树已先快照）。
    func restore(skillName: String, versionID: String) -> Result<Version?, SkillHistoryCore.Failure> {
        guard let skill = SkillStore.shared.skills.first(where: { $0.name == skillName }) else {
            return .failure(.skillNotFound)
        }
        if SkillTreeHistoryCore.validateVersionID(versionID) {
            return restoreTree(skillName: skillName, versionID: versionID, skill: skill)
        }
        if let failure = SkillHistoryCore.validateRestore(skillName: skillName, versionID: versionID) {
            return .failure(failure)
        }
        guard let version = versions(for: skillName).first(where: {
            $0.id == versionID && $0.kind == .legacy
        }) else {
            return .failure(.versionNotFound)
        }
        guard let old = try? String(contentsOfFile: version.path, encoding: .utf8), !old.isEmpty else {
            return .failure(.emptyContent)
        }
        if skill.directory != nil {
            if case .failure = snapshotTree(skillName: skillName) {
                return .failure(.backupFailed)
            }
        } else if let current = currentContent(for: skillName) {
            snapshotLegacy(skillName: skillName, content: current)
        }
        do {
            try old.write(to: skill.url, atomically: true, encoding: .utf8)
        } catch {
            return .failure(.writeFailed)
        }
        SkillStore.shared.reload()
        if case .success(let outcome) = snapshotTree(skillName: skillName) {
            return .success(outcome.version)
        }
        return .success(snapshotLegacy(skillName: skillName, content: old))
    }

    private func restoreTree(skillName: String, versionID: String,
                             skill: SkillStore.Skill) -> Result<Version?, SkillHistoryCore.Failure> {
        guard let dir = skill.directory else { return .failure(.skillNotFound) }
        guard let version = versions(for: skillName).first(where: {
            $0.id == versionID && $0.kind == .tree
        }) else {
            return .failure(.versionNotFound)
        }
        let versionURL = URL(fileURLWithPath: version.path, isDirectory: true)
        guard let manifest = verifiedTreeManifest(at: versionURL, skillName: skillName) else {
            return .failure(.verifyFailed)
        }
        if case .failure = snapshotTree(skillName: skillName, force: true) {
            return .failure(.backupFailed)
        }
        let fm = FileManager.default
        let parent = dir.deletingLastPathComponent()
        let stamp = UUID().uuidString
        let stage = parent.appendingPathComponent(
            ".\(SkillHistoryCore.safeName(skillName)).restore-\(stamp)", isDirectory: true)
        let old = parent.appendingPathComponent(
            ".\(SkillHistoryCore.safeName(skillName)).restore-old-\(stamp)", isDirectory: true)
        do {
            try fm.createDirectory(at: stage, withIntermediateDirectories: true)
            let filesRoot = versionURL.appendingPathComponent("files", isDirectory: true)
            for entry in manifest.files {
                let src = filesRoot.appendingPathComponent(entry.path)
                let dst = stage.appendingPathComponent(entry.path)
                try fm.createDirectory(at: dst.deletingLastPathComponent(),
                                       withIntermediateDirectories: true)
                try fm.copyItem(at: src, to: dst)
            }
            guard case .success(let staged) = Self.collectEntries(at: stage),
                  SkillTreeHistoryCore.contentHash(files: staged) == manifest.contentSHA256 else {
                throw SkillHistoryCore.Failure.verifyFailed
            }
            if fm.fileExists(atPath: dir.path) {
                try fm.moveItem(at: dir, to: old)
            }
            do {
                try fm.moveItem(at: stage, to: dir)
            } catch {
                if fm.fileExists(atPath: old.path) {
                    try? fm.moveItem(at: old, to: dir)
                }
                throw SkillHistoryCore.Failure.restoreFailed
            }
            guard case .success(let installed) = Self.collectEntries(at: dir),
                  SkillTreeHistoryCore.contentHash(files: installed) == manifest.contentSHA256 else {
                try? fm.removeItem(at: dir)
                if fm.fileExists(atPath: old.path) {
                    try? fm.moveItem(at: old, to: dir)
                }
                throw SkillHistoryCore.Failure.verifyFailed
            }
            try? fm.removeItem(at: old)
            SkillStore.shared.reload()
            return .success(version)
        } catch let failure as SkillHistoryCore.Failure {
            try? fm.removeItem(at: stage)
            return .failure(failure)
        } catch {
            try? fm.removeItem(at: stage)
            return .failure(.restoreFailed)
        }
    }

    private func pruneLegacy(_ dir: URL) {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        let listed: [(name: String, date: Date)] = names.filter { $0.hasSuffix(".md") }.map { name in
            let url = dir.appendingPathComponent(name)
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let mtime = attrs?[.modificationDate] as? Date
            let date = SkillHistoryCore.date(fromVersionFileName: name) ?? mtime ?? Date.distantPast
            return (name, date)
        }
        for stale in SkillHistoryCore.pruned(listed) {
            try? fm.removeItem(at: dir.appendingPathComponent(stale))
        }
    }

    private static func hash(_ text: String) -> String {
        hash(data: Data(text.utf8))
    }

    private static func hash(data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
