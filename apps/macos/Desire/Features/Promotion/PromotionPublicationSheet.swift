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
        DesireSheetScaffold(
            icon: "paperplane",
            title: String(localized: "Discourse Publication Review"),
            subtitle: String(localized: "This action creates a public topic using the selected account. Review the frozen content, site and category. Sending is never retried automatically."),
            width: 680,
            height: 680,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSheetNotice(
                        kind: current.evaluation.allowed ? .info : .warning,
                        message: cadenceSummary)
                        .accessibilityIdentifier("ops.publication.cadence")
                    DesireSectionCard(padding: 10) {
                        HStack(spacing: 8) {
                            TextField(String(localized: "Discourse category ID"), text: $categoryText)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("ops.publication.category")
                            Button(String(localized: "Create Publication Review")) {
                                Task { @MainActor in
                                    let a = await store.create(postID: postID, accountID: accountID,
                                                               categoryID: Int(categoryText) ?? 0)
                                    attemptID = a?.id
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(store.isWorking || !current.evaluation.allowed)
                            .accessibilityIdentifier("ops.publication.plan")
                        }
                    }
                    if let a = attempt {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(a.origin + " · " + a.username + " · #" + String(a.categoryID))
                                    .font(.callout).textSelection(.enabled)
                                Text(a.id.uuidString + " · " + a.state.rawValue)
                                    .font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                                Text(a.title + "\n\n" + a.body)
                                    .font(.system(size: 12))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Text(String(localized: "Review expires after five minutes. Changing the draft, account binding or destination requires a new review."))
                            .font(.caption).foregroundStyle(.secondary)
                        if let url = a.verifiedURL, let target = URL(string: url) {
                            Link(String(localized: "Open Verified Topic"), destination: target)
                        }
                        if let code = a.code {
                            Text(code).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        if [.outcomeUnknown, .pendingModeration].contains(a.state) {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 6) {
                                    TextField(String(localized: "Candidate post ID for read-only reconciliation"), text: $candidateText)
                                        .textFieldStyle(.roundedBorder)
                                    Button(String(localized: "Reconcile Without Resending")) {
                                        Task { @MainActor in await store.reconcile(a.id, candidatePostID: Int(candidateText)) }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(store.isWorking)
                                    .accessibilityIdentifier("ops.publication.reconcile")
                                }
                            }
                        }
                        Button(String(localized: "Approve and Publish Topic")) { confirming = true }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(store.isWorking || a.state != .needsApproval || !current.evaluation.allowed)
                            .accessibilityIdentifier("ops.publication.approve")
                    }
                    if let error = store.lastError {
                        DesireSheetNotice(kind: .error, message: error)
                            .textSelection(.enabled)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Close")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    if store.isWorking { ProgressView().controlSize(.small) }
                }
            }
        )
        .confirmationDialog(String(localized: "Submit the reviewed topic now?"), isPresented: $confirming) {
            Button(String(localized: "Approve and Publish Topic")) {
                guard let a = attempt else { return }
                Task { @MainActor in await store.approveAndSubmit(a.id, reviewedHash: a.contentHash) }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(cadence.evaluation.allowed
                 ? String(localized: "The local cadence guard allows this submission now.")
                 : PromotionCadenceService.message(for: cadence.evaluation.blockedBy.first ?? ""))
        }
        .accessibilityIdentifier("ops.publication.sheet")
    }

}
