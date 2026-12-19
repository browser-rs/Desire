import Foundation

/// DPP Studio 校验修复建议与安全草稿补丁纯逻辑核心（v0.9.43 F-14，Foundation-only）。
///
/// 只读 `DPPStudioValidationCore.Report` + 草稿三字段（name/hosts/pathPrefixes），
/// 确定性映射为修复建议；仅无歧义的字符串规范化可自动应用，不改协议 JSON、
/// 不猜选择器、不写 Store/页面/网络。
nonisolated enum DPPStudioRepairCore {
    static let maxSuggestions = 64
    static let maxDetailLength = 240

    struct DraftInput: Codable, Equatable, Sendable {
        var name: String
        var hosts: [String]
        var pathPrefixes: [String]
    }

    enum SuggestionKind: String, Codable, Sendable {
        case autoFix = "auto-fix"
        case manual
    }

    struct Suggestion: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var diagnosticCode: String?
        var path: String
        var severity: DPPStudioValidationCore.Severity
        var kind: SuggestionKind
        var title: String
        var detail: String
        var action: String

        var autoFixable: Bool { kind == .autoFix }

        var bridgeJSON: [String: Any] {
            [
                "id": id,
                "diagnosticCode": diagnosticCode ?? NSNull(),
                "path": path,
                "severity": severity.rawValue,
                "kind": kind.rawValue,
                "action": action,
                "title": title,
                "detail": detail,
                "autoFixable": autoFixable,
            ]
        }
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case suggestionNotFound = "suggestion-not-found"
        case notAutoFixable = "not-auto-fixable"
        case applyFailed = "apply-failed"
    }

    // MARK: - Suggestions

    /// 诊断顺序稳定（沿用 report 的 canonical 顺序），随后追加草稿规范化建议；
    /// 建议总数 ≤64，detail 截断 ≤240 字符。
    static func suggestions(report: DPPStudioValidationCore.Report,
                            draft: DraftInput) -> [Suggestion] {
        var out: [Suggestion] = []
        for diagnostic in report.diagnostics {
            out.append(suggestion(for: diagnostic, draft: draft))
        }
        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName != draft.name {
            out.append(makeSuggestion(
                code: nil, path: "adapter.name", severity: .info,
                kind: .autoFix, action: "trimName",
                title: String(localized: "Trim surrounding whitespace from adapter name (optional)"),
                detail: String(localized: "Removes leading and trailing whitespace from the adapter name.")))
        }
        let normalizedHosts = normalizeHosts(draft.hosts)
        if normalizedHosts != draft.hosts {
            out.append(makeSuggestion(
                code: nil, path: "adapter.hosts", severity: .info,
                kind: .autoFix, action: "normalizeHosts",
                title: String(localized: "Trim whitespace and remove empty hosts"),
                detail: String(localized: "Trims surrounding whitespace from hosts, removes empty entries, and keeps order.")))
        }
        if out.count > maxSuggestions {
            out = Array(out.prefix(maxSuggestions))
        }
        return out
    }

    private static func suggestion(for diagnostic: DPPStudioValidationCore.Diagnostic,
                                   draft: DraftInput) -> Suggestion {
        let code = diagnostic.code
        let path = diagnostic.path
        switch code {
        case "path-prefix-invalid":
            if let index = pathPrefixIndex(path),
               draft.pathPrefixes.indices.contains(index) {
                let raw = draft.pathPrefixes[index]
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    return makeSuggestion(
                        code: code, path: path, severity: diagnostic.severity,
                        kind: .autoFix, action: "removeEmptyPathPrefixes",
                        title: String(localized: "Remove empty path prefix \(index)"),
                        detail: String(localized: "Path prefix \(index) is empty and can be removed."))
                }
                if !trimmed.hasPrefix("/") {
                    return makeSuggestion(
                        code: code, path: path, severity: diagnostic.severity,
                        kind: .autoFix, action: "normalizePathPrefixes",
                        title: String(localized: "Add leading / to path prefix \(index)"),
                        detail: String(localized: "\(trimmed) → /\(trimmed)"))
                }
                if trimmed != raw {
                    return makeSuggestion(
                        code: code, path: path, severity: diagnostic.severity,
                        kind: .autoFix, action: "normalizePathPrefixes",
                        title: String(localized: "Trim whitespace from path prefix \(index)"),
                        detail: String(localized: "\(raw) → \(trimmed)"))
                }
            }
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Fix path prefix"),
                detail: String(localized: "Update \(path) to a valid path prefix starting with /."))
        case "adapter-name-empty":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Enter an adapter name"),
                detail: String(localized: "Provide a name for the adapter."))
        case "adapter-name-invalid":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Remove / from the adapter name"),
                detail: String(localized: "Adapter names cannot contain /."))
        case "adapter-host-invalid":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Add at least one site host"),
                detail: String(localized: "Enter one or more site hosts, separated by commas."))
        case "download-rule-invalid":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Fix download rule issue"),
                detail: messageDetail(diagnostic))
        case "download-rule-warning":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Review download rule warning"),
                detail: messageDetail(diagnostic))
        case "protocol-unreadable":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Fix protocol JSON"),
                detail: String(localized: "Correct the protocol JSON so it can be decoded."))
        case "decode-warning":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Review decode warning"),
                detail: messageDetail(diagnostic))
        case "no-views":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Add a view"),
                detail: String(localized: "Declare at least one view in the protocol."))
        case "view-item-empty":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Enter a real view item selector"),
                detail: String(localized: "Set a real CSS selector for \(path); it is not guessed automatically."))
        case "view-fields-empty":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Add view fields"),
                detail: String(localized: "Define at least one field for \(path)."))
        case "field-selector-empty":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Enter a real field selector"),
                detail: String(localized: "Set a real CSS selector for \(path); it is not guessed automatically."))
        case "signal-selector-empty":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Enter a real signal selector"),
                detail: String(localized: "Set a real CSS selector for \(path); it is not guessed automatically."))
        case "signal-placeholder":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Replace placeholder selector"),
                detail: String(localized: "Replace the placeholder selector at \(path) with a real selector."))
        case "action-name-empty":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Name the action"),
                detail: String(localized: "Give the action a non-empty name."))
        case "action-name-duplicate":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Rename duplicate action"),
                detail: String(localized: "Action names must be unique; rename the action at \(path)."))
        case "action-run-empty":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Fill in action steps"),
                detail: String(localized: "Enter a non-empty JSON step array for \(path)."))
        case "step-plan-invalid":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Fix malformed action step"),
                detail: String(localized: "Review the action step at \(path) and enter a valid step."))
        case "action-run-not-array":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Enter valid action JSON"),
                detail: String(localized: "Action run at \(path) must be a JSON array of steps."))
        case "action-precondition-empty":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Enter a real precondition selector"),
                detail: String(localized: "Set a real CSS selector for the precondition at \(path); it is not guessed automatically."))
        case "action-precondition-placeholder":
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Replace placeholder selector"),
                detail: String(localized: "Replace the placeholder precondition selector at \(path) with a real selector."))
        default:
            if code.hasPrefix("ops-") {
                return manualSuggestion(
                    diagnostic,
                    title: String(localized: "Review ops contract issue"),
                    detail: messageDetail(diagnostic))
            }
            return manualSuggestion(
                diagnostic,
                title: String(localized: "Fix diagnostic: \(code)"),
                detail: messageDetail(diagnostic))
        }
    }

    private static func manualSuggestion(_ diagnostic: DPPStudioValidationCore.Diagnostic,
                                         title: String, detail: String) -> Suggestion {
        makeSuggestion(
            code: diagnostic.code, path: diagnostic.path, severity: diagnostic.severity,
            kind: .manual, action: "manual", title: title, detail: detail)
    }

    private static func messageDetail(_ diagnostic: DPPStudioValidationCore.Diagnostic) -> String {
        let message = diagnostic.message.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? String(localized: "Review this diagnostic before saving.") : message
    }

    private static func makeSuggestion(code: String?, path: String,
                                       severity: DPPStudioValidationCore.Severity,
                                       kind: SuggestionKind, action: String,
                                       title: String, detail: String) -> Suggestion {
        let idCode = code ?? "draft"
        return Suggestion(
            id: "\(idCode):\(path):\(action)",
            diagnosticCode: code,
            path: path,
            severity: severity,
            kind: kind,
            title: title,
            detail: truncated(detail),
            action: action)
    }

    private static func truncated(_ text: String) -> String {
        guard text.count > maxDetailLength else { return text }
        return String(text.prefix(maxDetailLength - 1)) + "…"
    }

    // MARK: - Apply

    /// 仅接受当前 report + draft 生成的 autoFix 建议；返回纯内存 patched draft。
    /// 未知/已解决 id → `.suggestionNotFound`；manual → `.notAutoFixable`；
    /// 同一输入重复 apply 结果一致（幂等），不触碰协议/下载规则/Store/页面。
    static func apply(suggestionID: String, draft: DraftInput,
                      report: DPPStudioValidationCore.Report) -> Result<DraftInput, Failure> {
        let identifier = suggestionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty else { return .failure(.invalidInput) }
        let current = suggestions(report: report, draft: draft)
        guard let suggestion = current.first(where: { $0.id == identifier }) else {
            return .failure(.suggestionNotFound)
        }
        guard suggestion.kind == .autoFix else { return .failure(.notAutoFixable) }
        var patched = draft
        switch suggestion.action {
        case "trimName":
            patched.name = patched.name.trimmingCharacters(in: .whitespacesAndNewlines)
        case "normalizeHosts":
            patched.hosts = normalizeHosts(patched.hosts)
        case "normalizePathPrefixes":
            guard let index = pathPrefixIndex(suggestion.path),
                  patched.pathPrefixes.indices.contains(index) else {
                return .failure(.applyFailed)
            }
            let raw = patched.pathPrefixes[index]
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .failure(.applyFailed) }
            patched.pathPrefixes[index] = trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
        case "removeEmptyPathPrefixes":
            guard let index = pathPrefixIndex(suggestion.path),
                  patched.pathPrefixes.indices.contains(index),
                  patched.pathPrefixes[index]
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(.applyFailed)
            }
            patched.pathPrefixes.remove(at: index)
        default:
            return .failure(.applyFailed)
        }
        return .success(patched)
    }

    /// 草稿三字段的完整安全规范化（trim / 去空项 / 缺失前导 `/` 补 `/`），幂等。
    static func normalizedDraft(_ draft: DraftInput) -> (draft: DraftInput, changed: Bool) {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let hosts = normalizeHosts(draft.hosts)
        let paths = draft.pathPrefixes.compactMap { raw -> String? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
        }
        let patched = DraftInput(name: name, hosts: hosts, pathPrefixes: paths)
        return (patched, patched != draft)
    }

    /// 诊断级自动修复判定：仅 path-prefix-invalid 且对应索引在草稿中存在
    /// （空项删除 / 非空缺 `/` 或带首尾空白时规范化）。其余 code 一律 manual。
    static func isAutoFixable(code: String, path: String, draft: DraftInput) -> Bool {
        guard code == "path-prefix-invalid",
              let index = pathPrefixIndex(path),
              draft.pathPrefixes.indices.contains(index) else { return false }
        let raw = draft.pathPrefixes[index]
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if !trimmed.hasPrefix("/") { return true }
        return trimmed != raw
    }

    // MARK: - Helpers

    private static func normalizeHosts(_ hosts: [String]) -> [String] {
        hosts.compactMap { raw -> String? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    private static func pathPrefixIndex(_ path: String) -> Int? {
        let prefix = "adapter.pathPrefixes["
        guard path.hasPrefix(prefix), path.hasSuffix("]") else { return nil }
        let inner = path.dropFirst(prefix.count).dropLast()
        guard !inner.isEmpty,
              inner.allSatisfy({ "0123456789".contains($0) }),
              let index = Int(String(inner)) else { return nil }
        return index
    }
}
