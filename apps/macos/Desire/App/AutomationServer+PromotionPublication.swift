import Foundation

extension AutomationServer {
    static func promotionPublicationState() -> [String: Any] {
        ["attempts": PromotionPublicationStore.shared.attempts.map(publicationJSON),
         "busy": PromotionPublicationStore.shared.isWorking]
    }

    static func publicationJSON(_ a: PromotionPublicationAttempt) -> [String: Any] {
        var out: [String: Any] = ["id": a.id.uuidString, "accountID": a.accountID.uuidString, "postID": a.postID.uuidString,
         "origin": a.origin, "username": a.username, "title": a.title, "categoryID": a.categoryID,
         "contentHash": a.contentHash, "state": a.state.rawValue, "publicationVerified": a.state == .verified, "code": a.code ?? "",
         "remotePostID": a.remotePostID as Any? ?? NSNull(), "remoteTopicID": a.remoteTopicID as Any? ?? NSNull(),
         "url": a.verifiedURL ?? "", "ledgerStatus": a.ledger?.status.rawValue ?? "none"]
        if let submitted = a.submittedAt {
            out["submittedAt"] = submitted.timeIntervalSince1970
            out["submittedAtISO"] = ISO.string(from: submitted)
        }
        return out
    }

    static func publicationFailure(_ fallback: String) -> [String: Any] {
        let store = PromotionPublicationStore.shared
        var out: [String: Any] = ["ok": false, "error": store.lastError ?? fallback]
        if let cadence = store.lastCadenceBlock {
            if let code = cadence["code"] as? String { out["code"] = code }
            out["cadence"] = cadence
        }
        return out
    }

    static func promotionPublicationAction(_ body: [String: Any]) async -> [String: Any] {
        let store = PromotionPublicationStore.shared
        switch string(body, "op") ?? "" {
        case "plan":
            guard let postID = string(body, "postID").flatMap(UUID.init(uuidString:)),
                  let accountID = string(body, "accountID").flatMap(UUID.init(uuidString:)),
                  let category = body["categoryID"] as? Int,
                  let a = await store.create(postID: postID, accountID: accountID, categoryID: category) else {
                return publicationFailure("Error: invalid-publication-plan")
            }
            return ["ok": true, "attempt": publicationJSON(a)]
        case "approve-fixture", "reconcile":
            guard let id = string(body, "attemptID").flatMap(UUID.init(uuidString:)), let a = store.attempt(id) else {
                return ["ok": false, "error": "Error: attempt-missing"]
            }
            if string(body, "op") == "approve-fixture" {
                // Test approval must never become an API for remotely approving
                // public actions on real accounts/sites.
                let host = URLComponents(string: a.origin)?.host?.lowercased() ?? ""
                guard StorageRoot.isOverridden, ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host) else {
                    return ["ok": false, "error": "Error: fixture-approval-requires-hermetic-loopback"]
                }
                await store.approveAndSubmit(id, reviewedHash: string(body, "reviewedHash") ?? "")
            } else {
                await store.reconcile(id, candidatePostID: body["candidatePostID"] as? Int)
            }
            var out: [String: Any] = ["ok": store.lastError == nil,
                                      "attempt": store.attempt(id).map(publicationJSON) ?? [:],
                                      "error": store.lastError ?? ""]
            if let cadence = store.lastCadenceBlock {
                if let code = cadence["code"] as? String { out["code"] = code }
                out["cadence"] = cadence
            }
            return out
        default: return ["ok": false, "error": "Error: unknown-publication-operation"]
        }
    }
}
