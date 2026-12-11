import Foundation

/// 多机位桥端点（v0.9.11 ⑤-1）：驱动当前打开的 VideoPro 工程。
extension AutomationServer {
    static func videoMulticam(_ body: [String: Any]) -> [String: Any] {
        guard let store = VideoEditorStore.active else {
            return ["ok": false, "error": "no open video editor"]
        }
        let op = (body["op"] as? String ?? "state").lowercased()
        switch op {
        case "state":
            return ["ok": true, "multicam": groupDict(store),
                    "playhead": store.playhead,
                    "duration": store.projectDuration]
        case "create":
            let paths = (body["paths"] as? [String]) ?? []
            let wanted = Set(paths.map { ($0 as NSString).expandingTildeInPath })
            let media = store.sources.filter { wanted.contains($0.url.path) }
            guard store.createMulticam(from: media) else {
                return ["ok": false, "error": "need 2–4 existing video sources"]
            }
            return ["ok": true, "multicam": groupDict(store)]
        case "offset":
            guard let rawID = body["angleID"] as? String, let id = UUID(uuidString: rawID),
                  let offset = body["offset"] as? Double else {
                return ["ok": false, "error": "offset needs angleID and offset"]
            }
            guard store.setMulticamOffset(angleID: id, offset: offset) else {
                return ["ok": false, "error": "angle not found or unchanged"]
            }
            return ["ok": true, "multicam": groupDict(store)]
        case "applysegments":
            guard let rawID = body["angleID"] as? String, let id = UUID(uuidString: rawID),
                  let raw = body["segments"] as? [[String: Any]] else {
                return ["ok": false, "error": "applySegments needs angleID and segments"]
            }
            let segments = raw.compactMap { item -> MulticamCore.OffsetSegment? in
                guard let start = item["start"] as? Double,
                      let offset = item["offset"] as? Double else { return nil }
                return .init(start: start, offset: offset)
            }
            guard store.applyMulticamSegments(angleID: id, segments: segments) else {
                return ["ok": false, "error": "angle not found or unchanged"]
            }
            return ["ok": true, "multicam": groupDict(store)]
        case "cut":
            guard let rawID = body["angleID"] as? String, let id = UUID(uuidString: rawID),
                  let at = body["at"] as? Double else {
                return ["ok": false, "error": "cut needs angleID and at"]
            }
            guard store.setMulticamCut(at: at, angleID: id) else {
                return ["ok": false, "error": "angle not found"]
            }
            return ["ok": true, "multicam": groupDict(store)]
        case "removecut":
            guard let rawID = body["id"] as? String, let id = UUID(uuidString: rawID) else {
                return ["ok": false, "error": "removeCut needs id"]
            }
            guard store.removeMulticamCut(id: id) else {
                return ["ok": false, "error": "cut not found"]
            }
            return ["ok": true, "multicam": groupDict(store)]
        case "build":
            guard store.buildMulticamTimeline() else {
                return ["ok": false, "error": "could not build the multicam timeline"]
            }
            return ["ok": true, "multicam": groupDict(store)]
        case "clear":
            store.clearMulticam()
            return ["ok": true]
        default:
            return ["ok": false, "error": "op must be state|create|offset|applySegments|cut|removeCut|build|clear"]
        }
    }

    /// 自动同步（v0.9.12 ⑤-1）：读前 60 秒音频，写一次 offset（一次 undo）。
    static func videoMulticamAutoSync() async -> [String: Any] {
        guard let store = VideoEditorStore.active,
              let group = store.multicamGroup else {
            return ["ok": false, "error": "no open multicam group"]
        }
        let outcomes = await MulticamAudioSync.offsets(for: group.angles)
        var offsets: [UUID: Double] = [:]
        for outcome in outcomes {
            if let offset = outcome.offset { offsets[outcome.angleID] = offset }
        }
        let changed = store.setMulticamOffsets(offsets)
        return [
            "ok": true,
            "changed": changed,
            "outcomes": outcomes.map { outcome -> [String: Any] in
                var row: [String: Any] = [
                    "angleID": outcome.angleID.uuidString,
                    "confidence": outcome.confidence,
                ]
                row["offset"] = outcome.offset ?? NSNull()
                row["reason"] = outcome.reason ?? NSNull()
                return row
            },
            "multicam": groupDict(store),
        ]
    }

    static func groupDict(_ store: VideoEditorStore) -> Any {
        guard let group = store.multicamGroup else { return NSNull() }
        let angles: [[String: Any]] = group.angles.map { angle in
            var row: [String: Any] = [
                "id": angle.id.uuidString, "label": angle.label,
                "sourcePath": angle.sourcePath, "syncOffset": angle.syncOffset,
            ]
            row["offsetSegments"] = (angle.offsetSegments ?? []).map {
                ["start": $0.start, "offset": $0.offset] as [String: Any]
            }
            return row
        }
        let cuts: [[String: Any]] = group.cuts.map { cut in
            ["id": cut.id.uuidString, "start": cut.start,
             "angleID": cut.angleID.uuidString]
        }
        return ["angles": angles, "cuts": cuts, "frameRate": group.frameRate]
    }
}
