import Foundation

/// 桥端点处理器（v0.9.45 V-17）：
/// `POST /video/project/clips/replace/preview` / `POST /video/project/clips/replace/apply`。
/// 路由/ep 文档接入共享 `AutomationServer.swift`（本项不改共享文件）。
extension AutomationServer {
    private static func clipReplaceFailure(_ failure: VideoClipReplaceCore.Failure) -> [String: Any] {
        ["ok": false, "code": failure.rawValue, "error": "Error: \(failure.rawValue)"]
    }

    static func videoClipReplacePreview(_ body: [String: Any]) async -> [String: Any] {
        guard let rawClip = string(body, "clip"), let clipID = UUID(uuidString: rawClip),
              let path = string(body, "path"), !path.isEmpty else {
            return clipReplaceFailure(.invalidInput)
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return clipReplaceFailure(.noSession)
        }
        let updateLabel = (body["updateLabel"] as? Bool) ?? false
        switch await VideoClipReplaceService.preview(
            store: store, clipID: clipID, path: path, updateLabel: updateLabel) {
        case .success(let plan):
            return plan.bridgeJSON
        case .failure(let failure):
            return clipReplaceFailure(failure)
        }
    }

    static func videoClipReplaceApply(_ body: [String: Any]) async -> [String: Any] {
        guard let rawClip = string(body, "clip"), let clipID = UUID(uuidString: rawClip),
              let path = string(body, "path"), !path.isEmpty else {
            return clipReplaceFailure(.invalidInput)
        }
        guard let store = VideoEditorStore.resolve(body) else {
            return clipReplaceFailure(.noSession)
        }
        let updateLabel = (body["updateLabel"] as? Bool) ?? false
        let confirm = (body["confirm"] as? Bool) ?? false
        switch await VideoClipReplaceService.apply(
            store: store, clipID: clipID, path: path,
            updateLabel: updateLabel, confirm: confirm) {
        case .success(let receipt):
            return receipt.bridgeJSON
        case .failure(let failure):
            return clipReplaceFailure(failure)
        }
    }
}
