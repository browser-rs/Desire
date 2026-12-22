import SwiftUI

/// 跨会话草稿/排队消息集中管理 Sheet（v0.9.49 A-20）。
struct AgentConversationDraftsSheet: View {
    @ObservedObject var conversationStore: ConversationStore
    @ObservedObject var sessionStore: AgentSessionStore
    var onOpen: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var scope = "all"
    @State private var showAllProfiles = false
    @State private var pendingDiscard: PendingDiscard?
    @State private var notice: String?
    @State private var errorText: String?

    private struct PendingDiscard: Identifiable {
        let id = UUID()
        let conversationID: UUID
        let title: String
        let mode: AgentConversationDraftCenterCore.ClearMode
        let draftCount: Int
        let queuedCount: Int
        var modeRaw: String { mode.rawValue }
    }

    private var rows: [AgentConversationDraftCenterService.SnapshotRow] {
        let all = AgentConversationDraftCenterService.snapshot(
            conversationStore: conversationStore, query: query,
            profileID: sessionStore.profileID, allProfiles: showAllProfiles)
        switch scope {
        case "draft": return all.filter { $0.summary.hasDraft }
        case "queue": return all.filter { $0.summary.queuedCount > 0 }
        default: return all
        }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.pencil",
            title: String(localized: "Drafts & Queued Messages"),
            subtitle: String(localized: "Local unsent drafts and queued messages across conversations. Opening a draft does not send it."),
            width: 660,
            height: 620,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                        TextField(String(localized: "Search drafts…"), text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .accessibilityIdentifier("agent.drafts.search")
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11)).foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                    HStack(spacing: 8) {
                        Picker("", selection: $scope) {
                            Text(String(localized: "All")).tag("all")
                            Text(String(localized: "Draft")).tag("draft")
                            Text(String(localized: "Queued")).tag("queue")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 260)
                        .accessibilityIdentifier("agent.drafts.scope")
                        Spacer()
                        Toggle(String(localized: "All Browser Profiles"), isOn: $showAllProfiles)
                            .toggleStyle(.checkbox)
                            .controlSize(.small)
                    }
                    if let notice {
                        DesireSheetNotice(kind: .success, message: notice)
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            if rows.isEmpty {
                                Text(String(localized: "Drafts you type in any conversation appear here."))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.tertiary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 36)
                                    .accessibilityIdentifier("agent.drafts.empty")
                            } else {
                                ForEach(rows, id: \.summary.conversationID) { row in
                                    rowView(row)
                                }
                            }
                        }
                    }
                }
            },
            footer: { HStack { Spacer() } }
        )
        .accessibilityIdentifier("agent.drafts.sheet")
        .alert(String(localized: "Discard unsent content?"),
               isPresented: Binding(get: { pendingDiscard != nil },
                                    set: { if !$0 { pendingDiscard = nil } })) {
            Button(String(localized: "Discard"), role: .destructive) {
                if let pending = pendingDiscard { performDiscard(pending) }
                pendingDiscard = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingDiscard = nil }
        } message: {
            if let pending = pendingDiscard {
                Text(String(format: String(localized: "Clear %lld draft and %lld queued message(s) from “%@”? Sent messages and archives are kept."),
                            Int64(pending.draftCount), Int64(pending.queuedCount), pending.title))
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: AgentConversationDraftCenterService.SnapshotRow) -> some View {
        let summary = row.summary
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(summary.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                if summary.hasDraft {
                    Text(String(localized: "Draft"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(appAccent)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(appAccent.opacity(0.12)))
                }
                if summary.queuedCount > 0 {
                    Text(String(format: String(localized: "%lld queued"), Int64(summary.queuedCount)))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange.opacity(0.12)))
                }
                if let live = row.live {
                    Text(live.busy ? String(localized: "Open · busy") : String(localized: "Open in \(live.window)"))
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button(String(localized: "Open")) {
                    onOpen(summary.conversationID)
                    dismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("agent.drafts.open.\(summary.conversationID.uuidString)")
                Menu {
                    Button(String(localized: "Discard Draft…")) {
                        pendingDiscard = PendingDiscard(conversationID: summary.conversationID,
                                                        title: summary.title, mode: .draft,
                                                        draftCount: 1, queuedCount: 0)
                    }
                    .disabled(!summary.hasDraft)
                    Button(String(localized: "Discard Queued Messages…")) {
                        pendingDiscard = PendingDiscard(conversationID: summary.conversationID,
                                                        title: summary.title, mode: .queue,
                                                        draftCount: 0, queuedCount: summary.queuedCount)
                    }
                    .disabled(summary.queuedCount == 0)
                    Button(String(localized: "Discard All…")) {
                        pendingDiscard = PendingDiscard(conversationID: summary.conversationID,
                                                        title: summary.title, mode: .all,
                                                        draftCount: summary.hasDraft ? 1 : 0,
                                                        queuedCount: summary.queuedCount)
                    }
                } label: {
                    Text(String(localized: "Discard…"))
                        .font(.system(size: 10.5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(row.live != nil)
                .help(row.live != nil
                      ? String(localized: "Open the conversation to clear its draft or queue.")
                      : String(localized: "Discard unsent content"))
                .accessibilityIdentifier("agent.drafts.discard.\(summary.conversationID.uuidString)")
            }
            if let preview = summary.draftPreview {
                Text(preview)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if !summary.queued.isEmpty {
                Text(summary.queued.map { "↳ " + ($0.textPreview.isEmpty ? String(localized: "(attachment)") : $0.textPreview) }.joined(separator: "  ·  "))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
            HStack(spacing: 8) {
                if summary.draftImageCount > 0 || summary.draftAttachmentCount > 0 {
                    Text(String(format: String(localized: "%lld image(s) · %lld attachment(s)"),
                                Int64(summary.draftImageCount), Int64(summary.draftAttachmentCount)))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Text(summary.updatedAt, style: .relative)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.42)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
        .accessibilityIdentifier("agent.drafts.row.\(summary.conversationID.uuidString)")
    }

    private func performDiscard(_ pending: PendingDiscard) {
        notice = nil
        errorText = nil
        switch AgentConversationDraftCenterService.discard(
            conversationStore: conversationStore, conversationID: pending.conversationID,
            modeRaw: pending.modeRaw, confirm: true) {
        case .success(let cleared):
            let parts: [String] = [
                cleared.draftCleared ? String(localized: "draft cleared") : nil,
                cleared.queuedCleared > 0 ? String(format: String(localized: "%lld queued cleared"), Int64(cleared.queuedCleared)) : nil,
            ].compactMap { $0 }
            notice = parts.joined(separator: " · ")
        case .failure(let failure):
            errorText = failure.errorDescription ?? failure.code
        }
    }

    @Environment(\.appAccent) private var appAccent
}
