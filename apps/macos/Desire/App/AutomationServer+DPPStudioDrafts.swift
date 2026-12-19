import Foundation

extension AutomationServer {
    /// GET /dpp/studio/drafts — metadata-only list of local Studio drafts.
    static func dppStudioDraftsList(_ query: [String: String]) -> [String: Any] {
        DPPStudioDraftService.bridgeList()
    }

    /// GET /dpp/studio/drafts/detail?key=<draftKey> — full local draft fields.
    static func dppStudioDraftDetail(_ query: [String: String]) -> [String: Any] {
        DPPStudioDraftService.bridgeDetail(key: query["key"] ?? "")
    }

    /// POST /dpp/studio/drafts/save — validate and upsert one local Studio draft.
    /// Never saves/installs/enables an adapter.
    static func dppStudioDraftSave(_ body: [String: Any]) -> [String: Any] {
        DPPStudioDraftService.bridgeSave(body)
    }

    /// POST /dpp/studio/drafts/discard — remove one local Studio draft
    /// (`confirm=true` required on the bridge). Never touches adapters.
    static func dppStudioDraftDiscard(_ body: [String: Any]) -> [String: Any] {
        DPPStudioDraftService.bridgeDiscard(body)
    }

    /// POST /dpp/studio/drafts/diff — read-only preview diff/risk vs installed
    /// adapter (or new-adapter validation summary). Never writes.
    static func dppStudioDraftDiff(_ body: [String: Any]) -> [String: Any] {
        DPPStudioDraftService.bridgeDiff(body)
    }
}
