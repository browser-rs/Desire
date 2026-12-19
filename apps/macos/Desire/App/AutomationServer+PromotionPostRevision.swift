import Foundation

extension AutomationServer {
    private static func postRevisionInvalidInput() -> [String: Any] {
        ["ok": false, "code": "invalid-input", "error": "Error: invalid-input"]
    }

    private static func postRevisionUUID(_ raw: String?) -> UUID? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return UUID(uuidString: trimmed)
    }

    static func promotionPostRevisionsList(_ query: [String: String]) -> [String: Any] {
        guard let id = postRevisionUUID(query["id"]) else {
            return postRevisionInvalidInput()
        }
        var limit = PromotionPostRevisionCore.maxPerPost
        if let raw = query["limit"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            guard let value = Int(raw), value > 0 else {
                return postRevisionInvalidInput()
            }
            limit = value
        }
        return PromotionPostRevisionService.list(id: id, limit: limit)
    }

    static func promotionPostRevisionsDetail(_ query: [String: String]) -> [String: Any] {
        guard let id = postRevisionUUID(query["id"]),
              let revisionID = postRevisionUUID(query["revisionID"]) else {
            return postRevisionInvalidInput()
        }
        return PromotionPostRevisionService.detail(id: id, revisionID: revisionID)
    }

    static func promotionPostRevisionsRestore(_ body: [String: Any]) -> [String: Any] {
        guard let id = postRevisionUUID(string(body, "id")),
              let revisionID = postRevisionUUID(string(body, "revisionID")) else {
            return postRevisionInvalidInput()
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        return PromotionPostRevisionService.restore(
            id: id, revisionID: revisionID, confirm: confirm)
    }

    static func promotionPostRevisionsClear(_ body: [String: Any]) -> [String: Any] {
        guard let id = postRevisionUUID(string(body, "id")) else {
            return postRevisionInvalidInput()
        }
        let confirm = (body["confirm"] as? Bool) ?? false
        return PromotionPostRevisionService.clear(id: id, confirm: confirm)
    }
}
