import SwiftUI

struct PromotionAccountManagementPanel: View {
    @ObservedObject private var manager = PromotionAccountManagementStore.shared
    @ObservedObject private var accounts = PromotionStore.shared
    @ObservedObject private var sessions = PromotionAccountSessionStore.shared
    @ObservedObject private var identities = PromotionIdentityStore.shared
    @ObservedObject private var identityHistory = PromotionIdentityHistoryStore.shared
    @ObservedObject private var containers = ContainerStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var creating = false
    @State private var editing: PromotionAccount?
    @State private var configuring: PromotionAccount?
    @State private var deleting: PromotionAccount?
    @State private var unbinding: PromotionAccount?
    @State private var historyAccount: PromotionAccount?
    @State private var cadenceAccount: PromotionAccount?
    @State private var showPublicationAudit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Manage Operations Accounts").font(.title2.bold())
                Spacer()
                Button("Publication Audit") { showPublicationAudit = true }
                    .accessibilityIdentifier("ops.accounts.audit")
                Button("New Account") { creating = true }.accessibilityIdentifier("ops.accounts.new")
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("Account records, local browser sessions and identity observations are managed separately. A configured session is not proof of login or publishing capability.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("Search accounts", text: $manager.query).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("ops.accounts.search")
                Picker("Platform", selection: $manager.platform) {
                    Text("All platforms").tag("")
                    ForEach(manager.platforms, id: \.self) { Text($0).tag($0) }
                }.frame(width: 210)
                Toggle("Include paused accounts", isOn: $manager.includeInactive).toggleStyle(.checkbox)
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(manager.rows) { account in
                        PromotionManagedAccountRow(account: account, binding: sessions.session(for: account.id),
                            containerAvailable: sessions.session(for: account.id).map { containers.container(for: $0.containerID) != nil } ?? false,
                            observation: identities.observation(for: account.id), checking: identities.checking.contains(account.id),
                            historyCount: identityHistory.count(for: account.id),
                            latestChangeKind: identityHistory.latest(for: account.id)?.changeKind,
                            actions: .init(edit: { editing = account }, session: { configuring = account },
                                cadence: { cadenceAccount = account },
                                verify: { Task { await identities.verify(account.id) } },
                                toggleActive: { _ = manager.setActive(account.id, active: !account.isActive) },
                                unbind: { unbinding = account }, remove: { deleting = account },
                                history: { historyAccount = account }))
                    }
                    if accounts.accounts.isEmpty { Text("No operations accounts yet").foregroundStyle(.secondary).padding() }
                    else if manager.rows.isEmpty { Text("No matching accounts").foregroundStyle(.secondary).padding() }
                }.padding(2)
            }
        }.padding(20).frame(minWidth: 820, idealWidth: 900, minHeight: 520, idealHeight: 640)
            .accessibilityIdentifier("ops.accounts.manager")
            .sheet(isPresented: $creating) { PromotionAccountEditorPanel() }
            .sheet(item: $editing) { PromotionAccountEditorPanel(account: $0) }
            .sheet(item: $configuring) { PromotionAccountSessionSheet(account: $0, onOpened: { dismiss() }) }
            .sheet(item: $historyAccount) { PromotionIdentityHistorySheet(account: $0) }
            .sheet(item: $cadenceAccount) { PromotionCadenceSheet(account: $0) }
            .sheet(isPresented: $showPublicationAudit) { PromotionPublicationAuditSheet() }
            .confirmationDialog("Delete this account record?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                Button("Delete", role: .destructive) { if let id = deleting?.id { manager.remove(id) }; deleting = nil }
            } message: { Text("The account record and metric history will be removed. Browser cookies and publication receipts are retained.") }
            .confirmationDialog("Unbind this account session?", isPresented: Binding(get: { unbinding != nil }, set: { if !$0 { unbinding = nil } })) {
                Button("Unbind Session", role: .destructive) { if let id = unbinding?.id { manager.unbind(id) }; unbinding = nil }
            } message: { Text("Future account operations require a new binding. Browser cookies are retained; this does not sign out of the website.") }
    }
}
