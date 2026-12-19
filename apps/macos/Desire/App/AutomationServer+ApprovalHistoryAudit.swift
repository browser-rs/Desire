import CoreFoundation
import Foundation

/// 审批历史审计包桥端点实现（v0.9.43 A-14）。
///
/// 路由（由 `AutomationServer.swift` 登记）：
/// - `GET /approvals/history/audit/preview`
/// - `POST /approvals/history/audit/export`
/// - `POST /approvals/history/audit/verify`
extension AutomationServer {
    private static func approvalHistoryAuditFailure(
        _ error: ApprovalHistoryAuditCore.AuditError) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
    }

    private static func approvalHistoryAuditQueryString(
        _ query: [String: Any], _ key: String) -> String? {
        if let text = query[key] as? String { return text }
        if let number = query[key] as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            return number.stringValue
        }
        return nil
    }

    private static func approvalHistoryAuditEpochValue(
        _ raw: Any?) -> (ok: Bool, date: Date?) {
        guard let raw, !(raw is NSNull) else { return (true, nil) }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return (false, nil) }
            let value = number.doubleValue
            guard value.isFinite else { return (false, nil) }
            return (true, Date(timeIntervalSince1970: value))
        }
        if let text = raw as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return (true, nil) }
            guard let value = Double(trimmed), value.isFinite else { return (false, nil) }
            return (true, Date(timeIntervalSince1970: value))
        }
        return (false, nil)
    }

    private static func approvalHistoryAuditDecisionClass(
        _ raw: String?) -> (ok: Bool, value: ApprovalHistoryAuditCore.DecisionClass?) {
        guard let raw else { return (true, nil) }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == "all" { return (true, nil) }
        guard let cls = ApprovalHistoryAuditCore.DecisionClass(rawValue: trimmed) else {
            return (false, nil)
        }
        return (true, cls)
    }

    /// `GET /approvals/history/audit/preview?from?&to?&tool?&decisionClass?&source?&host?`
    static func approvalHistoryAuditPreview(_ query: [String: Any]) -> [String: Any] {
        var filter = ApprovalHistoryAuditCore.Filter()
        if let raw = approvalHistoryAuditQueryString(query, "from")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            guard let value = Double(raw), value.isFinite else {
                return approvalHistoryAuditFailure(.invalidInput)
            }
            filter.from = Date(timeIntervalSince1970: value)
        }
        if let raw = approvalHistoryAuditQueryString(query, "to")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            guard let value = Double(raw), value.isFinite else {
                return approvalHistoryAuditFailure(.invalidInput)
            }
            filter.to = Date(timeIntervalSince1970: value)
        }
        let tool = (approvalHistoryAuditQueryString(query, "tool")
            ?? approvalHistoryAuditQueryString(query, "toolName"))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let tool, !tool.isEmpty { filter.toolName = tool }
        let rawClass = approvalHistoryAuditQueryString(query, "decisionClass")
            ?? approvalHistoryAuditQueryString(query, "class")
        let parsedClass = approvalHistoryAuditDecisionClass(rawClass)
        guard parsedClass.ok else { return approvalHistoryAuditFailure(.invalidInput) }
        filter.decisionClass = parsedClass.value
        if let source = approvalHistoryAuditQueryString(query, "source")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !source.isEmpty {
            filter.source = source
        }
        if let host = approvalHistoryAuditQueryString(query, "host")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !host.isEmpty {
            filter.host = host
        }
        return ApprovalHistoryAuditService.preview(filter: filter)
    }

    /// `POST /approvals/history/audit/export` `{directory, from?, to?, tool?, decisionClass?, source?, host?}`
    static func approvalHistoryAuditExport(_ body: [String: Any]) -> [String: Any] {
        guard let directory = Self.string(body, "directory"), !directory.isEmpty else {
            return approvalHistoryAuditFailure(.invalidInput)
        }
        var filter = ApprovalHistoryAuditCore.Filter()
        let fromValue = approvalHistoryAuditEpochValue(body["from"])
        guard fromValue.ok else { return approvalHistoryAuditFailure(.invalidInput) }
        filter.from = fromValue.date
        let toValue = approvalHistoryAuditEpochValue(body["to"])
        guard toValue.ok else { return approvalHistoryAuditFailure(.invalidInput) }
        filter.to = toValue.date
        let tool = Self.string(body, "tool") ?? Self.string(body, "toolName")
        if let tool, !tool.isEmpty { filter.toolName = tool }
        let rawClass = Self.string(body, "decisionClass") ?? Self.string(body, "class")
        let parsedClass = approvalHistoryAuditDecisionClass(rawClass)
        guard parsedClass.ok else { return approvalHistoryAuditFailure(.invalidInput) }
        filter.decisionClass = parsedClass.value
        if let source = Self.string(body, "source"), !source.isEmpty {
            filter.source = source
        }
        if let host = Self.string(body, "host"), !host.isEmpty {
            filter.host = host
        }
        switch ApprovalHistoryAuditService.export(directory: directory, filter: filter) {
        case .failure(let error):
            return approvalHistoryAuditFailure(error)
        case .success(let receipt):
            return receipt.bridgeJSON
        }
    }

    /// `POST /approvals/history/audit/verify` `{path}`
    static func approvalHistoryAuditVerify(_ body: [String: Any]) -> [String: Any] {
        guard let path = Self.string(body, "path"), !path.isEmpty else {
            return approvalHistoryAuditFailure(.invalidInput)
        }
        return ApprovalHistoryAuditService.verify(path: path)
    }
}
