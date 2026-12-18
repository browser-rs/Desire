import Foundation

extension AutomationServer {
    private static func manifestFailure(code: String, message: String? = nil) -> [String: Any] {
        var out: [String: Any] = ["ok": false, "code": code, "error": "Error: \(code)"]
        if let message { out["message"] = message }
        return out
    }

    private static func manifestFailure(_ error: Error) -> [String: Any] {
        if let update = error as? WebAppManifestUpdateService.UpdateError {
            return manifestFailure(code: update.rawValue,
                                   message: WebAppManifestUpdateService.message(for: update))
        }
        return manifestFailure(code: "write-failed")
    }

    private static func manifestChangeJSON(_ change: WebAppManifestUpdateCore.Change) -> [String: Any] {
        ["field": change.field, "before": change.before,
         "after": change.after, "risk": change.risk]
    }

    private static func manifestSnapshotJSON(_ s: WebAppManifestUpdateCore.Snapshot) -> [String: Any] {
        ["name": s.name,
         "manifestName": s.manifestName ?? "",
         "startURL": s.startURL,
         "host": s.host,
         "manifestScope": s.manifestScope ?? "",
         "manifestDisplay": s.manifestDisplay ?? "",
         "manifestSourceURL": s.manifestSourceURL ?? "",
         "themeColor": s.themeColor ?? "",
         "backgroundColor": s.backgroundColor ?? "",
         "iconSHA256": s.iconSHA256 ?? ""]
    }

    static func webAppManifestCheck(_ body: [String: Any]) async -> [String: Any] {
        guard let raw = string(body, "id"), let id = UUID(uuidString: raw) else {
            return manifestFailure(code: "invalid-input")
        }
        do {
            let result = try await WebAppManifestUpdateService.check(appID: id)
            var out: [String: Any] = [
                "ok": true,
                "updateAvailable": result.updateAvailable,
                "breaking": result.breaking,
                "changes": result.changes.map(manifestChangeJSON),
                "warnings": result.warnings,
                "current": manifestSnapshotJSON(result.current),
            ]
            if let planID = result.planID { out["planID"] = planID.uuidString }
            if let proposed = result.proposed { out["proposedSummary"] = manifestSnapshotJSON(proposed) }
            return out
        } catch {
            return manifestFailure(error)
        }
    }

    static func webAppManifestApply(_ body: [String: Any]) async -> [String: Any] {
        guard let rawID = string(body, "id"), let id = UUID(uuidString: rawID),
              let rawPlan = string(body, "planID"), let planID = UUID(uuidString: rawPlan) else {
            return manifestFailure(code: "invalid-input")
        }
        do {
            let result = try await WebAppManifestUpdateService.apply(
                appID: id, planID: planID, confirm: body["confirm"] as? Bool ?? false)
            return ["ok": true,
                    "app": webAppDict(result.app),
                    "changes": result.changes.map(manifestChangeJSON),
                    "warnings": result.warnings]
        } catch {
            return manifestFailure(error)
        }
    }

    static func webAppManifestHistory(_ query: [String: String]) -> [String: Any] {
        guard let raw = query["id"], let id = UUID(uuidString: raw) else {
            return manifestFailure(code: "invalid-input")
        }
        do {
            let list = try WebAppManifestUpdateService.history(appID: id)
            let store = WebAppManifestHistoryStore.shared
            let rows = list.entries.map { entry -> [String: Any] in
                var row: [String: Any] = [
                    "id": entry.id.uuidString,
                    "savedAt": entry.savedAt.timeIntervalSince1970,
                    "savedAtISO": ISO.string(from: entry.savedAt),
                    "reason": entry.reason,
                    "valid": true,
                    "iconAvailable": store.iconAvailable(appID: id, entry: entry),
                    "name": entry.snapshot.name,
                    "startURL": entry.snapshot.startURL,
                    "host": entry.snapshot.host,
                    "manifestScope": entry.snapshot.manifestScope ?? "",
                    "manifestDisplay": entry.snapshot.manifestDisplay ?? "",
                    "manifestSourceURL": entry.snapshot.manifestSourceURL ?? "",
                    "themeColor": entry.snapshot.themeColor ?? "",
                    "backgroundColor": entry.snapshot.backgroundColor ?? "",
                    "iconSHA256": entry.iconSHA256 ?? "",
                ]
                if let name = entry.snapshot.manifestName { row["manifestName"] = name }
                if let icon = entry.iconPath { row["iconPath"] = icon }
                return row
            }
            return ["ok": true, "entries": rows, "invalidCount": list.invalidCount,
                    "cap": list.cap]
        } catch {
            return manifestFailure(error)
        }
    }

    static func webAppManifestRestore(_ body: [String: Any]) async -> [String: Any] {
        guard let rawID = string(body, "id"), let id = UUID(uuidString: rawID),
              let rawEntry = string(body, "entryID"), let entryID = UUID(uuidString: rawEntry) else {
            return manifestFailure(code: "invalid-input")
        }
        do {
            let result = try await WebAppManifestUpdateService.restore(
                appID: id, entryID: entryID, confirm: body["confirm"] as? Bool ?? false)
            return ["ok": true, "app": webAppDict(result.app), "warnings": result.warnings]
        } catch {
            return manifestFailure(error)
        }
    }
}
