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
        DesireSheetScaffold(
            icon: "person.crop.circle.badge.checkmark",
            title: String(localized: "Account Browser Session"),
            subtitle: account.platform + " · " + account.handle,
            width: 640,
            height: 720,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(String(localized: "1. Configure and save"))
                                .font(.system(size: 12, weight: .semibold))
                            Text(String(localized: "Each account uses its own browser storage. Sign in on the site in that session; no password or cookie is exported. Identity selectors are advanced configuration and must identify the signed-in user, not the post author."))
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            TextField(String(localized: "Composer URL"), text: $setup.draft.composerURL)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("ops.session.url")
                            TextField(String(localized: "Signed-in identity selector"), text: $setup.draft.selector)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("ops.session.selector")
                            TextField(String(localized: "Identity attribute (empty = text)"), text: $setup.draft.attribute)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("ops.session.attribute")
                            TextField(String(localized: "Expected signed-in identity"), text: $setup.draft.identity)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("ops.session.identity")
                            HStack {
                                if let binding = sessions.session(for: account.id) {
                                    Text(String(localized: "Dedicated container") + ": " + binding.containerID.uuidString.prefix(8))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(String(localized: "Save Session Binding")) { setup.save() }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .accessibilityIdentifier("ops.session.save")
                            }
                        }
                    }
                    DesireSectionCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(String(localized: "2. Sign in on the website"))
                                .font(.system(size: 12, weight: .semibold))
                            Text(String(localized: "Open the saved account tab and sign in there. Return to account management to check the identity; opening a tab alone does not verify login."))
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button(String(localized: "Open Session to Sign In")) {
                                if setup.open(select: true) != nil { dismiss(); onOpened?() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(!setup.canUseSavedBinding)
                            .accessibilityIdentifier("ops.session.open")
                        }
                    }
                    DesireSectionCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(String(localized: "3. Check the signed-in identity"))
                                .font(.system(size: 12, weight: .semibold))
                            HStack(spacing: 8) {
                                Button(String(localized: "Check Account Identity")) { Task { await setup.verify() } }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(!setup.canUseSavedBinding || identities.checking.contains(account.id))
                                    .accessibilityIdentifier("ops.session.verify")
                                if identities.checking.contains(account.id) { ProgressView().controlSize(.small) }
                            }
                            if setup.canUseSavedBinding, let observation = identities.observation(for: account.id) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(observation.identityMatched ? String(localized: "Identity matched at check time") : String(localized: "Identity check failed"))
                                        .font(.caption.weight(.medium))
                                    Text(observation.source + " · " + observation.code).font(.caption).foregroundStyle(.secondary)
                                    if let id = observation.stableID { Text(String(localized: "Observed platform user ID") + ": " + id).font(.caption) }
                                    Text(observation.checkedAt, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.03)))
                                .accessibilityIdentifier("ops.session.observation")
                            }
                        }
                    }
                    if let error = setup.error {
                        DesireSheetNotice(kind: .error, message: PromotionSessionSetupStore.message(error))
                    } else if !setup.canUseSavedBinding {
                        DesireSheetNotice(kind: .info, message: PromotionSessionSetupStore.message(setup.code))
                    }
                    Text(String(localized: "This observation does not authorize publication or guarantee the session remains signed in."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Close")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                }
            }
        )
        .accessibilityIdentifier("ops.session.sheet")
    }

}
