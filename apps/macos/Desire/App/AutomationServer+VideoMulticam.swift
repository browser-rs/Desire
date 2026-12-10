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
            return ["ok": false, "error": "op must be state|create|offset|cut|removeCut|build|clear"]
        }
    }

    static func groupDict(_ store: VideoEditorStore) -> Any {
        guard let group = store.multicamGroup else { return NSNull() }
        let angles: [[String: Any]] = group.angles.map { angle in
            ["id": angle.id.uuidString, "label": angle.label,
             "sourcePath": angle.sourcePath, "syncOffset": angle.syncOffset]
        }
        let cuts: [[String: Any]] = group.cuts.map { cut in
            ["id": cut.id.uuidString, "start": cut.start,
             "angleID": cut.angleID.uuidString]
        }
        return ["angles": angles, "cuts": cuts, "frameRate": group.frameRate]
    }
}
