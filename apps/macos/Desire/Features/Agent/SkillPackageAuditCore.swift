import Foundation

/// 技能包导入预检核心（v0.9.37 A-08，Foundation-only 进 harness）。
///
/// 预览只读：校验 zip/目录/markdown 路径安全、链接、文件数/大小、唯一技能根、
/// 名称与 `SkillContractCore` 诊断；绝不落盘、不执行包内任何脚本。
nonisolated enum SkillPackageAuditCore {
    static let maxFiles = 200
    static let maxFileBytes = 4 * 1024 * 1024
    static let maxTotalBytes = 16 * 1024 * 1024
    static let maxPathLength = 500
    static let maxNameLength = 80

    struct ArchiveEntry: Equatable, Sendable {
        var path: String
        var bytes: Int
        var isDirectory: Bool
        var isLink: Bool
    }

    struct FileRow: Equatable, Codable, Sendable {
        var path: String
        var bytes: Int
    }

    struct Input: Equatable, Sendable {
        var kind: String                  // zip | skill | directory | markdown
        var entries: [ArchiveEntry]
        var text: String?
        var existingNames: Set<String> = []
        var knownTools: Set<String> = []
        var conflictingTriggers: [String] = []
        var backupAvailable: Bool = false
    }

    struct Preview: Equatable, Sendable {
        var kind: String
        var shape: String                 // directory-skill | single-markdown | invalid
        var proposedName: String
        var description: String
        var files: [FileRow]
        var totalBytes: Int
        var blockers: [String]
        var warnings: [String]
        var contract: SkillContractCore.Report?
        var riskSummaries: [String]
        var existingSameName: Bool
        var requiresReplaceConfirmation: Bool
        var backupAvailable: Bool
        var rootPrefix: String = ""
        var skillRelativePath: String = ""

        var ok: Bool { blockers.isEmpty }

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "ok": ok,
                "kind": kind,
                "shape": shape,
                "proposedName": proposedName,
                "description": description,
                "files": files.map { ["path": $0.path, "bytes": $0.bytes] },
                "totalBytes": totalBytes,
                "blockers": blockers,
                "warnings": warnings,
                "riskSummaries": riskSummaries,
                "existingSameName": existingSameName,
                "requiresReplaceConfirmation": requiresReplaceConfirmation,
                "backupAvailable": backupAvailable,
            ]
            if let contract { out["contract"] = contract.bridgeJSON }
            return out
        }
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    static func normalizeRelativePath(_ raw: String) -> String? {
        guard !raw.isEmpty, raw.count <= maxPathLength else { return nil }
        if raw.hasPrefix("/") || raw.contains("\\") || raw.contains("\0") { return nil }
        let components = raw.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = []
        for component in components {
            guard !component.isEmpty, component != ".", component != ".." else { return nil }
            if component.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
                return nil
            }
            out.append(component)
        }
        guard !out.isEmpty else { return nil }
        return out.joined(separator: "/")
    }

    static func safeSkillName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains("\\"),
              !trimmed.contains(".."), trimmed.count <= maxNameLength else { return nil }
        let cleaned = SkillHistoryCore.safeName(trimmed)
        guard !cleaned.isEmpty, cleaned != "skill" || trimmed.lowercased() == "skill" else {
            return nil
        }
        return cleaned
    }

    private static func isMetadata(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        return parts.contains("__MACOSX") || parts.last == ".DS_Store" || parts.last?.hasPrefix("._") == true
    }

    private static func parseFrontmatter(_ text: String) -> (name: String, description: String,
                                                             vars: [SkillVars.Var],
                                                             tools: [String]?) {
        guard let block = SkillVars.frontmatterBlock(text) else {
            let firstLine = text.components(separatedBy: .newlines)
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
            return ("", String(firstLine.prefix(300)), [], nil)
        }
        var name = ""
        var description = ""
        for rawLine in block.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("name:") {
                name = line.dropFirst("name:".count).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("description:") {
                description = line.dropFirst("description:".count).trimmingCharacters(in: .whitespaces)
            }
        }
        return (name, description, SkillVars.parse(frontmatter: block),
                SkillVars.toolNames(frontmatter: block))
    }

    static func inspect(_ input: Input) -> Preview {
        var blockers: [String] = []
        var warnings: [String] = []
        var skippedMetadata = false
        var byPath: [String: ArchiveEntry] = [:]
        for entry in input.entries where !entry.isDirectory {
            if entry.isLink {
                blockers.append("archive-link-rejected")
                continue
            }
            guard let normalized = normalizeRelativePath(entry.path) else {
                blockers.append("unsafe-package-path")
                continue
            }
            if isMetadata(normalized) {
                skippedMetadata = true
                continue
            }
            if byPath[normalized] != nil {
                blockers.append("ambiguous-package")
                continue
            }
            byPath[normalized] = entry
        }
        if skippedMetadata { warnings.append("metadata-skipped") }
        if byPath.count > maxFiles { blockers.append("too-many-files") }
        var totalBytes = 0
        for entry in byPath.values {
            let size = max(0, entry.bytes)
            totalBytes += size
            if size > maxFileBytes { blockers.append("package-too-large") }
        }
        if totalBytes > maxTotalBytes { blockers.append("package-too-large") }

        let skillPaths = byPath.keys
            .filter { $0 == "SKILL.md" || $0.hasSuffix("/SKILL.md") }
            .sorted()
        var skillPath: String?
        var rootPrefix = ""
        var shape = "invalid"
        if skillPaths.count > 1 {
            blockers.append("ambiguous-package")
        } else if let single = skillPaths.first {
            skillPath = single
            shape = "directory-skill"
            if single != "SKILL.md" {
                rootPrefix = (single as NSString).deletingLastPathComponent + "/"
            }
        } else {
            let topMarkdown = byPath.keys
                .filter { !$0.contains("/") && $0.lowercased().hasSuffix(".md") }
                .sorted()
            if topMarkdown.count > 1 {
                blockers.append("ambiguous-package")
            } else if let md = topMarkdown.first, byPath.count == 1 {
                skillPath = md
                shape = "single-markdown"
            } else if topMarkdown.count == 1 && byPath.count > 1 {
                blockers.append("ambiguous-package")
            } else if byPath.isEmpty {
                blockers.append("missing-skill-file")
            } else {
                blockers.append("missing-skill-file")
            }
        }
        if !rootPrefix.isEmpty {
            let outside = byPath.keys.filter { !$0.hasPrefix(rootPrefix) }
            if !outside.isEmpty { blockers.append("ambiguous-package") }
        }

        var files: [FileRow] = []
        if skillPath != nil {
            for path in byPath.keys.sorted() {
                let relative = rootPrefix.isEmpty ? path : String(path.dropFirst(rootPrefix.count))
                files.append(FileRow(path: relative, bytes: byPath[path]?.bytes ?? 0))
            }
        }

        guard let skillPath else {
            return Preview(
                kind: input.kind, shape: shape, proposedName: "", description: "",
                files: [], totalBytes: totalBytes,
                blockers: unique(blockers + ["missing-skill-file"]),
                warnings: unique(warnings), contract: nil, riskSummaries: [],
                existingSameName: false, requiresReplaceConfirmation: false,
                backupAvailable: input.backupAvailable, rootPrefix: "", skillRelativePath: "")
        }

        let text = input.text ?? ""
        let parsed = parseFrontmatter(text)
        let fallbackName: String
        if shape == "directory-skill" && !rootPrefix.isEmpty {
            fallbackName = (rootPrefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                as NSString).lastPathComponent
        } else {
            fallbackName = (skillPath as NSString).deletingPathExtension
        }
        let rawName = parsed.name.isEmpty ? fallbackName : parsed.name
        let name = safeSkillName(rawName)
        if name == nil { blockers.append("invalid-skill-name") }
        let proposedName = name ?? rawName
        let body = SkillContractCore.stripFrontmatter(text)
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            blockers.append("empty-body")
        }
        let relativeSkillPath = rootPrefix.isEmpty ? skillPath : String(skillPath.dropFirst(rootPrefix.count))
        let companionPaths = files.map(\.path).filter { $0 != relativeSkillPath }
        let contract = SkillContractCore.assess(SkillContractCore.Input(
            name: proposedName,
            description: parsed.description,
            frontmatterPresent: SkillVars.frontmatterBlock(text) != nil,
            body: body,
            declaredVars: parsed.vars,
            declaredTools: parsed.tools,
            companionPaths: companionPaths,
            knownTools: input.knownTools,
            triggerPhrases: SkillVars.frontmatterBlock(text)
                .map(SkillVars.triggerPhrases(frontmatter:)) ?? [],
            conflictingTriggers: input.conflictingTriggers))
        for diagnostic in contract.diagnostics where diagnostic.severity == .error {
            if diagnostic.code == .emptyBody { continue }
            if diagnostic.code == .missingName { blockers.append("invalid-skill-name"); continue }
            blockers.append(diagnostic.code.rawValue)
        }
        for diagnostic in contract.diagnostics where diagnostic.severity != .error {
            warnings.append(diagnostic.code.rawValue)
        }
        let riskSummaries = SkillScanner.findings(in: body).map {
            "\($0.level.rawValue): \($0.message)"
        }
        if !riskSummaries.isEmpty { warnings.append("risk-findings") }
        let existing = input.existingNames.contains(proposedName)
        return Preview(
            kind: input.kind, shape: shape, proposedName: proposedName,
            description: parsed.description, files: files, totalBytes: totalBytes,
            blockers: unique(blockers), warnings: unique(warnings),
            contract: contract, riskSummaries: riskSummaries,
            existingSameName: existing, requiresReplaceConfirmation: existing,
            backupAvailable: input.backupAvailable,
            rootPrefix: rootPrefix, skillRelativePath: relativeSkillPath)
    }
}
