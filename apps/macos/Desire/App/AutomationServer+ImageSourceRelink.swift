import Foundation

extension AutomationServer {
    private static func imageRelinkFailure(_ error: ImageSourceRelinkService.ServiceError) -> [String: Any] {
        ["ok": false, "code": error.rawValue, "error": "Error: \(error.rawValue)"]
    }

    private static func imageRelinkPlanJSON(_ plan: ImageSourceRelinkCore.Plan) -> [String: Any] {
        let rows: [[String: Any]] = plan.rows.map { row in
            var item: [String: Any] = [
                "layerID": row.layerID.uuidString,
                "layerName": row.layerName,
                "fileName": row.fileName,
                "currentStatus": row.currentStatus,
                "state": row.state.rawValue,
                "candidates": row.candidates.map { candidate -> [String: Any] in
                    ["path": candidate.path, "relativePath": candidate.relativePath,
                     "width": candidate.width, "height": candidate.height,
                     "sha256": candidate.sha256, "bytes": candidate.bytes]
                },
            ]
            if let code = row.messageCode { item["messageCode"] = code }
            return item
        }
        return ["ok": true, "planID": plan.id.uuidString,
                "createdAt": plan.createdAt.timeIntervalSince1970,
                "expiresAt": plan.expiresAt.timeIntervalSince1970,
                "expiresAtISO": ISO.string(from: plan.expiresAt),
                "folder": plan.folder, "rows": rows, "truncated": plan.truncated]
    }

    static func imageSourceRelinkPreview(_ body: [String: Any]) -> [String: Any] {
        guard let folder = string(body, "folder"), !folder.isEmpty else {
            return imageRelinkFailure(.invalidInput)
        }
        guard let session = ImageEditorSession.resolve(body) else {
            return imageRelinkFailure(.editorNotOpen)
        }
        switch ImageSourceRelinkService.preview(folder: folder, session: session) {
        case .success(let plan): return imageRelinkPlanJSON(plan)
        case .failure(let error): return imageRelinkFailure(error)
        }
    }

    static func imageSourceRelinkApply(_ body: [String: Any]) -> [String: Any] {
        guard let rawPlan = string(body, "planID"), let planID = UUID(uuidString: rawPlan),
              let rawMappings = body["mappings"] as? [[String: Any]], !rawMappings.isEmpty else {
            return imageRelinkFailure(.invalidInput)
        }
        var mappings: [(layerID: UUID, path: String)] = []
        for raw in rawMappings {
            guard let rawLayer = raw["layerID"] as? String,
                  let layerID = UUID(uuidString: rawLayer),
                  let path = raw["path"] as? String, !path.isEmpty else {
                return imageRelinkFailure(.invalidInput)
            }
            mappings.append((layerID, path))
        }
        guard let session = ImageEditorSession.resolve(body) else {
            return imageRelinkFailure(.editorNotOpen)
        }
        let acceptChanged = (body["acceptChanged"] as? Bool) ?? false
        switch ImageSourceRelinkService.apply(planID: planID, mappings: mappings,
                                               acceptChanged: acceptChanged, session: session) {
        case .success(let outcome):
            return ["ok": true, "applied": outcome.applied,
                    "acceptedChanged": outcome.acceptedChanged,
                    "layerIDs": outcome.layerIDs.map(\.uuidString)]
        case .failure(let error):
            return imageRelinkFailure(error)
        }
    }
}
