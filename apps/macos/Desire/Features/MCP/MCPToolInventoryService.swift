import Foundation

/// MCP 工具清单审查桥服务（v0.9.40 A-11）。
@MainActor
enum MCPToolInventoryService {
    static func message(for code: String) -> String {
        switch code {
        case "invalid-input": return String(localized: "The tool inventory request is invalid.")
        case "server-not-found": return String(localized: "The MCP server was not found.")
        case "confirm-required": return String(localized: "Confirmation is required to accept the current tool inventory as the new baseline.")
        case "no-snapshot": return String(localized: "No tool snapshot has been recorded for this server yet.")
        case "write-failed": return String(localized: "Could not update the stored tool inventory baseline.")
        default: return code
        }
    }

    static func failurePayload(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)",
         "message": message(for: code)]
    }

    private static func findServer(named raw: String) -> MCPServer? {
        let wanted = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !wanted.isEmpty else { return nil }
        return MCPStore.shared.servers.first { $0.name.lowercased() == wanted }
    }

    static func summaryJSON(server: MCPServer) -> [String: Any] {
        let inventory = MCPToolInventoryStore.shared
        let record = inventory.record(for: server.id)
        let diff = inventory.diff(for: server.id)
        let changes: [[String: Any]] = diff.changes.map { change in
            var row: [String: Any] = ["tool": change.tool, "kinds": change.kinds]
            if let from = change.fromRisk { row["fromRisk"] = from }
            if let to = change.toRisk { row["toRisk"] = to }
            if let direction = change.riskDirection { row["riskDirection"] = direction }
            return row
        }
        let counts: [String: Any] = [
            "added": diff.counts.added,
            "removed": diff.counts.removed,
            "schemaChanged": diff.counts.schemaChanged,
            "descriptionChanged": diff.counts.descriptionChanged,
            "riskChanged": diff.counts.riskChanged,
            "riskIncreased": diff.counts.riskIncreased,
        ]
        var out: [String: Any] = [
            "server": server.name,
            "serverID": server.id.uuidString,
            "toolCount": record?.latest?.tools.count ?? MCPStore.shared.allTools(for: server.id).count,
            "baselineCount": record?.baseline?.tools.count ?? 0,
            "truncated": diff.truncated,
            "pending": !diff.changes.isEmpty,
            "counts": counts,
            "changes": changes,
        ]
        if let baseline = record?.baselineCapturedAt?.timeIntervalSince1970 {
            out["baselineAt"] = baseline
        } else {
            out["baselineAt"] = NSNull()
        }
        if let latest = record?.latestCapturedAt?.timeIntervalSince1970 {
            out["latestAt"] = latest
        } else {
            out["latestAt"] = NSNull()
        }
        return out
    }

    static func payload(serverName: String?) -> [String: Any] {
        let servers: [MCPServer]
        if let serverName, !serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let server = findServer(named: serverName) else {
                return failurePayload("server-not-found")
            }
            servers = [server]
        } else {
            servers = MCPStore.shared.servers
        }
        let rows = servers.map { summaryJSON(server: $0) }
        var totalPending = 0
        for server in servers {
            totalPending += MCPToolInventoryStore.shared.pendingCount(for: server.id)
        }
        return ["ok": true, "servers": rows, "totalPending": totalPending]
    }

    static func acceptPayload(serverName: String, confirm: Bool) -> [String: Any] {
        guard confirm else { return failurePayload("confirm-required") }
        guard let server = findServer(named: serverName) else {
            return failurePayload("server-not-found")
        }
        let result = MCPToolInventoryStore.shared.accept(
            serverID: server.id, confirm: true)
        guard result["ok"] as? Bool == true else {
            let code = (result["code"] as? String) ?? "write-failed"
            return failurePayload(code)
        }
        var out: [String: Any] = [
            "ok": true,
            "server": server.name,
            "serverID": server.id.uuidString,
            "cleared": true,
            "pending": false,
            "counts": [
                "added": 0, "removed": 0, "schemaChanged": 0,
                "descriptionChanged": 0, "riskChanged": 0, "riskIncreased": 0,
            ],
            "changes": [],
        ]
        if let baseline = result["baselineAt"] {
            out["baselineAt"] = baseline
        } else {
            out["baselineAt"] = NSNull()
        }
        if let warning = MCPToolInventoryStore.shared.loadWarning {
            out["loadWarning"] = warning
        }
        return out
    }
}
