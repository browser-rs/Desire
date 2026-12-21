import SwiftUI

/// 排队消息条：逐条列出回合进行中排队待发的消息，支持就地编辑、立即执行、
/// 删除与清空。只负责渲染与本地编辑态，所有变更走回调（不直接持有 Store）。
struct AgentQueuedMessagesStrip: View {
    let items: [AgentSessionStore.QueuedMessage]
    let isProcessing: Bool
    let onRunNow: (UUID) -> Void
    let onRemove: (UUID) -> Void
    let onUpdate: (UUID, String) -> Void
    let onClearAll: () -> Void

    @State private var editingID: UUID?
    @State private var draft = ""
    @FocusState private var editorFocused: Bool

    /// 列表高度按条数估算并封顶，超出后在条内滚动，避免挤掉消息区和输入框。
    private var listHeight: CGFloat {
        let rows = CGFloat(max(items.count, 1)) * 27 + 6 + (editingID == nil ? 0 : 28)
        return min(rows, 168)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "hourglass")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Text("\(items.count) queued")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button {
                    if editingID != nil { cancelEditing() }
                    onClearAll()
                } label: {
                    Text("Clear all")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear queued messages")
                .accessibilityIdentifier("agent.queue.clear")
            }
            ScrollView(.vertical, showsIndicators: items.count > 4) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        row(item, index: index)
                    }
                }
            }
            .frame(height: listHeight)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .accessibilityIdentifier("agent.queue.strip")
        .onChange(of: items.map(\.id)) { _, ids in
            if let editingID, !ids.contains(editingID) {
                self.editingID = nil
                draft = ""
            }
        }
    }

    @ViewBuilder
    private func row(_ item: AgentSessionStore.QueuedMessage, index: Int) -> some View {
        if editingID == item.id {
            HStack(alignment: .top, spacing: 6) {
                Text("\(index + 1)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .frame(width: 12, alignment: .trailing)
                    .padding(.top, 4)
                TextField("", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .lineLimit(1...3)
                    .focused($editorFocused)
                    .onSubmit { saveEditing(item) }
                    .accessibilityIdentifier("agent.queue.field.\(item.id.uuidString)")
                Button(String(localized: "Save")) { saveEditing(item) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!canSave(item))
                    .accessibilityIdentifier("agent.queue.save.\(item.id.uuidString)")
                Button(String(localized: "Cancel")) { cancelEditing() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("agent.queue.cancel.\(item.id.uuidString)")
            }
        } else {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                badges(item)
                Text(item.text)
                    .font(.system(size: 11))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .help(item.text)
                    .accessibilityIdentifier("agent.queue.text.\(item.id.uuidString)")
                Spacer(minLength: 0)
                Button {
                    beginEditing(item)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(String(localized: "Edit queued message"))
                .accessibilityIdentifier("agent.queue.edit.\(item.id.uuidString)")
                Button {
                    onRunNow(item.id)
                } label: {
                    Image(systemName: "play.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.tint)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("立即执行（取消当前回合并优先运行这条）")
                .disabled(!isProcessing)
                .accessibilityIdentifier("agent.queue.run.\(item.id.uuidString)")
                Button {
                    if editingID == item.id { cancelEditing() }
                    onRemove(item.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Remove from queue")
                .accessibilityIdentifier("agent.queue.remove.\(item.id.uuidString)")
            }
            .frame(minHeight: 24)
        }
    }

    @ViewBuilder
    private func badges(_ item: AgentSessionStore.QueuedMessage) -> some View {
        if item.quote != nil || !(item.images ?? []).isEmpty || !item.attachments.isEmpty {
            HStack(spacing: 3) {
                if item.quote != nil {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .help(String(localized: "Quote"))
                }
                if let images = item.images, !images.isEmpty {
                    HStack(spacing: 1) {
                        Image(systemName: "photo")
                        Text("\(images.count)")
                    }
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                }
                if !item.attachments.isEmpty {
                    HStack(spacing: 1) {
                        Image(systemName: "paperclip")
                        Text("\(item.attachments.count)")
                    }
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func canSave(_ item: AgentSessionStore.QueuedMessage) -> Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(item.images ?? []).isEmpty
            || !item.attachments.isEmpty
    }

    private func beginEditing(_ item: AgentSessionStore.QueuedMessage) {
        editingID = item.id
        draft = item.text
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            editorFocused = true
        }
    }

    private func saveEditing(_ item: AgentSessionStore.QueuedMessage) {
        guard canSave(item) else { return }
        onUpdate(item.id, draft.trimmingCharacters(in: .whitespacesAndNewlines))
        editingID = nil
        draft = ""
        editorFocused = false
    }

    private func cancelEditing() {
        editingID = nil
        draft = ""
        editorFocused = false
    }
}
