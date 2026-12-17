import Foundation

/// 技能契约体检（v0.9.36 A-06，Foundation-only 进 harness）。
///
/// 只读诊断：未声明占位符、未使用的 var、未知工具、重复工具、缺失 companion
/// 文件、触发短语冲突、风险模式、空正文/缺描述。不改技能文件、不调用模型；
/// 旧技能（无 frontmatter）保持兼容，仅给 info/warning。
nonisolated enum SkillContractCore {
    enum Severity: String, Comparable {
        case error, warning, info

        private var rank: Int {
            switch self {
            case .error: return 0
            case .warning: return 1
            case .info: return 2
            }
        }

        static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs.rank < rhs.rank
        }
    }

    enum Code: String {
        case missingFrontmatter = "missing-frontmatter"
        case missingName = "missing-name"
        case missingDescription = "missing-description"
        case emptyBody = "empty-body"
        case undeclaredPlaceholder = "undeclared-placeholder"
        case unusedVar = "unused-var"
        case missingDefault = "missing-var-default"
        case unknownDeclaredTool = "unknown-declared-tool"
        case duplicateTool = "duplicate-declared-tool"
        case missingCompanionFile = "missing-companion-file"
        case triggerAmbiguous = "trigger-ambiguous"
        case unsafePattern = "unsafe-pattern"
        case overContentLimit = "over-content-limit"
    }

    struct Diagnostic: Equatable {
        var code: Code
        var severity: Severity
        var message: String
        var detail: String?

        var bridgeJSON: [String: Any] {
            var out: [String: Any] = [
                "code": code.rawValue, "severity": severity.rawValue,
                "message": message,
            ]
            if let detail { out["detail"] = detail }
            return out
        }
    }

    struct Input: Equatable {
        var name: String
        var description: String
        var frontmatterPresent: Bool
        var body: String
        var declaredVars: [SkillVars.Var]
        var declaredTools: [String]?
        var companionPaths: [String]
        var knownTools: Set<String>
        var triggerPhrases: [String]
        var conflictingTriggers: [String]

        init(name: String, description: String = "", frontmatterPresent: Bool = false,
             body: String = "", declaredVars: [SkillVars.Var] = [],
             declaredTools: [String]? = nil,
             companionPaths: [String] = [], knownTools: Set<String> = [],
             triggerPhrases: [String] = [], conflictingTriggers: [String] = []) {
            self.name = name
            self.description = description
            self.frontmatterPresent = frontmatterPresent
            self.body = body
            self.declaredVars = declaredVars
            self.declaredTools = declaredTools
            self.companionPaths = companionPaths
            self.knownTools = knownTools
            self.triggerPhrases = triggerPhrases
            self.conflictingTriggers = conflictingTriggers
        }
    }

    struct Report: Equatable {
        var skill: String
        var diagnostics: [Diagnostic]
        var errors: Int
        var warnings: Int
        var infos: Int
        var summary: String

        var bridgeJSON: [String: Any] {
            [
                "skill": skill,
                "diagnostics": diagnostics.map(\.bridgeJSON),
                "errors": errors, "warnings": warnings, "infos": infos,
                "summary": summary,
            ]
        }
    }

    static let maxBodyCharacters = 256_000

    static func stripFrontmatter(_ text: String) -> String {
        guard text.hasPrefix("---"), let end = text.range(of: "\n---") else { return text }
        let after = text[end.upperBound...]
        return after.hasPrefix("\n") ? String(after.dropFirst()) : String(after)
    }

    static func referencedCompanionPaths(in body: String) -> [String] {
        let pattern = #"(?:^|[\s`"'(\[])((?:scripts|references|assets)/[A-Za-z0-9._/\-]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = body as NSString
        var seen = Set<String>()
        var out: [String] = []
        for match in regex.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            guard match.numberOfRanges > 1 else { continue }
            let path = ns.substring(with: match.range(at: 1))
            guard !path.isEmpty, !path.contains(".."), seen.insert(path).inserted else { continue }
            out.append(path)
        }
        return out.sorted()
    }

    static func assess(_ input: Input) -> Report {
        var diagnostics: [Diagnostic] = []
        let name = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            diagnostics.append(.init(code: .missingName, severity: .error,
                                     message: "Skill name is missing"))
        }
        if !input.frontmatterPresent {
            diagnostics.append(.init(code: .missingFrontmatter, severity: .info,
                                     message: "No frontmatter block; using file-based defaults"))
        }
        let description = input.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if description.isEmpty {
            diagnostics.append(.init(code: .missingDescription, severity: .warning,
                                     message: "Description is empty; the model uses it to choose the skill"))
        }
        let body = input.body
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            diagnostics.append(.init(code: .emptyBody, severity: .error,
                                     message: "Skill body is empty"))
        }
        if body.count > maxBodyCharacters {
            diagnostics.append(.init(code: .overContentLimit, severity: .warning,
                                     message: "Skill body is very large (\(body.count) characters)"))
        }

        let placeholders = SkillVars.placeholders(in: body)
        let declared = input.declaredVars
        let declaredNames = Set(declared.map(\.name))
        for placeholder in placeholders where !declaredNames.contains(placeholder) {
            diagnostics.append(.init(
                code: .undeclaredPlaceholder, severity: .warning,
                message: "Placeholder {{\(placeholder)}} is not declared in vars",
                detail: placeholder))
        }
        let placeholderSet = Set(placeholders)
        for variable in declared {
            if !placeholderSet.contains(variable.name) {
                diagnostics.append(.init(
                    code: .unusedVar, severity: .info,
                    message: "Declared var '\(variable.name)' is not referenced in the body",
                    detail: variable.name))
            }
            if variable.defaultValue?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false,
               (variable.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                diagnostics.append(.init(
                    code: .missingDefault, severity: .info,
                    message: "Var '\(variable.name)' has neither a default nor a description",
                    detail: variable.name))
            }
        }

        let tools = input.declaredTools ?? []
        var seenTools = Set<String>()
        for tool in tools {
            let trimmed = tool.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if !seenTools.insert(trimmed).inserted {
                diagnostics.append(.init(code: .duplicateTool, severity: .warning,
                                         message: "Tool '\(trimmed)' is declared more than once",
                                         detail: trimmed))
                continue
            }
            if !input.knownTools.isEmpty, !input.knownTools.contains(trimmed) {
                diagnostics.append(.init(code: .unknownDeclaredTool, severity: .warning,
                                         message: "Declared tool '\(trimmed)' is not in the tool catalog",
                                         detail: trimmed))
            }
        }

        let companions = Set(input.companionPaths.map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        })
        for path in referencedCompanionPaths(in: body) where !companions.contains(path) {
            diagnostics.append(.init(
                code: .missingCompanionFile, severity: .warning,
                message: "Referenced companion file '\(path)' is missing from the skill package",
                detail: path))
        }

        let conflicts = Set(input.conflictingTriggers.map { SkillTrigger.normalize($0) })
        for trigger in input.triggerPhrases where conflicts.contains(SkillTrigger.normalize(trigger)) {
            diagnostics.append(.init(
                code: .triggerAmbiguous, severity: .warning,
                message: "Trigger '\(trigger)' also belongs to another skill",
                detail: trigger))
        }
        for finding in SkillScanner.findings(in: body) {
            diagnostics.append(.init(
                code: .unsafePattern, severity: .warning,
                message: finding.message))
        }

        diagnostics.sort {
            if $0.severity != $1.severity { return $0.severity < $1.severity }
            if $0.code.rawValue != $1.code.rawValue { return $0.code.rawValue < $1.code.rawValue }
            return ($0.detail ?? $0.message) < ($1.detail ?? $1.message)
        }
        let errors = diagnostics.filter { $0.severity == .error }.count
        let warnings = diagnostics.filter { $0.severity == .warning }.count
        let infos = diagnostics.filter { $0.severity == .info }.count
        let summary = errors == 0 && warnings == 0
            ? "ok (\(infos) info)"
            : "\(errors) error(s) · \(warnings) warning(s) · \(infos) info"
        return Report(skill: name, diagnostics: diagnostics, errors: errors,
                      warnings: warnings, infos: infos, summary: summary)
    }
}
