import Foundation

extension AutomationServer {
    private static func mixPackFailure(_ code: String) -> [String: Any] {
        ["ok": false, "code": code, "error": "Error: \(code)"]
    }

    static func videoMixTransferExport(_ body: [String: Any]) -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty else {
            return mixPackFailure("invalid-input")
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return mixPackFailure("no-session")
        }
        var ids: [UUID]?
        if let raw = body["snapshotIDs"] {
            guard let strings = raw as? [String] else { return mixPackFailure("invalid-input") }
            var parsed: [UUID] = []
            for text in strings {
                guard let id = UUID(uuidString: text) else { return mixPackFailure("invalid-input") }
                parsed.append(id)
            }
            ids = parsed
        }
        switch VideoMixTransferService.export(path: path, snapshotIDs: ids, store: store) {
        case .failure(let error): return mixPackFailure(error.rawValue)
        case .success(let receipt): return receipt.bridgeJSON
        }
    }

    static func videoMixTransferPreview(_ body: [String: Any]) -> [String: Any] {
        guard let path = string(body, "path"), !path.isEmpty else {
            return mixPackFailure("invalid-input")
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return mixPackFailure("no-session")
        }
        switch VideoMixTransferService.preview(path: path, store: store) {
        case .failure(let error): return mixPackFailure(error.rawValue)
        case .success(let outcome): return outcome.bridgeJSON
        }
    }

    static func videoMixTransferApply(_ body: [String: Any]) -> [String: Any] {
        guard let rawPlan = string(body, "planID"), let planID = UUID(uuidString: rawPlan) else {
            return mixPackFailure("invalid-input")
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return mixPackFailure("no-session")
        }
        var mappings: [VideoMixTransferCore.Mapping] = []
        if let rawMappings = body["mappings"] {
            guard let rows = rawMappings as? [[String: Any]] else {
                return mixPackFailure("invalid-input")
            }
            for row in rows {
                guard let snapshotIndex = row["snapshotIndex"] as? Int,
                      let trackIndex = row["trackIndex"] as? Int,
                      let rawTarget = row["targetTrackID"] as? String,
                      let target = UUID(uuidString: rawTarget) else {
                    return mixPackFailure("invalid-input")
                }
                mappings.append(VideoMixTransferCore.Mapping(
                    snapshotIndex: snapshotIndex, trackIndex: trackIndex,
                    targetTrackID: target))
            }
        }
        var selected: Set<Int>?
        if let rawSelected = body["selectedIndices"] {
            guard let ints = rawSelected as? [Int] else { return mixPackFailure("invalid-input") }
            selected = Set(ints)
        }
        let rawPolicy = string(body, "policy") ?? "rename"
        guard let policy = VideoMixTransferCore.ConflictPolicy(rawValue: rawPolicy) else {
            return mixPackFailure("invalid-input")
        }
        let confirmReplace = (body["confirmReplace"] as? Bool) ?? false
        switch VideoMixTransferService.apply(
            planID: planID, mappings: mappings, selectedIndices: selected,
            policy: policy, confirmReplace: confirmReplace, store: store) {
        case .failure(let error): return mixPackFailure(error.rawValue)
        case .success(let receipt): return receipt.bridgeJSON
        }
    }
}
