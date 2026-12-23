import SwiftUI

/// 独立 Agent 窗口两栏布局的**左侧智能体侧栏**（2026-10-10）。
/// 上半区是目的地导航（任务/技能/记忆/统计/轨迹/能力，带计数徽标），
/// 下半区是会话列表（标题搜索 + 按时间分组的原生 `List`：点行即切换、
/// 右键/Delete 键删除）。多选/重命名/正文级搜索仍走聊天列的历史页
/// （clock 入口），两边不重复造。
struct AgentWindowSidebar: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @Binding var destination: AgentWindowDestination
    @ObservedObject var conversationStore: ConversationStore
    @ObservedObject var sessionStore: AgentSessionStore
    /// 目的地徽标的数据源（任务/技能计数）。
    @ObservedObject private var scheduler = AgentScheduler.shared
    @ObservedObject private var skillStore = SkillStore.shared
    /// 推广徽标 = 待发布草稿数（行动项）。
    @ObservedObject private var promotionStore = PromotionStore.shared
    @ObservedObject private var excerptStore = ExcerptStore.shared
    @ObservedObject private var notifications = ProactiveNotificationStore.shared
    var onNewChat: () -> Void
    /// 从侧栏点会话时把右栏带回聊天列。
    var onActivateChat: () -> Void

    @State private var searchText = ""
    /// 全文搜索状态（v0.9.51 A-22）：250ms 防抖 + generation 丢弃过期结果。
    @State private var searchOutcome: AgentConversationSearchCore.Outcome?
    @State private var searchFailure: AgentConversationSearchCore.Failure?
    @State private var searchDebounceTask: Task<Void, Never>?
    @State private var searchGeneration = 0
    /// 会话多选模式（v0.8.67 用户反馈"批量操作不方便"）：进入后 ⌘/Shift
    /// 点选（List 的 Set selection），头部变批量工具条（全选/删除/完成）。
    @State private var multiSelectMode = false
    @State private var selectedIDs: Set<UUID> = []
    /// 目的地导航（收件箱…摘录库）默认折叠：会话列表上移，不被 10 行导航压到下面。
    @State private var workspaceExpanded = AppPrefs.defaults.bool(
        forKey: "agent.window.workspaceExpanded")

    private var isSearchActive: Bool {
        !AgentConversationSearchCore.cleanQuery(searchText).isEmpty && !multiSelectMode
    }

    var body: some View {
        VStack(spacing: 0) {
            workspaceSection
            Divider().opacity(0.6)
            conversationsHeader
            searchField
            if multiSelectMode {
                if conversationStore.conversations.isEmpty {
                    emptyState
                } else if groups.isEmpty {
                    noMatchState
                } else {
                    conversationList
                }
            } else if isSearchActive {
                searchResultsSection
            } else if conversationStore.conversations.isEmpty {
                emptyState
            } else if groups.isEmpty {
                noMatchState
            } else {
                conversationList
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: multiSelectMode) { _, on in
            searchDebounceTask?.cancel()
            if on {
                searchText = ""
                searchOutcome = nil
                searchFailure = nil
            }
        }
    }

    private var workspaceSection: some View {
        DisclosureGroup(isExpanded: $workspaceExpanded) {
            destinationsSection
        } label: {
            HStack(spacing: 6) {
                Text("Workspace")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let current = currentDestinationSummary {
                    HStack(spacing: 4) {
                        Image(systemName: current.icon)
                            .font(.system(size: 9, weight: .medium))
                        Text(current.label)
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(appAccent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(appAccent.opacity(0.14)))
                }
                Text(verbatim: "\(destinationCount)")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.trailing, 4)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .onChange(of: workspaceExpanded) { _, expanded in
            AppPrefs.defaults.set(expanded, forKey: "agent.window.workspaceExpanded")
        }
    }

    private var destinationCount: Int { 10 }

    private var currentDestinationSummary: (label: String, icon: String)? {
        switch destination {
        case .chat: return nil
        case .inbox: return (String(localized: "Inbox"), "tray")
        case .tasks: return (String(localized: "Tasks"), "clock.badge.checkmark")
        case .skills: return (String(localized: "Skills"), "puzzlepiece.extension")
        case .memory: return (String(localized: "Memory"), "brain.head.profile")
        case .stats: return (String(localized: "Usage"), "chart.bar.xaxis")
        case .trace: return (String(localized: "Trace"),
                             "point.topleft.down.to.point.bottomright.curvepath")
        case .capabilities: return (String(localized: "Capabilities"),
                                    "sparkles.rectangle.stack")
        case .doctor: return (String(localized: "Doctor"), "stethoscope")
        case .promotion: return (String(localized: "Operations"), "megaphone")
        case .excerpts: return (String(localized: "Excerpts"), "text.quote")
        }
    }

    // MARK: - Destinations（智能体区）

    /// 收件箱待办角标：与收件箱页同一份构建逻辑（只数"等你处理"）。
    private var inboxActionCount: Int {
        AgentInbox.actionCount(AgentInbox.build(
            AgentInboxCollector.liveInputs(conversationStore: conversationStore)))
    }

    private var destinationsSection: some View {
        VStack(spacing: 2) {
            destinationRow(.inbox, icon: "tray",
                           label: String(localized: "Inbox"),
                           badge: inboxActionCount == 0 ? nil : "\(inboxActionCount)")
            destinationRow(.tasks, icon: "clock.badge.checkmark",
                           label: String(localized: "Tasks"),
                           badge: scheduler.tasks.isEmpty ? nil : "\(scheduler.tasks.count)")
            destinationRow(.skills, icon: "puzzlepiece.extension",
                           label: String(localized: "Skills"),
                           badge: skillStore.skills.isEmpty ? nil : "\(skillStore.skills.count)")
            destinationRow(.memory, icon: "brain.head.profile",
                           label: String(localized: "Memory"))
            destinationRow(.stats, icon: "chart.bar.xaxis",
                           label: String(localized: "Usage"))
            destinationRow(.trace, icon: "point.topleft.down.to.point.bottomright.curvepath",
                           label: String(localized: "Trace"))
            destinationRow(.capabilities, icon: "sparkles.rectangle.stack",
                           label: String(localized: "Capabilities"))
            destinationRow(.doctor, icon: "stethoscope",
                           label: String(localized: "Doctor"))
            destinationRow(.promotion, icon: "megaphone",
                           label: String(localized: "Operations"),
                           badge: promotionStore.outstandingDraftCount == 0
                               ? nil : "\(promotionStore.outstandingDraftCount)")
            destinationRow(.excerpts, icon: "text.quote",
                           label: String(localized: "Excerpts"),
                           badge: excerptStore.excerpts.isEmpty ? nil : "\(excerptStore.excerpts.count)")
        }
        .padding(.horizontal, 8)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private func destinationRow(
        _ target: AgentWindowDestination,
        icon: String,
        label: String,
        badge: String? = nil
    ) -> some View {
        let isActive = destination == target
        return Button {
            withAnimation(.transitionNormal) {
                destination = target
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isActive ? appAccent : Color.secondary)
                    .frame(width: 16)
                Text(label)
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? appAccent : .primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? appAccent.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Conversations（会话区）

    private var conversationsHeader: some View {
        Group {
            if multiSelectMode {
                multiSelectHeader
            } else {
                normalHeader
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private var normalHeader: some View {
        HStack(spacing: 6) {
            Text("Conversations")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text("\(conversationStore.conversations.count)")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            HoverIcon(systemName: "checkmark.circle",
                      action: { enterMultiSelect() },
                      help: "Select multiple")
        }
    }

    /// 批量工具条：已选计数 + 全选/删除/完成。删除走与单删同一确认弹窗
    /// 语义（NSAlert），删完退出多选。
    private var multiSelectHeader: some View {
        HStack(spacing: 6) {
            Text(String(localized: "\(selectedIDs.count) selected"))
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            HoverIcon(systemName: "checkmark.circle.fill",
                      action: { selectedIDs = Set(groups.flatMap { $0.items.map(\.id) }) },
                      help: "Select all")
            HoverIcon(systemName: "trash",
                      action: { confirmBatchDelete() },
                      help: "Delete selected")
            HoverIcon(systemName: "xmark.circle",
                      action: { exitMultiSelect() },
                      help: "Done")
        }
    }

    private func enterMultiSelect() {
        selectedIDs = []
        multiSelectMode = true
    }

    private func exitMultiSelect() {
        multiSelectMode = false
        selectedIDs = []
    }

    private func confirmBatchDelete() {
        guard !selectedIDs.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Move \(selectedIDs.count) Conversations to Trash")
        alert.informativeText = String(localized: "Moved conversations stay in Trash for 30 days.")
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            let ids = selectedIDs
            conversationStore.trash(ids)
            sessionStore.handleConversationsDeleted(ids)
            exitMultiSelect()
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField("Search conversations", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .disabled(multiSelectMode)
                .onSubmit { activateFirstSearchResult() }
                .onExitCommand {
                    if !searchText.isEmpty { searchText = "" }
                }
                .accessibilityIdentifier("agent.sidebar.search.field")
                .onChange(of: searchText) { _, newValue in
                    guard !multiSelectMode else { return }
                    scheduleSearch(newValue)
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
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .onChange(of: conversationStore.conversations.count) { _, _ in
            guard !multiSelectMode, !searchText.isEmpty else { return }
            scheduleSearch(searchText)
        }
    }

    // MARK: - Full-text search results (v0.9.51 A-22)

    private func scheduleSearch(_ raw: String) {
        searchDebounceTask?.cancel()
        let query = AgentConversationSearchCore.cleanQuery(raw)
        if query.isEmpty {
            searchOutcome = nil
            searchFailure = nil
            return
        }
        if query.count < AgentConversationSearchCore.minQueryChars {
            searchOutcome = nil
            searchFailure = .queryTooShort
            return
        }
        if query.count > AgentConversationSearchCore.maxQueryChars {
            searchOutcome = nil
            searchFailure = .queryTooLong
            return
        }
        searchFailure = nil
        searchGeneration += 1
        let generation = searchGeneration
        searchDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, generation == searchGeneration else { return }
            let result = await AgentConversationSearchService.search(query: query, store: conversationStore)
            guard !Task.isCancelled, generation == searchGeneration else { return }
            switch result {
            case .success(let outcome):
                searchOutcome = outcome
                searchFailure = nil
            case .failure(let failure):
                searchOutcome = nil
                searchFailure = failure
            }
        }
    }

    private func activateFirstSearchResult() {
        guard let outcome = searchOutcome, let first = outcome.results.first else { return }
        if let hit = first.hits.first {
            jumpToSearchHit(first, hit: hit, query: outcome.query)
        } else {
            selectSearchConversation(first)
        }
    }

    private func selectSearchConversation(_ result: AgentConversationSearchCore.ConversationResult) {
        guard let conv = conversationStore.conversation(for: result.conversationID) else { return }
        selectConversation(conv)
    }

    private func jumpToSearchHit(_ result: AgentConversationSearchCore.ConversationResult,
                                 hit: AgentConversationSearchCore.Hit, query: String) {
        guard let conv = conversationStore.conversation(for: result.conversationID) else { return }
        let alreadyCurrent = sessionStore.conversationId == conv.id
        selectConversation(conv)
        guard let messageID = hit.messageID else { return }
        let info: [String: Any] = [
            "conversationID": conv.id.uuidString,
            "messageID": messageID.uuidString,
            "query": query,
        ]
        if alreadyCurrent {
            NotificationCenter.default.post(name: .agentJumpToMessage, object: nil, userInfo: info)
        } else {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 120_000_000)
                NotificationCenter.default.post(name: .agentJumpToMessage, object: nil, userInfo: info)
            }
        }
    }

    @ViewBuilder
    private var searchResultsSection: some View {
        let query = AgentConversationSearchCore.cleanQuery(searchText)
        if query.count < AgentConversationSearchCore.minQueryChars {
            searchHintState(String(localized: "Type at least 2 characters to search conversations."))
        } else if searchFailure == .queryTooLong {
            searchHintState(String(localized: "Search text is too long."))
        } else if let failure = searchFailure {
            searchHintState(failure.code)
        } else if let outcome = searchOutcome {
            if outcome.results.isEmpty {
                searchHintState(String(localized: "No conversations match."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(outcome.results.enumerated()), id: \.element.conversationID) { index, result in
                            VStack(alignment: .leading, spacing: 2) {
                                Button {
                                    selectSearchConversation(result)
                                } label: {
                                    searchResultHeader(result)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("agent.sidebar.search.result.\(index)")
                                ForEach(Array(result.hits.enumerated()), id: \.offset) { hitIndex, hit in
                                    Button {
                                        jumpToSearchHit(result, hit: hit, query: outcome.query)
                                    } label: {
                                        searchHitRow(hit)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("agent.sidebar.search.hit.\(index).\(hitIndex)")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
            }
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 14)
        }
    }

    private func searchHintState(_ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .accessibilityIdentifier("agent.sidebar.search.empty")
    }

    private func searchResultHeader(_ result: AgentConversationSearchCore.ConversationResult) -> some View {
        HStack(spacing: 6) {
            Text(result.title.isEmpty ? String(localized: "Untitled") : result.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            if result.messageHitCount > 0 {
                Text("\(result.messageHitCount)")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(appAccent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(appAccent.opacity(0.14)))
            }
            if result.hits.contains(where: { $0.matchKind == .archive }) {
                Image(systemName: "archivebox")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .help(String(localized: "Archived"))
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
    }

    private func searchHitRow(_ hit: AgentConversationSearchCore.Hit) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: roleIcon(hit.role))
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .frame(width: 12)
            Text(highlightedSnippet(hit.snippet, range: hit.matchRange))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if hit.matchKind == .archive {
                Image(systemName: "archivebox")
                    .font(.system(size: 8.5))
                    .foregroundStyle(.tertiary)
                    .help(String(localized: "Archived"))
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 2)
    }

    private func roleIcon(_ role: String) -> String {
        switch role {
        case "user": return "person"
        case "assistant": return "sparkles"
        case "tool": return "wrench.and.screwdriver"
        default: return "gearshape"
        }
    }

    /// Builds a fresh AttributedString from UTF-16 slices (never mutates an
    /// existing AttributedString with stale ranges).
    private func highlightedSnippet(_ snippet: String, range: Range<Int>?) -> AttributedString {
        let ns = snippet as NSString
        guard let range, range.lowerBound >= 0, range.upperBound <= ns.length,
              range.upperBound > range.lowerBound else {
            return AttributedString(snippet)
        }
        let before = ns.substring(to: range.lowerBound)
        let mid = ns.substring(with: NSRange(location: range.lowerBound, length: range.count))
        let after = ns.substring(from: range.upperBound)
        var out = AttributedString(before)
        var marked = AttributedString(mid)
        marked.font = .system(size: 11, weight: .semibold)
        marked.foregroundColor = appAccent
        out += marked
        out += AttributedString(after)
        return out
    }

    /// 侧栏搜索只按标题过滤（轻量切换器口径）；正文级搜索在历史页。
    private var filtered: [Conversation] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return conversationStore.conversations }
        return conversationStore.conversations.filter {
            $0.title.localizedCaseInsensitiveContains(query)
        }
    }

    private var groups: [AgentHistoryGroup] {
        AgentHistoryBucketing.buckets(filtered)
    }

    /// 原生 `List(selection:)`：选中态直接绑定"当前会话"——点行即切换，
    /// 其他宿主装载了别的会话时高亮也跟着走。行不自绘高亮（系统画）。
    /// `.swipeActions` 在 macOS 的 `.sidebar` 风格 List 上不响应滑动，因此这里
    /// 使用 `.plain` 样式（隐藏行分隔线 + 收紧行边距以保持侧栏观感）来启用系统
    /// 原生 swipe actions：右滑编辑、左滑删除。
    @ViewBuilder
    private var conversationList: some View {
        if multiSelectMode {
            List(selection: $selectedIDs) {
                ForEach(groups) { group in
                    Section(group.title) {
                        ForEach(group.items) { conv in
                            AgentWindowSidebarRow(
                                conversation: conv,
                                isCurrent: conv.id == sessionStore.conversationId,
                                isSelected: selectedIDs.contains(conv.id),
                                lineage: ConversationForkCore.summary(
                                    for: conv.id, in: conversationStore.conversations)
                            )
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                            .tag(conv.id)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    confirmDelete(conv)
                                } label: {
                                    Label(String(localized: "Delete"), systemImage: "trash")
                                }
                                .accessibilityIdentifier("agent.conversation.swipe.delete")
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                Button {
                                    renameConversation(conv)
                                } label: {
                                    Label(String(localized: "Edit"), systemImage: "pencil")
                                }
                                .tint(appAccent)
                                .accessibilityIdentifier("agent.conversation.swipe.edit")
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        } else {
            normalConversationList
        }
    }

    private func selectConversation(_ conv: Conversation) {
        if conv.id != sessionStore.conversationId {
            sessionStore.loadConversation(conv.id)
        }
        onActivateChat()
    }

    /// 选中行背景：与 macOS 侧栏一致的圆角灰底，替代 `.plain` List 自带的全宽亮蓝高亮。
    @ViewBuilder
    private func conversationRowBackground(_ selected: Bool) -> some View {
        if selected {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.10))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
        } else {
            Color.clear
        }
    }

    private var normalConversationList: some View {
        List {
            ForEach(groups) { group in
                Section(group.title) {
                    ForEach(group.items) { conv in
                        let selected = conv.id == sessionStore.conversationId
                        AgentWindowSidebarRow(
                            conversation: conv,
                            isCurrent: selected,
                            lineage: ConversationForkCore.summary(
                                for: conv.id, in: conversationStore.conversations)
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { selectConversation(conv) }
                        .listRowBackground(conversationRowBackground(selected))
                        .listRowSeparator(.hidden)
                        .listSectionSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                confirmDelete(conv)
                            } label: {
                                Label(String(localized: "Delete"), systemImage: "trash")
                            }
                            .accessibilityIdentifier("agent.conversation.swipe.delete")
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button {
                                renameConversation(conv)
                            } label: {
                                Label(String(localized: "Edit"), systemImage: "pencil")
                            }
                            .tint(appAccent)
                            .accessibilityIdentifier("agent.conversation.swipe.edit")
                        }
                        .contextMenu {
                            Button("Open") {
                                sessionStore.loadConversation(conv.id)
                                onActivateChat()
                            }
                            lineageMenuItems(for: conv)
                            Button("Rename") { renameConversation(conv) }
                            Divider()
                            Button("Delete", role: .destructive) { confirmDelete(conv) }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .onDeleteCommand {
            // 键盘 Delete：删当前会话（与历史页同款确认弹窗）。
            if let id = sessionStore.conversationId,
               let conv = conversationStore.conversations.first(where: { $0.id == id }) {
                confirmDelete(conv)
            }
        }
    }

    @ViewBuilder
    private func lineageMenuItems(for conv: Conversation) -> some View {
        if let summary = ConversationForkCore.summary(
            for: conv.id, in: conversationStore.conversations), summary.isFork {
            if let parent = summary.parent {
                Button(String(localized: "Go to Parent")) {
                    sessionStore.loadConversation(parent.id)
                    onActivateChat()
                }
            }
            if summary.siblingCount > 1, let index = summary.siblingIndex {
                Button(String(localized: "Previous Sibling")) {
                    let previous = (index - 1 + summary.siblingCount) % summary.siblingCount
                    sessionStore.loadConversation(summary.siblings[previous].id)
                    onActivateChat()
                }
                Button(String(localized: "Next Sibling")) {
                    let next = (index + 1) % summary.siblingCount
                    sessionStore.loadConversation(summary.siblings[next].id)
                    onActivateChat()
                }
            }
            if summary.parent != nil || summary.siblingCount > 1 {
                Divider()
            }
        }
    }

    private func confirmDelete(_ conv: Conversation) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Move Conversation to Trash")
        alert.informativeText = "Move \"\(conv.title)\" to Trash? You can restore it within 30 days."
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            conversationStore.trash([conv.id])
            // 删的是面板正在显示的会话 → 面板重置回空态（防止残留下回合写回复活）。
            sessionStore.handleConversationsDeleted([conv.id])
        }
    }

    /// 侧栏重命名（右键）：带输入框的系统弹窗，与历史页行内编辑同一 API
    /// （conversationStore.rename）。
    private func renameConversation(_ conv: Conversation) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = conv.title
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                conversationStore.rename(conv.id, to: trimmed)
            }
        }
    }

    // MARK: - Empty states

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 20))
                .foregroundStyle(.tertiary)
            Text("No conversations yet")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noMatchState: some View {
        VStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18))
                .foregroundStyle(.tertiary)
            Text("No matching conversations")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Row

/// 侧栏行：标题 + 条数/相对时间两行紧凑布局。选中高亮由系统 List 画，
/// 行内不自绘底色（原生列表行禁令）。
private struct AgentWindowSidebarRow: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    let conversation: Conversation
    let isCurrent: Bool
    /// 行处于 List 选中态（蓝底）时，文字/图标统一用高对比白色，
    /// 避免强调色图标和编辑按钮背景被选中底色吃掉。
    var isSelected: Bool = false
    var lineage: ConversationForkCore.LineageSummary? = nil

    private var iconStyle: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(Color.white) }
        return AnyShapeStyle(isCurrent ? appAccent : Color.secondary)
    }

    private var titleStyle: AnyShapeStyle {
        isSelected ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.primary)
    }

    private var metaStyle: AnyShapeStyle {
        isSelected ? AnyShapeStyle(Color.white.opacity(0.86)) : AnyShapeStyle(.tertiary)
    }

    private var lineageStyle: AnyShapeStyle {
        isSelected ? AnyShapeStyle(Color.white.opacity(0.82)) : AnyShapeStyle(Color.secondary)
    }

    private var forkStyle: AnyShapeStyle {
        isSelected ? AnyShapeStyle(Color.white) : AnyShapeStyle(appAccent)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isCurrent ? "bubble.left.fill" : "bubble.left")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(iconStyle)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(conversation.title)
                        .font(.system(size: 12.5, weight: isCurrent ? .semibold : .medium))
                        .foregroundStyle(titleStyle)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if conversation.forkOrigin != nil {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(forkStyle)
                            .help(String(localized: "Forked conversation"))
                            .accessibilityIdentifier("agent.conversation.forkBadge")
                    }
                }
                if conversation.forkOrigin != nil {
                    HStack(spacing: 4) {
                        if let parent = lineage?.parent {
                            Text(String(format: String(localized: "From: %@"), parent.title))
                        } else {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 8))
                            Text(String(localized: "Source conversation unavailable"))
                        }
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(lineageStyle)
                    .lineLimit(1)
                }
                HStack(spacing: 4) {
                    Text("\(conversation.messages.count) 条")
                    Text(verbatim: "·")
                    TimelineView(.periodic(from: Date(), by: 1)) { context in
                        Text(verbatim: AgentRelativeTimeCore.compact(
                            conversation.updatedAt, relativeTo: context.date))
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(metaStyle)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
