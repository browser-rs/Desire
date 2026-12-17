import Combine
import Foundation

@MainActor
final class PromotionSessionSetupStore: ObservableObject {
    let accountID: UUID
    @Published var draft: PromotionSessionSetupDraft
    @Published private(set) var error: String?
    private var baselineHash: String
    private let accountRevision: Double

    init(account: PromotionAccount, bindingHash: String? = nil, revision: Double? = nil) {
        accountID = account.id
        baselineHash = bindingHash ?? PromotionAccountSessionStore.shared.session(for: account.id).map(PromotionPublicationCore.bindingHash) ?? ""
        accountRevision = revision ?? account.effectiveUpdatedAt.timeIntervalSince1970
        let binding = PromotionAccountSessionStore.shared.session(for: account.id)
        draft = PromotionSessionSetupDraft(composerURL: binding?.composerURL ?? PromotionChannel.preset(platform: account.platform)?.composerURL ?? "",
            selector: binding?.identitySelector ?? "", attribute: binding?.identityAttribute ?? "", identity: binding?.expectedIdentity ?? account.handle)
    }

    var bindingHash: String { baselineHash }
    var revision: Double { accountRevision }
    var code: String {
        guard let account = PromotionStore.shared.accounts.first(where: { $0.id == accountID && $0.isActive }) else { return "account-missing-or-inactive" }
        guard account.effectiveUpdatedAt.timeIntervalSince1970 == accountRevision else { return "setup-account-changed" }
        let binding = PromotionAccountSessionStore.shared.session(for: accountID)
        guard (binding.map(PromotionPublicationCore.bindingHash) ?? "") == baselineHash else { return "setup-binding-changed" }
        guard let binding else { return "setup-needs-save" }
        guard binding.composerURL == draft.composerURL.trimmingCharacters(in: .whitespacesAndNewlines),
              binding.identitySelector == draft.selector.trimmingCharacters(in: .whitespacesAndNewlines),
              (binding.identityAttribute ?? "") == draft.attribute.trimmingCharacters(in: .whitespacesAndNewlines),
              binding.expectedIdentity == draft.identity.trimmingCharacters(in: .whitespacesAndNewlines) else { return "setup-needs-save" }
        guard ContainerStore.shared.container(for: binding.containerID) != nil else { return "account-container-unavailable" }
        return "setup-ready-to-check"
    }
    var canUseSavedBinding: Bool { code == "setup-ready-to-check" }

    @discardableResult
    func save() -> Bool {
        error = nil
        if let code = PromotionAccountSessionStore.shared.bind(accountID: accountID,
            composerURL: draft.composerURL, selector: draft.selector, attribute: draft.attribute, identity: draft.identity,
            expectedBindingHash: baselineHash, expectedAccountRevision: accountRevision) {
            error = code; return false
        }
        baselineHash = PromotionAccountSessionStore.shared.session(for: accountID).map(PromotionPublicationCore.bindingHash) ?? ""
        return true
    }

    func open(select: Bool = false) -> Tab? {
        error = nil
        guard canUseSavedBinding else { error = code; return nil }
        guard let tab = PromotionAccountSessionStore.shared.open(accountID: accountID) else { error = "account-session-unavailable"; return nil }
        if select, let manager = TabSessionCoordinator.shared.activeTabManager,
           let index = manager.tabs.firstIndex(where: { $0.id == tab.id }) { manager.selectTab(at: index) }
        return tab
    }

    @discardableResult
    func verify() async -> PromotionIdentityObservation? {
        error = nil
        guard canUseSavedBinding else { error = code; return nil }
        let value = await PromotionIdentityStore.shared.verify(accountID)
        if !value.identityMatched { error = value.code }
        return value
    }

    static func message(_ code: String) -> String {
        switch code {
        case "setup-binding-changed", "setup-account-changed": String(localized: "The account or session changed elsewhere. Close and reopen setup to load the latest configuration.")
        case "setup-needs-save": String(localized: "Save these changes before opening or checking this account session.")
        case "invalid-composer-origin": String(localized: "Enter an HTTPS composer URL, or HTTP on localhost for a local forum.")
        case "invalid-identity-selector", "invalid-identity-attribute", "invalid-expected-identity": String(localized: "Enter a signed-in user selector and expected identity. Check the optional attribute name.")
        case "visible-identity-mismatch", "visible-identity-changed", "session-identity-mismatch", "session-identity-unavailable", "identity-page-unavailable-or-origin-mismatch", "identity-check-failed": String(localized: "The signed-in user could not be confirmed. Sign in in the saved account tab, then check again.")
        default: String(localized: "Resume the account and check that its dedicated container and browser window are available.")
        }
    }
}
