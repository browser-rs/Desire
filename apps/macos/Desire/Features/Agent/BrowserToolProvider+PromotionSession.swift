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
        case "verify":
            let value = await PromotionIdentityStore.shared.verify(id)
            guard value.identityMatched else { return Self.fail(value.code) }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            encoder.outputFormatting = .sortedKeys
            guard let data = try? encoder.encode(value),
                  var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                return Self.fail("identity-receipt-encoding-failed")
            }
            if let context = AccountExecutionContextService.currentReceipt(accountID: id) {
                object["contextMode"] = context["mode"] as? String ?? ""
                object["contextReceipt"] = context
            }
            guard let output = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
                  let text = String(data: output, encoding: .utf8) else {
                return Self.fail("identity-receipt-encoding-failed")
            }
            return text
        case "open":
            switch AccountExecutionContextService.openScopedTab(accountID: id, reason: "tool-session-open") {
            case .failure(let failure):
                return Self.fail(failure.code)
            case .success(let scoped):
                let receipt = AccountExecutionContextCore.receipt(
                    mode: scoped.context.mode.rawValue,
                    accountID: id.uuidString,
                    platform: scoped.context.platform,
                    origin: scoped.context.origin,
                    bindingHashPrefix: scoped.context.bindingHashPrefix,
                    observedAt: scoped.context.observedAt)
                return "Account session opened: tabID=\(scoped.tab.id.uuidString) contextMode=\(scoped.context.mode.rawValue) receipt=\(receipt). Opening is not identity verification."
            }
        case "publication-plan":
            guard let raw = args["postID"] as? String, let postID = UUID(uuidString: raw),
                  let categoryID = args["categoryID"] as? Int else { return Self.fail("post-and-category-required") }
            let store = PromotionPublicationStore.shared
            guard let a = await store.create(postID: postID, accountID: id, categoryID: categoryID) else {
                return store.lastError ?? Self.fail("publication-plan-unavailable")
            }
            return publicationToolReceipt(a, summary: String(localized: "Publication review created. Only the local user review UI can approve submission."))
        case "publication-status", "publication-reconcile":
            guard let raw = args["attemptID"] as? String, let attemptID = UUID(uuidString: raw) else {
                return Self.fail("attempt-required")
            }
            let store = PromotionPublicationStore.shared
            guard let a = store.attempt(attemptID), a.accountID == id else {
                return Self.fail("attempt-account-mismatch")
            }
            if op == "publication-reconcile" {
                await store.reconcile(attemptID, candidatePostID: args["candidatePostID"] as? Int)
                if let error = store.lastError { return error }
            }
            guard let current = store.attempt(attemptID), current.accountID == id else {
                return Self.fail("attempt-account-changed")
            }
            return publicationToolReceipt(current, summary: String(localized: "Publication state inspected. No submission or approval was performed."))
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
    private func publicationToolReceipt(_ a: PromotionPublicationAttempt, summary: String) -> String {
        let bindingCurrent = PromotionAccountSessionStore.shared.session(for: a.accountID).map {
            PromotionPublicationCore.bindingHash($0) == a.bindingHash
        } ?? false
        let row: [String: Any] = [
            "summary": summary, "attemptID": a.id.uuidString, "accountID": a.accountID.uuidString,
            "postID": a.postID.uuidString, "state": a.state.rawValue,
            "publicationVerified": a.state == .verified, "bindingCurrent": bindingCurrent,
            "accountActive": PromotionStore.shared.accounts.contains { $0.id == a.accountID && $0.isActive },
            "observation": "local-journal", "updatedAt": a.updatedAt.timeIntervalSince1970,
            "code": a.code ?? "", "url": a.verifiedURL ?? "",
            "remotePostID": a.remotePostID as Any? ?? NSNull(),
            "ledgerStatus": a.ledger?.status.rawValue ?? "none"
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return Self.fail("publication-receipt-encoding-failed") }
        return text
    }
}
