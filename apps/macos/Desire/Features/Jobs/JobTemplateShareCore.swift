import Foundation

/// 任务模板分享（v0.9.18 ④-1，Foundation-only）。
///
/// 版本化信封 `{version, exportedAt, templates}`：导入前逐条校验（名称/工具/argv/
/// 步骤上限），不接受 shell 工具、不自动运行；同名按 keep/both/replace 处理。
/// 导出/导入只走本地文件，不支持远程 URL。
nonisolated enum JobTemplateShareCore {
    static let version = 1
    static let maxTemplates = 50
    static let maxSteps = 20
    static let maxArgs = 64
    static let maxArgLength = 8_192
    static let maxNameLength = 80

    enum Mode: String, Codable, CaseIterable, Sendable {
        /// 同名跳过（默认，最安全）。
        case keep
        /// 同名保留两份（导入件改名 "name (2)"）。
        case both
        /// 导入件覆盖同名旧模板（保留旧 id/createdAt）。
        case replace
    }

    struct Result: Equatable, Sendable {
        var templates: [JobTemplate]
        /// 被跳过的条目（"name: reason"）。
        var skipped: [String]
        var warnings: [String]
    }

    enum ShareError: LocalizedError, Equatable {
        case empty
        case tooMany(Int)
        case malformed
        case unsupportedVersion(Int)

        var errorDescription: String? {
            switch self {
            case .empty: "The file contains no templates"
            case .tooMany(let count): "Too many templates (\(count)); the limit is \(maxTemplates)"
            case .malformed: "Not a valid Desire job-template file"
            case .unsupportedVersion(let version):
                "Unsupported template file version \(version)"
            }
        }
    }

    private struct Envelope: Codable {
        var version: Int
        var exportedAt: Date
        var templates: [JobTemplate]
    }

    // MARK: - 导出

    static func encode(_ templates: [JobTemplate]) throws -> Data {
        guard !templates.isEmpty else { throw ShareError.empty }
        guard templates.count <= maxTemplates else {
            throw ShareError.tooMany(templates.count)
        }
        let envelope = Envelope(version: version, exportedAt: Date(), templates: templates)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(envelope)
    }

    // MARK: - 导入

    static func decode(_ data: Data, existing: [JobTemplate] = [],
                       mode: Mode = .keep) throws -> Result {
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw ShareError.malformed
        }
        guard envelope.version == version else {
            throw ShareError.unsupportedVersion(envelope.version)
        }
        guard !envelope.templates.isEmpty else { throw ShareError.empty }
        guard envelope.templates.count <= maxTemplates else {
            throw ShareError.tooMany(envelope.templates.count)
        }

        var existingByName: [String: JobTemplate] = [:]
        var usedNames = Set<String>()
        for template in existing {
            let key = template.name.lowercased()
            existingByName[key] = template
            usedNames.insert(key)
        }

        var out: [JobTemplate] = []
        var skipped: [String] = []
        var warnings: [String] = []
        var seenInFile = Set<String>()

        for raw in envelope.templates {
            let trimmedName = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if let reason = validationError(raw, trimmedName: trimmedName) {
                skipped.append("\(trimmedName.isEmpty ? "(unnamed)" : trimmedName): \(reason)")
                continue
            }
            let key = trimmedName.lowercased()
            guard seenInFile.insert(key).inserted else {
                skipped.append("\(trimmedName): duplicate name in file")
                continue
            }

            var template = raw
            template.name = trimmedName
            template.tool = template.tool.trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            template.retryOn = normalizedRetryOn(template.retryOn)
            template.priority = normalizedPriority(template.priority)

            if existingByName[key] != nil, mode == .keep {
                skipped.append("\(trimmedName): already exists")
                continue
            }
            if existingByName[key] != nil, mode == .replace {
                let old = existingByName[key]!
                template.id = old.id
                template.createdAt = old.createdAt
            } else {
                if existingByName[key] != nil, mode == .both {
                    template.name = uniqueName(base: trimmedName, used: &usedNames)
                }
                // 导入件一律换新 id：避免与来源机器的其它模板 id 冲突。
                template.id = UUID()
                template.createdAt = Date()
            }
            usedNames.insert(template.name.lowercased())
            out.append(template)
        }

        if out.count > maxTemplates {
            warnings.append("Only the first \(maxTemplates) templates were imported")
            out = Array(out.prefix(maxTemplates))
        }
        return Result(templates: out, skipped: skipped, warnings: warnings)
    }

    /// 单条模板校验；nil = 通过。错误文案进跳过清单（不中断整包）。
    static func validationError(_ template: JobTemplate, trimmedName: String? = nil) -> String? {
        let name = trimmedName ?? template.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "name is required" }
        if name.count > maxNameLength { return "name is too long" }
        if hasControlCharacters(name) { return "name contains control characters" }

        let tool = template.tool.trimmingCharacters(in: .whitespacesAndNewlines)
        if template.steps == nil || (template.steps ?? []).isEmpty {
            if tool.isEmpty { return "tool is required" }
            if tool.count > 128 { return "tool name is too long" }
            if hasControlCharacters(tool) { return "tool contains control characters" }
            if isShell(tool) { return "shell tools are not allowed" }
        }
        if template.args.count > maxArgs { return "too many arguments" }
        for argument in template.args {
            if argument.count > maxArgLength { return "argument is too long" }
            if hasControlCharacters(argument) { return "argument contains control characters" }
        }
        if let cwd = template.cwd {
            if cwd.count > 1_024 { return "working directory path is too long" }
            if hasControlCharacters(cwd) { return "working directory contains control characters" }
        }
        if !template.timeoutMinutes.isFinite
            || template.timeoutMinutes <= 0 || template.timeoutMinutes > 10_080 {
            return "invalid timeout"
        }
        if template.maxAttempts < 1 || template.maxAttempts > 5 {
            return "max attempts must be 1–5"
        }
        if let steps = template.steps, !steps.isEmpty {
            if steps.count > maxSteps { return "too many steps (max \(maxSteps))" }
            if let chainError = JobChainCore.validationError(steps: steps) {
                return chainError
            }
            for (index, step) in steps.enumerated() {
                if step.params.count > 32 {
                    return "step \(index + 1) has too many parameters"
                }
                for (key, value) in step.params {
                    if key.count > 64 || hasControlCharacters(key) {
                        return "step \(index + 1) has an invalid parameter name"
                    }
                    if value.count > 16_384 || hasControlCharacters(value) {
                        return "step \(index + 1) has an invalid parameter value"
                    }
                    if step.kind == .command, key == "tool", isShell(value) {
                        return "step \(index + 1) uses a shell tool"
                    }
                }
            }
        }
        return nil
    }

    // MARK: - 内部

    private static func isShell(_ tool: String) -> Bool {
        let base = (tool as NSString).lastPathComponent.lowercased()
        return ["sh", "bash", "zsh", "fish", "csh", "tcsh", "dash", "ksh", "osascript"]
            .contains(base)
    }

    private static func normalizedRetryOn(_ raw: String) -> String {
        switch raw.lowercased() {
        case "timeout": return "timeout"
        case "always": return "always"
        case "never": return "never"
        default: return "nonZero"
        }
    }

    private static func normalizedPriority(_ raw: String) -> String {
        switch raw.lowercased() {
        case "high": return "high"
        case "low": return "low"
        default: return "normal"
        }
    }

    private static func uniqueName(base: String, used: inout Set<String>) -> String {
        var index = 2
        while true {
            let candidate = "\(base) (\(index))"
            if used.insert(candidate.lowercased()).inserted { return candidate }
            index += 1
        }
    }

    private static func hasControlCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}
