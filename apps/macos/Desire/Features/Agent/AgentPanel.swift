import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Composition root for the AI Assistant side panel. Renders the
/// header, message list / empty state, quick-action strip, and input
/// bar. The history view takes over the body when toggled.
///
/// This view always fills its container's available height — the host
/// (sidebar GeometryReader or floating NSPanel) controls the overall
/// height, and AgentPanel fills that space.
struct AgentPanel: View {
    /// fork 完成提示（v0.8.20 会话分支）。
    @State private var forkNote: String?

    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var crewStore = AgentCrewStore.shared
    @ObservedObject var store: AgentSessionStore
    @ObservedObject var conversationStore: ConversationStore
    @ObservedObject private var draftInbox = AgentDraftInbox.shared
    /// 技能候选收件箱（v0.8.76 批 4）：本会话产生的技能修正建议在面板里当场提示。
    @ObservedObject private var skillCandidates = SkillCandidateStore.shared

    @State private var inputText = ""
    /// 待发送的消息引用（v0.9.22 ②-2）：气泡上的「引用」写入，输入框上方显示芯片。
    @State private var quotedMessage: QuotedMessage?
    /// `@` 引用的标签页（v0.8.22）：发送时读正文注入系统备注。
    @State private var pendingTabRefs: [AgentTabReference] = []
    /// 输入草稿保存防抖（v0.9.48 A-19）。
    @State private var draftSaveTask: Task<Void, Never>?
    @State private var showTrace = false
    @State private var showCostDetails = false

    /// 成本 chip 文案：token 常显；金额只在全部可定价时显示（`AgentUsage` 口径）。
    private var costChipText: String {
        let usage = store.conversationUsage
        let tokens = AgentUsage.formatTokens(usage.totalTokens)
        let summary = AgentCostPresentationCore.summary(for: usage)
        switch summary.state {
        case .known:
            if let total = summary.formattedTotal { return "\(tokens) · \(total)" }
            return tokens
        case .partial:
            let known = summary.formattedKnown.map { " \($0)" } ?? ""
            return "\(tokens) · " + String(localized: "Partial pricing") + known
        case .unknown:
            return "\(tokens) · " + String(localized: "Price not set")
        }
    }

    /// 发送前预演：token 常显；金额只在输入单价已知时显示（只估输入）。
    private func preflightText(_ estimate: CostPreflightCore.Estimate) -> String {
        let tokens = AgentUsage.formatTokens(estimate.promptTokens)
        if let usd = estimate.inputUSD {
            return "≈ \(tokens) in · \(AgentUsage.formatUSD(usd))"
        }
        return "≈ \(tokens) in"
    }

    /// 多步任务区间：token 常显，金额只在价目已知时显示。
    private func adHocForecastText(_ forecast: AdHocCostForecastCore.Forecast) -> String {
        let low = AgentUsage.formatTokens(forecast.promptTokensLow)
        let high = AgentUsage.formatTokens(forecast.promptTokensHigh)
        let tokens = String(localized: "≈ \(low)–\(high) in · \(forecast.steps) steps")
        if let lowUSD = forecast.usdLow, let highUSD = forecast.usdHigh {
            return tokens + String(localized:
                " · \(AgentUsage.formatUSD(lowUSD))–\(AgentUsage.formatUSD(highUSD))")
        }
        return tokens
    }
    @State private var showStats = false
    /// 输入历史翻阅位置（nil = 不在翻阅）。历史本身在 store 里、按对话保存。
    @State private var historyIndex: Int?
    /// 上一次的文本变化来自历史回填（据此区分"用户手打" → 退出翻阅）。
    @State private var recalledFromHistory = false
    @State private var showHistory = false
    /// 归档回合面板（v0.9.27 ②-1）。
    @State private var showArchive = false
    // 从会话提炼技能（v0.7.22 旗舰）：跑一次旁路调用 → 编辑器预填草稿。
    @State private var distillRunning = false
    @State private var distillDraft: SkillDistill.Draft?
    @State private var showDistillEditor = false
    @State private var distillError: String?

    // 会话内查找（v0.7.21）：⌘F 打开；命中消息高亮 + 滚动定位。
    @State private var showFind = false
    @State private var findText = ""
    /// 查找 2.1（v0.9.25 ②-2）：正则 / 全词 / 大小写 / 字段筛选。
    @State private var findRegex = false
    @State private var findWholeWord = false
    @State private var findCaseSensitive = false
    @State private var findField: AgentMessageSearch.Hit.Field? = nil
    @State private var findError: String? = nil
    @State private var findMatches: [UUID] = []
    /// 归档回合里的命中（v0.9.2 件 4）：只展示预览，不参与滚动定位。
    @State private var archivedFindHits: [AgentMessage] = []
    @State private var findHitList: [AgentMessageSearch.Hit] = []
    @State private var archivedFindHitList: [AgentMessageSearch.Hit] = []
    @State private var findIndex = 0
    /// 集中搜索的"跳到命中轮"（v0.8.6）：载入会话后滚动到该消息并开查找框。
    @State private var pendingJumpMessageID: UUID?
    @State private var scrollProxy: ScrollViewProxy?
    @FocusState private var isFindFieldFocused: Bool
    @State private var showCapabilities = false
    @State private var showMemory = false
    /// 白板开关（由宿主窗口注入——面板不持有窗口对象）。
    var onToggleWhiteboard: (() -> Void)? = nil
    /// 悬浮球开关（同上）。
    var onToggleBall: (() -> Void)? = nil
    /// 两栏布局（独立 Agent 窗口）：侧栏开关回调与显隐状态。浏览器内嵌的
    /// 窄栏宿主不传（nil = 单栏，头部不出现开关）。
    /// 独立窗口两栏模式：历史/能力/轨迹/统计/记忆的导航入口已上移到侧栏
    /// 的"智能体"区，头部不再重复这排按钮（白板/悬浮球/新对话/清空保留——
    /// 它们是动作不是导航）。浏览器内嵌面板不受影响（默认 false）。
    var hidesHeaderNavigation: Bool = false
    /// 由原生 NavigationSplitView 托管的窗口（独立工作台 / 浏览器 toolbar 窗口）：
    /// 不画自绘 AgentHeaderView，改把标题/动作放进系统 toolbar；聊天区内容不变。
    /// 浏览器内嵌侧栏保持 false（没有 window toolbar，沿用原 header）。
    var usesNativeToolbar: Bool = false
    /// 多 Agent 人设名册：原生 toolbar 标题/切换菜单用。
    @ObservedObject private var roster = AgentRosterStore.shared
    @ObservedObject private var memory = AgentMemoryStore.shared
    /// Context Packs（v0.9.8 件 ③-1）。
    @ObservedObject private var contextPacks = ContextPackStore.shared
    @State private var showPackNamePrompt = false
    @State private var packNameDraft = ""
    /// Image attachments (JPEG data URIs) awaiting the next send.
    @State private var pendingImages: [String] = []
    /// 待发文件附件（v0.9.19 ②-1）：抽取出的文本，随消息走。
    @State private var pendingAttachments: [AttachmentCore.Attachment] = []
    /// 编辑重发（v0.8.31）：正在编辑的用户消息 id（nil = 非编辑态）。
    @State private var editingMessageID: UUID?
    /// 多候选对比 sheet（v0.9.23 ②-1）。
    @State private var variantCompare: VariantCompareRequest?
    @State private var isDroppingImage = false
    @ObservedObject private var planStore = AgentPlanStore.shared
    @ObservedObject private var recorder = WindowRecorder.shared
    @ObservedObject var promptCenter: UserPromptCenter
    /// 全局提问中心（askUser 已 per-session 化，但**系统命令协商、桥 /agent/prompt、
    /// 远程提问卡**仍走 shared 单例——面板双通道渲染，任何一条提问都可可见）。
    @ObservedObject var sharedPromptCenter = UserPromptCenter.shared
    /// True while the message list viewport sits at the bottom — gates the
    /// streaming auto-follow so reading older messages isn't interrupted.
    @State private var isPinnedToBottom = true
    /// 用户此刻是否在**自己滚动**（拖拽/惯性）。贴底状态只在它为真时才由几何变化
    /// 改写：内容增长同样会触发 `onScrollGeometryChange`，把它当成"用户上滑了"
    /// 会在输出到一半时停掉跟随（见下面两处的注释）。
    @State private var isUserScrolling = false
    /// 折叠的回合（按轮首消息 id）；默认展开，点折叠条收起/展开。
    @State private var collapsedTurnIDs: Set<UUID> = []
    /// 消息条当前点选的回合（短暂显示预览卡）。
    @State private var outlineSelectedTurnID: UUID?
    /// 消息区宽度（用于把消息条对齐到居中内容列的左侧）。
    @State private var messageViewportWidth: CGFloat = 0
    @StateObject private var voiceManager = VoiceInputManager()
    @FocusState private var isInputFocused: Bool

    /// 会话内容的统一宽度上限（消息、快捷按钮、输入框同一列，居中）。
    /// 面板可拖到 1200 宽，不给上限时满行文字很难扫读——但**所有内容行必须用同一个
    /// 值**，否则会出现"上面一列窄、下面输入框通栏"的错位感（用户实测反馈）。
    /// v0.8.67 起参数化：浏览器内嵌面板维持 960（默认）；独立 Agent 窗口可拖
    /// 很宽，传 nil 完全放开（用户反馈"固定了最大宽度…独立窗口了…需要放开"）。
    var contentMaxWidth: CGFloat? = AgentPanel.defaultContentMaxWidth

    static let defaultContentMaxWidth: CGFloat = 960

    /// 对比 sheet 的目标轮（v0.9.23 ②-1）：user message id + 是否最后一轮
    ///（只有最后一轮能「再生成」）。
    private struct VariantCompareRequest: Identifiable {
        let id = UUID()
        let userMessage: UUID
        let isLastTurn: Bool
    }

    /// Memo box for the per-render derived collections (tool result lookup
    /// + tool-call chip ids). Rebuilt only when the message count, the tail
    /// message id, or the tail's tool-call count changes — streaming text
    /// deltas mutate none of them, so the full-list scans are skipped on
    /// every token flush. Class box on purpose: mutating its fields inside
    /// `body` is not a @State write, so it can't trip SwiftUI's
    /// "modifying state during view update".
    private final class DerivedBox {        var count = -1
        var tailID: UUID?
        var tailCalls = -1
        var results: [String: String] = [:]
        var chips: Set<String> = []
        /// toolCallId → 耗时（毫秒），工具卡片上直接显示。
        var durations: [String: Double] = [:]
        /// 按轮分组的大纲（折叠条 / 消息条共用；随消息增删重建）。
        var turns: [AgentConversationTurn] = []
    }
    @State private var derived = DerivedBox()

    @ViewBuilder
    var body: some View {
        if usesNativeToolbar {
            panelBody
                .toolbar { nativeToolbarContent }
                .navigationTitle(AgentNativeToolbarText.title(store: store, roster: roster))
                .navigationSubtitle(AgentNativeToolbarText.subtitle(store: store))
        } else {
            panelBody
        }
    }

    private var panelBody: some View {
        VStack(spacing: 0) {
            if !memory.onboardingCompleted {
                // 三步首启引导（0.6.7）：模型/拦截/同步+个性化（取代旧单屏）。
                OnboardingFlowView(onFinish: {})
            } else if showMemory {
                AgentMemoryView(onBack: { showMemory = false },
                               profileID: store.profileID,
                               onOpenConversation: { id in
                                   store.loadConversation(id)
                                   showMemory = false
                               })
            } else if showHistory {
                AgentHistoryListView(
                    conversationStore: conversationStore,
                    sessionStore: store,
                    onSelect: { id in
                        store.loadConversation(id)
                        showHistory = false
                    },
                    onBack: { showHistory = false }
                )
            } else if showStats {
                AgentStatsView(conversationStore: conversationStore, preference: store.preference,
                               onBack: { showStats = false })
            } else if showTrace {
                AgentTraceView(conversationStore: conversationStore, preference: store.preference,
                               onBack: { showTrace = false })
            } else if showCapabilities {
                AgentCapabilitiesView(conversationStore: conversationStore,
                                     onBack: { showCapabilities = false })
            } else {
                mainContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showDistillEditor) {
            AgentSkillEditorSheet(editing: nil, draftPrelude: distillDraft) {
                SkillStore.shared.reload()
            }
        }
        .sheet(isPresented: $showArchive) {
            AgentArchiveSheet(
                conversationTitle: store.conversationTitle ?? "",
                initialMessages: store.archivedMessages() ?? [],
                liveMessages: store.messages,
                budgetChars: store.effectiveContextBudget,
                onRestore: { ids, allowOverBudget in
                    store.applyArchiveRestore(ids: ids, allowOverBudget: allowOverBudget)
                },
                onClear: { store.clearArchivedMessages() }
            )
        }
        .sheet(item: $variantCompare) { request in
            let list = store.variantList(forUserMessage: request.userMessage)
            let activeIndex = store.variantPosition(forUserMessage: request.userMessage)?.index
            AgentVariantCompareSheet(
                variants: list,
                activeID: activeIndex.flatMap { index in
                    list.indices.contains(index - 1) ? list[index - 1].id : nil
                },
                onRegenerate: request.isLastTurn && !store.isProcessing
                    ? { store.regenerate() } : nil,
                onSelect: { id in
                    store.selectAnswerVariant(forUserMessage: request.userMessage, variantID: id)
                }
            )
        }
        .alert(String(localized: "Skill distillation failed"),
               isPresented: Binding(
                    get: { distillError != nil },
                    set: { if !$0 { distillError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(distillError ?? "")
        }
        .alert(String(localized: "Name Context Pack"), isPresented: $showPackNamePrompt) {
            TextField(String(localized: "Name"), text: $packNameDraft)
            Button(String(localized: "Save")) { captureOpenTabsAsPack() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "The current conversation will attach the captured tabs."))
        }
        .onAppear {
            store.refreshArchiveCount()
            restoreDraftFromStoreIfNeeded()
            if let text = draftInbox.take() {
                inputText = text
            }
            // 面板出现（打开/从子页回来）时把焦点交给输入框 —— 否则必须先用鼠标
            // 点一下输入框才能打字（用户反馈过的 UX 缺陷）。@FocusState 在 onAppear
            // 的事务里直接置真**不生效**（走不进 AppKit 的 first responder），
            // 要跳一帧并给足时间（~400ms，实测能成的值，AGENTS 记录在案）。
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                let onSubpage = showMemory || showStats || showTrace || showCapabilities || showHistory
                if !onSubpage { isInputFocused = true }
            }
        }
        // 工具结果 → Agent（v0.8.33 融合）：Toolbox 的「问 Agent」把草稿放进来。
        .onChange(of: draftInbox.pending) { _, value in
            guard value != nil, let text = draftInbox.take() else { return }
            inputText = text
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(120))
                isInputFocused = true
            }
        }
    }

    // MARK: - Native toolbar (hosted windows)

    /// 原生 NavigationSplitView 窗口的系统 toolbar 按钮；聊天区主体完全不变。
    @ToolbarContentBuilder
    private var nativeToolbarContent: some ToolbarContent {
        SwiftUI.ToolbarItem(placement: .automatic) {
            HStack(spacing: 8) {
                CrossWindowSessionsIndicator(currentStore: store)
                AgentJobsChip(conversationID: store.conversationId)
                AgentTaskPagesChip(sessionStore: store)
                if store.fullAccess {
                    // 原生 toolbar 会把 Label 压成纯图标；这里必须显式拼
                    // HStack 才能保留文字。也不要在里面再画一层胶囊——
                    // toolbar item 本身已有玻璃底，叠起来就是「胶囊里套胶囊」，
                    // 图标态下还会把外框撑成竖长条（用户反馈的 toolbar 错位）。
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.shield.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text("FULL ACCESS")
                            .font(.system(size: 9, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .fixedSize()
                    .help("All tools run without approval — including code execution. Toggle in the input bar.")
                    .accessibilityIdentifier("agent.fullAccess.badge")
                }
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                AgentPersonaMenuContent(
                    store: store,
                    preference: store.preference,
                    roster: roster,
                    onDistillSkill: { distillCurrentConversation() }
                )
            } label: {
                Image(systemName: "sparkles")
            }
            .help(String(localized: "Switch persona for this window"))
            if store.isProcessing {
                Button {
                    if store.isPaused { store.resume() } else { store.pause() }
                } label: {
                    Label(store.isPaused ? "Resume" : "Pause",
                          systemImage: store.isPaused ? "play.fill" : "pause.fill")
                }
                Button {
                    store.cancel()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
            }
            if let onToggleWhiteboard {
                Button(action: onToggleWhiteboard) {
                    Label("Whiteboard", systemImage: "paintpalette")
                }
                .help("Whiteboard")
            }
            if let onToggleBall {
                Button(action: onToggleBall) {
                    Label("Floating Ball", systemImage: "circle.circle")
                }
                .help("Toggle Agent Ball")
            }
            Button {
                store.refreshArchiveCount()
                showArchive = true
            } label: {
                Label("Archived Turns", systemImage: "archivebox")
            }
            .disabled(store.archiveCount == 0)
            .help("Archived Turns")
            Button {
                store.clear()
            } label: {
                Label("New chat", systemImage: "plus.bubble")
            }
            .help("New chat")
            Button {
                store.clear()
            } label: {
                Label("Clear conversation", systemImage: "trash")
            }
            .disabled(store.messages.isEmpty)
            .help("Clear conversation")
        }
    }

    // MARK: - Main content

    /// 快捷动作行显示条件（同时决定上下文包控件是并入这一行还是单独一行）。
    private var showsQuickActions: Bool {
        !store.messages.isEmpty && !store.awaitingQuestion && !store.isProcessing
    }

    /// 上下文包切换菜单 + 已附着包芯片（可嵌进快捷动作行或单独成行）。
    private var contextPackControls: some View {
        HStack(spacing: 6) {
            Menu {
                let visible = contextPacks.packs(for: store.profileID)
                if visible.isEmpty {
                    Text(String(localized: "No saved packs"))
                } else {
                    ForEach(visible) { pack in
                        Button {
                            if store.attachedPackIDs.contains(pack.id) {
                                store.detachPack(pack.id)
                            } else {
                                store.attachPack(pack.id)
                            }
                        } label: {
                            Label(pack.name,
                                  systemImage: store.attachedPackIDs.contains(pack.id)
                                    ? "checkmark.circle.fill" : "circle")
                        }
                    }
                }
                Divider()
                Button(String(localized: "Save Open Tabs as Pack…")) {
                    packNameDraft = String(localized: "Context") + " " + Date()
                        .formatted(date: .abbreviated, time: .shortened)
                    showPackNamePrompt = true
                }
            } label: {
                Label(String(localized: "Context Packs"), systemImage: "shippingbox")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(String(localized: "Attach saved tabs/files to this conversation"))

            ForEach(store.attachedPacks) { pack in
                HStack(spacing: 3) {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 8.5))
                    Text(pack.name)
                        .font(.system(size: 10))
                        .lineLimit(1)
                    Button {
                        store.detachPack(pack.id)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 9))
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Detach"))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(appAccent.opacity(0.12)))
                .foregroundStyle(appAccent)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            if !usesNativeToolbar {
                AgentHeaderView(
                    store: store,
                    preference: store.preference,
                    hasHistory: !conversationStore.conversations.isEmpty,
                    hasArchive: store.archiveCount > 0,
                    onShowArchive: {
                        store.refreshArchiveCount()
                        showArchive = true
                    },
                    onShowHistory: hidesHeaderNavigation ? nil : { showHistory = true },
                    onShowCapabilities: hidesHeaderNavigation ? nil : { showCapabilities = true },
                    onDistillSkill: { distillCurrentConversation() },
                    onShowTrace: hidesHeaderNavigation ? nil : { showTrace = true },
                    onShowStats: hidesHeaderNavigation ? nil : { showStats = true },
                    onShowMemory: hidesHeaderNavigation ? nil : { showMemory = true },
                    onShowWhiteboard: onToggleWhiteboard,
                    onToggleBall: onToggleBall,
                    onNewChat: { store.clear() }
                )
            }

            if let currentID = store.conversationId,
               let lineage = ConversationForkCore.summary(
                   for: currentID, in: conversationStore.conversations),
               lineage.isFork {
                ConversationLineageBar(summary: lineage) { target in
                    store.loadConversation(target)
                }
            }

            if let warning = store.injectionWarning {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.shield")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.orange.opacity(0.10))
            }

            if distillRunning {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Distilling a skill draft from this conversation…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(.bar)
            }

            if showFind {
                findBar
            }

            // 本对话成本（v0.7.26）：token 常有、金额按"有单价才显示"的口径；
            // 点开按 模型×类型（主回合/子代理/旁路）拆明细。
            if !store.conversationUsage.isEmpty {
                Button {
                    showCostDetails.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "dollarsign.circle")
                            .font(.system(size: 9))
                        Text(costChipText)
                            .font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 12)
                .padding(.top, 2)
                .popover(isPresented: $showCostDetails, arrowEdge: .bottom) {
                    CostBreakdownPopover(
                        breakdown: CostBreakdown.derive(store.messages,
                                                        ledger: store.compactedUsage,
                                                        price: store.preference.usagePrice(for:)))
                }
                .help("本对话成本明细")
            }

            // "via Cloud / via On-device" indicator, shown only when the
            // router is active (lastProviderUsed is set by activeProvider).
            if let via = store.lastProviderUsed {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 9))
                    Text("via \(via)")
                        .font(.caption2)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 12)
                .padding(.top, 2)
            }

            // The page the agent will actually act on — always the real tool
            // target, so multi-window mismatches are visible at a glance.
            // Recording indicator (started via the startRecording tool).
            if recorder.isRecording {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 7, height: 7)
                    Text("REC")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.red)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .background(Color.red.opacity(0.08))
            }

            // Live task checklist from the updatePlan tool（按本面板会话读取，
            // 切换对话跟随显示对应计划）。
            let activePlan = planStore.steps(for: store.conversationId?.uuidString)
            if !activePlan.isEmpty {
                AgentPlanView(steps: activePlan)
            }

            // Live progress of delegated subagents (spawnSubagent).
            if !store.runningSubagents.isEmpty {
                VStack(spacing: 4) {
                    ForEach(store.runningSubagents) { run in
                        HStack(spacing: 6) {
                            Image(systemName: "person.2")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(appAccent)
                            Text(run.label)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if let tool = run.currentTool {
                                Text(tool)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(appAccent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(appAccent.opacity(0.12)))
                            }
                            Spacer(minLength: 0)
                            Text("\(run.step)/\(run.maxSteps)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.secondary.opacity(0.07))
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
            }

            // Tab Crew 进度条（0.3.1）：作业组活跃/最近落定时显示子任务瓦片。
            if let crew = crewStore.crew {
                CrewProgressStrip(crew: crew,
                                  price: store.preference.usagePrice(for:),
                                  onCancelAll: { crewStore.cancelAll() })
            } else if let snapshot = crewStore.resumeCandidate {
                // 上次 crew 被退出/崩溃中断（或还有没开始的任务）：给一条
                // 可续跑提示，不自动重跑（v0.9.4 件 2-2）。
                CrewHistoryStrip(
                    snapshot: snapshot,
                    canResume: AgentScheduler.shared.deliveryTarget?.toolSurface != nil,
                    onResume: {
                        guard let surface = AgentScheduler.shared.deliveryTarget?.toolSurface else { return }
                        _ = crewStore.resume(snapshotID: snapshot.id, surface: surface)
                    },
                    onDismiss: { crewStore.dismissHistoryCard(snapshot.id) })
            }

            if let context = store.contextLabel {
                HStack(spacing: 4) {
                    Image(systemName: "scope")
                        .font(.system(size: 9))
                    Text(context)
                        .font(.caption2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.08))
            }

            if store.messages.isEmpty {
                // 空态放进 ScrollView：窗口矮时先压缩/滚动内容，不能把底部输入栏
                // 挤出窗口（此前 EmptyState 的 maxHeight: .infinity 让 VStack 在
                // 矮窗下仍按内容理想高度排，输入框底部被裁掉）。
                ScrollView {
                    AgentEmptyStateView { action in
                        store.performQuickAction(action)
                    }
                }
            } else {
                messageScrollView
            }

            // 被中断的回合：面板给恢复入口（此前只能靠 /resume 或桥）。
            if store.hasInterruptedTurn && !store.isProcessing && !store.awaitingQuestion {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                    Text(String(localized: "The last turn was interrupted."))
                        .font(.system(size: 11))
                    Spacer(minLength: 0)
                    Button(String(localized: "Resume")) {
                        store.resumeInterruptedTurn()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.12)))
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
            }

            // 自评后自动修订（v0.8.80 批 3）：一次有界调用，明确告诉用户在改什么。
            if store.isRevisingAnswer {
                HStack(spacing: 7) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Revising the answer after self-review…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
            }

            // 技能修正建议条（v0.8.76 批 4）：用户刚纠正了按某技能执行的做法、旁路
            // 起草出定点补丁 → 当场可见、当场可处理。只显示**当前会话**产生的；
            // 回合进行中收起（补丁在回合收尾后才落卡，出现时正好不忙）。
            if !store.isProcessing, !store.awaitingQuestion, store.conversationId != nil {
                let patches = skillCandidates.candidates.filter {
                    $0.patch != nil && $0.conversationId == store.conversationId
                }
                if !patches.isEmpty {
                    AgentSkillPatchBanner(
                        patches: patches,
                        contentMaxWidth: contentMaxWidth,
                        onAdopt: { _ = skillCandidates.adopt($0) },
                        onDiscard: { skillCandidates.discard($0) })
                }
            }

            if showsQuickActions {
                AgentQuickActionBar(
                    isProcessing: store.isProcessing,
                    onAction: { action in store.performQuickAction(action) },
                    customTemplates: store.preference.customTemplates.filter { !$0.isEmpty },
                    onCustomTemplate: { template in
                        // 与固定动作同语义：整条 prompt 发送、不进输入历史。
                        store.sendMessage(template.prompt, recordHistory: false)
                    },
                    // 与快捷动作同一行（此前是独立的一行，看着像两组无关按钮）。
                    onRegenerate: canRegenerate ? { store.regenerate() } : nil,
                    contextPackControls: AnyView(contextPackControls)
                )
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
            }

            if let question = promptCenter.pending {
                AgentQuestionCard(question: question.question, quickOptions: question.quickOptions) { answer in
                    promptCenter.answer(answer)
                }
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
            } else if let question = sharedPromptCenter.pending {
                // 系统命令协商 / 桥 / 远程的全局提问（同一张卡片样式）。
                AgentQuestionCard(question: question.question, quickOptions: question.quickOptions) { answer in
                    sharedPromptCenter.answer(answer)
                }
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
            }

            if store.pendingApproval != nil {
                approvalBar
                    .contentColumnWidth(contentMaxWidth)
                    .frame(maxWidth: .infinity)
            }

            // 排队中的消息逐条列出：支持多条、就地编辑、立即执行与删除。
            if !store.queuedMessages.isEmpty {
                AgentQueuedMessagesStrip(
                    items: store.queuedMessages,
                    isProcessing: store.isProcessing,
                    onRunNow: { store.runQueuedNow(id: $0) },
                    onRemove: { store.removeQueued(id: $0) },
                    onUpdate: { id, text in store.updateQueuedMessage(id: id, text: text) },
                    onClearAll: { store.clearQueuedMessages() }
                )
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.bottom, 2)
            }

            if store.hasUnansweredPrompt && !store.isProcessing {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("上一条提问还没有收到回答")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button {
                        store.resumeLastPrompt()
                    } label: {
                        Text("继续回答")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(appAccent)
                    }
                    .buttonStyle(.plain)
                    .help("Resume the unanswered prompt")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(appAccent.opacity(0.06))
                )
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.bottom, 2)
            }

            // 检查点恢复：上回合被打断（崩溃/强杀残留标志）→ 继续/放弃。
            if store.hasInterruptedTurn && !store.isProcessing {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("上一次的回合被中断")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button {
                        store.resumeInterruptedTurn()
                    } label: {
                        Text("继续回合")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(appAccent)
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.discardInterruptedTurn()
                    } label: {
                        Text("放弃")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(appAccent.opacity(0.06))
                )
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.bottom, 2)
            }

            sessionDirectiveBar
            if !showsQuickActions {
                contextPackBar
            }
            if store.costBudgetUnknownForCurrentModel {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                    Text(String(localized: "Cost guard inactive: current model has no price. Tokens are still recorded."))
                        .font(.caption2)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.orange)
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.top, 2)
                .accessibilityIdentifier("agent.cost.budget.unenforced")
            }
            if let estimate = store.costPreflight(for: inputText) {
                HStack(spacing: 4) {
                    Image(systemName: "function")
                        .font(.system(size: 9))
                    Text(preflightText(estimate))
                        .font(.caption2)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.top, 2)
                .help(String(localized: "Estimated input only, based on character count and the model's calibrated chars/token; output tokens are not included."))
                .accessibilityLabel(Text(String(localized: "Estimated input cost")))
            }
            if let forecast = store.adHocForecast(for: inputText) {
                HStack(spacing: 4) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 9))
                    Text(adHocForecastText(forecast))
                        .font(.caption2)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.top, 2)
                .help(String(localized: "Rough range for a multi-step run; output and tool results are estimates, not a bill."))
                .accessibilityLabel(Text(String(localized: "Estimated multi-step cost")))
            }
            AgentInputBar(
                text: $inputText,
                isProcessing: store.isProcessing,
                awaitingQuestion: store.awaitingQuestion,
                canSubmit: canSubmit,
                attachments: pendingImages,
                onAddAttachment: pickImages,
                onRemoveAttachment: { idx in
                    guard pendingImages.indices.contains(idx) else { return }
                    pendingImages.remove(at: idx)
                },
                fileAttachments: pendingAttachments,
                onAddFileAttachment: pickFiles,
                onRemoveFileAttachment: { idx in
                    guard pendingAttachments.indices.contains(idx) else { return }
                    pendingAttachments.remove(at: idx)
                },
                tabRefs: $pendingTabRefs,
                tabCandidates: tabCandidates,
                quote: quotedMessage,
                onClearQuote: { quotedMessage = nil },
                onSubmit: submit,
                onCancel: {
                    // 多 store 结构：流的主人未必是这个面板的 store（另一窗口/
                    // 浮窗的回合在跑时，这里只有空闲 store）——单 cancel 自己
                    // 是空操作（用户实测"开关窗口后打断无效"）。先记状态再停，
                    // 自己在跑就只停自己，空闲则把其余还在跑的一并停掉。
                    let wasProcessing = store.isProcessing
                    store.cancel()
                    if !wasProcessing {
                        AgentScheduler.shared.cancelStreamingSessions(except: nil)
                    }
                },
                onCancelQuestion: {
                    store.awaitingQuestion = false
                    store.cancel()
                },
                isFocused: $isInputFocused,
                onHistoryUp: {
                    let history = store.inputHistory
                    guard !history.isEmpty else { return nil }
                    let next = historyIndex.map { max(0, $0 - 1) } ?? (history.count - 1)
                    historyIndex = next
                    recalledFromHistory = true
                    return history[next]
                },
                onHistoryDown: {
                    guard let index = historyIndex else { return nil }
                    guard index + 1 < store.inputHistory.count else {
                        historyIndex = nil
                        recalledFromHistory = true
                        return ""          // 翻过最新一条 → 回到空白草稿
                    }
                    historyIndex = index + 1
                    recalledFromHistory = true
                    return store.inputHistory[index + 1]
                },
                isBrowsingHistory: historyIndex != nil,
                voiceManager: voiceManager,
                modelMenu: AnyView(AgentModelMenu(store: store, preference: store.preference)),
                thinkingMenu: AnyView(AgentThinkingMenu(preference: store.preference)),
                contextChip: AnyView(AgentContextChip(store: store, onOpenArchive: { showArchive = true })),
                fullAccessPill: AnyView(AgentFullAccessPill(store: store)),
                onSessionDirective: {
                    directiveDraft = store.activeDirective ?? ""
                    directiveEditing = true
                },
                isSessionDirectiveActive: store.activeDirective != nil
            )
            .contentColumnWidth(contentMaxWidth)
            .frame(maxWidth: .infinity)
            .onChange(of: inputText) { _, _ in
                // 历史回填的那次变化不算"手打"；其余任何输入都退出翻阅状态。
                if recalledFromHistory {
                    recalledFromHistory = false
                } else {
                    historyIndex = nil
                }
                scheduleDraftSave()
            }
            .onChange(of: quotedMessage) { _, _ in scheduleDraftSave() }
            .onChange(of: pendingImages) { _, _ in scheduleDraftSave() }
            .onChange(of: pendingAttachments) { _, _ in scheduleDraftSave() }
            .onChange(of: store.conversationId) { old, new in
                historyIndex = nil      // 换了对话：历史也跟着换
                // 换对话时停掉上一段的回复朗读（v0.7.28）。
                ReaderSpeechService.shared.stop()
                // 草稿按对话持久化（v0.9.48 A-19）：先把旧会话草稿写回，再恢复新会话草稿。
                store.persistInputDraft(for: old, text: inputText, quoted: quotedMessage,
                                        images: pendingImages, attachments: pendingAttachments)
                restoreDraftFromStoreIfNeeded()
                _ = new
            }
            .onChange(of: voiceManager.transcribedText) { _, newText in
                inputText = newText
            }
            .onChange(of: voiceManager.isRecording) { _, recording in
                // Voice recording stopped (silence detection) — auto-send.
                if !recording, !inputText.trimmingCharacters(in: .whitespaces).isEmpty {
                    let text = inputText
                    inputText = ""
                    store.clearCurrentInputDraft()
                    // 同一个坑：onChange 回调可能在 SwiftUI 更新事务里执行，直接发
                    // 会让 store 在更新中发布（见 AgentInputBar 回车那段的注释）。
                    Task { @MainActor in store.sendMessage(text) }
                }
            }
            .onDrop(of: ["public.image"], isTargeted: $isDroppingImage) { providers in
                Task { await dropImages(providers) }
                return true
            }
            .overlay {
                if isDroppingImage {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(appAccent.opacity(0.12))
                        .overlay(
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 22))
                                .foregroundStyle(appAccent)
                        )
                        .allowsHitTesting(false)
                }
            }
        }
        .onKeyPress { press in
            // `.onKeyPress` 的处理器在 SwiftUI 更新事务里跑：凡是会写 `@Published`
            // 的动作都要跳一帧（见 AgentInputBar 回车那段的注释，用户实测一次提交
            // 刷 59 条 "Publishing changes from within view updates"）。
            if press.key == KeyEquivalent("f") && press.modifiers.contains(.command) {
                Task { @MainActor in openFind() }
                return .handled
            }
            if press.key == .escape && showFind {
                Task { @MainActor in showFind = false }
                return .handled
            }
            if press.key == .return && press.modifiers.contains(.command) {
                Task { @MainActor in submit() }
                return .handled
            }
            if press.key == .escape && store.isProcessing {
                Task { @MainActor in store.cancel() }
                return .handled
            }
            return .ignored
        }
        .contextMenu {
            Button("Copy Conversation as Text") {
                let text = store.messages.map { msg in
                    let role = msg.role.rawValue.capitalized
                    let body = msg.content ?? msg.toolCalls?.map { "[\($0.function.name)]" }.joined(separator: " ") ?? ""
                    return "**\(role)**: \(body)"
                }.joined(separator: "\n\n")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            Button("Export as Markdown…") {
                exportMarkdown()
            }
        }
    }

    // MARK: - Message list

    /// 点踩原因 → feedback 记忆（学习开关关了不沉淀）。拆出方法——闭包内
    /// 联 String(localized:) 插值曾让 SwiftUI 表达式 type-check 超时。
    private func learnFromDislike(_ messageID: UUID, _ reason: String) {
        guard store.preference.memoryLearning else { return }
        // 点踩同时弱化本回合注入过的记忆（使用反馈闭环的负反馈侧）。
        store.weakenInjectedMemory()
        let trimmed = reason.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        // 负反馈统一出口（v0.8.73 批 1）：点踩原因走结构化 correction
        // （与失败教训同管道、同注入提权），不再裸 feedback fact。
        AgentMemoryStore.shared.addFact(
            content: String(localized: "User dislikes: \(trimmed)"),
            category: "correction", source: "lesson",
            profileID: store.profileID, origin: "feedback")
    }

    /// 会话级临时指令条（输入框上方）：活跃时显示，点文案编辑、✕ 清除。
    @State private var directiveEditing = false
    @State private var directiveDraft = ""

    private var contextPackBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                contextPackControls
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
    }

    private func captureOpenTabsAsPack() {
        guard let tabs = store.boundTabManager?.tabs, !tabs.isEmpty else { return }
        let name = packNameDraft
        Task { @MainActor in
            if let pack = await ContextPackStore.shared.captureTabs(
                tabs, name: name, profileID: store.profileID) {
                store.attachPack(pack.id)
            }
        }
    }

    @ViewBuilder
    private var sessionDirectiveBar: some View {
        if let directive = store.activeDirective {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10))
                    .foregroundStyle(appAccent)
                Text(directive)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .onTapGesture {
                        directiveDraft = directive
                        directiveEditing = true
                    }
                Spacer(minLength: 0)
                Button {
                    store.setSessionDirective(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Clear session instruction"))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(appAccent.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(appAccent.opacity(0.25), lineWidth: 0.5)
            )
            .popover(isPresented: $directiveEditing, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "Session instruction"))
                        .font(.system(size: 12, weight: .medium))
                    TextField(String(localized: "e.g. Answer in English for this conversation"),
                              text: $directiveDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .frame(width: 260)
                        .onSubmit { store.setSessionDirective(directiveDraft); directiveEditing = false }
                    HStack {
                        Button(String(localized: "Apply")) {
                            store.setSessionDirective(directiveDraft)
                            directiveEditing = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(directiveDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                        Button(String(localized: "Cancel")) { directiveEditing = false }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12))
                    Text(String(localized: "Applies to this conversation only — never saved to memory."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
        }
    }

    /// 某条消息之前最近的一条用户消息（多候选按"用户在问哪一轮"挂）。
    private func precedingUserID(for messageID: UUID) -> UUID? {
        var last: UUID?
        for message in store.messages {
            if message.id == messageID { return last }
            if message.role == .user { last = message.id }
        }
        return nil
    }

    /// 消息条与居中内容列左缘对齐（宽窗时不飘到窗口最左）。
    private var railLeadingOffset: CGFloat {
        guard messageViewportWidth > 0 else { return 2 }
        let limit = contentMaxWidth ?? messageViewportWidth
        let columnWidth = min(messageViewportWidth, limit)
        return max(2, (messageViewportWidth - columnWidth) / 2 - 28)
    }

    /// 一轮对话：用户消息保持可见，助手/工具消息收进可折叠组。
    @ViewBuilder
    private func turnGroup(
        _ turn: AgentConversationTurn,
        isLastTurn: Bool,
        messagesByID: [UUID: AgentMessage],
        toolResults: [String: String],
        chipToolIds: Set<String>,
        toolDurations: [String: Double],
        latestBoardCardID: UUID?
    ) -> some View {
        let userMessage = turn.userMessageID.flatMap { messagesByID[$0] }
        let replyMessages: [AgentMessage] = turn.messageIDs.compactMap { id in
            guard id != turn.userMessageID, let msg = messagesByID[id] else { return nil }
            if msg.role == .system { return nil }
            if msg.role == .tool, let callId = msg.toolCallId,
               chipToolIds.contains(callId) { return nil }
            return msg
        }
        let isCollapsed = collapsedTurnIDs.contains(turn.id)
        let isStreaming = isLastTurn && store.isProcessing
        VStack(alignment: .leading, spacing: 10) {
            if let userMessage {
                messageRow(
                    userMessage,
                    toolResults: toolResults,
                    chipToolIds: chipToolIds,
                    toolDurations: toolDurations,
                    latestBoardCardID: latestBoardCardID
                )
            }
            if !replyMessages.isEmpty {
                AgentTurnSummaryBar(
                    turn: turn,
                    replyPreview: turnPreview(turn, isLastTurn: isLastTurn),
                    isCollapsed: isCollapsed,
                    isStreaming: isStreaming,
                    onToggle: {
                        withAnimation(.hoverFast) {
                            if collapsedTurnIDs.contains(turn.id) {
                                collapsedTurnIDs.remove(turn.id)
                            } else {
                                collapsedTurnIDs.insert(turn.id)
                            }
                        }
                    }
                )
                if !isCollapsed {
                    ForEach(replyMessages) { msg in
                        messageRow(
                            msg,
                            toolResults: toolResults,
                            chipToolIds: chipToolIds,
                            toolDurations: toolDurations,
                            latestBoardCardID: latestBoardCardID
                        )
                    }
                }
            }
        }
    }

    /// 流式尾轮的预览直接取实时正文（缓存的 turns 不随每个 token 重建）。
    private func turnPreview(_ turn: AgentConversationTurn, isLastTurn: Bool) -> String {
        if isLastTurn {
            for message in store.messages.reversed() where message.role == .assistant {
                let preview = AgentConversationOutlineCore.preview(message.content)
                if !preview.isEmpty { return preview }
            }
        }
        return turn.replyPreview
    }

    /// 跳转/定位前展开目标消息所在的折叠轮；返回是否发生了展开。
    @discardableResult
    private func expandTurnContaining(_ messageID: UUID) -> Bool {
        let turns = AgentConversationOutlineCore.turns(from: store.messages)
        guard let turnID = AgentConversationOutlineCore.turnID(containing: messageID, in: turns),
              collapsedTurnIDs.contains(turnID) else { return false }
        collapsedTurnIDs.remove(turnID)
        return true
    }

    /// 点击消息条刻度：展开目标轮（如已折叠）并滚动到该轮开头。
    private func selectOutlineTurn(_ turn: AgentConversationTurn, proxy: ScrollViewProxy) {
        let wasCollapsed = collapsedTurnIDs.contains(turn.id)
        if wasCollapsed {
            withAnimation(.hoverFast) { _ = collapsedTurnIDs.remove(turn.id) }
        }
        outlineSelectedTurnID = turn.id
        isPinnedToBottom = false
        let target = turn.id
        Task { @MainActor in
            if wasCollapsed { try? await Task.sleep(for: .milliseconds(40)) }
            withAnimation(.hoverFast) { proxy.scrollTo(target, anchor: .top) }
            try? await Task.sleep(for: .seconds(2.5))
            if outlineSelectedTurnID == target {
                withAnimation(.hoverFast) { outlineSelectedTurnID = nil }
            }
        }
    }

    /// 单条消息行（拆出方法——原来内联在 ForEach 里的表达式加了 onLearnReason
    /// 闭包后 type-check 超时）。
    @ViewBuilder
    private func messageRow(
        _ msg: AgentMessage,
        toolResults: [String: String],
        chipToolIds: Set<String>,
        toolDurations: [String: Double],
        latestBoardCardID: UUID?
    ) -> some View {
        if msg.role == .tool,
           let id = msg.toolCallId,
           chipToolIds.contains(id) {
            EmptyView()
        } else {
            // 多候选（v0.9.23 ②-1）：助手气泡定位到它回答的那条用户消息；
            // 流式进行中不给切换（避免把半成品答案当候选落账）。
            let questionID = msg.role == .assistant ? precedingUserID(for: msg.id) : nil
            let variantPosition = (!store.isProcessing ? questionID : nil)
                .flatMap { store.variantPosition(forUserMessage: $0) }
            AgentMessageBubble(
                message: msg,
                toolResults: toolResults,
                isStreamingTail: isStreamingTail(msg),
                onFeedback: { vote in store.setFeedback(vote, for: msg.id) },
                onEdit: (msg.role == .user && msg.id == lastUserMessageID
                         && !store.isProcessing) ? { beginEditResend(msg) } : nil,
                onQuote: msg.role == .tool ? nil : { id in
                    guard let quoted = store.messages.first(where: { $0.id == id }) else { return }
                    quotedMessage = QuotedMessage(messageID: quoted.id,
                                                  role: quoted.role.rawValue,
                                                  excerpt: quoted.content ?? "",
                                                  createdAt: quoted.createdAt)
                },
                onLearnReason: { learnFromDislike(msg.id, $0) },
                toolDurations: toolDurations,
                conversationID: store.conversationId?.uuidString,
                onFork: { mid in
                    guard let cid = store.conversationId else { return }
                    if store.forkConversation(from: mid, in: cid) != nil {
                        forkNote = String(localized: "Forked — find the branch in the conversation list")
                    }
                },
                onUndoRevision: { mid in _ = store.undoRevision(for: mid) },
                isLatestBoardCard: msg.id == latestBoardCardID,
                variantIndex: variantPosition?.index,
                variantCount: variantPosition?.count,
                onVariantStep: { delta in
                    guard let questionID else { return }
                    store.stepAnswerVariant(forUserMessage: questionID, delta: delta)
                },
                onVariantCompare: {
                    guard let questionID else { return }
                    variantCompare = VariantCompareRequest(
                        userMessage: questionID,
                        isLastTurn: questionID == store.messages.last(where: { $0.role == .user })?.id)
                }
            )
            .id(msg.id)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(appAccent.opacity(0.65), lineWidth: 1.5)
                    .opacity(isCurrentFindMatch(msg.id) ? 1 : 0)
                    .allowsHitTesting(false)
            )
        }
    }

    // MARK: - 会话内查找

    private var findBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField(String(localized: "Find in conversation"), text: $findText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .frame(width: 200)
                .focused($isFindFieldFocused)
                .onChange(of: findText) { _, _ in recomputeFind(reset: true) }
                .onSubmit { advanceFind(1) }
                .onKeyPress(.upArrow) { advanceFind(-1); return .handled }
                .onKeyPress(.downArrow) { advanceFind(1); return .handled }
                .onKeyPress(.escape) { Task { @MainActor in showFind = false }; return .handled }
            Button {
                findRegex.toggle()
                recomputeFind(reset: true)
            } label: {
                Text(verbatim: ".*")
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(findRegex ? appAccent : Color.secondary)
            .help(String(localized: "Regular expression"))
            .accessibilityIdentifier("agent.find.regex")
            Button(String(localized: "Whole word")) {
                findWholeWord.toggle()
                recomputeFind(reset: true)
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(findWholeWord ? appAccent : Color.secondary)
            .help(String(localized: "Whole word"))
            .accessibilityIdentifier("agent.find.wholeword")
            Button(String(localized: "Case sensitive")) {
                findCaseSensitive.toggle()
                recomputeFind(reset: true)
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(findCaseSensitive ? appAccent : Color.secondary)
            .help(String(localized: "Case sensitive"))
            .accessibilityIdentifier("agent.find.case")
            Menu {
                Button(String(localized: "All fields")) { findField = nil; recomputeFind(reset: true) }
                Divider()
                ForEach(AgentMessageSearch.Hit.Field.allCases, id: \.self) { field in
                    Button(fieldTitle(field)) {
                        findField = field
                        recomputeFind(reset: true)
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 11))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(findField.map(fieldTitle) ?? String(localized: "All fields"))
            .accessibilityIdentifier("agent.find.field")
            if !findText.isEmpty {
                if let findError {
                    Text(findError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    Text(findMatches.isEmpty
                         ? String(localized: "No matches")
                         : "\(findIndex + 1) / \(findMatches.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if findError == nil, findHitList.indices.contains(findIndex) {
                    let hit = findHitList[findIndex]
                    Text("\(hit.field.rawValue) · \(hit.snippet)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .frame(maxWidth: 220, alignment: .leading)
                        .help(hit.snippet)
                }
            }
            Button("Previous", systemImage: "chevron.up") { advanceFind(-1) }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .disabled(findMatches.isEmpty)
            Button("Next", systemImage: "chevron.down") { advanceFind(1) }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .disabled(findMatches.isEmpty)
            Button("Done", systemImage: "xmark") { showFind = false }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(.bar)
    }

    /// 「提炼为技能」：当前会话 → 旁路模型 → 草稿 → 编辑器预填（用户在编辑器里
    /// 剪裁后保存；这里**不落盘**——草稿是建议，保存动作归用户）。
    private func distillCurrentConversation() {
        guard !distillRunning else { return }
        distillRunning = true
        let messages = store.messages
        let preference = store.preference
        Task { @MainActor in
            let draft = await SkillDistiller.draft(from: messages, preference: preference)
            distillRunning = false
            if let draft {
                distillDraft = draft
                showDistillEditor = true
            } else {
                distillError = String(localized: "Could not distill a skill from this conversation — the run may be too short, or the model did not return a parsable draft.")
            }
        }
    }

    private func openFind() {
        showFind = true
        recomputeFind(reset: true)
        // 聚焦晚一帧（焦点在更新事务内同步置位会被字段编辑器吃掉，见既有惯例）。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            isFindFieldFocused = true
        }
    }

    private var findQuery: AgentMessageSearch.Query {
        var q = AgentMessageSearch.Query(text: findText)
        q.mode = findRegex ? .regex : .substring
        q.wholeWord = findWholeWord
        q.caseSensitive = findCaseSensitive
        q.fields = findField.map { [$0] }
        return q
    }

    private func fieldTitle(_ field: AgentMessageSearch.Hit.Field) -> String {
        switch field {
        case .content: String(localized: "Content")
        case .reasoning: String(localized: "Reasoning")
        case .quoted: String(localized: "Quoted")
        case .toolCall: String(localized: "Tool calls")
        case .toolResult: String(localized: "Tool results")
        }
    }

    private func recomputeFind(reset: Bool) {
        let query = findQuery
        if case .failure(let failure) = AgentMessageSearch.compiled(query) {
            findError = failure.message
            findHitList = []
            findMatches = []
            archivedFindHits = []
            archivedFindHitList = []
            return
        }
        findError = nil
        findHitList = AgentMessageSearch.search(messages: store.messages, query: query)
        findMatches = findHitList.map(\.messageID)
        let archived = store.archivedMessages() ?? []
        archivedFindHits = AgentMessageSearch.archivedMatches(
            messages: archived, query: query,
            excluding: Set(store.messages.map(\.id)))
        let live = Set(store.messages.map(\.id))
        archivedFindHitList = AgentMessageSearch.search(messages: archived, query: query)
            .filter { !live.contains($0.messageID) }
        if reset { findIndex = 0 }
        findIndex = min(max(0, findIndex), max(0, findMatches.count - 1))
        jumpToCurrentMatch()
    }

    private func advanceFind(_ delta: Int) {
        guard !findMatches.isEmpty else { return }
        findIndex = (findIndex + delta + findMatches.count) % findMatches.count
        jumpToCurrentMatch()
    }

    private func jumpToCurrentMatch() {
        guard findMatches.indices.contains(findIndex) else { return }
        let target = findMatches[findIndex]
        if expandTurnContaining(target) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(40))
                scrollProxy?.scrollTo(target, anchor: .center)
            }
        } else {
            scrollProxy?.scrollTo(target, anchor: .center)
        }
    }

    private func isCurrentFindMatch(_ id: UUID) -> Bool {
        showFind && findMatches.indices.contains(findIndex) && findMatches[findIndex] == id
    }

    /// 归档命中预览（v0.9.2 件 4）：这些消息已不在当前列表，不能滚动定位，
    /// 但"找那句话"要能看见它们在哪里。
    private var archivedFindSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "archivebox")
                    .font(.system(size: 10, weight: .medium))
                Text("Archived matches")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(archivedFindHits.count)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            ForEach(Array(archivedFindHitList.prefix(20).enumerated()), id: \.offset) { _, hit in
                HStack(alignment: .top, spacing: 4) {
                    Text(hit.field.rawValue)
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .frame(width: 54, alignment: .leading)
                    Text(hit.snippet)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
            }
            if archivedFindHitList.count > 20 {
                Text("+ \(archivedFindHitList.count - 20) more")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color.secondary.opacity(0.07)))
    }

    private var messageScrollView: some View {
        ScrollViewReader { proxy in
            let derivedData = refreshDerivedCache()
            let toolResults = derivedData.results
            let chipToolIds = derivedData.chips
            let toolDurations = derivedData.durations
            let turns = derivedData.turns
            let showOutline = turns.count >= 2
            let messagesByID = Dictionary(store.messages.map { ($0.id, $0) },
                                          uniquingKeysWith: { first, _ in first })
            // 最新一张"可见"白板卡拿实时预览，其余折叠（见 WhiteboardToolCard）。
            let latestBoardCardID = store.messages.last { msg in
                guard msg.isWhiteboardToolResult else { return false }
                if let id = msg.toolCallId { return !chipToolIds.contains(id) }
                return true
            }?.id
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(turns) { turn in
                        turnGroup(
                            turn,
                            isLastTurn: turn.id == turns.last?.id,
                            messagesByID: messagesByID,
                            toolResults: toolResults,
                            chipToolIds: chipToolIds,
                            toolDurations: toolDurations,
                            latestBoardCardID: latestBoardCardID
                        )
                    }
                    if showFind, !archivedFindHits.isEmpty {
                        archivedFindSection
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("__bottom__")
                        .onAppear { scrollProxy = proxy }
                }
                .padding(.vertical, 12)
                .padding(.leading, showOutline ? 28 : 0)
                // 可读性上限：面板能拖很宽，满行的文字不好扫读。
                .contentColumnWidth(contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
            .onGeometryChange(for: CGFloat.self) { geo in
                geo.size.width
            } action: { width in
                messageViewportWidth = width
            }
            // 锚点**固定为 .top**：内容增长本身绝不移动视口。
            //  - `.bottom`（最初写法）会在每次内容长高时把视口拽回底部——流式期间
            //    用户没法上滑看历史（实测反馈）。
            //  - 跟着 `isPinnedToBottom` 在两个锚点之间切（中间版本）会在流式时
            //    **反复切换**，每次切换都是一次跳动——用户看到的是"上下抖动得厉害"。
            // 跟随改成显式的 `scrollTo`（只在贴底时触发，见下方 onChange），
            // 初始位置由 onAppear 的那次滚动兜底。
            .defaultScrollAnchor(.top)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .leading) {
                if showOutline {
                    AgentMessageOutlineRail(
                        turns: turns,
                        selectedTurnID: outlineSelectedTurnID,
                        onSelect: { selectOutlineTurn($0, proxy: proxy) }
                    )
                    .padding(.leading, railLeadingOffset)
                }
            }
            .overlay(alignment: .bottom) {
                // fork 完成提示（v0.8.20 会话分支）。
                if let forkNote {
                    Text(forkNote)
                        .font(.system(size: 10.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(.regularMaterial))
                        .padding(.bottom, 40)
                        .transition(.opacity)
                        .task {
                            try? await Task.sleep(for: .seconds(3))
                            _forkNote.wrappedValue = nil
                        }
                }
                // Mainstream pattern: jump back to the live tail after
                // scrolling up to read.
                if !isPinnedToBottom, !store.messages.isEmpty {
                    Button {
                        scrollToBottom(proxy, force: true)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.primary)
                            .frame(width: 26, height: 26)
                            .background(
                                Circle().fill(Color(nsColor: .controlBackgroundColor))
                            )
                            .overlay(
                                Circle().stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                            )
                            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                    }
                    .buttonStyle(.plain)
                    .help("Jump to latest")
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .onScrollPhaseChange { _, phase, _ in
                // **只有用户在自己滚**时才允许几何变化改贴底状态。
                // 内容增长（流式每 80ms 长一截、工具卡片/代码块一次长出一大块）
                // 同样会触发下面的 geometry 回调；单次增长超过 160pt 的迟滞阈值时，
                // 旧写法会把它判成"用户上滑了"→ 跟随从此停住 → 用户看到的就是
                // "消息输出到一半被输入框挡住"（尾部留在可视区外）。
                isUserScrolling = phase != .idle
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // 视口没动、是内容长高了 —— 保持跟随，不改状态。
                guard isUserScrolling else { return isPinnedToBottom }
                let distance = geometry.contentSize.height
                    - (geometry.contentOffset.y + geometry.containerSize.height)
                // "贴底"判定带**迟滞**：进入 60pt 内才算贴上、离开 160pt 才算脱离。
                // 单一阈值在流式时会来回翻转，翻一次跳一次——实测就是"上下抖动"。
                // （判定只在用户自己滚动时发生，所以迟滞只需挡住手抖，不必再挡内容增长。）
                if isPinnedToBottom {
                    return distance < 160
                }
                return distance < 60
            } action: { _, pinned in
                guard pinned != isPinnedToBottom else { return }
                withAnimation(.hoverFast) { isPinnedToBottom = pinned }
            }
            .onAppear {
                // An immediate scrollTo is a no-op before the first layout
                // pass — defer it one tick.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    proxy.scrollTo("__bottom__", anchor: .bottom)
                }
            }
            // 集中搜索跳转（v0.8.6）：收到通知时若正在展示该会话，滚动到
            // 命中消息并开查找框预填查询词。跳一帧（Task）——通知可能
            // 恰在 loadConversation 的状态写入事务里到达。
            .onReceive(NotificationCenter.default.publisher(for: .agentJumpToMessage)) { note in
                guard let info = note.userInfo,
                      let convID = info["conversationID"] as? String,
                      convID == (store.conversationId?.uuidString ?? ""),
                      let messageID = info["messageID"] as? String,
                      let target = UUID(uuidString: messageID) else { return }
                let query = info["query"] as? String ?? ""
                Task { @MainActor in
                    if !query.isEmpty {
                        findText = query
                        showFind = true
                        recomputeFind(reset: true)
                        if let idx = findMatches.firstIndex(of: target) { findIndex = idx }
                    }
                    if store.messages.contains(where: { $0.id == target }) {
                        // 命中的就是当前会话：消息已在列表里，直接滚（onChange
                        // 只覆盖"切换会话后"的路径——同会话时它不触发）。
                        _ = expandTurnContaining(target)
                        isPinnedToBottom = false
                        try? await Task.sleep(nanoseconds: 120_000_000)
                        scrollProxy?.scrollTo(target, anchor: .center)
                    } else {
                        // 切换会话中：等 onChange(conversationId) 布局完成后滚。
                        pendingJumpMessageID = target
                    }
                }
            }
            // 载入新会话（集中搜索先 loadConversation 再发通知）后，滚动
            // 到跳转目标：消息列表此时已换血，须等本轮 body 完成布局。
            .onChange(of: store.conversationId) { _, _ in
                collapsedTurnIDs.removeAll()
                outlineSelectedTurnID = nil
                guard let target = pendingJumpMessageID else { return }
                pendingJumpMessageID = nil
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    scrollProxy?.scrollTo(target, anchor: .center)
                }
            }
            .onChange(of: store.messages.count) { _, _ in
                // Force-follow when the USER sent something; otherwise only
                // while pinned (tool results streaming in shouldn't yank a
                // reader who scrolled up).
                let lastIsUser = store.messages.last?.role == .user
                scrollToBottom(proxy, force: lastIsUser)
            }
            .onChange(of: store.streamingVersion) { _, _ in
                scrollToBottom(proxy)
            }
        }
        // 弹性尺寸必须挂在 **ScrollViewReader**（VStack 的直接子视图）上：
        // 挂在里面的 ScrollView 上时，VStack 的剩余空间会漏给下面那条横向
        // ScrollView（快捷按钮行），把按钮行撑成一大块空白（实测）。
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func isStreamingTail(_ msg: AgentMessage) -> Bool {
        guard store.isProcessing, msg.role == .assistant else { return false }
        return store.messages.last?.id == msg.id
    }

    /// Memoized derived collections (see `DerivedBox`). Rebuilt only when
    /// the message count, tail id, or tail tool-call count changed.
    private func refreshDerivedCache() -> (results: [String: String], chips: Set<String>, durations: [String: Double], turns: [AgentConversationTurn]) {
        let tail = store.messages.last
        if derived.count != store.messages.count
            || derived.tailID != tail?.id
            || derived.tailCalls != (tail?.toolCalls?.count ?? -1) {
            derived.results = Dictionary(
                store.messages.compactMap { m in
                    m.toolCallId.map { ($0, m.content ?? "") }
                },
                uniquingKeysWith: { current, _ in current }
            )
            derived.durations = Dictionary(
                store.messages.compactMap { m in
                    guard let id = m.toolCallId, let ms = m.toolDurationMs else { return nil }
                    return (id, ms)
                },
                uniquingKeysWith: { current, _ in current }
            )
            derived.chips = Set(store.messages.flatMap { m -> [String] in
                guard m.role == .assistant else { return [] }
                // whiteboard 的结果消息由 WhiteboardToolCard 渲染（聊天内嵌
                // 实时板）——不 chip 化，否则消息行被 EmptyView 吞掉、白板卡
                // 永远不出现（2026-10-04 用户实测抓到）。
                return (m.toolCalls ?? []).compactMap { call in
                    call.function.name == "whiteboard" ? nil : call.id
                }
            })
            derived.turns = AgentConversationOutlineCore.turns(from: store.messages)
            derived.count = store.messages.count
            derived.tailID = tail?.id
            derived.tailCalls = tail?.toolCalls?.count ?? -1
        }
        return (derived.results, derived.chips, derived.durations, derived.turns)
    }

    /// 审批 UI（v0.8.11 互斥呈现）：手机在线 → 一行"已发送到手机"指引
    /// （回合照常挂起；手机先响应为准）；点"在本机处理"关掉透传收回卡片。
    @ViewBuilder
    private var approvalBar: some View {
        if (AppState.live?.remoteControlStore.isRemoteAttached) == true {
            HStack(spacing: 6) {
                Image(systemName: "iphone.radiowaves.left.and.right")
                    .foregroundStyle(appAccent)
                Text("Approval sent to your phone — handle it there")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                Button(String(localized: "Handle Here")) {
                    AppState.live?.remoteControlStore.approvalForwardingEnabled = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(appAccent.opacity(0.07)))
        } else if let plan = store.pendingPlan {
            PlanCard(plan: plan,
                     onApprove: { store.resolvePlan(.approve) },
                     onEditRun: { steps in store.resolvePlan(.edit, editedSteps: steps) },
                     onReject: { store.resolvePlan(.reject) })
        } else if let recovered = store.recoveredApproval, !store.isProcessing {
            recoveredApprovalBar(recovered)
        } else if let approval = store.pendingApproval {
            ToolApprovalBar(
                approval: approval,
                onAllowOnce: { store.resolveApproval(.allowOnce) },
                onAlwaysAllow: { store.resolveApproval(.alwaysAllow) },
                onDeny: { store.resolveApproval(.deny) },
                onAlwaysAllowOnSite: { _ in
                    // 站点级放行（0.8.1）：通用工具落成「工具 × 站点」规则；
                    // DPP pageAction 仍走 store 里的「站点 × 动作」授权。
                    store.resolveApproval(.alwaysAllow, siteGrant: true)
                },
                onDenyOnSite: { _ in
                    store.resolveApproval(.deny, siteGrant: true)
                },
                siteHost: store.pendingApprovalSiteHost,
                sourceFrameHost: store.pendingApprovalSourceFrameHost,
                onShowLivePage: {
                    PeekCenter.shared.showForApproval(
                        reason: String(localized: "Review the page before approving"))
                },
                onAllowRestOfTurn: { store.resolveApproval(.allowOnce, batch: true) },
                purchase: approval.purchase,
                purchaseNotes: approval.purchaseNotes,
                outbound: approval.outbound,
                outboundNotes: approval.outboundNotes,
                actionNotes: approval.actionNotes,
                explanation: approval.explanation,
                actionPlan: approval.actionPlan
            )
        }
    }

    /// 重启后恢复的待批操作（v0.8.80 批 3）：允许/拒绝后继续被打断的回合。
    private func recoveredApprovalBar(_ record: PendingApprovalSnapshot) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(appAccent)
            VStack(alignment: .leading, spacing: 4) {
                Text("A tool call from the interrupted turn was waiting for approval")
                    .font(.system(size: 12, weight: .semibold))
                Text(verbatim: record.toolName + " · " + record.risk)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                if !record.summary.isEmpty {
                    Text(record.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if let notes = record.actionNotes, !notes.isEmpty {
                    ForEach(Array(notes.prefix(3)), id: \.self) { note in
                        Label(note, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                }
                if let plan = record.actionPlan {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "Write preview expired after restart"))
                            .font(.system(size: 11, weight: .semibold))
                        Text(plan.preview.target + " · " + plan.preview.summary)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Text(String(localized: "Continue to ask the agent to propose this change again with a fresh preview."))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(String(plan.preview.planHash.prefix(12)))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    .accessibilityIdentifier("approval.recovered.planExpired")
                }
                if let explanation = record.explanation {
                    ApprovalDecisionReasonsView(explanation: explanation)
                } else if record.actionPlan == nil {
                    Text(String(localized: "This recovered approval did not save decision reasons."))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .accessibilityIdentifier("approval.decision.reasons.missing")
                }
                HStack(spacing: 8) {
                    if record.actionPlan != nil {
                        Button(String(localized: "Continue and Re-preview")) {
                            store.resolveRecoveredApproval(allow: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        Button(String(localized: "Dismiss")) {
                            store.discardRecoveredApproval()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        Button(String(localized: "Allow and Resume")) {
                            store.resolveRecoveredApproval(allow: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        Button(String(localized: "Deny and Resume")) {
                            store.resolveRecoveredApproval(allow: false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button(String(localized: "Dismiss")) {
                            store.discardRecoveredApproval()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(appAccent.opacity(0.07)))
        .contentColumnWidth(contentMaxWidth)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, force: Bool = false) {
        guard force || isPinnedToBottom else { return }
        // Instant reposition: per-token animated scrolls fight the user and
        // can desync under LazyVStack.
        proxy.scrollTo("__bottom__", anchor: .bottom)
        // 强制跟随（用户刚发消息 / 点"回到最新"）顺手恢复贴底状态：状态现在只由
        // 用户滚动改，程序化滚动得自己认领，否则"回到最新"按钮会一直挂着。
        if force { isPinnedToBottom = true }
    }

    private func exportMarkdown() {
        // 渲染收口在 AgentConversationExport（slash /export 与这里共用一份）。
        let lines = AgentConversationExport.markdown(
            store.messages, archived: store.archivedMessages() ?? [])

        let panel = NSSavePanel()
        panel.title = "Export Conversation"
        panel.nameFieldStringValue = "\(store.conversationTitle ?? "conversation").md"
        panel.allowedContentTypes = [.plainText]
        // 非阻塞（PERF-6）：runModal 冻结整个 app。
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? lines.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    // MARK: - Submit

    /// 最后一条用户消息 id（编辑重发按钮只挂它）。
    private var lastUserMessageID: UUID? {
        store.messages.last(where: { $0.role == .user })?.id
    }

    /// 进入编辑态：输入框回填原文；发送分流到 resendEdited。
    private func beginEditResend(_ message: AgentMessage) {
        editingMessageID = message.id
        inputText = message.content ?? ""
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    private var canSubmit: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !pendingImages.isEmpty || !pendingAttachments.isEmpty
    }

    /// A finished assistant turn is on top — offer a re-run.
    private var canRegenerate: Bool {
        !store.isProcessing && !store.awaitingQuestion && store.messages.last?.role == .assistant
    }

    /// 恢复 store 当前会话草稿到输入区（v0.9.48 A-19）。
    private func restoreDraftFromStoreIfNeeded() {
        guard let draft = store.restoredInputDraft() else {
            inputText = ""
            quotedMessage = nil
            pendingImages = []
            pendingAttachments = []
            pendingTabRefs = []
            return
        }
        inputText = draft.text
        quotedMessage = draft.quoted
        pendingImages = draft.images ?? []
        pendingAttachments = draft.attachments ?? []
        pendingTabRefs = []
    }

    private func scheduleDraftSave() {
        draftSaveTask?.cancel()
        draftSaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            store.updateCurrentInputDraft(text: inputText, quoted: quotedMessage,
                                          images: pendingImages, attachments: pendingAttachments)
        }
    }

    private func submit() {
        let text = inputText
        let images = pendingImages.isEmpty ? nil : pendingImages
        let files = pendingAttachments
        let tabRefs = pendingTabRefs
        let quote = quotedMessage
        quotedMessage = nil
        historyIndex = nil            // 输入历史由 sendMessage 记录（按对话）
        inputText = ""
        draftSaveTask?.cancel()
        store.clearCurrentInputDraft()
        // 编辑重发：改最后一条用户消息后重跑（图片/引用不参与编辑态）。
        if editingMessageID != nil {
            editingMessageID = nil
            store.resendEdited(text)
            return
        }
        pendingImages = []
        pendingAttachments = []
        pendingTabRefs = []
        guard !tabRefs.isEmpty else {
            if store.awaitingQuestion {
                store.sendFollowUp(text, images: images, attachments: files)
            } else {
                store.sendMessage(text, images: images, attachments: files, quote: quote)
            }
            return
        }
        // @ 引用：先把标签正文读成系统备注（异步，几百毫秒），再发回合——
        // 备注会并入本轮系统提示词，聊天记录里看不到大段正文。
        Task { @MainActor in
            await AgentTabReferenceInjector.appendNote(tabRefs, to: store)
            if store.awaitingQuestion {
                store.sendFollowUp(text, images: images, attachments: files)
            } else {
                store.sendMessage(text, images: images, quote: quote)
            }
        }
    }

    /// `@` 可引用的标签（活动窗口的 http(s) 标签；新标签页/desire:// 跳过）。
    private var tabCandidates: [AgentTabReference] {
        guard let manager = TabSessionCoordinator.shared.activeTabManager else { return [] }
        return manager.tabs.compactMap { tab in
            let url = tab.browser.webView.url?.absoluteString ?? tab.urlString
            guard url.hasPrefix("http://") || url.hasPrefix("https://") else { return nil }
            return AgentTabReference(id: tab.id, title: tab.displayTitle, url: url)
        }
    }

    // MARK: - Image attachments

    /// 文件附件（v0.9.19 ②-1）：PDF / Office / 文本，抽取文本后随消息带走。
    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Attach Files")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK else { return }
            let urls = Array(panel.urls.prefix(AttachmentCore.maxCount))
            Task { @MainActor in
                var added: [AttachmentCore.Attachment] = []
                for url in urls {
                    if let attachment = await AttachmentService.extract(from: url) {
                        added.append(attachment)
                    }
                }
                self.pendingAttachments.append(contentsOf: added)
            }
        }
    }

    private func pickImages() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Attach Images")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        // 非阻塞（PERF-6）。
        panel.begin { response in
            guard response == .OK else { return }
            let uris = panel.urls.compactMap { url -> String? in
                guard let image = NSImage(contentsOf: url) else { return nil }
                return ImageAttachment.dataURI(from: image)
            }
            self.pendingImages.append(contentsOf: uris)
        }
    }

    private func dropImages(_ providers: [NSItemProvider]) async {
        let uris = await ImageAttachment.dataURIs(from: providers)
        guard !uris.isEmpty else { return }
        pendingImages.append(contentsOf: uris)
    }
}

#Preview {
    let preference = AgentPreferenceStore()
    preference.model = "gpt-4o"
    let conversationStore = ConversationStore()
    let store = AgentSessionStore(preference: preference, conversationStore: conversationStore)
    return AgentPanel(store: store, conversationStore: conversationStore, promptCenter: store.promptCenter)
        .frame(width: 360, height: 560)
}
/// Tab Crew 进度条（0.3.1 起；v0.7.22 运行观察面；v0.7.27 补逐 worker 成本）：
/// 概要行（状态点 + 目标 + 取消/关闭）+ 每个 worker 的详情（当前步骤 / 已用时 /
/// 工具调用数 / token 与金额）。终态 worker 保留在条子里（悬停看结果），
/// 否则"跑完就消失"，看不到每个子任务花了多少。WorkerTask 是引用类型，进度靠
/// store 侧节流 objectWillChange 推动重绘；运行中的已用时用 TimelineView 自走。
struct CrewProgressStrip: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    let crew: AgentCrewStore.Crew
    /// 单价查询（与全 app 成本口径同源：未定价返回 nil → 只显示 token）。
    let price: (String?) -> ModelPrice?
    let onCancelAll: () -> Void

    private func tint(_ state: AgentCrewStore.WorkerTask.State) -> Color {
        switch state {
        case .pending: return Color.secondary.opacity(0.4)
        case .running: return appAccent
        case .done: return .green
        case .failed: return .red
        case .cancelled: return .secondary
        }
    }

    /// dispatch 上限就是 6 个；终态也保留。
    private var observedTasks: [AgentCrewStore.WorkerTask] {
        Array(crew.tasks.prefix(6))
    }

    private func costText(_ task: AgentCrewStore.WorkerTask) -> String? {
        guard let model = price(task.model),
              let usd = model.cost(promptTokens: task.promptTokens,
                                   completionTokens: task.completionTokens) else { return nil }
        return AgentUsage.formatUSD(usd)
    }

    private func elapsedText(_ task: AgentCrewStore.WorkerTask) -> String? {
        guard let start = task.startedAt else { return nil }
        return msText((task.finishedAt ?? Date()).timeIntervalSince(start))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Image(systemName: "person.3.sequence")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(crew.objective)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    ForEach(crew.tasks) { t in
                        Circle()
                            .fill(tint(t.state))
                            .frame(width: 8, height: 8)
                            .help("[\(t.index)] \(t.state.rawValue): \(t.instruction)")
                    }
                }
                Spacer(minLength: 8)
                if !crew.isSettled {
                    Button("Cancel", action: onCancelAll)
                        .buttonStyle(.plain)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        AgentCrewStore.shared.clear()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss")
                }
            }
            ForEach(observedTasks) { t in
                HStack(spacing: 6) {
                    Text("#\(t.index)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(t.instruction)
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                        .foregroundStyle(t.state == .cancelled ? .secondary : .primary)
                    if let persona = t.personaName, !persona.isEmpty {
                        Text(persona)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                            .accessibilityLabel(Text("Role \(persona)"))
                    }
                    if let model = t.modelOverride, !model.isEmpty {
                        Text(model)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .accessibilityLabel(Text("Model \(model)"))
                    }
                    if t.state == .running, let step = t.currentStep {
                        Text(step)
                            .font(.system(size: 10))
                            .foregroundStyle(appAccent)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if t.totalTokens > 0 {
                        Text(AgentUsage.formatTokens(t.totalTokens))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .help(t.model.map {
                                "\($0) · \(t.promptTokens) prompt / \(t.completionTokens) completion"
                            } ?? "\(t.promptTokens) prompt / \(t.completionTokens) completion")
                    }
                    if let cost = costText(t) {
                        Text(cost)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if t.toolCallCount > 0 {
                        Text("\(t.toolCallCount)×")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    if t.state == .running, let started = t.startedAt {
                        TimelineView(.periodic(from: started, by: 1)) { context in
                            Text(msText(context.date.timeIntervalSince(started)))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    } else if let elapsed = elapsedText(t) {
                        Text(elapsed)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 18)
                .help(t.result.map { String($0.prefix(400)) } ?? "")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(appAccent.opacity(0.08))
        .animation(.overlaySpring, value: crew.tasks.map { $0.state.rawValue })
    }

    private func msText(_ seconds: TimeInterval) -> String {
        seconds >= 60
            ? String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
            : String(format: "%.0fs", seconds)
    }
}


/// 上次 crew 的续跑提示（v0.9.4 件 2-2）：只在没有进行中 crew、且账本里
/// 确实有未完成任务时出现；Resume 需要二次确认，避免误触重跑。
private struct CrewHistoryStrip: View {
    let snapshot: CrewSnapshot
    let canResume: Bool
    let onResume: () -> Void
    let onDismiss: () -> Void
    @Environment(\.appAccent) private var appAccent: Color
    @State private var confirming = false

    private var runnable: Int {
        CrewLedgerCore.resumePlan(snapshot).runnable.count
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "person.3.sequence")
                .font(.system(size: 10))
                .foregroundStyle(appAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Last crew: \(snapshot.objective)"))
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                Text(String(localized: "\(snapshot.doneCount)/\(snapshot.tasks.count) done · \(runnable) unfinished"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button(String(localized: "Resume")) { confirming = true }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(!canResume)
            Button(String(localized: "Dismiss"), action: onDismiss)
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(appAccent.opacity(0.06))
        .alert(String(localized: "Resume this crew?"), isPresented: $confirming) {
            Button(String(localized: "Resume"), role: .destructive, action: onResume)
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Only unfinished tasks will run. Completed tasks are never rerun."))
        }
    }
}

extension Notification.Name {
    /// 集中搜索命中会话正文后请求跳转：userInfo 带 conversationID/messageID/query。
    /// 面板已展示该会话才响应（多窗口各面板按会话 id 认领）。
    static let agentJumpToMessage = Notification.Name("desire.agent.jumpToMessage")
}


/// 内容列限宽（v0.8.67）：nil = 通栏（独立窗口放开），非 nil = 居中限宽。
/// 统一修饰符，保证所有内容行走同一分支（同宽铁律不因参数化而破）。
extension View {
    @ViewBuilder
    func contentColumnWidth(_ maxWidth: CGFloat?) -> some View {
        if let maxWidth {
            self.frame(maxWidth: maxWidth)
        } else {
            self
        }
    }
}

/// 计划卡（v0.9.20 ②-1）：计划模式下 proposePlan 的结果——批准执行 / 编辑后执行 / 拒绝。
private struct PlanCard: View {
    let plan: AgentSessionStore.PendingPlan
    let onApprove: () -> Void
    let onEditRun: ([PlanModeCore.Step]) -> Void
    let onReject: () -> Void

    @State private var editing = false
    @State private var draft = ""
    @Environment(\.appAccent) private var appAccent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "list.clipboard")
                    .foregroundStyle(appAccent)
                Text(String(localized: "Plan for approval"))
                    .font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 6)
                Text(plan.title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if editing {
                TextEditor(text: $draft)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(height: 120)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                HStack(spacing: 8) {
                    Text(String(localized: "One step per line"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button(String(localized: "Cancel")) { editing = false }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Save & Run")) {
                        let steps = draft.components(separatedBy: .newlines)
                            .map { PlanModeCore.Step(summary: $0) }
                        onEditRun(steps)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            } else {
                ForEach(Array(plan.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(index + 1).")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                        Text(step.summary)
                            .font(.system(size: 11.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let notes = plan.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                HStack(spacing: 8) {
                    Button(String(localized: "Reject")) { onReject() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Spacer()
                    Button(String(localized: "Edit")) {
                        draft = plan.steps.map(\.summary).joined(separator: "\n")
                        editing = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button(String(localized: "Approve & Run")) { onApprove() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(appAccent.opacity(0.07)))
    }
}
