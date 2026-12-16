import SwiftUI

/// Local browser binding editor; business validation lives in SessionStore/Core.
struct PromotionAccountSessionSheet: View {
    let account: PromotionAccount
    @ObservedObject private var store = PromotionAccountSessionStore.shared
    @ObservedObject private var identityStore = PromotionIdentityStore.shared
    @ObservedObject private var promotionStore = PromotionStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var composerURL: String
    @State private var selector: String
    @State private var attribute: String
    @State private var identity: String
    @State private var error: String?

    init(account: PromotionAccount) {
        self.account = account
        let binding = PromotionAccountSessionStore.shared.session(for: account.id)
        _composerURL = State(initialValue: binding?.composerURL ?? PromotionChannel.preset(platform: account.platform)?.composerURL ?? "")
        _selector = State(initialValue: binding?.identitySelector ?? "")
        _attribute = State(initialValue: binding?.identityAttribute ?? "")
        _identity = State(initialValue: binding?.expectedIdentity ?? account.handle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Account Browser Session").font(.headline)
            Text(account.platform + " · " + account.handle).foregroundStyle(.secondary)
            Text("Each account uses its own browser storage. Sign in on the site in that session; no password or cookie is exported. Identity selectors are advanced configuration and must identify the signed-in user, not the post author.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                TextField("Composer URL", text: $composerURL).accessibilityIdentifier("ops.session.url")
                TextField("Signed-in identity selector", text: $selector).accessibilityIdentifier("ops.session.selector")
                TextField("Identity attribute (empty = text)", text: $attribute).accessibilityIdentifier("ops.session.attribute")
                TextField("Expected signed-in identity", text: $identity).accessibilityIdentifier("ops.session.identity")
            }
            if let binding = store.session(for: account.id) {
                Text(String(localized: "Dedicated container") + ": " + binding.containerID.uuidString.prefix(8))
                    .font(.caption).foregroundStyle(.secondary)
                Text("Configured does not mean signed in or verified. Identity is checked again before every draft preparation.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            if let observation = identityStore.observation(for: account.id) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(observation.identityMatched ? String(localized: "Identity matched at check time") : String(localized: "Identity check failed"))
                    Text(observation.source + " · " + observation.code).font(.caption).foregroundStyle(.secondary)
                    if let id = observation.stableID {
                        Text(String(localized: "Observed platform user ID") + ": " + id).font(.caption)
                    }
                    Text(observation.checkedAt, style: .time).font(.caption).foregroundStyle(.secondary)
                    Text("This observation does not authorize publication or guarantee the session remains signed in.")
                        .font(.caption).foregroundStyle(.secondary)
                }.accessibilityIdentifier("ops.session.observation")
            }
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Check Account Identity") {
                    Task { await identityStore.verify(account.id) }
                }.disabled(store.session(for: account.id) == nil || identityStore.checking.contains(account.id)
                    || !promotionStore.accounts.contains(where: { $0.id == account.id && $0.isActive }))
                    .accessibilityIdentifier("ops.session.verify")
                Button("Open Account Session") {
                    if store.open(accountID: account.id) == nil { error = String(localized: "Save a valid binding and keep a browser window open first.") }
                }.disabled(store.session(for: account.id) == nil)
                    .accessibilityIdentifier("ops.session.open")
                Button("Save Session Binding") {
                    error = store.bind(accountID: account.id, composerURL: composerURL,
                        selector: selector, attribute: attribute, identity: identity)
                }.keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("ops.session.save")
            }
        }
        .padding(20).frame(width: 600)
        .accessibilityIdentifier("ops.session.sheet")
    }
}
