import AppKit
import Combine
import os
import SwiftUI
import UniformTypeIdentifiers

/// Sidebar-style list of saved conversations. Supports search and groups
/// entries by recency (Today / Yesterday / This Week / Older).
struct AgentHistoryListView: View {
    @ObservedObject var conversationStore: ConversationStore
    @ObservedObject var sessionStore: AgentSessionStore
    var onSelect: (UUID) -> Void
    var onBack: () -> Void
    /// 跨窗徽标刷新（liveSessions 的变化不经 @Published，2s 轮询足够——
    /// 这是个子页面，不是热路径）。
    @State private var liveTick = false
    @State private var refreshBag = Set<AnyCancellable>()

    @State private var searchText: String = ""
    /// 列表多选（`List(selection:)`，⌘/⇧ 点击原生支持）。选中 1 条 = 打开该会话，
    /// 选中多条 = 进入批量模式（顶部出现操作条）。
    @State private var selection = Set<UUID>()
    /// 显式多选模式（头部「选择」进入）：整行点击 = 勾选/取消，不再打开会话。
    /// 只靠 ⌘-click 没人发现得了批量入口（2026-10-03 用户反馈），这是显式入口。
    @State private var isSelectionMode = false
    /// 正在行内重命名的会话（由滑动/右键触发）。
    @State private var renamingID: UUID?
    /// 防抖后的搜索词:过滤对每条会话每条消息做全文扫描,直接跟键
    /// 会随每次按键全量重扫。结果缓存盒按 (词, 会话数, 更新时间) 失效。
    @State private var debouncedQuery: String = ""
    @State private var searchDebounce: Task<Void, Never>?
    private final class FilterCacheBox {
        var key: String = ""
        var stamp: String = ""
        var out: [Conversation] = []
    }
    @State private var filterCache = FilterCacheBox()
    /// 删除确认改用 SwiftUI alert（v0.7.29）：NSAlert.runModal 在 List 选区
    /// 更新事务里会卡住主循环（用户实测"全选→取消几条→删除→卡死"）。
    @State private var pendingDeleteIDs: Set<UUID> = []
    @State private var showDeleteConfirmation = false
    /// 档案过滤（v0.9.7 件 ②-1）：默认只看当前浏览器档案的会话；可切到全部。
    @State private var showAllProfiles = false
    @State private var showTrash = false
    @State private var showDrafts = false
    /// 会话 JSON 导入失败原因（v0.9.23 ②-2）；非 nil 弹 alert。
    @State private var importError: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            if isSelectionMode || selection.count > 1 {
                batchBar
            } else {
                searchField
            }
            content
        }
        // 与记忆页等兄弟子页同一底色。List 自身还会再画一层背景，必须配
        // `scrollContentBackground(.hidden)`（见 listBody），否则顶部搜索栏与
        // 下方列表之间会出现一条横向色界——看起来"分成了两层"。
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: selection) { _, newValue in
            // 原生语义：单选 = 打开；多选 = 批量模式（不打开）。
            // 显式多选模式下点击只勾选，绝不打开。
            if !isSelectionMode, newValue.count == 1, let id = newValue.first, id != sessionStore.conversationId {
                onSelect(id)
            }
        }
        .onExitCommand {
            // Esc 退出多选模式（重命名态有自己的 onExitCommand，先于这里）。
            if isSelectionMode { exitSelectionMode() }
        }
        .alert(deleteConfirmationTitle, isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                performDelete(pendingDeleteIDs)
            }
            Button("Cancel", role: .cancel) {
                pendingDeleteIDs = []
            }
        } message: {
            Text(deleteConfirmationMessage)
        }
        .sheet(isPresented: $showTrash) {
            ConversationTrashSheet(conversationStore: conversationStore)
        }
        .sheet(isPresented: $showDrafts) {
            AgentConversationDraftsSheet(conversationStore: conversationStore,
                                         sessionStore: sessionStore) { id in
                onSelect(id)
            }
        }
        .alert(String(localized: "Import failed"),
               isPresented: Binding(get: { importError != nil },
                                    set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    private var deleteConfirmationTitle: LocalizedStringKey {
        pendingDeleteIDs.count == 1 ? "Move Conversation to Trash" : "Move Conversations to Trash"
    }

    private var deleteConfirmationMessage: String {
        if pendingDeleteIDs.count == 1, let id = pendingDeleteIDs.first,
           let conv = conversationStore.conversations.first(where: { $0.id == id }) {
            return String(format: String(localized: "Move \"%@\" to Trash? You can restore it within 30 days."),
                          conv.title)
        }
        return String(localized: "Moved conversations stay in Trash for 30 days.")
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 6) {
            HoverIcon(systemName: "chevron.left", action: onBack, help: "Back")
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text("History")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Button { showDrafts = true } label: {
                HStack(spacing: 3) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11, weight: .medium))
                    if draftCount > 0 {
                        Text("\(draftCount)")
                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    }
                }
                .foregroundStyle(draftCount > 0 ? appAccent : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Drafts & queued messages across conversations"))
            .accessibilityIdentifier("agent.drafts.open")
            Button {
                if isSelectionMode {
                    exitSelectionMode()
                } else {
                    isSelectionMode = true
                    selection.removeAll()
                }
            } label: {
                Text(isSelectionMode ? String(localized: "Done") : String(localized: "Select"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isSelectionMode ? appAccent : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(isSelectionMode ? String(localized: "Done") : String(localized: "Select multiple conversations"))
            Text("\(scopedConversations.count)")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            Menu {
                Toggle(String(localized: "All Browser Profiles"), isOn: $showAllProfiles)
            } label: {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(String(localized: "Filter conversations by browser profile"))
            Menu {
                Button(String(localized: "Import Conversation…")) { importConversation() }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(String(localized: "Import a conversation JSON export"))
            Button { showTrash = true } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Trash"))
                .padding(.vertical, 2)
                .background(Capsule().fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.6)
        }
    }

    // MARK: - Search

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField("Search conversations", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .onChange(of: searchText) { _, query in
                    // 300ms 防抖:打字期间不做全量正文扫描。
                    searchDebounce?.cancel()
                    searchDebounce = Task {
                        try? await Task.sleep(for: .seconds(0.3))
                        guard !Task.isCancelled else { return }
                        debouncedQuery = query
                    }
                }
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5)
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Batch bar

    /// 多选时顶部的操作条：批量删除 / 取消选择。删除前统一确认一次。
    /// 显式多选模式 0 条也显示（此时第三钮 = Done 退出）；⌘ 圈出来的
    /// 隐式批量（≥2 条）保持原样（第三钮 = Deselect）。
    private var batchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(appAccent)
            Text("\(selection.count) selected")
                .font(.system(size: 12, weight: .medium))
            Spacer()
            Button {
                // 全选当前列表里的（含分组里的全部）
                selection = Set(filteredGrouped.flatMap { $0.items.map(\.id) })
            } label: {
                Text("Select All").font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Button {
                confirmDelete(ids: selection)
            } label: {
                Text("Delete")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.red.opacity(0.12)))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .disabled(selection.isEmpty)
            .opacity(selection.isEmpty ? 0.4 : 1)

            if isSelectionMode {
                Button {
                    exitSelectionMode()
                } label: {
                    Text("Done").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(appAccent)
            } else {
                Button {
                    selection.removeAll()
                } label: {
                    Text("Deselect").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    private func exitSelectionMode() {
        isSelectionMode = false
        selection.removeAll()
    }

    private func toggleSelection(_ id: UUID) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if scopedConversations.isEmpty {
            emptyState
        } else {
            let grouped = filteredGrouped
            if grouped.isEmpty {
                noMatchState
            } else {
                listBody(grouped: grouped)
                    .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
                        liveTick.toggle()
                    }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5))
                    .frame(width: 48, height: 48)
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 18))
                    .foregroundStyle(.tertiary)
            }
            Text("No conversations yet")
                .font(.system(size: 13, weight: .semibold))
            Text("Start chatting and your history\nwill appear here.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var noMatchState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
            Text("No matching conversations")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    /// 该对话是否正被某个窗口的会话装载（跨窗徽标数据源）。
    private func liveInfo(for conversationID: UUID) -> (window: String, busy: Bool)? {
        _ = liveTick  // 依赖 tick 触发重算
        for entry in AgentScheduler.shared.liveSessions() {
            guard let store = entry.store, store.conversationId == conversationID else { continue }
            let title = entry.windowTitle?.isEmpty == false ? entry.windowTitle! : entry.displayLabel
            return (title, store.isProcessing)
        }
        return nil
    }

    /// "在新窗口打开此会话"：开一个新浏览器窗口，把对话装载进**新窗口的**
    /// 会话（新窗口的 store 注册后按 id 差集找到它）。
    private func openInNewWindow(_ conversationID: UUID) {
        let before = Set(AgentScheduler.shared.liveSessions().map(\.id))
        CommandBus.shared.send(.newWindow)
        Task { @MainActor in
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(200))
                if let fresh = AgentScheduler.shared.liveSessions()
                    .first(where: { !before.contains($0.id) })?.store {
                    fresh.loadConversation(conversationID)
                    return
                }
            }
            Log.agent.warning("openInNewWindow: no new session registered within 4s")
        }
    }

    @ViewBuilder
    private func lineageMenuItems(_ conv: Conversation) -> some View {
        if let summary = ConversationForkCore.summary(
            for: conv.id, in: conversationStore.conversations), summary.isFork {
            if let parent = summary.parent {
                Button(String(localized: "Go to Parent")) { onSelect(parent.id) }
            }
            if summary.siblingCount > 1, let index = summary.siblingIndex {
                Button(String(localized: "Previous Sibling")) {
                    let previous = (index - 1 + summary.siblingCount) % summary.siblingCount
                    onSelect(summary.siblings[previous].id)
                }
                Button(String(localized: "Next Sibling")) {
                    let next = (index + 1) % summary.siblingCount
                    onSelect(summary.siblings[next].id)
                }
            }
            Divider()
        }
    }

    private func confirmDelete(_ conv: Conversation) {
        confirmDelete(ids: [conv.id])
    }

    /// 删除确认（单条与批量共用）。多选时只确认一次。
    private func confirmDelete(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        pendingDeleteIDs = ids
        showDeleteConfirmation = true
    }

    /// 真正执行删除：先退出多选并清空 selection，让 List 处理完选区；
    /// 下一拍再改 store，避免选区失效与分组收缩挤在同一次 diff（SIGTRAP/卡死）。
    private func performDelete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        pendingDeleteIDs = []
        let deleting = ids
        selection.removeAll()
        isSelectionMode = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            conversationStore.trash(deleting)
            sessionStore.handleConversationsDeleted(deleting)
        }
    }

    // MARK: - 会话 JSON 导出 / 导入（v0.9.23 ②-2）

    /// 单条会话导出（含压缩归档）；非阻塞面板，落盘失败才弹错。
    private func exportJSON(_ conv: Conversation) {
        let archived = conversationStore.archivedMessages(for: conv.id)
        let liveIDs = Set(conv.messages.map(\.id))
        let all = archived.filter { !liveIDs.contains($0.id) } + conv.messages
        do {
            let data = try AgentConversationCodec.export(
                title: conv.title,
                model: conv.messages.last(where: { $0.role == .assistant })?.model,
                profileID: conv.profileID,
                messages: all,
                answerVariants: conv.answerVariants)
            let panel = NSSavePanel()
            panel.title = String(localized: "Export Conversation as JSON")
            panel.nameFieldStringValue = "\(conv.title).json"
            panel.allowedContentTypes = [.json]
            panel.begin { response in
                guard response == .OK, let url = panel.url else { return }
                do {
                    try data.write(to: url)
                } catch {
                    importError = error.localizedDescription
                }
            }
        } catch {
            importError = error.localizedDescription
        }
    }

    /// 导入为**新会话**（不覆盖当前），完成后跳到它。
    private func importConversation() {
        guard !sessionStore.isProcessing else {
            importError = String(localized: "Finish or stop the running turn before importing a conversation.")
            return
        }
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Conversation")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let data = try Data(contentsOf: url)
                let id = try sessionStore.importConversationJSON(data)
                onSelect(id)
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    /// 原生 `List`：多选（⌘/⇧ 点击）、行内左右滑动操作、右键菜单、Delete 键删除
    /// 全部由系统提供——此前是 ScrollView + 自绘卡片，这些一个都没有。
    /// 显式多选模式下解绑系统选区（点击由行内手势接管=勾选/取消，
    /// 否则 List 会把 selection 整个替换成被点的那一行），选中态由行首
    /// 勾选圈表达（原生 `List` 的行不许自绘底色/高亮，圆圈是内容不是高亮）。
    private func listBody(grouped: [AgentHistoryGroup]) -> some View {
        List(selection: isSelectionMode ? Binding<Set<UUID>>?.none : $selection) {
            ForEach(grouped) { group in
                Section {
                    ForEach(group.items) { conv in
                        ConversationRow(
                            conversation: conv,
                            isCurrent: conv.id == sessionStore.conversationId,
                            isSelecting: isSelectionMode,
                            isSelected: selection.contains(conv.id),
                            onToggleSelect: { toggleSelection(conv.id) },
                            isRenaming: renamingID == conv.id,
                            onRename: { newTitle in
                                conversationStore.rename(conv.id, to: newTitle)
                                if renamingID == conv.id { renamingID = nil }
                            },
                            onBeginRename: { renamingID = conv.id },
                            onEndRename: { if renamingID == conv.id { renamingID = nil } },
                            liveBadge: liveInfo(for: conv.id),
                            lineage: ConversationForkCore.summary(
                                for: conv.id, in: conversationStore.conversations)
                        )
                        .tag(conv.id)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                confirmDelete(conv)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                renamingID = conv.id
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            .tint(appAccent)
                        }
                        .contextMenu {
                            if isSelectionMode {
                                Button("Delete", role: .destructive) { confirmDelete(conv) }
                            } else {
                                Button("Open") { onSelect(conv.id) }
                                Button("Open in New Window") { openInNewWindow(conv.id) }
                                lineageMenuItems(conv)
                                Button("Rename") { renamingID = conv.id }
                                Button(conv.pinnedAt == nil ? "Pin" : "Unpin") {
                                    conversationStore.setPinned(conv.pinnedAt == nil,
                                                                conversationID: conv.id)
                                }
                                Button(String(localized: "Export JSON…")) { exportJSON(conv) }
                                // 批量入口的第二条路：右键直接以该行为起点进入多选。
                                Button("Select") {
                                    isSelectionMode = true
                                    selection = [conv.id]
                                }
                                Divider()
                                Button("Delete", role: .destructive) { confirmDelete(conv) }
                            }
                        }
                    }
                } header: {
                    Text(group.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                        .padding(.top, 4)
                }
            }
        }
        .listStyle(.inset)
        // 让 List 露出父级底色（否则它自绘的一层背景会与顶部搜索栏形成色界）
        .scrollContentBackground(.hidden)
        .onDeleteCommand {
            // 键盘 Delete：有选中就删选中的，否则删当前高亮的（List 会选中它）
            if !selection.isEmpty { confirmDelete(ids: selection) }
        }
    }

    // MARK: - Grouping / filtering

    private var draftCount: Int {
        AgentConversationDraftCenterCore.summaries(
            from: scopedConversations, profileID: sessionStore.profileID,
            allProfiles: showAllProfiles).count
    }

    private var filteredGrouped: [AgentHistoryGroup] {
        // 搜索词变化 → 重置缓存;会话列表变化(count 或最新 updatedAt)→ 失效。
        let scoped = scopedConversations
        let stamp = "\(scoped.count)-\(scoped.first?.updatedAt.timeIntervalSince1970 ?? 0)-\(showAllProfiles)"
        let key = debouncedQuery
        if filterCache.key != key || filterCache.stamp != stamp {
            let filtered: [Conversation]
            if key.isEmpty {
                filtered = scoped
            } else {
                filtered = scoped.filter { conv in
                    if conv.title.localizedCaseInsensitiveContains(key) { return true }
                    return conv.messages.contains { message in
                        message.content?.localizedCaseInsensitiveContains(key) == true
                    }
                }
            }
            filterCache.out = filtered
            filterCache.key = key
            filterCache.stamp = stamp
        }
        return AgentHistoryBucketing.buckets(filterCache.out)
    }

    /// 当前档案的会话（nil = Default）；「全部」用于迁移/排查。
    private var scopedConversations: [Conversation] {
        guard !showAllProfiles else { return conversationStore.conversations }
        return conversationStore.conversations.filter {
            $0.profileID == sessionStore.profileID
        }
    }
}

// 分组口径在 AgentHistoryBucketing.swift（v0.8.96 件 7 抽成纯逻辑，进 harness）。

// MARK: - Row

private struct ConversationRow: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    let conversation: Conversation
    let isCurrent: Bool
    /// 显式多选模式：行首画勾选圈、整行点击 = 勾选/取消（状态与回调都在父视图）。
    let isSelecting: Bool
    let isSelected: Bool
    let onToggleSelect: () -> Void
    /// 是否处于行内重命名（由滑动/右键/双击触发，状态在父视图里，才能被这些入口设置）。
    let isRenaming: Bool
    let onRename: (String) -> Void
    let onBeginRename: () -> Void
    let onEndRename: () -> Void
    /// 跨窗徽标：该对话正被哪个窗口的会话装载（含运行中状态）——nil = 没有窗口打开它
    var liveBadge: (window: String, busy: Bool)? = nil
    var lineage: ConversationForkCore.LineageSummary? = nil

    @State private var isEditing = false
    @State private var editTitle = ""
    @FocusState private var isEditFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isSelected ? appAccent : Color.secondary)
                    .frame(width: 18, alignment: .center)
                    .padding(.top, 2)
            }
            // 单个 SF Symbol 取代原来的「18×18 圆角小方块 + 9pt 图标」——
            // 那个方块在 macOS 列表里又小又糊，也和系统图标语言不搭。
            Image(systemName: isCurrent ? "bubble.left.fill" : "bubble.left")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isCurrent ? appAccent : Color.secondary)
                .frame(width: 18, alignment: .center)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if isEditing {
                        TextField("Title", text: $editTitle)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, weight: .medium))
                            .focused($isEditFocused)
                            .onSubmit { commitRename() }
                            .onExitCommand { cancelRename() }
                    } else {
                        Text(conversation.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if isCurrent {
                        Text("当前")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(appAccent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(appAccent.opacity(0.14)))
                    }
                    if conversation.pinnedAt != nil {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .help(String(localized: "Pinned"))
                    }
                    if conversation.forkOrigin != nil {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(appAccent)
                            .help(String(localized: "Forked conversation"))
                            .accessibilityIdentifier("agent.conversation.forkBadge")
                    }
                    if let draftSummary = AgentConversationDraftCenterCore.summary(for: conversation) {
                        if draftSummary.hasDraft {
                            Text(String(localized: "Draft"))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(appAccent)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(appAccent.opacity(0.12)))
                                .accessibilityIdentifier("agent.history.draftBadge.\(conversation.id.uuidString)")
                        }
                        if draftSummary.queuedCount > 0 {
                            Text(String(format: String(localized: "%lld queued"), Int64(draftSummary.queuedCount)))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange.opacity(0.12)))
                        }
                    }
                    if let live = liveBadge {
                        HStack(spacing: 3) {
                            if live.busy {
                                Circle().fill(appAccent).frame(width: 5, height: 5)
                            }
                            Text(live.busy ? "运行中 · \(live.window)" : live.window)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                    }
                    Spacer(minLength: 8)
                    // 条数与时间收到右上角：原来塞进副标题、和消息数挤成一行
                    // 10pt tertiary，几乎读不出来。
                    Text(messageCountText)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize()
                    Text(conversation.updatedAt, style: .relative)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .fixedSize()
                }
                if conversation.forkOrigin != nil {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 8.5))
                        if let parent = lineage?.parent {
                            Text(String(format: String(localized: "From: %@"), parent.title))
                        } else {
                            Text(String(localized: "Source conversation unavailable"))
                        }
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                // 内容预览：让列表有"内容感"，不点开也能想起那条说过什么
                if let preview {
                    Text(preview)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        // 显式多选：整行点击 = 勾选/取消（List 选区已解绑，见 listBody；
        // 非多选态不装这个手势，单击仍交给 List 的"选中即打开"语义）。
        .onTapGesture { if isSelecting { onToggleSelect() } }
        // 不在行里自绘底色、也不放 hover 按钮：原生 List 画高亮，
        // 删除走滑动 / 右键 / Delete 键（用户："hover 的删除按钮可以去掉了"）。
        .onDisappear { cancelRename() }
        // nsui gesture for double-click (NSView-style)
        .onLongPressGesture(minimumDuration: .infinity, maximumDistance: .infinity, pressing: { _ in }, perform: {})
        .background(
            DoubleClickHandler { if !isSelecting { onBeginRename() } }
        )
        .onChange(of: isEditFocused) { _, focused in
            if !focused && isEditing { commitRename() }
        }
        .onChange(of: isRenaming) { _, wanted in
            // 滑动/右键/双击都只是把 isRenaming 置真，这里统一进入编辑态。
            if wanted, !isEditing { beginRename() }
        }
    }

    private func beginRename() {
        editTitle = conversation.title
        isEditing = true
        isEditFocused = true
    }

    private func commitRename() {
        guard isEditing else { return }
        isEditing = false
        onEndRename()
        let trimmed = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != conversation.title {
            onRename(trimmed)
        }
    }

    private func cancelRename() {
        isEditing = false
        editTitle = ""
        onEndRename()
    }

    /// 最后一条有内容的消息，作为列表预览（单行截断）。
    private var preview: String? {
        for message in conversation.messages.reversed() {
            guard let text = message.content?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            // 换行会撑破单行截断 → 压成空格；再截长度，避免超长正文参与布局
            return String(text.replacingOccurrences(of: "\n", with: " ").prefix(120))
        }
        return nil
    }

    private var messageCountText: String {
        "\(conversation.messages.count) 条"
    }
}

// MARK: - DoubleClickHandler (NSViewRepresentable)

/// Detects double-click on the hosting view and forwards it to the closure.
fileprivate struct DoubleClickHandler: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> DoubleClickView {
        DoubleClickView(action: action)
    }
    func updateNSView(_ nsView: DoubleClickView, context: Context) {
        nsView.action = action
    }

    final class DoubleClickView: NSView {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { action() }
            super.mouseDown(with: event)
        }
    }
}
