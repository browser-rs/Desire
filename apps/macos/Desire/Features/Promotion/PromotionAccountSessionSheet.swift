import SwiftUI

/// Guided local setup. Draft validation and side effects live in SetupStore.
struct PromotionAccountSessionSheet: View {
    let account: PromotionAccount
    let onOpened: (() -> Void)?
    @StateObject private var setup: PromotionSessionSetupStore
    @ObservedObject private var sessions = PromotionAccountSessionStore.shared
    @ObservedObject private var identities = PromotionIdentityStore.shared
    @ObservedObject private var accounts = PromotionStore.shared
    @ObservedObject private var containers = ContainerStore.shared
    @Environment(\.dismiss) private var dismiss

    init(account: PromotionAccount, onOpened: (() -> Void)? = nil) {
        self.account = account
        self.onOpened = onOpened
        _setup = StateObject(wrappedValue: PromotionSessionSetupStore(account: account))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Account Browser Session").font(.headline)
            Text(account.platform + " · " + account.handle).foregroundStyle(.secondary)
            Text("1. Configure and save").font(.subheadline.bold())
            Text("Each account uses its own browser storage. Sign in on the site in that session; no password or cookie is exported. Identity selectors are advanced configuration and must identify the signed-in user, not the post author.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                TextField("Composer URL", text: $setup.draft.composerURL).accessibilityIdentifier("ops.session.url")
                TextField("Signed-in identity selector", text: $setup.draft.selector).accessibilityIdentifier("ops.session.selector")
                TextField("Identity attribute (empty = text)", text: $setup.draft.attribute).accessibilityIdentifier("ops.session.attribute")
                TextField("Expected signed-in identity", text: $setup.draft.identity).accessibilityIdentifier("ops.session.identity")
            }
            HStack {
                if let binding = sessions.session(for: account.id) {
                    Text(String(localized: "Dedicated container") + ": " + binding.containerID.uuidString.prefix(8))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Save Session Binding") { setup.save() }
                    .accessibilityIdentifier("ops.session.save")
            }
            Divider()
            Text("2. Sign in on the website").font(.subheadline.bold())
            Text("Open the saved account tab and sign in there. Return to account management to check the identity; opening a tab alone does not verify login.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Open Session to Sign In") {
                if setup.open(select: true) != nil { dismiss(); onOpened?() }
            }.disabled(!setup.canUseSavedBinding).accessibilityIdentifier("ops.session.open")
            Divider()
            Text("3. Check the signed-in identity").font(.subheadline.bold())
            HStack {
                Button("Check Account Identity") { Task { await setup.verify() } }
                    .disabled(!setup.canUseSavedBinding || identities.checking.contains(account.id))
                    .accessibilityIdentifier("ops.session.verify")
                if identities.checking.contains(account.id) { ProgressView().controlSize(.small) }
            }
            if setup.canUseSavedBinding, let observation = identities.observation(for: account.id) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(observation.identityMatched ? String(localized: "Identity matched at check time") : String(localized: "Identity check failed"))
                    Text(observation.source + " · " + observation.code).font(.caption).foregroundStyle(.secondary)
                    if let id = observation.stableID { Text(String(localized: "Observed platform user ID") + ": " + id).font(.caption) }
                    Text(observation.checkedAt, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                }.accessibilityIdentifier("ops.session.observation")
            }
            if let error = setup.error {
                Text(PromotionSessionSetupStore.message(error)).font(.caption).foregroundStyle(.red)
            } else if !setup.canUseSavedBinding {
                Text(PromotionSessionSetupStore.message(setup.code)).font(.caption).foregroundStyle(.secondary)
            }
            Text("This observation does not authorize publication or guarantee the session remains signed in.")
                .font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(20).frame(width: 640).accessibilityIdentifier("ops.session.sheet")
    }
}
