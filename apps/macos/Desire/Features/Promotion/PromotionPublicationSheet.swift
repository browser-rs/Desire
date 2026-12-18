import SwiftUI

/// Explicit public-action review. The model tool can create/read a plan but
/// cannot invoke this UI's approval callback.
struct PromotionPublicationSheet: View {
    let postID: UUID
    let accountID: UUID
    @ObservedObject private var store = PromotionPublicationStore.shared
    @ObservedObject private var cadenceStore = PromotionCadenceStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var categoryText = ""
    @State private var attemptID: UUID?
    @State private var candidateText = ""
    @State private var confirming = false

    private var attempt: PromotionPublicationAttempt? { attemptID.flatMap { store.attempt($0) } }
    private var cadence: PromotionCadenceService.AccountStatus {
        PromotionCadenceService.status(accountID: accountID)
    }

    private var cadenceSummary: String {
        let status = cadence
        let ev = status.evaluation
        if status.configUnreadable {
            return String(localized: "Cadence config unreadable — reset required")
        }
        if let policy = status.policy {
            var text = String(format: String(localized: "Cadence: %lld/%lld in 24h · %lld/%lld in 7d"),
                              Int64(ev.used24h), Int64(policy.maxPer24Hours),
                              Int64(ev.used7d), Int64(policy.maxPer7Days))
            if !ev.allowed {
                text += " · " + PromotionCadenceService.message(for: ev.blockedBy.first ?? "")
            }
            if let next = ev.nextAllowedAt {
                text += " · " + String(format: String(localized: "Next allowed %@"),
                                        next.formatted(.dateTime.month().day().hour().minute()))
            }
            return text
        }
        return String(format: String(localized: "No cadence limit · Used %lld in 24h · %lld in 7d"),
                      Int64(ev.used24h), Int64(ev.used7d))
    }

    var body: some View {
        let current = cadence
        VStack(alignment: .leading, spacing: 12) {
            Text("Discourse Publication Review").font(.headline)
            Text("This action creates a public topic using the selected account. Review the frozen content, site and category. Sending is never retried automatically.")
                .font(.caption).foregroundStyle(.secondary)
            Text(cadenceSummary)
                .font(.caption)
                .foregroundStyle(current.evaluation.allowed ? Color.secondary : Color.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ops.publication.cadence")
            HStack {
                TextField("Discourse category ID", text: $categoryText)
                    .accessibilityIdentifier("ops.publication.category")
                Button("Create Publication Review") {
                    Task { @MainActor in
                        let a = await store.create(postID: postID, accountID: accountID,
                                                   categoryID: Int(categoryText) ?? 0)
                        attemptID = a?.id
                    }
                }.disabled(store.isWorking || !current.evaluation.allowed)
                    .accessibilityIdentifier("ops.publication.plan")
            }
            if let a = attempt {
                Text(a.origin + " · " + a.username + " · #" + String(a.categoryID))
                    .font(.callout).textSelection(.enabled)
                Text(a.id.uuidString + " · " + a.state.rawValue).font(.caption).textSelection(.enabled)
                ScrollView {
                    Text(a.title + "\n\n" + a.body).frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }.frame(maxHeight: .infinity)
                Text("Review expires after five minutes. Changing the draft, account binding or destination requires a new review.")
                    .font(.caption).foregroundStyle(.secondary)
                if let url = a.verifiedURL, let target = URL(string: url) {
                    Link("Open Verified Topic", destination: target)
                }
                if let code = a.code { Text(code).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                if [.outcomeUnknown, .pendingModeration].contains(a.state) {
                    TextField("Candidate post ID for read-only reconciliation", text: $candidateText)
                    Button("Reconcile Without Resending") {
                        Task { @MainActor in await store.reconcile(a.id, candidatePostID: Int(candidateText)) }
                    }.disabled(store.isWorking).accessibilityIdentifier("ops.publication.reconcile")
                }
                Button("Approve and Publish Topic") { confirming = true }
                    .disabled(store.isWorking || a.state != .needsApproval || !current.evaluation.allowed)
                    .accessibilityIdentifier("ops.publication.approve")
            }
            if let error = store.lastError { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if store.isWorking { ProgressView().controlSize(.small) }
            }
        }.padding(20).frame(width: 680, height: 680)
            .confirmationDialog("Submit the reviewed topic now?", isPresented: $confirming) {
                Button("Approve and Publish Topic") {
                    guard let a = attempt else { return }
                    Task { @MainActor in await store.approveAndSubmit(a.id, reviewedHash: a.contentHash) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(cadence.evaluation.allowed
                     ? String(localized: "The local cadence guard allows this submission now.")
                     : PromotionCadenceService.message(for: cadence.evaluation.blockedBy.first ?? ""))
            }
            .accessibilityIdentifier("ops.publication.sheet")
    }
}
