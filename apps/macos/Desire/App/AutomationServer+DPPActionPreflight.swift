import Foundation

/// DPP Action 参数契约只读预检桥（v0.9.46 F-18）：零写入、零审批、零页面/DOM。
/// 可显式传 protocol/protocolText，否则读活动标签的 effectiveProtocol。
extension AutomationServer {
    private static func actionPreflightFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func dppActionPreflight(_ body: [String: Any]) -> [String: Any] {
        guard let rawAction = body["action"] as? String else {
            return actionPreflightFailure("invalid-input")
        }
        let actionName = rawAction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !actionName.isEmpty else {
            return actionPreflightFailure("invalid-input")
        }
        let rawArgs: [String: Any]
        if let raw = body["args"], !(raw is NSNull) {
            guard let dict = raw as? [String: Any] else {
                return actionPreflightFailure("invalid-input")
            }
            rawArgs = dict
        } else {
            rawArgs = [:]
        }
        let source: String
        let proto: DesireProtocol?
        if body["protocol"] != nil || body["protocolText"] != nil {
            source = "provided"
            proto = dppStudioDecodeProtocol(body).proto
        } else {
            source = "page"
            let tab = Self.shared.resolveIndex(Self.index(body))
                ?? AgentScheduler.shared.deliveryTarget?.boundTabManager?.selectedTab
            proto = tab?.browser.effectiveProtocol
        }
        guard let proto else {
            return [
                "ok": true, "valid": false, "action": actionName,
                "code": "no-protocol", "message": "No readable protocol",
                "missing": [], "invalid": [], "normalizedArgCount": 0,
                "source": source,
            ]
        }
        let action = proto.actions.first(where: { $0.name == actionName })
        switch DPPActionArgumentCore.validate(
            action: action, actionName: actionName, args: rawArgs,
            availableActions: proto.actions.map(\.name)) {
        case .success(let normalized):
            return [
                "ok": true, "valid": true, "action": actionName,
                "missing": [], "invalid": [],
                "normalizedArgCount": normalized.count, "source": source,
            ]
        case .failure(let issue):
            return [
                "ok": true, "valid": false, "action": actionName,
                "code": issue.code.rawValue, "message": issue.message,
                "missing": issue.missing, "invalid": issue.invalid,
                "normalizedArgCount": 0, "source": source,
            ]
        }
    }
}
