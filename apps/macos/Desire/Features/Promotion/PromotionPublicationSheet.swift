import SwiftUI

/// Explicit public-action review. The model tool can create/read a plan but
/// cannot invoke this UI's approval callback.
struct PromotionPublicationSheet: View {
    let postID: UUID
    let accountID: UUID
    @ObservedObject private var store = PromotionPublicationStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var categoryText = ""
    @State private var attemptID: UUID?
    @State private var candidateText = ""
    @State private var confirming = false

    private var attempt: PromotionPublicationAttempt? { attemptID.flatMap { store.attempt($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Discourse Publication Review").font(.headline)
            Text("This action creates a public topic using the selected account. Review the frozen content, site and category. Sending is never retried automatically.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("Discourse category ID", text: $categoryText)
                    .accessibilityIdentifier("ops.publication.category")
                Button("Create Publication Review") {
                    Task { @MainActor in
                        let a = await store.create(postID: postID, accountID: accountID,
                                                   categoryID: Int(categoryText) ?? 0)
                        attemptID = a?.id
                    }
                }.disabled(store.isWorking)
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
                    .disabled(store.isWorking || a.state != .needsApproval)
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
            }
            .accessibilityIdentifier("ops.publication.sheet")
    }
}
