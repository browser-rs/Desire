import SwiftUI

/// 会话回收站（v0.9.4 件 2-1）：软删的会话保留 30 天，可恢复或永久删除。
struct ConversationTrashSheet: View {
    @ObservedObject var conversationStore: ConversationStore
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Conversation] = []
    @State private var pendingPurge: Conversation?
    @State private var showPurgeConfirm = false

    var body: some View {
        DesireSheetScaffold(
            icon: "trash",
            title: String(localized: "Trash"),
            width: 620,
            height: 420,
            actions: {
                Button(String(localized: "Empty Trash")) { purgeAll() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(items.isEmpty)
            },
            content: {
                if items.isEmpty {
                    DesireSheetEmptyState(
                        symbol: "trash",
                        title: String(localized: "Trash is empty"))
                } else {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(items) { conv in
                            DesireSectionCard(padding: 10) {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(conv.title)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .lineLimit(1)
                                        Text(subtitle(for: conv))
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(String(localized: "Restore")) {
                                        conversationStore.restore([conv.id])
                                        reload()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    Button(role: .destructive) {
                                        pendingPurge = conv
                                        showPurgeConfirm = true
                                    } label: {
                                        Text(String(localized: "Delete Permanently"))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                }
            }
        )
        .onAppear(perform: reload)
        .alert(String(localized: "Delete Forever?"), isPresented: $showPurgeConfirm) {
            Button(String(localized: "Delete"), role: .destructive) {
                if let conv = pendingPurge {
                    conversationStore.delete([conv.id])
                }
                pendingPurge = nil
                reload()
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingPurge = nil }
        } message: {
            Text("This removes the conversation and its archived turns for good.")
        }
    }

    private func reload() {
        items = conversationStore.trashed()
    }

    private func subtitle(for conv: Conversation) -> String {
        let deleted = conv.deletedAt ?? Date()
        let elapsed = Calendar.current.dateComponents([.day], from: deleted, to: Date()).day ?? 0
        let remaining = max(0, ConversationTrashPolicy.retentionDays - elapsed)
        return String(format: String(localized: "%lld messages · %lld days left"),
                      conv.messages.count, remaining)
    }

    private func purgeAll() {
        conversationStore.delete(Set(items.map(\.id)))
        reload()
    }
}
