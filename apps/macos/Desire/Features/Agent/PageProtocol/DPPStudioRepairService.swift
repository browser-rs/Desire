import Foundation

/// DPP Studio 校验修复建议与安全草稿补丁服务（v0.9.43 F-14）。
///
/// 复用 Studio 校验入参解码 → `DPPStudioValidationCore.validate` →
/// `DPPStudioRepairCore.suggestions/apply` → patched draft 重新校验。
/// 全程纯内存：零 Store 写、零页面访问、零网络、零安装/保存。
@MainActor
enum DPPStudioRepairService {
    private static func failure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func decodeDraft(_ payload: [String: Any]) -> DPPStudioRepairCore.DraftInput? {
        var name = ""
        if let rawName = payload["name"], !(rawName is NSNull) {
            guard let value = rawName as? String else { return nil }
            name = value
        }
        func stringArray(_ key: String) -> [String]? {
            guard let raw = payload[key], !(raw is NSNull) else { return [] }
            return raw as? [String]
        }
        guard let hosts = stringArray("hosts"),
              let paths = stringArray("pathPrefixes") else { return nil }
        return DPPStudioRepairCore.DraftInput(name: name, hosts: hosts, pathPrefixes: paths)
    }

    private static func decodeInputs(_ payload: [String: Any])
        -> (proto: DesireProtocol?, rawJSONError: String?,
            downloadErrors: [String], downloadWarnings: [String]) {
        let decoded = AutomationServer.dppStudioDecodeProtocol(payload)
        var downloadErrors: [String] = []
        let downloadWarnings: [String] = []
        if let raw = payload["downloadRules"] as? [String: Any] {
            if JSONSerialization.isValidJSONObject(raw),
               let data = try? JSONSerialization.data(withJSONObject: raw),
               let rules = try? JSONDecoder().decode(DPPDownloadRules.self, from: data) {
                downloadErrors = DPPDownloadRulesEditing.validate(rules)
            } else {
                downloadErrors = [String(localized: "Download rules are not valid JSON.")]
            }
        } else if let text = AutomationServer.string(payload, "downloadJSON"), !text.isEmpty {
            let parsed = DPPDownloadRulesEditing.parse(json: text)
            if let error = parsed.error {
                downloadErrors = [error]
            } else if let rules = parsed.rules {
                downloadErrors = DPPDownloadRulesEditing.validate(rules)
            }
        }
        return (decoded.proto, decoded.error, downloadErrors, downloadWarnings)
    }

    private static func validationReport(payload: [String: Any],
                                         draft: DPPStudioRepairCore.DraftInput)
        -> DPPStudioValidationCore.Report {
        let inputs = decodeInputs(payload)
        return DPPStudioValidationCore.validate(
            protocol: inputs.proto, rawJSONError: inputs.rawJSONError,
            name: draft.name, hosts: draft.hosts, pathPrefixes: draft.pathPrefixes,
            downloadErrors: inputs.downloadErrors, downloadWarnings: inputs.downloadWarnings)
    }

    /// 只读建议：同 `/dpp/studio/validate` 参数，返回报告计数 + 确定性建议列表。
    /// 坏协议文本沿用 `protocol-unreadable` 报告 + manual 建议；字段类型非法 → invalid-input。
    static func suggest(payload: [String: Any]) -> [String: Any] {
        guard let draft = decodeDraft(payload) else { return failure("invalid-input") }
        let evaluated = validationReport(payload: payload, draft: draft)
        let suggestions = DPPStudioRepairCore.suggestions(
            report: evaluated, draft: draft)
        return [
            "ok": true,
            "valid": evaluated.valid,
            "errors": evaluated.errorsCount,
            "warnings": evaluated.warningsCount,
            "suggestions": suggestions.map(\.bridgeJSON),
        ]
    }

    /// 应用一条 autoFix 建议：只改内存草稿三字段并重新校验，返回 patched draft + 新 report。
    /// 不修改协议 JSON/下载规则/Store/页面；未知或 manual id 拒绝且零改。
    static func apply(payload: [String: Any], suggestionID: String) -> [String: Any] {
        let identifier = suggestionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty else { return failure("invalid-input") }
        guard let draft = decodeDraft(payload) else { return failure("invalid-input") }
        let evaluated = validationReport(payload: payload, draft: draft)
        switch DPPStudioRepairCore.apply(
            suggestionID: identifier, draft: draft, report: evaluated) {
        case .failure(let error):
            return failure(error.rawValue)
        case .success(let patched):
            let revalidated = validationReport(payload: payload, draft: patched)
            return [
                "ok": true,
                "applied": true,
                "suggestionID": identifier,
                "draft": [
                    "name": patched.name,
                    "hosts": patched.hosts,
                    "pathPrefixes": patched.pathPrefixes,
                ],
                "report": revalidated.bridgeJSON,
            ]
        }
    }
}
