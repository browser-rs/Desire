import Combine
import Foundation
import WebKit

@MainActor
final class PromotionAccountSessionStore: ObservableObject {
    static let shared = PromotionAccountSessionStore()
    @Published private(set) var sessions: [PromotionAccountSession]
    private static let key = "promotion.accountSessions.local"

    private init() {
        sessions = DiskStore.load([PromotionAccountSession].self, key: Self.key) ?? []
    }

    func session(for id: UUID) -> PromotionAccountSession? { sessions.first { $0.accountID == id } }

    @discardableResult
    func bind(accountID: UUID, composerURL: String, selector: String,
              attribute: String?, identity: String, expectedBindingHash: String? = nil,
              expectedAccountRevision: Double? = nil) -> String? {
        guard let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID && $0.isActive }) else {
            return "account-missing-or-inactive"
        }
        let previous = session(for: accountID)
        if let expectedAccountRevision, account.effectiveUpdatedAt.timeIntervalSince1970 != expectedAccountRevision { return "setup-account-changed" }
        if let expectedBindingHash, (previous.map(PromotionPublicationCore.bindingHash) ?? "") != expectedBindingHash { return "setup-binding-changed" }
        let composerURL = composerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let selector = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        let attribute = attribute?.trimmingCharacters(in: .whitespacesAndNewlines)
        let identity = identity.trimmingCharacters(in: .whitespacesAndNewlines)
        if let error = PromotionSessionCore.validationError(composerURL: composerURL, selector: selector,
                                                           attribute: attribute, identity: identity) { return error }
        if let previous, previous.composerURL == composerURL, previous.identitySelector == selector,
           (previous.identityAttribute ?? "") == (attribute ?? ""), previous.expectedIdentity == identity,
           ContainerStore.shared.container(for: previous.containerID) != nil { return nil }
        // Keep an existing store only for the same origin; rebinding to a different
        // site never carries that site's old cookies along.
        let container: UUID
        if let previous, PromotionSessionCore.sameOrigin(previous.composerURL, composerURL),
           ContainerStore.shared.container(for: previous.containerID) != nil {
            container = previous.containerID
        } else {
            container = ContainerStore.shared.addContainer(name: "Ops \(accountID.uuidString.prefix(8))").id
        }
        let binding = PromotionAccountSession(accountID: accountID, containerID: container,
            composerURL: composerURL, identitySelector: selector,
            identityAttribute: attribute?.isEmpty == true ? nil : attribute,
            expectedIdentity: identity.trimmingCharacters(in: .whitespacesAndNewlines))
        sessions.removeAll { $0.accountID == accountID }
        sessions.append(binding)
        save()
        return nil
    }

    func unbind(_ accountID: UUID) {
        sessions.removeAll { $0.accountID == accountID }
        // Do not purge cookies or remove containers still in use by open tabs.
        save()
    }

    func invalidateEvidence(_ accountID: UUID) {
        guard let index = sessions.firstIndex(where: { $0.accountID == accountID }) else { return }
        sessions[index].updatedAt = Date()
        save()
    }

    /// Explicit data store wins over the current window profile; passing only a
    /// container ID is insufficient because profile stores have higher priority.
    func open(accountID: UUID, url: String? = nil) -> Tab? {
        guard let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID }), account.isActive,
              let binding = session(for: accountID),
              let dataStore = ContainerStore.shared.dataStore(for: binding.containerID),
              let manager = TabSessionCoordinator.shared.activeTabManager, !manager.isGuest else { return nil }
        let target = url ?? binding.composerURL
        guard PromotionSessionCore.sameOrigin(target, binding.composerURL) else { return nil }
        let before = Set(manager.tabs.map(\.id))
        manager.addTab(url: target, javaScriptEnabled: true,
            contentBlocker: AppState.live?.contentBlocker, containerID: binding.containerID,
            profileDataStore: dataStore, makeActive: false)
        return manager.tabs.first { !before.contains($0.id) }
    }

    private func save() { DiskStore.save(sessions, key: Self.key) }
}
