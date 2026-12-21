import Foundation

/// 实验决策证据快照的事务服务（v0.9.47 P-18）。历史只写本地
/// `StorageRoot/promotion/experimentDecisionHistory/<uuid>.json`，不进同步域。
@MainActor
enum PromotionExperimentDecisionService {
    static var directory: URL {
        let dir = StorageRoot.directory
            .appendingPathComponent("promotion", isDirectory: true)
            .appendingPathComponent("experimentDecisionHistory", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func fileURL(for experimentID: UUID) -> URL {
        directory.appendingPathComponent("\(experimentID.uuidString).json")
    }

    static func readEntries(experimentID: UUID) -> (entries: [PromotionExperimentDecisionCore.Snapshot], warning: String?) {
        let url = fileURL(for: experimentID)
        guard FileManager.default.fileExists(atPath: url.path) else { return ([], nil) }
        guard let data = try? Data(contentsOf: url) else { return ([], "history-unreadable") }
        let loaded = PromotionExperimentDecisionCore.loadHistory(data, experimentID: experimentID)
        return (loaded.entries, loaded.warning)
    }

    private static func writeRaw(_ data: Data, to url: URL) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let tmp = url.deletingLastPathComponent()
                .appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
            try data.write(to: tmp, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
            if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: tmp) }
            else { try fm.moveItem(at: tmp, to: url) }
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    private static func writeEntries(experimentID: UUID, entries: [PromotionExperimentDecisionCore.Snapshot]) -> Bool {
        var trimmed = PromotionExperimentDecisionCore.prune(entries)
        while !trimmed.isEmpty {
            guard let data = PromotionExperimentDecisionCore.encodeHistory(experimentID: experimentID, entries: trimmed) else {
                return false
            }
            if data.count <= PromotionExperimentDecisionCore.maxFileBytes {
                return writeRaw(data, to: fileURL(for: experimentID))
            }
            trimmed.removeLast()
        }
        let data = PromotionExperimentDecisionCore.encodeHistory(experimentID: experimentID, entries: []) ?? Data()
        return writeRaw(data, to: fileURL(for: experimentID))
    }

    static func removeHistory(experimentID: UUID) {
        try? FileManager.default.removeItem(at: fileURL(for: experimentID))
    }

    static func listPayload(experimentID: UUID) -> [String: Any] {
        guard PromotionStore.shared.experiment(id: experimentID) != nil else {
            return failure(.experimentNotFound)
        }
        let loaded = readEntries(experimentID: experimentID)
        var out: [String: Any] = [
            "ok": true,
            "experimentID": experimentID.uuidString,
            "entries": loaded.entries.map(PromotionExperimentDecisionCore.metadataJSON),
            "count": loaded.entries.count,
        ]
        if let warning = loaded.warning { out["warning"] = warning; out["loadWarning"] = warning }
        return out
    }

    static func detailPayload(experimentID: UUID, entryID: UUID) -> [String: Any] {
        guard PromotionStore.shared.experiment(id: experimentID) != nil else {
            return failure(.experimentNotFound)
        }
        let loaded = readEntries(experimentID: experimentID)
        guard let entry = loaded.entries.first(where: { $0.id == entryID }) else {
            return failure(.entryNotFound)
        }
        guard PromotionExperimentDecisionCore.validate(entry, experimentID: experimentID) else {
            return failure(.invalidEntry)
        }
        return ["ok": true, "experimentID": experimentID.uuidString,
                "snapshot": PromotionExperimentDecisionCore.snapshotJSON(entry)]
    }

    static func setDecision(experimentID: UUID, decisionRaw: String,
                            confirm: Bool, note: String?) -> [String: Any] {
        guard let decision = PromotionExperiment.Decision(rawValue: decisionRaw) else {
            return failure(.invalidInput)
        }
        let store = PromotionStore.shared
        guard let original = store.experiment(id: experimentID) else {
            return failure(.experimentNotFound)
        }
        if original.decision == decision {
            return ["ok": true, "recorded": false, "same": true,
                    "experimentID": experimentID.uuidString]
        }
        let report = PromotionExperimentAnalysis.report(experiment: original, posts: store.posts)
        if decision != .running, (!report.isReady || !report.comparable), !confirm {
            var warning: [String: Any] = [
                "isReady": report.isReady, "comparable": report.comparable,
                "detail": report.detail,
            ]
            if let leader = report.leader { warning["leader"] = leader }
            return [
                "ok": false, "code": "confirm-required", "error": "Error: confirm-required",
                "confirmRequired": true, "report": warning,
            ]
        }
        let cleanNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let snapshot = PromotionExperimentDecisionCore.makeSnapshot(
            experiment: original, posts: store.posts, decision: decision,
            previousDecision: original.decision,
            note: (cleanNote?.isEmpty ?? true) ? nil : cleanNote)
        let oldURL = fileURL(for: experimentID)
        let oldData = try? Data(contentsOf: oldURL)
        let loaded = readEntries(experimentID: experimentID)
        guard writeEntries(experimentID: experimentID, entries: [snapshot] + loaded.entries) else {
            return failure(.historyWriteFailed)
        }
        var updated = original
        updated.decision = decision
        updated.endedAt = decision.isOpen ? nil : Date()
        updated.updatedAt = Date()
        let saved = store.saveExperiment(updated)
        guard saved.decision == decision else {
            if let oldData { _ = writeRaw(oldData, to: oldURL) }
            else { removeHistory(experimentID: experimentID) }
            _ = store.saveExperiment(original)
            return failure(.applyFailed)
        }
        return [
            "ok": true, "recorded": true, "same": false,
            "experimentID": experimentID.uuidString,
            "snapshotID": snapshot.id.uuidString,
            "decision": decision.rawValue,
            "previousDecision": original.decision.rawValue,
            "capturedAt": MonthlyUsageReportCore.iso(snapshot.capturedAt),
            "endedAt": updated.endedAt.map(MonthlyUsageReportCore.iso) ?? NSNull(),
        ]
    }

    static func failure(_ failure: PromotionExperimentDecisionCore.Failure) -> [String: Any] {
        let code = failure.rawValue
        return ["ok": false, "code": code, "error": "Error: \(code)"]
    }
}
