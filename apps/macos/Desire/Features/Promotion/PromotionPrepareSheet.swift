import SwiftUI

/// Explicit identity selection; no implicit active-window account fallback.
struct PromotionPrepareSheet: View {
    let post: PromotionPost
    private let readiness: PromotionContentReadinessCore.Report
    @ObservedObject private var accounts = PromotionStore.shared
    @ObservedObject private var sessions = PromotionAccountSessionStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var accountID: UUID?
    @State private var running = false
    @State private var message: String?
    @State private var reviewingPublication = false

    init(post: PromotionPost) {
        self.post = post
        self.readiness = PromotionReadinessService.report(for: post, checkAssets: true)
    }

    private var candidates: [PromotionAccount] {
        accounts.accounts.filter { $0.isActive && PromotionSessionCore.samePlatform($0.platform, post.platform) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Prepare to publish").font(.headline)
            Text(post.platform + " · " + post.title).lineLimit(2)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: readiness.ready ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(readiness.ready ? Color.green : Color.orange)
                    Text(readiness.ready ? String(localized: "Readiness: ready") : String(localized: "Readiness: blocked"))
                        .font(.system(size: 11, weight: .semibold))
                    if !readiness.blockers.isEmpty {
                        Text(String(localized: "\(readiness.blockers.count) blocker(s)"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.red)
                    }
                    if !readiness.warnings.isEmpty {
                        Text(String(localized: "\(readiness.warnings.count) warning(s)"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Text(readiness.fingerprint)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                ForEach(Array(readiness.blockers.enumerated()), id: \.offset) { _, item in
                    Text("• \(item.code.rawValue): \(item.message)")
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !readiness.warnings.isEmpty {
                    DisclosureGroup(String(localized: "\(readiness.warnings.count) warning(s)")) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(readiness.warnings.enumerated()), id: \.offset) { _, item in
                                Text("• \(item.code.rawValue): \(item.message)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: 10))
                }
                if !readiness.ready {
                    Text(String(localized: "Fix blockers before preparing — this checklist cannot be bypassed."))
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("ops.prepare.blockedReason")
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            .accessibilityIdentifier("ops.readiness.summary")
            Picker("Operations Account", selection: $accountID) {
                Text("Select an account").tag(Optional<UUID>.none)
                ForEach(candidates) { account in Text(account.handle).tag(Optional(account.id)) }
            }.accessibilityIdentifier("ops.prepare.account")
            Text("Bind a browser session from the account row first. Preparation checks the signed-in identity and reads the draft back; it never clicks Publish.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if PromotionSessionCore.samePlatform(post.platform, "Discourse"), accountID != nil {
                Button("Review Discourse Publication") { reviewingPublication = true }
                    .disabled(running || !readiness.ready).accessibilityIdentifier("ops.prepare.publication")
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
                }.disabled(running || !readiness.ready || accountID.flatMap { sessions.session(for: $0) } == nil)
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
