import Foundation

/// Immutable review snapshot plus a durable, device-local delivery journal.
/// Neither passwords nor cookies/CSRF tokens are stored here.
nonisolated struct PromotionPublicationAttempt: Codable, Equatable, Identifiable {
    enum State: String, Codable {
        case needsApproval, submitting, outcomeUnknown, pendingModeration, verified, rejected, invalidated
    }
    let id: UUID
    let accountID: UUID
    let postID: UUID
    let origin: String
    let username: String
    let title: String
    let body: String
    let categoryID: Int
    let bindingHash: String
    let contentHash: String
    let createdAt: Date
    var state: State
    var updatedAt: Date
    var code: String?
    var approvedUntil: Date?
    var ledger: SideEffectLedgerEntry?
    var remotePostID: Int?
    var remoteTopicID: Int?
    var verifiedURL: String?
    var jobID: UUID?

    private enum CodingKeys: String, CodingKey {
        case id, accountID, postID, origin, username, title, body, categoryID, bindingHash, contentHash
        case createdAt, state, updatedAt, code, approvedUntil, ledger, remotePostID, remoteTopicID, verifiedURL, jobID
    }

    init(id: UUID = UUID(), accountID: UUID, postID: UUID, origin: String, username: String,
         title: String, body: String, categoryID: Int, bindingHash: String, contentHash: String,
         createdAt: Date = Date()) {
        self.id = id; self.accountID = accountID; self.postID = postID
        self.origin = origin; self.username = username; self.title = title; self.body = body
        self.categoryID = categoryID; self.bindingHash = bindingHash; self.contentHash = contentHash
        self.createdAt = createdAt; self.updatedAt = createdAt; self.state = .needsApproval
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        accountID = try c.decode(UUID.self, forKey: .accountID)
        postID = try c.decode(UUID.self, forKey: .postID)
        origin = try c.decode(String.self, forKey: .origin)
        username = try c.decode(String.self, forKey: .username)
        title = try c.decode(String.self, forKey: .title)
        body = try c.decode(String.self, forKey: .body)
        categoryID = try c.decode(Int.self, forKey: .categoryID)
        bindingHash = try c.decode(String.self, forKey: .bindingHash)
        contentHash = try c.decode(String.self, forKey: .contentHash)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        state = State(rawValue: try c.decode(String.self, forKey: .state)) ?? .outcomeUnknown
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        code = try c.decodeIfPresent(String.self, forKey: .code)
        approvedUntil = try c.decodeIfPresent(Date.self, forKey: .approvedUntil)
        ledger = try c.decodeIfPresent(SideEffectLedgerEntry.self, forKey: .ledger)
        remotePostID = try c.decodeIfPresent(Int.self, forKey: .remotePostID)
        remoteTopicID = try c.decodeIfPresent(Int.self, forKey: .remoteTopicID)
        verifiedURL = try c.decodeIfPresent(String.self, forKey: .verifiedURL)
        jobID = try c.decodeIfPresent(UUID.self, forKey: .jobID)
    }
}
