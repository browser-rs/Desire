import Foundation

extension AutomationServer {
    private static func videoProjectBackupFailure(_ error: VideoProjectSaveCore.SaveError) -> [String: Any] {
        ["ok": false, "code": error.rawValue,
         "error": "Error: \(error.rawValue)",
         "message": VideoProjectSaveService.message(for: error)]
    }

    static func videoProjectBackupsPayload(_ body: [String: Any]) -> [String: Any] {
        guard let target = string(body, "target"), !target.isEmpty else {
            return videoProjectBackupFailure(.invalidPath)
        }
        switch VideoProjectSaveService.listBackups(target: target) {
        case .success(let entries):
            let rows: [[String: Any]] = entries.map { entry in
                var row: [String: Any] = [
                    "id": entry.id,
                    "savedAt": entry.savedAt.timeIntervalSince1970,
                    "savedAtISO": ISO.string(from: entry.savedAt),
                    "bytes": entry.bytes,
                    "sha256": entry.sha256,
                    "reason": entry.reason,
                    "kind": entry.kind,
                    "valid": entry.valid,
                ]
                if let code = entry.errorCode { row["errorCode"] = code }
                return row
            }
            return ["ok": true, "entries": rows, "count": rows.count]
        case .failure(let error):
            return videoProjectBackupFailure(error)
        }
    }

    static func videoProjectBackupRestore(_ body: [String: Any]) -> [String: Any] {
        guard let target = string(body, "target"), !target.isEmpty,
              let entryID = string(body, "entryID"), !entryID.isEmpty else {
            return videoProjectBackupFailure(.invalidInput)
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        switch VideoProjectSaveService.restore(target: target, entryID: entryID, confirm: confirm) {
        case .success(let restored):
            let targetURL = URL(fileURLWithPath: (target as NSString).expandingTildeInPath)
                .standardizedFileURL
            var loaded = false
            var sessionID = ""
            if let session = VideoEditorStore.liveSessions.first(where: {
                $0.projectFileURL?.standardizedFileURL.path == targetURL.path
            }) {
                let previousKey = session.draftSourceKey
                session.loadProjectSnapshot(restored.project)
                session.noteProjectFile(targetURL)
                VideoEditorDraft.remove(for: session.draftSourceKey)
                if previousKey != session.draftSourceKey {
                    VideoEditorDraft.remove(for: previousKey)
                }
                session.pendingDraftNotice = false
                loaded = true
                sessionID = session.sessionID.uuidString
            }
            let receipt = restored.receipt
            var receiptJSON: [String: Any] = [
                "target": receipt.target, "bytes": receipt.bytes,
                "sha256": receipt.sha256,
                "backup": receipt.backupPath ?? "",
                "history": receipt.historyID ?? "",
                "warnings": receipt.warnings,
            ]
            if let backup = receipt.backupPath { receiptJSON["backupPath"] = backup }
            if let history = receipt.historyID { receiptJSON["historyID"] = history }
            return ["ok": true, "receipt": receiptJSON,
                    "warnings": receipt.warnings,
                    "loaded": loaded, "session": sessionID,
                    "project": [
                        "title": restored.project.title,
                        "duration": TimelineCore.projectDuration(restored.project),
                        "tracks": restored.project.tracks.count,
                    ]]
        case .failure(let error):
            return videoProjectBackupFailure(error)
        }
    }
}
