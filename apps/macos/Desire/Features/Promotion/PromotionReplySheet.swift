import SwiftUI

/// 回复台（v0.8.3）：拟稿 → 打开页面并**只填入** → 用户自己按发送 →
/// Mark replied。绝不自动发送。
struct PromotionReplySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = PromotionStore.shared
    @ObservedObject private var replyTemplates = PromotionReplyTemplateStore.shared
    let interaction: PromotionInteraction
    var onSendToAgent: ((String) -> Void)? = nil

    @State private var text: String
    @State private var result: PromotionReplyHelper.Result?
    @State private var working = false
    @State private var selectedAccountID: UUID?
    @State private var showTemplateManager = false
    @State private var templatePreview: TemplatePreview?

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
        let authorName = interaction.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(localized: "Author unknown (search snippet)")
            : interaction.author
        DesireSheetScaffold(
            icon: "bubble.left.and.bubble.right",
            title: "\(interaction.platform) · \(authorName)",
            subtitle: interaction.kind.rawValue + (interaction.evidenceKind.map { " · \($0)" } ?? ""),
            width: 540,
            height: templatePreview == nil ? 520 : 650,
            scrollsContent: false,
            actions: {
                if let url = interaction.url ?? interaction.postURL, let link = URL(string: url) {
                    Link(destination: link) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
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
                    HStack(spacing: 8) {
                        templateMenu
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
                    if templatePreview != nil {
                        templatePreviewPane
                    }
                    TextEditor(text: $text)
                        .font(.system(size: 12))
                        .frame(minHeight: 110)
                        .overlay(RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5))
                    if let result {
                        Text(result.message)
                            .font(.system(size: 10.5))
                            .foregroundStyle(result.ok ? Color.secondary : Color.orange)
                    }
                }
            },
            footer: {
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
        )
        .sheet(isPresented: $showTemplateManager) {
            PromotionReplyTemplateSheet()
        }
    }

    private var hasDraft: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var templateMenu: some View {
        Menu {
            Section {
                ForEach(PromotionReplyTemplateLabels.kinds, id: \.self) { kind in
                    Button(PromotionReplyTemplateLabels.kind(kind)) {
                        templatePreview = nil
                        text = PromotionReplyDesk.template(for: kind)
                    }
                    .accessibilityIdentifier("ops.reply.template.builtin.\(kind.rawValue)")
                }
            } header: {
                Text(String(localized: "Built-in"))
            }
            if !replyTemplates.templates.isEmpty {
                Divider()
                ForEach(replyTemplates.templates, id: \.id) { template in
                    Button(template.name) {
                        prepareTemplatePreview(template)
                    }
                    .accessibilityIdentifier("ops.reply.template.\(template.id.uuidString)")
                }
            }
            Divider()
            Button(String(localized: "Manage Templates…")) {
                templatePreview = nil
                showTemplateManager = true
            }
            .accessibilityIdentifier("ops.reply.manageTemplates")
        } label: {
            HStack(spacing: 4) {
                Text(String(localized: "Use Template"))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityIdentifier("ops.reply.templateMenu")
    }

    @ViewBuilder
    private var templatePreviewPane: some View {
        if let preview = templatePreview {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(String(localized: "Preview"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(preview.name)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                ScrollView {
                    Text(preview.render.text.isEmpty ? "—" : preview.render.text)
                        .font(.system(size: 11))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 78)
                if !preview.render.unknown.isEmpty {
                    Text(String(format: String(localized: "Unknown placeholders: %@"),
                                preview.render.unknown.joined(separator: ", ")))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
                if !preview.render.missing.isEmpty {
                    Text(String(format: String(localized: "Missing values: %@"),
                                preview.render.missing.joined(separator: ", ")))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                }
                if !preview.render.truncated.isEmpty {
                    Text(String(format: String(localized: "Truncated values: %@"),
                                preview.render.truncated.joined(separator: ", ")))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    Button(hasDraft
                           ? String(localized: "Replace Draft")
                           : String(localized: "Use in Reply")) {
                        text = preview.render.text
                        templatePreview = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.reply.template.preview.use")
                    Button(String(localized: "Cancel")) {
                        templatePreview = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.reply.template.preview.cancel")
                    Spacer(minLength: 0)
                }
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
            .accessibilityIdentifier("ops.reply.template.preview")
        }
    }

    private func prepareTemplatePreview(_ template: PromotionReplyTemplateCore.Template) {
        let accountID = selectedAccountID ?? interaction.accountID
        let context = PromotionReplyTemplateService.context(
            for: interaction, accountID: accountID, channel: template.channel)
        let rendered = PromotionReplyTemplateCore.render(body: template.body, context: context)
        templatePreview = TemplatePreview(templateID: template.id,
                                          name: template.name, render: rendered)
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

/// 回复台里待确认的自定义模板预演（不写草稿，直到用户点 Use in Reply / Replace Draft）。
private struct TemplatePreview: Equatable {
    let templateID: UUID
    let name: String
    let render: PromotionReplyTemplateCore.RenderResult
}
