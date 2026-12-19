import Foundation

/// 扩展更新历史桥（v0.9.43 B-14）：
///   GET  /plugins/history?id=<uuid>
///   GET  /plugins/history/diff?id=<uuid>&entryID=<string>
///   POST /plugins/history/restore {id, entryID, confirm:true}
///   POST /plugins/history/clear   {id, confirm:true}
///
/// 只返回摘要/差异计数，不返回插件代码或资源文件内容。
extension AutomationServer {
    private static func pluginHistoryFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func pluginHistoryISO(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func pluginHistoryPlugin(_ id: UUID) -> Plugin? {
        AppState.live?.pluginStore.plugins.first { $0.id == id }
    }

    static func pluginHistoryPayload(_ query: [String: Any]) -> [String: Any] {
        guard let rawID = Self.string(query, "id"), !rawID.isEmpty else {
            return pluginHistoryFailure("invalid-input")
        }
        guard let pluginID = UUID(uuidString: rawID) else {
            return pluginHistoryFailure("invalid-id")
        }
        guard pluginHistoryPlugin(pluginID) != nil else {
            return pluginHistoryFailure("plugin-not-found")
        }
        let rows = PluginHistoryService.shared.entries(for: pluginID)
        let entries: [[String: Any]] = rows.map { row in
            var out: [String: Any] = ["id": row.id, "valid": row.valid]
            if let meta = row.meta {
                out["capturedAt"] = meta.capturedAt.timeIntervalSince1970
                out["capturedAtISO"] = pluginHistoryISO(meta.capturedAt)
                out["reason"] = meta.reason.rawValue
                out["name"] = meta.name
                out["version"] = meta.version
                out["packageHash"] = meta.packageHash ?? ""
                out["resourcesBytes"] = meta.resourcesBytes
                out["resourceFileCount"] = meta.resourceFileCount
            }
            if let code = row.errorCode { out["errorCode"] = code }
            return out
        }
        return ["ok": true, "pluginID": pluginID.uuidString, "entries": entries]
    }

    static func pluginHistoryDiffPayload(_ query: [String: Any]) -> [String: Any] {
        guard let rawID = Self.string(query, "id"), !rawID.isEmpty else {
            return pluginHistoryFailure("invalid-input")
        }
        guard let pluginID = UUID(uuidString: rawID) else {
            return pluginHistoryFailure("invalid-id")
        }
        guard let entryID = Self.string(query, "entryID"), !entryID.isEmpty else {
            return pluginHistoryFailure("invalid-input")
        }
        guard PluginHistoryCore.validateID(entryID) else {
            return pluginHistoryFailure("invalid-id")
        }
        guard let current = pluginHistoryPlugin(pluginID) else {
            return pluginHistoryFailure("plugin-not-found")
        }
        switch PluginHistoryService.shared.diff(
            pluginID: pluginID, entryID: entryID, current: current) {
        case .failure(let error):
            return pluginHistoryFailure(error.rawValue)
        case .success(let diff):
            return [
                "ok": true,
                "entryID": entryID,
                "diff": [
                    "changedFields": diff.changedFields,
                    "addedPermissions": diff.addedPermissions,
                    "removedPermissions": diff.removedPermissions,
                    "addedHostPermissions": diff.addedHostPermissions,
                    "removedHostPermissions": diff.removedHostPermissions,
                    "addedOptionalPermissions": diff.addedOptionalPermissions,
                    "removedOptionalPermissions": diff.removedOptionalPermissions,
                    "codeChanged": diff.codeChanged,
                    "popupChanged": diff.popupChanged,
                    "backgroundChanged": diff.backgroundChanged,
                    "resourcesChanged": diff.resourcesChanged,
                    "resourceFilesAdded": diff.resourceFilesAdded,
                    "resourceFilesRemoved": diff.resourceFilesRemoved,
                    "resourceFilesChanged": diff.resourceFilesChanged,
                    "resourceBytesDelta": diff.resourceBytesDelta,
                ],
            ]
        }
    }

    static func pluginHistoryRestore(_ body: [String: Any]) -> [String: Any] {
        guard let rawID = Self.string(body, "id"), !rawID.isEmpty else {
            return pluginHistoryFailure("invalid-input")
        }
        guard let pluginID = UUID(uuidString: rawID) else {
            return pluginHistoryFailure("invalid-id")
        }
        guard let entryID = Self.string(body, "entryID"), !entryID.isEmpty else {
            return pluginHistoryFailure("invalid-input")
        }
        guard PluginHistoryCore.validateID(entryID) else {
            return pluginHistoryFailure("invalid-id")
        }
        guard (body["confirm"] as? Bool) == true else {
            return pluginHistoryFailure("confirm-required")
        }
        switch PluginHistoryService.shared.restore(
            pluginID: pluginID, entryID: entryID, confirm: true) {
        case .failure(let error):
            return pluginHistoryFailure(error.rawValue)
        case .success(let receipt):
            return [
                "ok": true,
                "pluginID": receipt.pluginID.uuidString,
                "entryID": receipt.entryID,
                "restoredVersion": receipt.restoredVersion,
                "resourceFileCount": receipt.resourceFileCount,
                "resourcesBytes": receipt.resourcesBytes,
            ]
        }
    }

    static func pluginHistoryClear(_ body: [String: Any]) -> [String: Any] {
        guard let rawID = Self.string(body, "id"), !rawID.isEmpty else {
            return pluginHistoryFailure("invalid-input")
        }
        guard let pluginID = UUID(uuidString: rawID) else {
            return pluginHistoryFailure("invalid-id")
        }
        guard (body["confirm"] as? Bool) == true else {
            return pluginHistoryFailure("confirm-required")
        }
        guard pluginHistoryPlugin(pluginID) != nil else {
            return pluginHistoryFailure("plugin-not-found")
        }
        switch PluginHistoryService.shared.clear(pluginID: pluginID) {
        case .failure(let error):
            return pluginHistoryFailure(error.rawValue)
        case .success(let removed):
            return ["ok": true, "removed": removed]
        }
    }
}
