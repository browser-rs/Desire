import SwiftUI

/// Explicit identity selection; no implicit active-window account fallback.
struct PromotionPrepareSheet: View {
    let post: PromotionPost
    @ObservedObject private var accounts = PromotionStore.shared
    @ObservedObject private var sessions = PromotionAccountSessionStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var accountID: UUID?
    @State private var running = false
    @State private var message: String?
    @State private var reviewingPublication = false

    private var candidates: [PromotionAccount] {
        accounts.accounts.filter { $0.isActive && PromotionSessionCore.samePlatform($0.platform, post.platform) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Prepare to publish").font(.headline)
            Text(post.platform + " · " + post.title).lineLimit(2)
            Picker("Operations Account", selection: $accountID) {
                Text("Select an account").tag(Optional<UUID>.none)
                ForEach(candidates) { account in Text(account.handle).tag(Optional(account.id)) }
            }.accessibilityIdentifier("ops.prepare.account")
            Text("Bind a browser session from the account row first. Preparation checks the signed-in identity and reads the draft back; it never clicks Publish.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if PromotionSessionCore.samePlatform(post.platform, "Discourse"), accountID != nil {
                Button("Review Discourse Publication") { reviewingPublication = true }
                    .disabled(running).accessibilityIdentifier("ops.prepare.publication")
            }
            if let message { Text(message).font(.caption).textSelection(.enabled) }
            HStack {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Verify Account and Prepare Draft") {
                    running = true
                    Task { @MainActor in
                        let result = await PromotionPublishHelper.prepare(post: post, accountID: accountID)
                        message = result.message
                        running = false
                    }
                }.disabled(running || accountID.flatMap { sessions.session(for: $0) } == nil)
                    .accessibilityIdentifier("ops.prepare.run")
            }
            if running { ProgressView().controlSize(.small) }
        }.padding(20).frame(width: 560)
        .accessibilityIdentifier("ops.prepare.sheet")
        .sheet(isPresented: $reviewingPublication) {
            if let accountID { PromotionPublicationSheet(postID: post.id, accountID: accountID) }
        }
    }
}
