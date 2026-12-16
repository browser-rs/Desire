import CryptoKit
import Foundation

nonisolated enum PromotionPublicationCore {
    static let maxAttempts = 100
    static let approvalSeconds: TimeInterval = 300

    static func hash(_ parts: [String]) -> String {
        // Length-delimited canonical encoding, so field boundaries cannot collide.
        let bytes = parts.map { "\($0.utf8.count):\($0)" }.joined()
        return SHA256.hash(data: Data(bytes.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func bindingHash(_ binding: PromotionAccountSession) -> String {
        hash([binding.accountID.uuidString, binding.containerID.uuidString, binding.composerURL,
              binding.identitySelector, binding.identityAttribute ?? "", binding.expectedIdentity,
              String(binding.updatedAt.timeIntervalSinceReferenceDate)])
    }

    static func contentHash(accountID: UUID, postID: UUID, origin: String, username: String,
                            title: String, body: String, categoryID: Int, bindingHash: String) -> String {
        hash([accountID.uuidString, postID.uuidString, origin, username, title, body,
              String(categoryID), bindingHash, "discourse-session-topic-v1"])
    }

    static func validationError(title: String, body: String, categoryID: Int) -> String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.count > 500 { return "invalid-title" }
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || body.utf8.count > 60_000 { return "invalid-body" }
        if !(1...Int(Int32.max)).contains(categoryID) { return "invalid-category" }
        return nil
    }

    static func approvalError(_ attempt: PromotionPublicationAttempt, reviewedHash: String,
                              now: Date = Date()) -> String? {
        guard attempt.state == .needsApproval else { return "attempt-not-awaiting-approval" }
        guard reviewedHash == attempt.contentHash else { return "reviewed-content-mismatch" }
        guard now.timeIntervalSince(attempt.createdAt) >= 0,
              now.timeIntervalSince(attempt.createdAt) <= approvalSeconds else { return "review-expired" }
        return nil
    }

    static func reconcileAtLaunch(_ attempt: PromotionPublicationAttempt) -> PromotionPublicationAttempt {
        var next = attempt
        next.approvedUntil = nil
        if next.state == .submitting {
            next.state = .outcomeUnknown
            next.code = "interrupted-after-submit-start"
        }
        if let entry = next.ledger, entry.status == .started {
            next.ledger = SideEffectLedgerCore.reconciledAtLaunch([entry]).first
        }
        return next
    }

    /// A successful HTTP response is insufficient. Verify canonical objects from
    /// independent GETs, including the public regular-topic and category gates.
    static func receiptError(_ a: PromotionPublicationAttempt, post: [String: Any],
                             topic: [String: Any]) -> String? {
        guard let id = post["id"] as? Int, id > 0,
              let topicID = post["topic_id"] as? Int, topicID > 0,
              topic["id"] as? Int == topicID,
              a.remotePostID == id, a.remoteTopicID == topicID else { return "receipt-object-mismatch" }
        guard post["post_number"] as? Int == 1 else { return "receipt-not-topic-start" }
        guard post["username"] as? String == a.username else { return "receipt-author-mismatch" }
        guard post["raw"] as? String == a.body, topic["title"] as? String == a.title else {
            return "receipt-content-mismatch"
        }
        guard topic["category_id"] as? Int == a.categoryID else { return "receipt-category-mismatch" }
        guard topic["visible"] as? Bool == true, topic["archetype"] as? String == "regular",
              topic["publicPostPresent"] as? Bool == true,
              post["deleted_at"] == nil || post["deleted_at"] is NSNull else { return "receipt-not-public" }
        return nil
    }
}
