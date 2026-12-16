import Foundation

/// Device-local browser binding. Never contains passwords, cookies or API tokens;
/// never syncs a device's container UUID to another device.
struct PromotionAccountSession: Codable, Equatable, Identifiable {
    var accountID: UUID
    var containerID: UUID
    var composerURL: String
    var identitySelector: String
    var identityAttribute: String?
    var expectedIdentity: String
    var updatedAt: Date
    var id: UUID { accountID }

    private enum CodingKeys: String, CodingKey {
        case accountID, containerID, composerURL, identitySelector, identityAttribute, expectedIdentity, updatedAt
    }

    init(accountID: UUID, containerID: UUID, composerURL: String, identitySelector: String,
         identityAttribute: String?, expectedIdentity: String, updatedAt: Date = Date()) {
        self.accountID = accountID
        self.containerID = containerID
        self.composerURL = composerURL
        self.identitySelector = identitySelector
        self.identityAttribute = identityAttribute
        self.expectedIdentity = expectedIdentity
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accountID = try c.decode(UUID.self, forKey: .accountID)
        containerID = try c.decode(UUID.self, forKey: .containerID)
        composerURL = try c.decode(String.self, forKey: .composerURL)
        identitySelector = try c.decode(String.self, forKey: .identitySelector)
        identityAttribute = try c.decodeIfPresent(String.self, forKey: .identityAttribute)
        expectedIdentity = try c.decode(String.self, forKey: .expectedIdentity)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
    }
}
