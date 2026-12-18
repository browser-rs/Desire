import Combine
import Foundation

/// Account administration shares the existing account ledger and local session
/// store. Editing never replaces metric history or silently merges identities.
@MainActor
final class PromotionAccountManagementStore: ObservableObject {
    static let shared = PromotionAccountManagementStore()
    @Published var query = ""
    @Published var platform = ""
    @Published var includeInactive = true
    var rows: [PromotionAccount] { filtered(query: query, platform: platform, includeInactive: includeInactive) }

    var platforms: [String] {
        // Preserve a selected filter even if its last record was edited/deleted.
        Array(Set(PromotionStore.shared.accounts.map(\.platform) + (platform.isEmpty ? [] : [platform]))).sorted()
    }

    func filtered(query: String, platform: String, includeInactive: Bool) -> [PromotionAccount] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return PromotionStore.shared.accounts.filter {
            (includeInactive || $0.isActive) && (platform.isEmpty || $0.platform == platform) &&
            (q.isEmpty || [$0.platform, $0.handle, $0.note, $0.url ?? ""].contains { $0.localizedCaseInsensitiveContains(q) })
        }.sorted { ($0.platform.localizedLowercase, $0.handle.localizedLowercase, $0.id.uuidString) <
                   ($1.platform.localizedLowercase, $1.handle.localizedLowercase, $1.id.uuidString) }
    }

    func save(id: UUID?, expectedRevision: Date? = nil, domain: OperationDomain,
              platform: String, handle: String, url: String, note: String) -> String? {
        let p = platform.trimmingCharacters(in: .whitespacesAndNewlines)
        let h = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty, !h.isEmpty, p.count <= 100, h.count <= 200, note.count <= 4000 else { return "account-fields-invalid" }
        if !u.isEmpty {
            guard let value = URL(string: u), ["https", "http"].contains(value.scheme?.lowercased() ?? ""),
                  value.host != nil, value.user == nil, value.password == nil else { return "account-profile-url-invalid" }
        }
        let store = PromotionStore.shared
        guard !store.accounts.contains(where: { $0.id != id && $0.domain == domain &&
            $0.platform.caseInsensitiveCompare(p) == .orderedSame && $0.handle.caseInsensitiveCompare(h) == .orderedSame }) else {
            return "account-already-exists"
        }
        if let id {
            guard var current = store.accounts.first(where: { $0.id == id }) else { return "account-not-found" }
            guard let expectedRevision else { return "account-revision-required" }
            if current.effectiveUpdatedAt.timeIntervalSince1970 != expectedRevision.timeIntervalSince1970 { return "account-changed-reopen-editor" }
            if current.platform != p || current.handle != h || current.domain != domain {
                PromotionAccountSessionStore.shared.unbind(id)
            }
            current.domain = domain; current.platform = p; current.handle = h
            current.url = u.isEmpty ? nil : u; current.note = note; current.updatedAt = Date()
            store.saveAccount(current)
        } else {
            store.saveAccount(PromotionAccount(domain: domain, platform: p, handle: h,
                url: u.isEmpty ? nil : u, note: note, updatedAt: Date()))
        }
        return nil
    }

    static func message(_ code: String) -> String {
        switch code {
        case "account-already-exists": String(localized: "An account with this domain, platform and handle already exists.")
        case "account-profile-url-invalid": String(localized: "Enter an HTTP or HTTPS profile URL without embedded credentials.")
        case "account-changed-reopen-editor": String(localized: "This account changed while editing. Close and reopen the editor.")
        case "account-not-found": String(localized: "This account no longer exists.")
        default: String(localized: "Enter a platform and handle within the allowed limits: platform 100, handle 200, note 4000 characters.")
        }
    }

    func setActive(_ id: UUID, active: Bool) -> String? {
        guard var current = PromotionStore.shared.accounts.first(where: { $0.id == id }) else { return "account-not-found" }
        guard current.isActive != active else { return nil }
        // Rotate the binding revision before suspension: re-enabling cannot
        // revive old review hashes or identity observations. Cookies stay local.
        if !active { PromotionAccountSessionStore.shared.invalidateEvidence(id) }
        current.isActive = active; current.updatedAt = Date()
        PromotionStore.shared.saveAccount(current)
        return nil
    }

    func remove(_ id: UUID) {
        PromotionIdentityHistoryStore.shared.clear(accountID: id)
        PromotionStore.shared.removeAccount(id)
    }
    func unbind(_ id: UUID) { PromotionAccountSessionStore.shared.unbind(id) }
}
