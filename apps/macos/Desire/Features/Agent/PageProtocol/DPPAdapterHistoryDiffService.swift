import Foundation

/// DPP 适配包历史差异/回滚预检桥服务（v0.9.40 F-11，只读）。
@MainActor
enum DPPAdapterHistoryDiffService {
    static func message(for code: String) -> String {
        switch code {
        case "invalid-input": return String(localized: "The adapter history comparison request is invalid.")
        case "adapter-not-found": return String(localized: "The adapter is not currently installed.")
        case "history-not-found": return String(localized: "That adapter history version was not found.")
        case "invalid-backup": return String(localized: "The adapter history version is invalid or corrupted.")
        default: return code
        }
    }

    static func failurePayload(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)",
         "message": message(for: code)]
    }

    private static func namedJSON(_ diff: DPPAdapterHistoryDiffCore.NamedDiff) -> [String: Any] {
        [
            "added": diff.added, "removed": diff.removed,
            "changed": diff.changed, "truncated": diff.truncated,
        ]
    }

    private static func fieldsJSON(_ fields: [DPPAdapterHistoryDiffCore.FieldChange]) -> [[String: Any]] {
        fields.map { ["field": $0.field, "before": $0.before, "after": $0.after] }
    }

    static func payload(name rawName: String, targetID: String, base rawBase: String?) -> [String: Any] {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard DPPAdapterHistoryCore.validName(name),
              DPPAdapterHistoryCore.validateEntryID(targetID) else {
            return failurePayload("invalid-input")
        }
        let target = DPPAdapterHistoryStore.validSnapshot(
            adapterName: name, entryID: targetID)
        if let code = target.code { return failurePayload(code) }
        guard let targetAdapter = target.adapter else {
            return failurePayload("invalid-backup")
        }

        let trimmedBase = rawBase?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let useCurrent = trimmedBase.isEmpty || trimmedBase.lowercased() == "current"
        let baseAdapter: DPPAdapter
        let baseKey: String
        let baseLabel: String
        if useCurrent {
            guard let current = DPPAdapterStore.shared.adapters.first(where: { $0.name == name }) else {
                return failurePayload("adapter-not-found")
            }
            baseAdapter = current
            baseKey = "current"
            baseLabel = String(localized: "Current")
        } else {
            guard DPPAdapterHistoryCore.validateEntryID(trimmedBase) else {
                return failurePayload("invalid-input")
            }
            let snapshot = DPPAdapterHistoryStore.validSnapshot(
                adapterName: name, entryID: trimmedBase)
            if let code = snapshot.code { return failurePayload(code) }
            guard let adapter = snapshot.adapter else {
                return failurePayload("invalid-backup")
            }
            baseAdapter = adapter
            baseKey = trimmedBase
            baseLabel = trimmedBase
        }

        let report = DPPAdapterHistoryDiffCore.diff(
            base: baseAdapter, baseKey: baseKey, baseLabel: baseLabel,
            target: targetAdapter, targetID: targetID, targetLabel: targetID)
        let protocolPayload: [String: Any] = [
            "scalars": fieldsJSON(report.protocolScalars),
            "views": namedJSON(report.views),
            "pages": namedJSON(report.pages),
            "sections": namedJSON(report.sections),
            "signals": namedJSON(report.signals),
            "events": namedJSON(report.events),
            "auth": namedJSON(report.auth),
            "context": namedJSON(report.context),
            "actions": namedJSON(report.actions),
            "ignore": namedJSON(report.ignore),
        ]
        let downloadPayload: [String: Any] = [
            "changed": report.downloadChanged,
            "fields": fieldsJSON(report.downloadFields),
        ]
        let riskFlags: [[String: Any]] = report.riskFlags.map { flag in
            ["code": flag.code, "severity": flag.severity, "detail": flag.detail]
        }
        var out: [String: Any] = [
            "ok": true,
            "name": report.adapterName,
            "base": report.base,
            "baseLabel": report.baseLabel,
            "targetID": report.targetID,
            "targetLabel": report.targetLabel,
            "metadata": fieldsJSON(report.metadata),
            "sourceURLChanged": report.sourceURLChanged,
            "hosts": namedJSON(report.hosts),
            "pathPrefixes": namedJSON(report.pathPrefixes),
            "protocol": protocolPayload,
            "download": downloadPayload,
            "riskFlags": riskFlags,
            "truncated": report.truncated,
        ]
        if let version = report.baseVersion { out["baseVersion"] = version }
        if let version = report.targetVersion { out["targetVersion"] = version }
        return out
    }
}
