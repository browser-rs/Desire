import Foundation

extension BrowserToolProvider {
    /// Binding/identity configuration is deliberately absent from the model tool.
    /// A model may use a user-configured identity, not redefine its own identity proof.
    func promotionAccountSessionTool(_ args: [String: Any]) async -> String {
        let op = args["op"] as? String ?? "list"
        if op == "list" {
            let rows = PromotionStore.shared.accounts.map { account -> String in
                let bound = PromotionAccountSessionStore.shared.session(for: account.id) != nil
                return "\(account.id.uuidString) [\(account.platform)] \(account.handle) session=\(bound ? "configured-not-verified" : "unbound")"
            }
            return rows.isEmpty ? "No operations accounts." : rows.joined(separator: "\n")
        }
        guard let raw = args["accountID"] as? String, let id = UUID(uuidString: raw) else {
            return Self.fail("account-required")
        }
        switch op {
        case "open":
            guard let tab = PromotionAccountSessionStore.shared.open(accountID: id) else {
                return Self.fail("account-session-unavailable")
            }
            return "Account session opened: tabID=\(tab.id.uuidString). Opening is not identity verification."
        case "publication-plan":
            guard let raw = args["postID"] as? String, let postID = UUID(uuidString: raw),
                  let categoryID = args["categoryID"] as? Int else { return Self.fail("post-and-category-required") }
            let store = PromotionPublicationStore.shared
            guard let a = await store.create(postID: postID, accountID: id, categoryID: categoryID) else {
                return store.lastError ?? Self.fail("publication-plan-unavailable")
            }
            return "Publication review created: attemptID=\(a.id.uuidString) state=\(a.state.rawValue). Only the local user review UI can approve a real submission."
        case "prepare":
            guard let raw = args["postID"] as? String, let postID = UUID(uuidString: raw),
                  let post = PromotionStore.shared.post(id: postID) else { return Self.fail("post-required") }
            let result = await PromotionPublishHelper.prepare(post: post, accountID: id)
            if !result.ok { return result.message }
            return result.message + " accountID=\(id.uuidString) tabID=\(result.tabID?.uuidString ?? "") adapter=\(result.adapterMode)"
        default:
            return Self.fail("unknown-session-operation")
        }
    }
}
