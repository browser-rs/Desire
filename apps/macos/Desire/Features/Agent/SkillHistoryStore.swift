import Combine
import CryptoKit
import Foundation

/// 技能版本历史 Store（v0.9.25 ②-1）：所有应用内写入路径在落盘后调用
/// `snapshot(skillName:content:)`（保留每个技能最近 10 份）；目录技能只快照
/// SKILL.md；恢复先给当前写快照，再原子写 SKILL.md 并 reload。
@MainActor
final class SkillHistoryStore: ObservableObject {
    static let shared = SkillHistoryStore()

    struct Version: Identifiable, Equatable, Sendable {
        let id: String          // 文件名（含扩展名）
        let skillName: String
        let path: String
        let savedAt: Date
        let bytes: Int
        let sha256: String
    }

    private static var historyRoot: URL {
        StorageRoot.directory
            .appendingPathComponent("skill-backups", isDirectory: true)
            .appendingPathComponent("history", isDirectory: true)
    }

    private init() {}

    private func directory(for skillName: String) -> URL {
        Self.historyRoot.appendingPathComponent(SkillHistoryCore.safeName(skillName), isDirectory: true)
    }

    /// 写入一份快照并清理超出上限的旧版本；返回新版本。
    @discardableResult
    func snapshot(skillName: String, content: String) -> Version? {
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
            prune(dir)
            return Version(id: name, skillName: skillName, path: url.path,
                           savedAt: SkillHistoryCore.date(fromVersionFileName: name) ?? now,
                           bytes: content.utf8.count,
                           sha256: Self.hash(content))
        } catch {
            return nil
        }
    }

    /// 落盘后的统一入口（读回文件内容再快照；调用方已 reload 也不影响）。
    @discardableResult
    func snapshotFile(skillName: String, url: URL) -> Version? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return snapshot(skillName: skillName, content: text)
    }

    /// 桥写相对路径后：只有单文件 `.md` 或 `<dir>/SKILL.md` 才算技能版本；
    /// companion 文件不进入版本历史。
    @discardableResult
    func snapshotIfSkillFile(relativePath path: String, content: String) -> Version? {
        let parts = path.split(separator: "/").map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ $0 != ".." && $0 != "." }) else { return nil }
        let file = parts.last ?? ""
        guard file.lowercased().hasSuffix(".md") else { return nil }
        if parts.count == 1 {
            return snapshot(skillName: (file as NSString).deletingPathExtension, content: content)
        }
        guard parts.count == 2, file == "SKILL.md" else { return nil }
        return snapshot(skillName: parts[0], content: content)
    }

    func versions(for skillName: String) -> [Version] {
        let fm = FileManager.default
        let dir = directory(for: skillName)
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.filter { $0.hasSuffix(".md") }.compactMap { name in
            let url = dir.appendingPathComponent(name)
            let data = (try? Data(contentsOf: url)) ?? Data()
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let mtime = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
            return Version(id: name, skillName: skillName, path: url.path,
                           savedAt: SkillHistoryCore.date(fromVersionFileName: name) ?? mtime,
                           bytes: data.count, sha256: Self.hash(data: data))
        }.sorted { a, b in
            a.savedAt != b.savedAt ? a.savedAt > b.savedAt : a.id > b.id
        }
    }

    func currentContent(for skillName: String) -> String? {
        guard let skill = SkillStore.shared.skills.first(where: { $0.name == skillName }) else { return nil }
        return try? String(contentsOf: skill.url, encoding: .utf8)
    }

    func diff(skillName: String, versionID: String) -> (version: Version, old: String,
                                                       current: String, diff: SkillHistoryCore.DiffResult)? {
        guard SkillHistoryCore.validateRestore(skillName: skillName, versionID: versionID) == nil,
              let version = versions(for: skillName).first(where: { $0.id == versionID }),
              let old = try? String(contentsOfFile: version.path, encoding: .utf8),
              let current = currentContent(for: skillName) else { return nil }
        return (version, old, current, SkillHistoryCore.lineDiff(old: old, new: current))
    }

    /// 恢复某版本：先给当前写快照，再写 SKILL.md（目录技能只改 SKILL.md），
    /// reload 后再给恢复后的内容写一份快照。失败不动当前文件。
    func restore(skillName: String, versionID: String) -> Result<Version?, SkillHistoryCore.Failure> {
        guard let skill = SkillStore.shared.skills.first(where: { $0.name == skillName }) else {
            return .failure(.skillNotFound)
        }
        if let failure = SkillHistoryCore.validateRestore(skillName: skillName, versionID: versionID) {
            return .failure(failure)
        }
        guard let version = versions(for: skillName).first(where: { $0.id == versionID }) else {
            return .failure(.versionNotFound)
        }
        guard let old = try? String(contentsOfFile: version.path, encoding: .utf8), !old.isEmpty else {
            return .failure(.emptyContent)
        }
        if let current = try? String(contentsOf: skill.url, encoding: .utf8) {
            snapshot(skillName: skillName, content: current)
        }
        do {
            try old.write(to: skill.url, atomically: true, encoding: .utf8)
        } catch {
            return .failure(.writeFailed)
        }
        SkillStore.shared.reload()
        return .success(snapshot(skillName: skillName, content: old))
    }

    private func prune(_ dir: URL) {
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
