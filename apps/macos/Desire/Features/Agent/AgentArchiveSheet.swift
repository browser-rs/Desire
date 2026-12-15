import AppKit
import SwiftUI

/// 归档回合浏览/恢复面板（v0.9.27 ②-1）：显示当前会话被压缩挪进伴生归档的
/// 早期轮次，可搜索、复制、恢复回当前会话（先备份）或清空（保留备份）。
/// 数据与恢复动作由调用方注入（预览快照用夹具，不读真实磁盘）。
struct AgentArchiveSheet: View {
    let conversationTitle: String
    let onRestore: () -> Result<Int, ArchiveRestoreError>
    let onClear: () -> Result<Int, ArchiveRestoreError>

    @Environment(\.dismiss) private var dismiss
    @State private var messages: [AgentMessage]
    @State private var query = ""
    @State private var errorText: String?
    @State private var noticeText: String?
    @State private var confirmRestore = false
    @State private var confirmClear = false

    init(conversationTitle: String = "",
         initialMessages: [AgentMessage],
         onRestore: @escaping () -> Result<Int, ArchiveRestoreError> = { .failure(.noArchive) },
         onClear: @escaping () -> Result<Int, ArchiveRestoreError> = { .failure(.noArchive) }) {
        self.conversationTitle = conversationTitle
        self.onRestore = onRestore
        self.onClear = onClear
        _messages = State(initialValue: initialMessages)
    }

    private var stats: AgentArchiveCore.Stats {
        AgentArchiveCore.stats(messages)
    }

    private var filtered: [AgentMessage] {
        AgentArchiveCore.filter(messages, query: query)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            searchBar
            if let noticeText {
                banner(noticeText, icon: "checkmark.circle", color: .green)
            }
            if let errorText {
                banner(errorText, icon: "exclamationmark.triangle", color: .orange)
            }
            Divider()
            content
            Divider()
            footer
        }
        .frame(minWidth: 520, minHeight: 420)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("agent.archive.sheet")
        .alert(String(localized: "Restore archived turns?"), isPresented: $confirmRestore) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Restore")) { restore() }
        } message: {
            Text(String(localized: "A backup of the archive file (.archive.json.bak) is written first, then archived turns move into the current conversation and the archive is removed."))
        }
        .alert(String(localized: "Clear archived turns?"), isPresented: $confirmClear) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(String(localized: "Clear Archive"), role: .destructive) { clearArchive() }
        } message: {
            Text(String(localized: "The archive is backed up to .archive.json.bak and then removed from this conversation."))
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "archivebox")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "Archived Turns"))
                    .font(.headline)
                if !conversationTitle.isEmpty {
                    Text(conversationTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 10) {
                    statChip(String(localized: "\(stats.total) total"))
                    statChip(String(localized: "\(stats.user) user"))
                    statChip(String(localized: "\(stats.assistant) assistant"))
                    statChip(String(localized: "\(stats.tool) tool"))
                }
            }
            Spacer(minLength: 0)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Close"))
            .accessibilityIdentifier("agent.archive.close")
        }
        .padding(14)
    }

    private func statChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField(String(localized: "Search archived turns"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityIdentifier("agent.archive.search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("agent.archive.search.clear")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func banner(_ text: String, icon: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(color.opacity(0.08))
    }

    @ViewBuilder
    private var content: some View {
        if messages.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "archivebox")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.tertiary)
                Text(String(localized: "No archived turns for this conversation"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Older turns land here when the context is compacted."))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filtered.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(.tertiary)
                Text(String(localized: "No matches"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { offset, message in
                        row(message, offset: offset)
                    }
                }
                .padding(14)
            }
        }
    }

    private func row(_ message: AgentMessage, offset: Int) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(roleLabel(message.role))
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(message.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    if let toolName = message.toolName, !toolName.isEmpty {
                        Text(toolName)
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                let text = AgentArchiveCore.messageText(message)
                if !text.isEmpty {
                    Text(AgentArchiveCore.preview(text, maxChars: 400))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary)
                        .lineLimit(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let reasoning = message.reasoning,
                   !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    DisclosureGroup(String(localized: "Reasoning")) {
                        Text(AgentArchiveCore.preview(reasoning, maxChars: 1200))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
                if let calls = message.toolCalls, !calls.isEmpty {
                    DisclosureGroup(String(localized: "Tool calls")) {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(calls.enumerated()), id: \.offset) { _, call in
                                Text("\(call.function.name)(\(call.function.arguments))")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .accessibilityIdentifier("agent.archive.row.\(offset)")
    }

    private func roleLabel(_ role: AgentMessageRole) -> String {
        switch role {
        case .user: String(localized: "User")
        case .assistant: String(localized: "Assistant")
        case .tool: String(localized: "Tool")
        case .system: String(localized: "System")
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                 ? String(localized: "\(messages.count) archived entries")
                 : String(localized: "\(filtered.count) of \(messages.count) archived entries"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button(String(localized: "Copy All")) { copyAll() }
                .disabled(messages.isEmpty)
                .accessibilityIdentifier("agent.archive.copy")
            Button(String(localized: "Clear Archive…")) { confirmClear = true }
                .disabled(messages.isEmpty)
                .accessibilityIdentifier("agent.archive.clear")
            Button(String(localized: "Restore to Conversation…")) { confirmRestore = true }
                .buttonStyle(.borderedProminent)
                .disabled(messages.isEmpty)
                .accessibilityIdentifier("agent.archive.restore")
        }
        .padding(12)
    }

    private func copyAll() {
        let all = messages.map { "[\($0.role.rawValue)] \(AgentArchiveCore.messageText($0))" }
            .joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(all, forType: .string)
        errorText = nil
        noticeText = String(localized: "Copied archived turns to the clipboard.")
    }

    private func restore() {
        switch onRestore() {
        case .success(let count):
            messages = []
            errorText = nil
            noticeText = String(localized: "Restored \(count) archived entries to the conversation.")
        case .failure(let error):
            errorText = error.errorDescription ?? String(localized: "Restore failed")
            noticeText = nil
        }
    }

    private func clearArchive() {
        switch onClear() {
        case .success(let count):
            messages = []
            errorText = nil
            noticeText = String(localized: "Cleared \(count) archived entries; backup kept at .archive.json.bak.")
        case .failure(let error):
            errorText = error.errorDescription ?? String(localized: "Clear failed")
            noticeText = nil
        }
    }
}
