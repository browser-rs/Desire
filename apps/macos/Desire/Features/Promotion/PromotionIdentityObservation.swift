import Foundation

/// Ephemeral evidence of a single observation, never an authorization grant.
struct PromotionIdentityObservation: Codable, Equatable {
    let accountID: UUID
    let bindingHash: String
    let origin: String
    let checkedAt: Date
    let identityMatched: Bool
    let source: String
    let stableID: String?
    let code: String
}
