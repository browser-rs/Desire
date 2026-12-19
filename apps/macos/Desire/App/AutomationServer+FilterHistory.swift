import Foundation

extension AutomationServer {
    private static func filterHistoryFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    private static func filterListState(_ id: String) -> FilterListStore.ListState? {
        FilterListStore.shared.lists.first { $0.id == id }
    }

    private static func filterHistoryISO(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    static func filterHistoryPayload(_ query: [String: String]) -> [String: Any] {
        let id = (query["id"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard FilterListHistoryCore.validListID(id) else { return filterHistoryFailure("invalid-input") }
        guard let list = filterListState(id) else { return filterHistoryFailure("list-not-found") }
        let rows = FilterListHistoryService.versions(for: id)
        let entries: [[String: Any]] = rows.map { row in
            var out: [String: Any] = ["id": row.id, "valid": row.valid]
            if let meta = row.meta {
                out["capturedAt"] = meta.capturedAt.timeIntervalSince1970
                out["capturedAtISO"] = filterHistoryISO(meta.capturedAt)
                out["reason"] = meta.reason
                out["sourceHost"] = meta.sourceHost
                out["bytes"] = meta.bytes
                out["lineCount"] = meta.lineCount
                out["ruleLineCount"] = meta.ruleLineCount
                out["sha256"] = meta.sha256
                if let ruleCount = meta.ruleCount { out["ruleCount"] = ruleCount }
            }
            if let code = row.errorCode { out["errorCode"] = code }
            return out
        }
        let currentRaw = FilterListStore.shared.rawText(for: id) ?? ""
        let stats = FilterListHistoryCore.rawStats(currentRaw)
        var current: [String: Any] = [
            "bytes": stats.bytes, "lineCount": stats.lineCount,
            "ruleLineCount": stats.ruleLineCount,
        ]
        if let ruleCount = list.ruleCount { current["ruleCount"] = ruleCount }
        if let updated = list.lastUpdated {
            current["lastUpdated"] = updated.timeIntervalSince1970
            current["lastUpdatedISO"] = filterHistoryISO(updated)
        }
        return [
            "ok": true, "id": id, "name": list.name,
            "current": current, "entries": entries,
            "invalidCount": rows.filter { !$0.valid }.count,
        ]
    }

    static func filterHistoryDiffPayload(_ query: [String: String]) -> [String: Any] {
        let id = (query["id"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let entryID = (query["entryID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard FilterListHistoryCore.validListID(id),
              FilterListHistoryCore.validID(entryID) else {
            return filterHistoryFailure("invalid-input")
        }
        guard let list = filterListState(id) else { return filterHistoryFailure("list-not-found") }
        guard let row = FilterListHistoryService.version(listID: id, entryID: entryID) else {
            return filterHistoryFailure("history-not-found")
        }
        guard row.valid, let meta = row.meta, let data = row.data,
              let versionText = String(data: data, encoding: .utf8) else {
            return filterHistoryFailure("invalid-history")
        }
        let currentText = FilterListStore.shared.rawText(for: id) ?? ""
        let summary = FilterListHistoryCore.diff(current: currentText, version: versionText)
        var out: [String: Any] = [
            "ok": true, "id": id, "entryID": entryID,
            "summary": [
                "addedRules": summary.addedRules,
                "removedRules": summary.removedRules,
                "unchangedRules": summary.unchangedRules,
                "sampleAdded": summary.sampleAdded,
                "sampleRemoved": summary.sampleRemoved,
                "truncated": summary.truncated,
            ],
        ]
        if let currentRuleCount = list.ruleCount { out["currentRuleCount"] = currentRuleCount }
        if let ruleCount = meta.ruleCount { out["versionRuleCount"] = ruleCount }
        return out
    }

    static func filterHistoryRestore(_ body: [String: Any]) async -> [String: Any] {
        guard let id = string(body, "id"), FilterListHistoryCore.validListID(id),
              let entryID = string(body, "entryID"), FilterListHistoryCore.validID(entryID) else {
            return filterHistoryFailure("invalid-input")
        }
        guard (body["confirm"] as? Bool) == true else {
            return filterHistoryFailure("confirm-required")
        }
        switch await FilterListStore.shared.restoreHistory(id: id, entryID: entryID,
                                                           confirm: true) {
        case .failure(let error):
            return filterHistoryFailure(error.rawValue)
        case .success(let receipt):
            var out: [String: Any] = [
                "ok": true, "id": receipt.id, "entryID": receipt.entryID,
                "ruleCount": receipt.ruleCount,
                "restoredAt": receipt.restoredAt.timeIntervalSince1970,
                "restoredAtISO": filterHistoryISO(receipt.restoredAt),
            ]
            if let historyEntryID = receipt.historyEntryID {
                out["historyEntryID"] = historyEntryID
            }
            return out
        }
    }

    static func filterHistoryClear(_ body: [String: Any]) -> [String: Any] {
        guard let id = string(body, "id"), FilterListHistoryCore.validListID(id) else {
            return filterHistoryFailure("invalid-input")
        }
        guard (body["confirm"] as? Bool) == true else {
            return filterHistoryFailure("confirm-required")
        }
        guard filterListState(id) != nil else { return filterHistoryFailure("list-not-found") }
        let removed = FilterListHistoryService.versions(for: id).count
        guard FilterListHistoryService.clear(listID: id) else {
            return filterHistoryFailure("write-failed")
        }
        return ["ok": true, "id": id, "removed": removed]
    }
}
