import SwiftUI

/// 回复台（v0.8.3）：拟稿 → 打开页面并**只填入** → 用户自己按发送 →
/// Mark replied。绝不自动发送。
struct PromotionReplySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @ObservedObject private var store = PromotionStore.shared
    let interaction: PromotionInteraction
    var onSendToAgent: ((String) -> Void)? = nil

    @State private var text: String
    @State private var result: PromotionReplyHelper.Result?
    @State private var working = false
    @State private var selectedAccountID: UUID?

    init(interaction: PromotionInteraction, onSendToAgent: ((String) -> Void)? = nil) {
        self.interaction = interaction
        self.onSendToAgent = onSendToAgent
        _text = State(initialValue: interaction.reply ?? "")
    }

    private var contextAssessment: InteractionEvidenceCore.ContextAssessment {
        let account = selectedAccountID.flatMap { store.accountSnapshot(for: $0) }
        return InteractionEvidenceCore.assess(interaction.contextInput(account: account))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            VStack(alignment: .leading, spacing: 4) {
                Text(interaction.text)
                    .font(.system(size: 11.5))
                    .textSelection(.enabled)
                    .lineLimit(6)
                if let post = interaction.postTitle, !post.isEmpty {
                    Text("「\(post)」")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(String(localized: "Context"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(contextAssessment.level.rawValue)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(contextAssessment.level == .threadBound ? Color.secondary : Color.orange)
                    if let source = interaction.sourceLabel, !source.isEmpty {
                        Text(String(localized: "Source: \(source)"))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                if interaction.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(String(localized: "Author unknown (search snippet) — do not pretend the source name is the author."))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
                if let thread = interaction.threadURL, !thread.isEmpty {
                    Text(String(localized: "Thread: \(thread)"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let postURL = interaction.postURL, !postURL.isEmpty {
                    Text(String(localized: "Thread: \(postURL)"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let evidence = interaction.replyEvidence {
                    Text(String(localized: "Reply evidence: \(evidence.kind.rawValue) · not platform-verified"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("ops.reply.evidence")
                }
                if !contextAssessment.blockers.isEmpty {
                    Text(String(localized: "Blocked: ") + contextAssessment.blockers.joined(separator: " · "))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("ops.reply.blockers")
                }
                if !contextAssessment.warnings.isEmpty {
                    Text(String(localized: "Warnings: ") + contextAssessment.warnings.joined(separator: " · "))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.orange)
                }
                Text(String(localized: "Replied means marked by user/agent; there is no platform verification receipt."))
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
            .accessibilityIdentifier("ops.reply.context")
            HStack(spacing: 6) {
                Text(String(localized: "Operations Account"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Picker("", selection: $selectedAccountID) {
                    Text(String(localized: "Select an account…")).tag(UUID?.none)
                    ForEach(store.accounts.filter(\.isActive)) { account in
                        Text("\(account.platform) · \(account.handle)").tag(Optional(account.id))
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .accessibilityIdentifier("ops.reply.account")
                if selectedAccountID == nil {
                    Text(String(localized: "Account context is required — the default browser session is never used."))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
            }
            TextEditor(text: $text)
                .font(.system(size: 12))
                .frame(minHeight: 110)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5))
            HStack(spacing: 8) {
                Button(String(localized: "Use Template")) {
                    text = PromotionReplyDesk.template(for: interaction.kind)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer()
                if let onSendToAgent {
                    Button(String(localized: "Ask Agent to Draft")) {
                        _ = store.replyInteraction(id: interaction.id, reply: text.isEmpty ? nil : text, status: nil)
                        onSendToAgent(PromotionReplyDesk.draftPrompt(for: interaction))
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            if let result {
                Text(result.message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(result.ok ? Color.secondary : Color.orange)
            }
            HStack(spacing: 8) {
                Spacer()
                Button(String(localized: "Ignore")) {
                    _ = store.replyInteraction(id: interaction.id, reply: nil, status: .ignored,
                                               source: "user")
                    dismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                if interaction.status != .replied {
                    Button(String(localized: "Mark Replied")) {
                        _ = store.replyInteraction(id: interaction.id,
                                                   reply: text.isEmpty ? nil : text,
                                                   status: .replied,
                                                   evidenceKind: .manualMark,
                                                   accountID: selectedAccountID ?? interaction.accountID,
                                                   source: "user")
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(working || !contextAssessment.canMarkReplied)
                    .help(String(localized: "Marks replied locally; this is never a platform verification receipt."))
                    .accessibilityIdentifier("ops.reply.markReplied")
                }
                Button {
                    runFill()
                } label: {
                    if working {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(String(localized: "Open & Fill"))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(working || selectedAccountID == nil
                          || !contextAssessment.canPrepare
                          || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("ops.reply.fill")
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 540, height: 430)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(appAccent)
            VStack(alignment: .leading, spacing: 1) {
                let authorName = interaction.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? String(localized: "Author unknown (search snippet)")
                    : interaction.author
                Text("\(interaction.platform) · \(authorName)")
                    .font(.system(size: 12.5, weight: .semibold))
                Text(interaction.kind.rawValue + (interaction.evidenceKind.map { " · \($0)" } ?? ""))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            if let url = interaction.url ?? interaction.postURL, let link = URL(string: url) {
                Link(destination: link) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func runFill() {
        let reply = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else { return }
        working = true
        result = nil
        // 先保存草稿文本（用户可能在页面上发送后再回来 Mark replied）。
        _ = store.replyInteraction(id: interaction.id, reply: reply, status: nil)
        guard let accountID = selectedAccountID else {
            working = false
            result = PromotionReplyHelper.Result(
                ok: false, message: String(localized: "Select an operations account first."),
                tabURL: "", filled: false, selector: nil, source: "none",
                code: "account-context-required")
            return
        }
        Task { @MainActor in
            let outcome = await PromotionReplyHelper.prepare(
                interaction: interaction, accountID: accountID, text: reply)
            working = false
            if outcome.ok {
                let kind: InteractionEvidenceCore.ReplyEvidence.Kind =
                    outcome.source == "dpp" ? .dppFill : .fallbackFill
                _ = store.recordReplyEvidence(
                    id: interaction.id, kind: kind, accountID: accountID,
                    selector: outcome.selector, uniqueTarget: true, source: outcome.source)
                result = outcome
                // sheet 会挡住页面：填入成功后立即收起，让用户检查并自己按发送。
                dismiss()
            } else {
                result = outcome
            }
        }
    }
}
