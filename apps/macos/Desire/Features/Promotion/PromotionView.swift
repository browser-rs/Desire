import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

/// 运营中心页（Agent 窗口侧栏「运营」目的地）：推广 / 自媒体 / 电商三专项
/// 共用一块工作台——目标、账号、帖子（草稿/已发/增长）、运营经验。
/// 数据全部来自 `PromotionStore`（与 Agent 工具、斜杠 /promote、桥
/// /promotion/* 同源）。起草、发布、采集、复盘这些"动作"走 Agent 对话
/// （promotion / media-operations / ecommerce-operations 技能），这里管台账
/// 与人工修正；「安排每周复盘」把持续学习闭环挂进定时任务。
struct PromotionView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.hidesAgentPageHeader) private var hidesPageHeader
    @ObservedObject private var store = PromotionStore.shared
    var onBack: () -> Void
    /// 点按「让智能体干活」的出口（Agent 窗口传入 store.sendMessage；
    /// 独立预览/桥快照可为 nil —— 按钮自动隐藏）。
    var onSendToAgent: ((String) -> Void)? = nil

    @State private var isCreatingGoal = false
    @State private var isCreatingCampaign = false
    @State private var isCreatingAccount = false
    @State private var isManagingAccounts = false
    @State private var sessionAccount: PromotionAccount?
    @State private var preparingPost: PromotionPost?
    @State private var readinessPost: PromotionPost?
    @State private var publishingPost: PromotionPost?
    @State private var revisionPost: PromotionPost?
    @State private var metricsEditorID: UUID?
    @State private var accountEditorID: UUID?
    @State private var lessonDraft = ""
    @State private var reportCopied = false
    /// 发布准备结果（填了 composer 后提示"还需你自己按发布"）。
    @State private var publishNote: String?
    @State private var isAddingMentionSource = false
    @State private var mentionQuery = "Desire"
    @State private var mentionScanning = false
    @State private var mentionNote: String?
    /// 自动化开关的刷新源（定时任务增删时重绘）。
    @ObservedObject private var scheduler = AgentScheduler.shared
    @ObservedObject private var playbookStore = PlaybookStore.shared
    /// DPP 运营就绪矩阵（v0.8.3）：渠道 → 适配包/能力/健康度。
    @ObservedObject private var dppAdapters = DPPAdapterStore.shared
    @State private var dppStudioRequest: DPPStudioRequest?
    @State private var accountChecks: [String: PromotionAccountHealth.Assessment] = [:]
    /// 账号健康结果持久化（v0.9.52 P-24）：跨离开页面/重启保留；按 accountID+host。
    @ObservedObject private var healthStore = PromotionAccountHealthStore.shared
    @State private var healthBatchRunning = false
    @State private var healthBatchCancel = false
    @State private var healthBatchProgress: (done: Int, total: Int) = (0, 0)
    @State private var checkingHosts: Set<String> = []
    @State private var healthAccountSelections: [String: UUID] = [:]
    @State private var runbookCampaign: PromotionCampaign?
    @State private var replyInteraction: PromotionInteraction?
    @State private var isCreatingExperiment = false
    @State private var editingExperiment: PromotionExperiment?
    @State private var historyExperiment: PromotionExperiment?
    @State private var showMetricsImport = false
    @State private var showReportArchive = false
    @State private var showBusinessPack = false
    @State private var businessPackMode: PromotionBusinessPackSheet.Mode = .export
    @State private var runningPlaybook: Playbook?
    @State private var editingPlaybook: Playbook?
    @State private var assetsCampaign: PromotionCampaign?
    @ObservedObject private var operationsLoop = OperationsLoop.shared
    @State private var loopRunning = false

    var body: some View {
        VStack(spacing: 0) {
            if !hidesPageHeader { header }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    goalsSection
                    campaignsSection
                    dppOpsSection
                    PromotionCalendarSection(onSendToAgent: onSendToAgent)
                    experimentsSection
                    PromotionMarketWatchSection(onSendToAgent: onSendToAgent)
                    PromotionGrowthSection()
                    mentionRadarSection
                    accountsSection
                    interactionsSection
                    automationSection
                    playbooksSection
                    ideasSection
                    draftsSection
                    publishedSection
                    lessonsSection
                    if store.goals.isEmpty && store.posts.isEmpty && store.accounts.isEmpty {
                        emptyState
                    }
                }
                .padding(12)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $isCreatingGoal) { PromotionGoalEditorSheet() }
        .sheet(isPresented: $isCreatingCampaign) { PromotionCampaignEditorSheet() }
        .sheet(item: $dppStudioRequest) { request in
            DPPStudioSheet(initialHost: request.host, initialPlatform: request.platform)
        }
        .sheet(item: $runbookCampaign) { campaign in
            PromotionRunbookSheet(campaign: campaign)
        }
        .sheet(item: $assetsCampaign) { campaign in
            PromotionCampaignAssetsSheet(campaign: campaign)
        }
        .sheet(item: $replyInteraction) { item in
            PromotionReplySheet(interaction: item, onSendToAgent: onSendToAgent)
        }
        .sheet(isPresented: $isCreatingExperiment) {
            PromotionExperimentEditorSheet()
        }
        .sheet(item: $editingExperiment) { experiment in
            PromotionExperimentEditorSheet(experiment: experiment)
        }
        .sheet(item: $historyExperiment) { experiment in
            PromotionExperimentDecisionHistorySheet(experiment: experiment)
        }
        .sheet(isPresented: $showReportArchive) {
            PromotionReportArchiveSheet()
        }
        .sheet(isPresented: $showBusinessPack) {
            PromotionBusinessPackSheet(mode: businessPackMode)
        }
        .sheet(isPresented: $showMetricsImport) {
            // 直通（v0.8.12 融合 15）：当前标签开着 CSV/TSV 表格时预填其文件，
            // 跳过文件选择器。
            PromotionMetricsImportSheet(
                initialFileURL: TabSessionCoordinator.shared.activeTabManager?.selectedTab.flatMap { $0.browser.spreadsheetViewerURL })
        }
        .sheet(item: $runningPlaybook) { playbook in
            PlaybookRunSheet(playbook: playbook) { prompt in
                onSendToAgent?(prompt)
            }
        }
        .sheet(item: $editingPlaybook) { playbook in
            PlaybookEditorSheet(playbook: playbook) { updated in
                _ = playbookStore.save(updated)
            }
        }
        .sheet(isPresented: $isCreatingAccount) { PromotionAccountEditorPanel() }
        .sheet(isPresented: $isManagingAccounts) { PromotionAccountManagementPanel() }
        .sheet(item: $sessionAccount) { PromotionAccountSessionSheet(account: $0) }
        .sheet(item: $preparingPost) { PromotionPrepareSheet(post: $0) }
        .sheet(item: $readinessPost) { PromotionReadinessSheet(post: $0) }
        .sheet(item: $revisionPost) { post in PromotionPostRevisionSheet(postID: post.id) }
        .sheet(isPresented: $isAddingMentionSource) { MentionSourceEditorSheet() }
        .sheet(item: $publishingPost) { post in
            PromotionPublishSheet(post: post)
        }
        .alert(String(localized: "Prepare to publish"),
               isPresented: Binding(get: { publishNote != nil },
                                    set: { if !$0 { publishNote = nil } })) {
            Button(String(localized: "OK"), role: .cancel) { publishNote = nil }
        } message: {
            Text(publishNote ?? "")
        }
        .onAppear {
            if mentionQuery == "Desire" { mentionQuery = store.mentionQuery }
        }
        .toolbar {
            if hidesPageHeader {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showMetricsImport = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .help(String(localized: "Import platform metrics (CSV/TSV)"))
                    Button {
                        runOperationsLoop()
                    } label: {
                        Image(systemName: loopRunning ? "gearshape.2" : "play.circle")
                    }
                    .help(loopRunning ? String(localized: "Loop running…") : String(localized: "Run operations loop now"))
                    .accessibilityIdentifier("ops.loop.run")
                    Button {
                        copyReport()
                    } label: {
                        Image(systemName: reportCopied ? "checkmark.circle" : "doc.text")
                    }
                    .help(String(localized: "Copy weekly report"))
                    Button {
                        showReportArchive = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .help(String(localized: "Weekly reports (freeze & export)…"))
                    .accessibilityIdentifier("promotion.reports.open")
                    Button {
                        businessPackMode = .export
                        showBusinessPack = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .help(String(localized: "Export Operations Data…"))
                    .accessibilityIdentifier("ops.businessPack.export")
                    Button {
                        businessPackMode = .importData
                        showBusinessPack = true
                    } label: {
                        Image(systemName: "tray.and.arrow.down")
                    }
                    .help(String(localized: "Import Operations Data…"))
                    .accessibilityIdentifier("ops.businessPack.import")
                    Menu {
                        Button(String(localized: "Word (.docx)")) { exportReport("docx") }
                        Button(String(localized: "RTF (.rtf)")) { exportReport("rtf") }
                    } label: {
                        Image(systemName: "arrow.up.doc")
                    }
                    .help(String(localized: "Export weekly report as a document"))
                    Button {
                        isCreatingCampaign = true
                    } label: {
                        Image(systemName: "megaphone.fill")
                    }
                    .help(String(localized: "New Campaign"))
                    Button {
                        isCreatingGoal = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .help(String(localized: "New Goal"))
                }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 6) {
            HoverIcon(systemName: "chevron.left", action: onBack, help: "Back")
            Image(systemName: "megaphone")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(appAccent)
            Text("Operations")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            HoverIcon(systemName: "square.and.arrow.down",
                      action: { showMetricsImport = true },
                      help: String(localized: "Import platform metrics (CSV/TSV)"))
            HoverIcon(systemName: loopRunning ? "gearshape.2" : "play.circle",
                      action: { runOperationsLoop() },
                      help: loopRunning ? String(localized: "Loop running…") : String(localized: "Run operations loop now"))
                .accessibilityIdentifier("ops.loop.run")
            HoverIcon(systemName: reportCopied ? "checkmark.circle" : "doc.text",
                      action: copyReport,
                      help: String(localized: "Copy weekly report"))
            HoverIcon(systemName: "clock.arrow.circlepath",
                      action: { showReportArchive = true },
                      help: String(localized: "Weekly reports (freeze & export)…"))
                .accessibilityIdentifier("promotion.reports.open")
            HoverIcon(systemName: "square.and.arrow.up",
                      action: {
                          businessPackMode = .export
                          showBusinessPack = true
                      },
                      help: String(localized: "Export Operations Data…"))
                .accessibilityIdentifier("ops.businessPack.export")
            HoverIcon(systemName: "tray.and.arrow.down",
                      action: {
                          businessPackMode = .importData
                          showBusinessPack = true
                      },
                      help: String(localized: "Import Operations Data…"))
                .accessibilityIdentifier("ops.businessPack.import")
            // 周报导出正式格式（v0.8.15）：docx/rtf（exportDocument 管道）——
            // 周报发出去就是附件而不是聊天气泡。
            Menu {
                Button(String(localized: "Word (.docx)")) { exportReport("docx") }
                Button(String(localized: "RTF (.rtf)")) { exportReport("rtf") }
            } label: {
                Image(systemName: "arrow.up.doc")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(String(localized: "Export weekly report as a document"))
            HoverIcon(systemName: "megaphone.fill", action: { isCreatingCampaign = true },
                      help: String(localized: "New Campaign"))
            HoverIcon(systemName: "plus", action: { isCreatingGoal = true },
                      help: String(localized: "New Goal"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Divider().opacity(0.6) }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "megaphone")
                .font(.system(size: 22))
                .foregroundStyle(.tertiary)
            Text("No goals or posts yet")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Tell the agent to run your operations — goals, accounts, content and lessons all live here.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    /// 运营循环：本地采集汇总 + 把待办清单交给 Agent 处理。
    private func runOperationsLoop() {
        guard !loopRunning else { return }
        loopRunning = true
        Task { @MainActor in
            let record = await OperationsLoop.shared.runNow(trigger: "manual")
            loopRunning = false
            guard record != nil, let report = operationsLoop.lastReport,
                  report.actionCount > 0 else { return }
            let todo = report.items.filter { !$0.isDone }
                .map { "• [\($0.kind.label)] \($0.title)" }
                .joined(separator: "\n")
            onSendToAgent?("每日运营循环结果（\(report.actionCount) 件事）：\n\(todo)\n\n逐件处理：需要发布/回复的先问我；数据/采集类直接做并汇报。")
        }
    }

    /// 复制运营周报（Markdown）到剪贴板——与 promotionReport 工具、桥 /promotion/report 同源。
    private func copyReport() {
        let markdown = PromotionReport.markdown(
            goals: store.goals, posts: store.posts,
            accounts: store.accounts, lessons: store.lessons,
            interactions: store.interactions,
            experiments: store.experiments)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        withAnimation(.transitionNormal) { reportCopied = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.transitionNormal) { reportCopied = false }
        }
    }

    /// 周报导出为 docx/rtf（v0.8.15 融合）：exportDocument 管道，
    /// 转好在 Finder 选中。
    private func exportReport(_ format: String) {
        let markdown = PromotionReport.markdown(
            goals: store.goals, posts: store.posts,
            accounts: store.accounts, lessons: store.lessons,
            interactions: store.interactions,
            experiments: store.experiments)
        let panel = NSSavePanel()
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "operations-weekly-\(stamp.string(from: Date())).\(format)"
        panel.allowedContentTypes = [format == "docx" ? .data : .rtf]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        guard DocumentText.exportDocument(content: markdown, format: format, to: dest) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([dest])
    }

    // MARK: - Goals

    private var activeProgress: [PromotionSummary.GoalProgress] {
        PromotionSummary.progress(goals: store.goals, posts: store.posts)
    }

    @ViewBuilder
    private var goalsSection: some View {
        if !store.goals.isEmpty {
            sectionHeader(String(localized: "Goals"), count: store.goals.count)
            VStack(spacing: 6) {
                ForEach(store.goals) { goal in
                    goalRow(goal)
                }
            }
        }
    }

    private func goalRow(_ goal: PromotionGoal) -> some View {
        let progress = activeProgress.first { $0.goalID == goal.id }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(goal.isActive ? appAccent : Color.secondary.opacity(0.4))
                    .frame(width: 6, height: 6)
                Text(goal.domain.label)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(appAccent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(appAccent.opacity(0.12)))
                Text(goal.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if progress?.isOverdue == true {
                    Text("⚠️ " + String(localized: "Overdue"))
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
                Spacer(minLength: 4)
                HoverIcon(systemName: goal.isActive ? "pause.fill" : "play.fill",
                          action: { store.setGoalActive(goal.id, active: !goal.isActive) },
                          help: goal.isActive ? String(localized: "Pause") : String(localized: "Resume"))
                HoverIcon(systemName: "trash", action: { store.removeGoal(goal.id) },
                          help: String(localized: "Delete"))
            }
            if !goal.objective.isEmpty {
                Text(goal.objective)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 10) {
                if !goal.platforms.isEmpty {
                    Text(goal.platforms.joined(separator: " · "))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if let target = goal.targetPosts {
                    Text(String(localized: "Published \(progress?.publishedCount ?? 0) / \(target)"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(progress?.isComplete == true ? appAccent : .secondary)
                } else if let count = progress?.publishedCount, count > 0 {
                    Text(String(localized: "\(count) published"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if let due = goal.dueDate {
                    Text(String(localized: "Due \(PromotionSummary.shortDate(due))"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                if let draftCount = progress?.draftCount, draftCount > 0 {
                    Text(String(localized: "\(draftCount) drafts"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.leading, 12)
        }
        .padding(10)
        .background(cardBackground)
    }

    // MARK: - Campaigns（v0.8.2）

    @ViewBuilder
    private var campaignsSection: some View {
        if !store.campaigns.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionHeader(String(localized: "Campaigns"), count: store.campaigns.count)
                    Spacer()
                    Button(String(localized: "New Campaign")) { isCreatingCampaign = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(appAccent)
                }
                ForEach(store.campaigns) { campaign in
                    campaignRow(campaign)
                }
            }
        }
    }

    private func campaignRow(_ campaign: PromotionCampaign) -> some View {
        let linked = store.posts(inCampaign: campaign.id)
        let drafts = linked.filter { $0.status == .draft }
        let published = linked.filter { $0.status == .published }
        let next = drafts.compactMap(\.plannedFor).min()
        let runbookProgress = campaign.runbook.map {
            PromotionRunbook.progress(steps: $0, campaignID: campaign.id, posts: linked)
        }
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "flag.checkered")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(appAccent)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(campaign.title)
                    .font(.system(size: 12.5, weight: .semibold))
                HStack(spacing: 6) {
                    Text(campaign.platforms.joined(separator: " / "))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    if let version = campaign.version, !version.isEmpty {
                        Text("v\(version)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text("\(published.count)/\(linked.count) " + String(localized: "published")
                     + " · \(drafts.count) " + String(localized: "draft(s)")
                     + (next.map { " · " + String(localized: "next") + " " + PromotionSummary.shortDate($0) } ?? "")
                     + (runbookProgress.map { " · Runbook \($0.done)/\($0.total)" } ?? ""))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                if !campaign.objective.isEmpty {
                    Text(campaign.objective)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Menu {
                ForEach(PromotionCampaign.Status.allCases, id: \.self) { status in
                    Button(status.label) {
                        store.updateCampaignStatus(campaign.id, status: status)
                    }
                    .disabled(campaign.status == status)
                }
                if let onSendToAgent {
                    Divider()
                    Button(String(localized: "Ask Agent to continue…")) {
                        onSendToAgent("继续推进运营战役「\(campaign.title)」：先看这条战役下的草稿与目标，按平台逐条检查/润色待审内容；任何发布或回复都必须先问我。")
                    }
                }
                Divider()
                Button(String(localized: "Campaign Assets…")) {
                    assetsCampaign = campaign
                }
                Button(String(localized: "Runbook…")) {
                    runbookCampaign = campaign
                }
                Divider()
                Button(String(localized: "Delete campaign"), role: .destructive) {
                    store.removeCampaign(campaign.id)
                }
            } label: {
                Text(campaign.status.label)
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(10)
        .background(cardBackground)
    }

    // MARK: - Experiments（v0.8.3）

    @ViewBuilder
    private var experimentsSection: some View {
        let items = store.experiments.sorted { $0.updatedAt > $1.updatedAt }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                sectionHeader(String(localized: "Experiments"), count: items.count)
                Spacer()
                Button(String(localized: "New Experiment")) { isCreatingExperiment = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(appAccent)
            }
            if items.isEmpty {
                Text(String(localized: "Define a hypothesis and variants; conclusions unlock only after each variant reaches the planned sample size."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(items) { experiment in
                    experimentRow(experiment)
                }
            }
        }
    }

    private func experimentRow(_ experiment: PromotionExperiment) -> some View {
        let report = PromotionExperimentAnalysis.report(experiment: experiment, posts: store.posts)
        let campaignName = experiment.campaignID.flatMap { id in
            store.campaigns.first { $0.id == id }?.title
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "flask")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(appAccent)
                Text(experiment.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(experiment.metric.label)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                if let campaignName {
                    Text(campaignName)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                experimentDecisionMenu(experiment)
                HoverIcon(systemName: "clock.arrow.circlepath",
                          action: { historyExperiment = experiment },
                          help: String(localized: "Decision History"))
                    .accessibilityIdentifier("promotion.experiment.history.\(experiment.id.uuidString)")
                HoverIcon(systemName: "pencil", action: { editingExperiment = experiment },
                          help: String(localized: "Edit"))
                HoverIcon(systemName: "trash", action: { store.removeExperiment(experiment.id) },
                          help: String(localized: "Delete"))
            }
            HStack(spacing: 8) {
                ForEach(Array(report.variants.enumerated()), id: \.offset) { _, result in
                    let average = result.average.map { String(format: "%.0f", $0) } ?? "—"
                    Text("\(result.variant) \(result.samples)/\(experiment.plannedSamples) · \(average)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(result.samples >= experiment.plannedSamples ? Color.secondary : Color.orange)
                }
                Spacer(minLength: 4)
                Text(experimentVerdict(report))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(report.isReady ? (report.leader == nil ? Color.secondary : Color.green) : Color.orange)
            }
            if !experiment.hypothesis.isEmpty {
                Text(experiment.hypothesis)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(cardBackground)
    }

    private func experimentDecisionMenu(_ experiment: PromotionExperiment) -> some View {
        Menu {
            ForEach(PromotionExperiment.Decision.allCases, id: \.self) { decision in
                Button(decision.label) {
                    requestDecision(experiment, decision: decision)
                }
                .disabled(decision == experiment.decision)
            }
        } label: {
            Text(experiment.decision.label)
                .font(.system(size: 9.5, weight: .medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(experimentDecisionColor(experiment.decision).opacity(0.12)))
                .foregroundStyle(experimentDecisionColor(experiment.decision))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func requestDecision(_ experiment: PromotionExperiment,
                                 decision: PromotionExperiment.Decision) {
        let report = PromotionExperimentAnalysis.report(experiment: experiment, posts: store.posts)
        if decision != .running, (!report.isReady || !report.comparable) {
            let alert = NSAlert()
            alert.messageText = String(localized: "Record this decision?")
            alert.informativeText = String(format: String(localized: "The current evidence is not ready or not comparable: %@. The snapshot will record this warning as-is."), report.detail)
            alert.addButton(withTitle: String(localized: "Record Decision"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let result = PromotionExperimentDecisionService.setDecision(
            experimentID: experiment.id, decisionRaw: decision.rawValue,
            confirm: true, note: nil)
        if result["ok"] as? Bool == true { return }
        let error = NSAlert()
        error.messageText = String(localized: "Could not record the decision")
        error.informativeText = result["error"] as? String ?? ""
        error.addButton(withTitle: String(localized: "OK"))
        error.runModal()
    }

    private func experimentVerdict(_ report: PromotionExperimentAnalysis.Report) -> String {
        if !report.isReady { return String(localized: "Not enough samples") }
        if let leader = report.leader { return String(localized: "\(leader) leads") }
        return String(localized: "Tied")
    }

    private func experimentDecisionColor(_ decision: PromotionExperiment.Decision) -> Color {
        switch decision {
        case .running: .blue
        case .adopted: .green
        case .rejected: .orange
        case .inconclusive: .secondary
        }
    }

    // MARK: - DPP Ops readiness（v0.8.3）

    /// 渠道 → DPP 运营适配包就绪矩阵：有适配包的显示能力与健康度，
    /// 没有的明确标"通用降级"并提供 Studio 入口。页面原生声明优先于适配包
    /// （这里只能看到已安装的包；站点自带声明在页面上生效）。
    @ViewBuilder
    private var dppOpsSection: some View {
        let channels = PromotionChannel.presets.filter(\.isEnabled)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                sectionHeader(String(localized: "DPP Ops"), count: channels.count)
                Spacer()
                if healthBatchRunning {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini)
                        Text(verbatim: "\(healthBatchProgress.done)/\(healthBatchProgress.total)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Button(String(localized: "Cancel")) { healthBatchCancel = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .accessibilityIdentifier("ops.health.checkAll.cancel")
                } else {
                    Button(String(localized: "Check All")) { checkAllAccounts(channels: channels) }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(appAccent)
                        .disabled(!channels.contains { healthSelection(for: $0).accountID != nil })
                        .help(String(localized: "Check all channels with selected accounts, in order"))
                        .accessibilityIdentifier("ops.health.checkAll")
                }
                Button(String(localized: "Reload")) { dppAdapters.reload() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(appAccent)
            }
            ForEach(channels) { channel in
                dppOpsRow(channel)
            }
            Text(String(localized: "Adapters are declarative JSON (no code). Publish/reply actions always require your approval; adapters you author are saved disabled until you enable them."))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }

    private func dppOpsRow(_ channel: PromotionChannel) -> some View {
        let host = channelHost(channel)
        let adapter = dppAdapters.adapters.first { !host.isEmpty && $0.matchesHost(host) }
        let report = adapter.map { DPPOpsContract.report(for: $0.protocolBody) }
        let capabilities = report?.orderedCapabilities ?? []
        let health = adapter.map { dppAdapters.health(of: $0.name) } ?? "ok"
        let selectedAccountID = healthAccountSelections[host]
        let candidateAccounts = store.accounts.filter(\.isActive)
        // 持久化结果优先（v0.9.52 P-24）：选中账号 → 该账号+host 记录；未选 → 该 host 最新一条。
        let persisted: PromotionAccountHealthStoreCore.Record? = {
            if let id = selectedAccountID {
                return healthStore.latest(accountID: id, host: host)
            }
            return healthStore.latestAnyAccount(host: host)
        }()
        let liveAssessment = accountChecks[host]
        let assessment: PromotionAccountHealth.Assessment? = liveAssessment ?? persisted.map { record in
            PromotionAccountHealth.Assessment(
                state: PromotionAccountHealth.State(rawValue: record.state) ?? .unknown,
                detail: record.detail, checkedAt: record.checkedAt, code: record.code)
        }
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: adapter == nil ? "exclamationmark.triangle" : "checkmark.seal")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(adapter == nil ? .orange : appAccent)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(channel.platform)
                        .font(.system(size: 12.5, weight: .semibold))
                    if let adapter {
                        Text(adapter.name)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                        if let version = adapter.opsVersion {
                            Text("ops/\(version)")
                                .font(.system(size: 9.5, weight: .medium))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.secondary.opacity(0.12)))
                                .foregroundStyle(.secondary)
                        }
                        if !dppAdapters.isEnabled(adapter) {
                            Text(String(localized: "disabled"))
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.orange)
                        }
                        if health != "ok" {
                            Text(health)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(health == "autoDisabled" ? .red : .orange)
                        }
                    }
                }
                Text(host.isEmpty ? String(localized: "No host configured") : host)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                if capabilities.isEmpty {
                    Text(String(localized: "No ops adapter — generic agent fallback (author one to make it deterministic)."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else {
                    Text(capabilities.map(\.shortLabel).joined(separator: " · "))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if let assessment {
                    HStack(spacing: 4) {
                        Image(systemName: assessment.state == .ready ? "checkmark.circle" : "info.circle")
                        Text(assessment.state.label)
                        if !assessment.detail.isEmpty {
                            Text("· " + assessment.detail)
                                .lineLimit(2)
                        }
                        if let record = persisted, liveAssessment == nil {
                            Text("· " + Self.relativeHealthTime(record.checkedAt))
                                .foregroundStyle(.tertiary)
                            if healthStore.isStale(record) {
                                Text(String(localized: "Stale"))
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.orange.opacity(0.12)))
                                    .accessibilityIdentifier("ops.health.stale")
                            }
                        }
                    }
                    .font(.system(size: 9.5))
                    .foregroundStyle(accountStateColor(assessment.state))
                    // A3 登录态指引（v0.8.8）：信号命中 → 一步式引导——打开
                    // 登录页（适配包 loginURL，缺省站点根）、说清 OAuth 弹窗预期、
                    // 登录完回来重新检查。
                    if assessment.state == .loginRequired {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Button(String(localized: "Open Login Page…")) {
                                    openLoginPage(channel: channel, host: host, adapter: adapter,
                                                  accountID: selectedAccountID)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button(String(localized: "Re-check After Login")) {
                                    checkAccount(channel: channel, host: host, adapter: adapter,
                                                 accountID: selectedAccountID)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Text(String(localized: "Login guidance: the login page opens in a new tab. Some sites use OAuth — a separate popup appears; complete it there and return. When done, click Re-check."))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Menu {
                    ForEach(candidateAccounts) { account in
                        Button("\(account.platform) · \(account.handle)") {
                            healthAccountSelections[host] = account.id
                        }
                    }
                } label: {
                    Text(selectedAccountID.flatMap { id in
                        candidateAccounts.first { $0.id == id }.map { "\($0.platform) · \($0.handle)" }
                    } ?? String(localized: "Select Account…"))
                    .font(.system(size: 10))
                    .lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(checkingHosts.contains(host))
                .accessibilityIdentifier("ops.health.account")
                .help(String(localized: "Account context is required — background checks use its isolated container, never the default browser session."))
                Button {
                    checkAccount(channel: channel, host: host, adapter: adapter, accountID: selectedAccountID)
                } label: {
                    if checkingHosts.contains(host) {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text(String(localized: "Check"))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("ops.health.check")
                .disabled(adapter == nil || selectedAccountID == nil || checkingHosts.contains(host))
                .help(String(localized: "Open the composer in a background tab and check login/composer readiness (read-only)"))
                Button(String(localized: "Author…")) {
                    dppStudioRequest = DPPStudioRequest(host: host, platform: channel.platform)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(cardBackground)
    }

    /// A3（v0.8.8）：打开渠道登录页——适配包 loginURL 优先，缺省站点根。
    /// v0.9.35 A-07：必须显式账号上下文，在账号容器打开并选中。
    private func openLoginPage(channel: PromotionChannel, host: String, adapter: DPPAdapter?,
                               accountID: UUID?) {
        guard let accountID else {
            accountChecks[host] = PromotionAccountHealth.Assessment(
                state: .contextInvalid,
                detail: String(localized: "Select an operations account first."),
                checkedAt: Date(), code: "account-context-required")
            return
        }
        let target = adapter?.loginURL?.trimmingCharacters(in: .whitespaces) ?? ""
        let raw = !target.isEmpty ? target : "https://\(host)"
        guard let url = URL(string: raw), url.scheme == "http" || url.scheme == "https" else { return }
        if case .failure(let failure) = AccountExecutionContextService.openScopedTab(
            accountID: accountID, url: url.absoluteString, reason: "login", makeActive: true) {
            accountChecks[host] = PromotionAccountHealth.Assessment(
                state: .contextInvalid, detail: failure.message, checkedAt: Date(),
                code: failure.code)
        }
    }

    private func checkAccount(channel: PromotionChannel, host: String, adapter: DPPAdapter?,
                              accountID: UUID?) {
        guard let accountID else { return }
        checkingHosts.insert(host)
        accountChecks[host] = nil
        Task { @MainActor in
            let result = await runHealthCheck(channel: channel, host: host,
                                              adapter: adapter, accountID: accountID)
            checkingHosts.remove(host)
            // 写进持久化 Store；内存态只作即时显示（离开页面/重启由 Store 保留）。
            accountChecks[host] = result
            _ = healthStore.record(assessment: result, host: host, accountID: accountID)
        }
    }

    /// 执行一次只读健康检查（不写入 Store；调用方负责落盘）。
    private func runHealthCheck(channel: PromotionChannel, host: String,
                                adapter: DPPAdapter?, accountID: UUID)
        async -> PromotionAccountHealth.Assessment {
        await PromotionAccountHealthChecker.check(
            channel: channel, accountID: accountID, adapter: adapter)
    }

    /// 某渠道当前选中的账号（healthAccountSelections[host]，缺省该渠道唯一活跃账号）。
    private func healthSelection(for channel: PromotionChannel)
        -> (accountID: UUID?, host: String, adapter: DPPAdapter?) {
        let host = channelHost(channel)
        let adapter = dppAdapters.adapters.first { !host.isEmpty && $0.matchesHost(host) }
        if let selected = healthAccountSelections[host] { return (selected, host, adapter) }
        let candidates = store.accounts.filter(\.isActive)
        let unique = candidates.count == 1 ? candidates[0].id : nil
        return (unique, host, adapter)
    }

    /// 顺序批量检查（v0.9.52 P-24）：并发 1；每完成一项立即落盘；取消后不再开下一个。
    private func checkAllAccounts(channels: [PromotionChannel]) {
        guard !healthBatchRunning else { return }
        let work = channels.compactMap { channel -> (PromotionChannel, String, DPPAdapter?, UUID)? in
            let selection = healthSelection(for: channel)
            guard let accountID = selection.accountID else { return nil }
            return (channel, selection.host, selection.adapter, accountID)
        }
        guard !work.isEmpty else { return }
        healthBatchRunning = true
        healthBatchCancel = false
        healthBatchProgress = (0, work.count)
        Task { @MainActor in
            for (index, item) in work.enumerated() {
                if healthBatchCancel { break }
                let assessment = await runHealthCheck(
                    channel: item.0, host: item.1, adapter: item.2, accountID: item.3)
                _ = healthStore.record(assessment: assessment, host: item.1, accountID: item.3)
                healthBatchProgress = (index + 1, work.count)
            }
            healthBatchRunning = false
            healthBatchCancel = false
        }
    }

    private static func relativeHealthTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func accountStateColor(_ state: PromotionAccountHealth.State) -> Color {
        switch state {
        case .ready: .green
        case .loginRequired, .contextInvalid: .orange
        case .adapterMissing, .adapterDisabled: .red
        case .noSignal, .unknown: .secondary
        }
    }

    /// 渠道对应的适配包匹配 host：优先 composer URL 的 host，其次平台名
    /// 归一化（适配包作者常用站点主域，匹配仍按 matchesHost 的精确/子域语义）。
    private func channelHost(_ channel: PromotionChannel) -> String {
        if let raw = channel.composerURL, let host = URL(string: raw)?.host, !host.isEmpty {
            return host.lowercased()
        }
        return channel.platform.lowercased().replacingOccurrences(of: " ", with: "")
    }

    // MARK: - Mention Radar（v0.8.2）

    @ViewBuilder
    private var mentionRadarSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                sectionHeader(String(localized: "Mention Radar"), count: store.mentionSources.count)
                Spacer()
                Menu(String(localized: "Add Source")) {
                    ForEach(MentionSource.presets) { preset in
                        Button(preset.name) {
                            _ = store.addMentionSource(name: preset.name,
                                                       platform: preset.platform,
                                                       searchURL: preset.searchURL)
                        }
                    }
                    Divider()
                    Button(String(localized: "Custom…")) { isAddingMentionSource = true }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .font(.system(size: 10.5))
            }
            if store.mentionSources.isEmpty {
                Text(String(localized: "Add a search or community entry to watch for mentions. Hits land in the interaction ledger — replies are always drafted first."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.mentionSources) { source in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(
                            get: { source.isEnabled },
                            set: { store.setMentionSourceEnabled(source.id, enabled: $0) }))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                        VStack(alignment: .leading, spacing: 1) {
                            Text(source.name)
                                .font(.system(size: 11.5, weight: .medium))
                            Text(source.searchURL)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 4)
                        HoverIcon(systemName: "trash", action: {
                            store.removeMentionSource(source.id)
                        }, help: String(localized: "Remove source"))
                    }
                    .padding(8)
                    .background(cardBackground)
                }
            }
            HStack(spacing: 8) {
                TextField(String(localized: "Keyword"), text: $mentionQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                Button(mentionScanning ? String(localized: "Scanning…") : String(localized: "Scan Now")) {
                    scanMentions()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(mentionScanning || store.enabledMentionSources.isEmpty
                          || mentionQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                if let last = store.lastMentionScanAt {
                    Text(String(localized: "Last scan \(PromotionSummary.shortDate(last))"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            if let mentionNote {
                Text(mentionNote)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func scanMentions() {
        let query = mentionQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        store.setMentionQuery(query)
        mentionScanning = true
        mentionNote = nil
        Task { @MainActor in
            let result = await MentionRadarScanner.scan(
                query: query, sources: store.mentionSources)
            mentionScanning = false
            mentionNote = String(localized: "Scanned \(result.scannedSources) source(s), added \(result.added) new mention(s).")
                + (result.errors.isEmpty ? "" : " · " + result.errors.prefix(2).joined(separator: "; "))
        }
    }

    // MARK: - Accounts（自媒体 / 电商专项）

    @ViewBuilder
    private var accountsSection: some View {
        HStack(spacing: 5) {
            sectionHeader(String(localized: "Accounts"), count: store.accounts.count)
            Spacer()
            Button("Manage Operations Accounts") { isManagingAccounts = true }
                .accessibilityIdentifier("ops.accounts.manage")
            HoverIcon(systemName: "plus.circle", action: { isCreatingAccount = true },
                      help: String(localized: "New Account"))
        }
        if store.accounts.isEmpty {
            Text("Add the accounts you run (掘金 / 公众号 / 小红书 / store…) — the agent tracks their growth from here.")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        } else {
            VStack(spacing: 6) {
                ForEach(store.accounts) { account in
                    accountRow(account)
                }
            }
        }
    }

    private func accountRow(_ account: PromotionAccount) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(account.domain.label)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(appAccent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(appAccent.opacity(0.12)))
                Button { sessionAccount = account } label: {
                    Image(systemName: "person.crop.rectangle.badge.checkmark")
                }
                .buttonStyle(.borderless)
                .help(String(localized: "Account Browser Session"))
                .accessibilityIdentifier("ops.account.session.\(account.id.uuidString)")
                Text("\(account.platform) · \(account.handle)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let urlString = account.url, let link = URL(string: urlString) {
                    Link(destination: link) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Button(String(localized: "Record Metrics")) {
                    withAnimation(.transitionNormal) {
                        accountEditorID = accountEditorID == account.id ? nil : account.id
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                HoverIcon(systemName: "slider.horizontal.3", action: { isManagingAccounts = true },
                          help: String(localized: "Manage Operations Accounts"))
            }
            HStack(spacing: 10) {
                if let latest = account.latest {
                    if let followers = latest.followers {
                        HStack(spacing: 3) {
                            Text(String(localized: "Followers"))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Text("\(followers)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            if let growth = account.followersGrowth, growth != 0 {
                                Text(growth > 0 ? "+\(growth)" : "\(growth)")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(growth > 0 ? appAccent : .orange)
                            }
                        }
                    }
                    Text(PromotionSummary.shortDate(latest.at))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Text("\(account.snapshots.count) " + String(localized: "snapshots"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    let trend = accountTrendPoints(account)
                    if trend.count >= 2 {
                        PromotionSparkline(points: trend, tint: appAccent)
                    }
                } else {
                    Text("No metrics yet")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            if !account.note.isEmpty {
                Text(account.note)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 10)
            }
            if accountEditorID == account.id {
                PromotionAccountMetricsEditor(account: account) {
                    accountEditorID = nil
                }
            }
        }
        .padding(10)
        .background(cardBackground)
    }

    // MARK: - Interactions（互动台账）

    @ViewBuilder
    private var interactionsSection: some View {
        let rows = PromotionReplyDesk.rows(interactions: store.interactions, accountLookup: {
            store.accountSnapshot(for: $0)
        })
        let summary = PromotionReplyDesk.summary(interactions: store.interactions)
        HStack(spacing: 6) {
            sectionHeader(String(localized: "Inbox"),
                          count: summary.pending > 0 ? summary.pending : store.interactions.count)
            if summary.overdue > 0 {
                Text(String(localized: "\(summary.overdue) overdue"))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.red)
            }
            Spacer()
            Text(String(localized: "\(summary.replyRate)% replied"))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
        }
        if store.interactions.isEmpty {
            Text("Comments and inquiries the agent finds land here — review replies before they go out.")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        } else {
            VStack(spacing: 4) {
                ForEach(rows.prefix(30)) { row in
                    interactionRow(row)
                }
            }
        }
    }

    private func interactionRow(_ row: PromotionReplyDesk.Row) -> some View {
        let item = row.interaction
        let authorName = item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(localized: "Author unknown (search snippet)")
            : item.author
        return HStack(alignment: .top, spacing: 6) {
            Image(systemName: interactionIcon(item.kind))
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.platform)
                        .font(.system(size: 10))
                        .foregroundStyle(appAccent)
                    Text(authorName)
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                    statusChip(item.status)
                    if item.status == .pending {
                        Text(ageLabel(row))
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(ageColor(row))
                    }
                    Spacer(minLength: 0)
                }
                Text(item.text)
                    .font(.system(size: 11.5))
                    .lineLimit(2)
                if let post = item.postTitle, !post.isEmpty {
                    Text("「\(post)」")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                if let reply = item.reply, !reply.isEmpty {
                    Text(String(localized: "Reply") + "：" + reply)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let evidence = item.replyEvidence {
                    Text(String(localized: "Reply evidence: \(evidence.kind.rawValue) · not platform-verified"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("ops.reply.row.evidence")
                }
                if item.status == .pending && (!row.blockers.isEmpty || !row.warnings.isEmpty) {
                    HStack(spacing: 4) {
                        ForEach(Array(row.blockers.enumerated()), id: \.offset) { _, code in
                            Text(code)
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.red.opacity(0.10)))
                        }
                        ForEach(Array(row.warnings.enumerated()), id: \.offset) { _, code in
                            Text(code)
                                .font(.system(size: 8.5, design: .monospaced))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange.opacity(0.10)))
                        }
                    }
                    .accessibilityIdentifier("ops.reply.row.blockers")
                }
            }
            Spacer(minLength: 4)
            if item.status == .pending {
                if row.blockers.contains(InteractionEvidenceCore.accountUnbound),
                   let accountID = item.accountID,
                   let account = store.accounts.first(where: { $0.id == accountID }) {
                    Button(String(localized: "Bind Account…")) { sessionAccount = account }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("ops.reply.bindAccount")
                }
                HoverIcon(systemName: "bubble.left.and.bubble.right", action: {
                    replyInteraction = item
                }, help: String(localized: "Open reply desk"))
                HoverIcon(systemName: "xmark.circle", action: {
                    _ = store.replyInteraction(id: item.id, reply: nil, status: .ignored,
                                               source: "user")
                }, help: String(localized: "Mark ignored"))
            }
            HoverIcon(systemName: "trash", action: { store.removeInteraction(item.id) },
                      help: String(localized: "Delete"))
        }
        .padding(8)
        .background(cardBackground)
    }

    private func ageLabel(_ row: PromotionReplyDesk.Row) -> String {
        if row.ageHours < 24 { return "\(Int(row.ageHours))h" }
        return "\(Int(row.ageHours / 24))d"
    }

    private func ageColor(_ row: PromotionReplyDesk.Row) -> Color {
        switch row.bucket {
        case .fresh: return .secondary
        case .aging: return .orange
        case .overdue: return .red
        }
    }

    private func interactionIcon(_ kind: PromotionInteraction.Kind) -> String {
        switch kind {
        case .comment: return "bubble.left"
        case .dm: return "envelope"
        case .mention: return "at"
        case .review: return "star"
        }
    }

    private func statusChip(_ status: PromotionInteraction.Status) -> some View {
        let label: String
        let color: Color
        switch status {
        case .pending: label = String(localized: "Pending reply"); color = .orange
        case .replied: label = String(localized: "Replied"); color = .green
        case .ignored: label = String(localized: "Ignored"); color = .secondary
        }
        return Text(label)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    // MARK: - Automation（持续学习闭环的自动部分）

    private var automationSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionHeader(String(localized: "Automation"), count: 0)
            automationRow(.dailyCollect,
                          icon: "sun.max",
                          label: String(localized: "Daily collection"),
                          detail: String(localized: "21:00 daily — refresh account/post numbers so growth curves stay continuous"))
            automationRow(.weeklyReview,
                          icon: "calendar.badge.clock",
                          label: String(localized: "Weekly review"),
                          detail: String(localized: "Monday 10:00 — compare growth, distil lessons, plan next week"))
            automationRow(.dailyTopics,
                          icon: "flame",
                          label: String(localized: "Daily topic scout"),
                          detail: String(localized: "09:30 daily — scan hot lists and stock 3-5 ideas into the idea backlog"))
            automationRow(.mentionScan,
                          icon: "dot.radiowaves.left.and.right",
                          label: String(localized: "Mention radar (daily)"),
                          detail: String(localized: "09:45 daily — scan the sources above for new mentions (no model, no window needed)"))
            operationsLoopRow()
        }
    }

    private func operationsLoopRow() -> some View {
        let isOn = OperationsLoop.shared.isScheduled
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isOn ? appAccent : Color.secondary)
                .frame(width: 16)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Operations daily loop"))
                    .font(.system(size: 12, weight: .medium))
                Text(String(localized: "09:00 daily — deterministic read-only mention scan, competitor check, attribution and inbox collection (no model, no publish/reply)"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                if let run = operationsLoop.lastRun {
                    Text(OperationsRunCore.summaryLine(run))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("ops.loop.summary")
                    Text(run.steps.prefix(4).map { step -> String in
                        "\(step.kind.rawValue): \(step.status.rawValue)" + (step.code.map { " (\($0))" } ?? "")
                    }.joined(separator: " · "))
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                        .accessibilityIdentifier("ops.loop.steps")
                } else {
                    Text(String(localized: "No runs yet"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .accessibilityIdentifier("ops.loop.summary")
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { OperationsLoop.shared.isScheduled },
                set: { on in
                    if on { OperationsLoop.shared.schedule() }
                    else { OperationsLoop.shared.unschedule() }
                }))
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    private func automationRow(_ kind: PromotionAutomation.Kind, icon: String,
                               label: String, detail: String) -> some View {
        let isOn = PromotionAutomation.isScheduled(kind)
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isOn ? appAccent : Color.secondary)
                .frame(width: 16)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { PromotionAutomation.isScheduled(kind) },
                set: { on in
                    if on { PromotionAutomation.schedule(kind) }
                    else { PromotionAutomation.remove(kind) }
                }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(10)
        .background(cardBackground)
    }

    // MARK: - Playbooks（v0.8.2）

    @ViewBuilder
    private var playbooksSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                sectionHeader(String(localized: "Playbooks"), count: playbookStore.playbooks.count)
                Spacer()
                Button(String(localized: "New")) {
                    editingPlaybook = Playbook(name: "", instructions: "")
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(appAccent)
                Menu(String(localized: "Add Template")) {
                    ForEach(PlaybookTemplate.all(version: WhatsNewStore.shared.versionName)) { template in
                        Button(template.name) {
                            _ = playbookStore.save(template)
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .font(.system(size: 10.5))
            }
            if playbookStore.playbooks.isEmpty {
                Text(String(localized: "No playbooks — add a template or ask the agent to create one."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(playbookStore.playbooks) { playbook in
                    HStack(spacing: 8) {
                        Image(systemName: "book.pages")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(appAccent)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(playbook.name)
                                .font(.system(size: 11.5, weight: .medium))
                            if !playbook.summary.isEmpty {
                                Text(playbook.summary)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        Button(String(localized: "Run")) {
                            runningPlaybook = playbook
                        }
                        .controlSize(.small)
                        .disabled(onSendToAgent == nil)
                        Menu {
                            if let task = playbookStore.scheduledTask(for: playbook) {
                                Text(String(localized: "Scheduled: \(task.recurrenceText)"))
                                Button(String(localized: "Remove schedule"), role: .destructive) {
                                    playbookStore.unschedule(playbook)
                                }
                                Divider()
                            }
                            Button(String(localized: "Daily at 09:00")) {
                                playbookStore.schedule(playbook, recurrence: .daily(hour: 9, minute: 0))
                            }
                            Button(String(localized: "Weekly on Monday 10:00")) {
                                playbookStore.schedule(playbook, recurrence: .weekly(weekday: 2, hour: 10, minute: 0))
                            }
                        } label: {
                            Image(systemName: "clock")
                                .font(.system(size: 10))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(!PlaybookRun.missingRequired(playbook, values: [:]).isEmpty)
                        .help("Schedule with default parameter values")
                        HoverIcon(systemName: "pencil", action: {
                            editingPlaybook = playbook
                        }, help: String(localized: "Edit playbook"))
                        HoverIcon(systemName: "trash", action: {
                            playbookStore.delete(playbook.id)
                        }, help: String(localized: "Delete playbook"))
                    }
                    .padding(8)
                    .background(cardBackground)
                }
            }
        }
    }

    // MARK: - Ideas（选题库）

    @ViewBuilder
    private var ideasSection: some View {
        let ideas = PromotionSummary.ideas(posts: store.posts)
        if !ideas.isEmpty {
            sectionHeader(String(localized: "Ideas"), count: ideas.count)
            VStack(spacing: 4) {
                ForEach(ideas) { idea in
                    ideaRow(idea)
                }
            }
        }
    }

    private func ideaRow(_ idea: PromotionPost) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "lightbulb")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Text(idea.title)
                .font(.system(size: 12))
                .lineLimit(2)
            Spacer(minLength: 4)
            Text(idea.platform)
                .font(.system(size: 10))
                .foregroundStyle(appAccent)
            if onSendToAgent != nil {
                HoverIcon(systemName: "square.and.pencil", action: {
                    onSendToAgent?("用 promotion 技能把选题「\(idea.title)」（\(idea.platform)）起草成草稿（先给我看全文，别发布）——写成后 promotionSave 用 id 更新这个选题为 draft。")
                }, help: String(localized: "Draft this idea with the agent"))
            }
            HoverIcon(systemName: "clock.arrow.circlepath", action: { revisionPost = idea },
                      help: String(localized: "Post Revisions…"))
            HoverIcon(systemName: "doc.on.doc", action: { copyTitle(idea) },
                      help: String(localized: "Copy"))
            HoverIcon(systemName: "trash", action: { store.removePost(idea.id) },
                      help: String(localized: "Delete"))
        }
        .padding(8)
        .background(cardBackground)
    }

    private func copyTitle(_ post: PromotionPost) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(post.title, forType: .string)
    }

    // MARK: - Drafts

    @ViewBuilder
    private var draftsSection: some View {
        let drafts = PromotionSummary.outstandingDrafts(posts: store.posts)
        if !drafts.isEmpty {
            sectionHeader(String(localized: "Drafts"), count: drafts.count)
            VStack(spacing: 6) {
                ForEach(drafts) { post in
                    draftRow(post)
                }
            }
        }
    }

    private func draftRow(_ post: PromotionPost) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(post.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(post.platform)
                        .font(.system(size: 10))
                        .foregroundStyle(appAccent)
                    if let variant = post.variantLabel {
                        Text(variant)
                            .font(.system(size: 9.5, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                            .foregroundStyle(.secondary)
                    }
                    Text(PromotionSummary.shortDate(post.createdAt))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    if let planned = post.plannedFor {
                        Text(String(localized: "Planned \(PromotionSummary.shortDate(planned))"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.orange)
                    }
                }
            }
            Spacer(minLength: 4)
            if onSendToAgent != nil {
                HoverIcon(systemName: "paperplane", action: {
                    onSendToAgent?("把草稿「\(post.title)」（\(post.platform)）按 promotion 流程推进：先给我确认最终稿，我点头后发布；发布成功用 promotionSave 更新为 published 并带上 URL。")
                }, help: String(localized: "Let the agent publish this draft"))
            }
            HoverIcon(systemName: "doc.on.doc", action: { copyBody(post) },
                      help: String(localized: "Copy Body"))
            HoverIcon(systemName: "clock.arrow.circlepath", action: { revisionPost = post },
                      help: String(localized: "Post Revisions…"))
            HoverIcon(systemName: "checklist", action: { readinessPost = post },
                      help: String(localized: "Check Readiness"))
            HoverIcon(systemName: "safari", action: { prepare(post) },
                      help: String(localized: "Open the composer and fill this draft (you press Publish)"))
            Button(String(localized: "Mark Published")) {
                publishingPost = post
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            HoverIcon(systemName: "trash", action: { store.removePost(post.id) },
                      help: String(localized: "Delete"))
        }
        .padding(10)
        .background(cardBackground)
    }

    // MARK: - Published

    @ViewBuilder
    private var publishedSection: some View {
        let published = PromotionSummary.recentPublished(posts: store.posts, limit: 50)
        if !published.isEmpty {
            sectionHeader(String(localized: "Published"), count: published.count)
            VStack(spacing: 6) {
                ForEach(published) { post in
                    publishedRow(post)
                }
            }
        }
    }

    private func publishedRow(_ post: PromotionPost) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(post.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        Text(post.platform)
                            .font(.system(size: 10))
                            .foregroundStyle(appAccent)
                        if let variant = post.variantLabel {
                            Text(variant)
                                .font(.system(size: 9.5, weight: .medium))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.secondary.opacity(0.12)))
                                .foregroundStyle(.secondary)
                        }
                        if let date = post.publishedAt {
                            Text(PromotionSummary.shortDate(date))
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                        if let urlString = post.url, let link = URL(string: urlString) {
                            Link(link.host() ?? urlString, destination: link)
                                .font(.system(size: 10))
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 4)
                if onSendToAgent != nil {
                    HoverIcon(systemName: "arrow.clockwise", action: {
                        let target = post.url ?? "帖子页"
                        onSendToAgent?("刷新帖子「\(post.title)」的数据：回访 \(target)（有适配包用视图，否则 getPageText）读浏览/点赞/评论，用 promotionMetrics 写回。")
                    }, help: String(localized: "Ask the agent to refresh metrics"))
                }
                if !post.body.isEmpty {
                    HoverIcon(systemName: "doc.on.doc", action: { copyBody(post) },
                              help: String(localized: "Copy Body"))
                }
                Button(String(localized: "Record Metrics")) {
                    withAnimation(.transitionNormal) {
                        metricsEditorID = metricsEditorID == post.id ? nil : post.id
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                HoverIcon(systemName: "clock.arrow.circlepath", action: { revisionPost = post },
                          help: String(localized: "Post Revisions…"))
                HoverIcon(systemName: "trash", action: { store.removePost(post.id) },
                          help: String(localized: "Delete"))
            }
            metricsLine(post)
            if metricsEditorID == post.id {
                PromotionMetricsEditor(post: post) {
                    metricsEditorID = nil
                }
            }
        }
        .padding(10)
        .background(cardBackground)
    }

    @ViewBuilder
    private func metricsLine(_ post: PromotionPost) -> some View {
        if let m = post.latestMetrics, !m.isEmpty {
            HStack(spacing: 10) {
                if let v = m.views {
                    HStack(spacing: 3) {
                        metric(String(localized: "Views"), v)
                        if let growth = MetricProvenanceCore.growth(for: post)?.delta, growth != 0 {
                            Text(growth > 0 ? "+\(growth)" : "\(growth)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(growth > 0 ? appAccent : .orange)
                        }
                    }
                    let trend = postTrendPoints(post)
                    if trend.count >= 2 {
                        PromotionSparkline(points: trend, tint: appAccent)
                    }
                }
                if let l = m.likes { metric(String(localized: "Likes"), l) } else { metricMissing(String(localized: "Likes")) }
                if let c = m.comments { metric(String(localized: "Comments"), c) } else { metricMissing(String(localized: "Comments")) }
                if let at = m.collectedAt {
                    Text(PromotionSummary.shortDate(at))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                if let provenance = post.latestProvenance, !provenance.isEmpty {
                    Text(MetricProvenanceCore.sourceDisplay(provenance))
                        .font(.system(size: 9.5, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("promotion.metric.source")
                    if let start = provenance.windowStart, let end = provenance.windowEnd {
                        Text("\(PromotionSummary.shortDate(start))~\(PromotionSummary.shortDate(end))")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                            .accessibilityIdentifier("promotion.metric.window")
                    }
                }
            }
            .padding(.leading, 10)
        } else {
            Text("No metrics yet")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.leading, 10)
        }
    }

    private func metric(_ label: String, _ value: Int) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text("\(value)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
        }
    }

    private func metricMissing(_ label: String) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text("—")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
        .help(String(localized: "Not measured — displayed as missing, not zero"))
    }

    // MARK: - Lessons（持续学习）

    private var lessonsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionHeader(String(localized: "Lessons"), count: store.lessons.count)
            HStack(spacing: 6) {
                TextField(String(localized: "Record a reusable lesson from the data…"), text: $lessonDraft)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onSubmit { addLesson() }
                Button(String(localized: "Add")) { addLesson() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(lessonDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if store.lessons.isEmpty {
                Text("Findings distilled during reviews land here and are fed back into the next drafts.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 4) {
                    ForEach(store.lessons.sorted(by: { $0.createdAt > $1.createdAt })) { lesson in
                        lessonRow(lesson)
                    }
                }
            }
        }
    }

    private func lessonRow(_ lesson: PromotionLesson) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: lesson.source == .user ? "person.fill" : "sparkles")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(lesson.text)
                    .font(.system(size: 11.5))
                    .lineLimit(3)
                HStack(spacing: 6) {
                    if let domain = lesson.domain {
                        Text(domain.label)
                            .font(.system(size: 9.5))
                            .foregroundStyle(appAccent)
                    }
                    if let platform = lesson.platform {
                        Text(platform)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                    Text(PromotionSummary.shortDate(lesson.createdAt))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 4)
            HoverIcon(systemName: "trash", action: { store.removeLesson(lesson.id) },
                      help: String(localized: "Delete"))
        }
        .padding(8)
        .background(cardBackground)
    }

    private func addLesson() {
        let text = lessonDraft
        lessonDraft = ""
        _ = store.addLesson(text: text, source: .user)
    }

    // MARK: - Shared bits

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(.secondary)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private func copyBody(_ post: PromotionPost) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(post.body, forType: .string)
    }

    /// 发布准备：开 composer 并填入草稿；最终发布按钮仍由用户按。
    private func prepare(_ post: PromotionPost) {
        preparingPost = post
    }

    private func accountTrendPoints(_ account: PromotionAccount) -> [(Date, Double)] {
        account.snapshots.compactMap { snapshot in
            snapshot.followers.map { (snapshot.at, Double($0)) }
        }
    }

    private func postTrendPoints(_ post: PromotionPost) -> [(Date, Double)] {
        post.metricHistory.compactMap { snapshot in
            snapshot.views.map { (snapshot.at, Double($0)) }
        }
    }
}

// MARK: - 迷你趋势（账号粉丝 / 帖子浏览的快照序列）

private struct PromotionSparkline: View {
    let points: [(Date, Double)]
    var tint: Color

    var body: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                LineMark(x: .value("t", point.0), y: .value("v", point.1))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(tint)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartPlotStyle { plot in plot.background(Color.clear) }
        .frame(width: 68, height: 20)
    }
}

// MARK: - 新建目标（Sheet）

/// 目标编辑器：标题/说明/领域/平台/条数/截止。保存走 PromotionStore.addGoal。
private struct PromotionGoalEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var objective = ""
    @State private var domain: OperationDomain = .promotion
    @State private var platforms = ""
    @State private var hasTarget = false
    @State private var target = 2
    @State private var hasDue = false
    @State private var due = Date().addingTimeInterval(7 * 86_400)

    var body: some View {
        DesireSheetScaffold(
            icon: "target",
            title: "New Goal",
            width: 380,
            height: 420,
            scrollsContent: false,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("", selection: $domain) {
                        ForEach(OperationDomain.allCases, id: \.self) { d in
                            Text(d.label).tag(d)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    TextField(String(localized: "Title"), text: $title)
                        .textFieldStyle(.roundedBorder)
                    TextField(String(localized: "Objective"), text: $objective)
                        .textFieldStyle(.roundedBorder)
                    TextField(String(localized: "Platforms"), text: $platforms)
                        .textFieldStyle(.roundedBorder)
                    Toggle(String(localized: "Target posts"), isOn: $hasTarget)
                    if hasTarget {
                        Stepper("\(target)", value: $target, in: 1...100)
                    }
                    Toggle(String(localized: "Due date"), isOn: $hasDue)
                    if hasDue {
                        DatePicker("", selection: $due, displayedComponents: .date)
                            .labelsHidden()
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Add")) { save() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        )
    }

    private func save() {
        PromotionStore.shared.addGoal(
            title: title,
            objective: objective,
            domain: domain,
            platforms: platforms.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) },
            targetPosts: hasTarget ? target : nil,
            dueDate: hasDue ? due : nil)
        dismiss()
    }
}

// MARK: - 新建账号（Sheet）

/// 账号建档：领域/平台/账号名/主页/备注。保存走 PromotionStore.saveAccount（upsert）。
// MARK: - 标记已发布（Sheet）

/// 把草稿标记为已发布：内容已在站点上线后调用，附上帖子 URL。
private struct PromotionPublishSheet: View {
    @Environment(\.dismiss) private var dismiss
    let post: PromotionPost
    @State private var url = ""

    var body: some View {
        DesireSheetScaffold(
            icon: "paperplane",
            title: "Mark Published",
            subtitle: "[\(post.platform)] \(post.title)",
            width: 380,
            height: 230,
            scrollsContent: false,
            actions: { EmptyView() },
            content: {
                TextField(String(localized: "Post URL"), text: $url)
                    .textFieldStyle(.roundedBorder)
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Mark Published")) {
                        PromotionStore.shared.markPublished(post.id, url: url)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        )
    }

}

// MARK: - 帖子数据编辑（行内）

/// 已发帖的互动数据录入：浏览/点赞/评论三个数字（留空 = 该平台没这项）。
private struct PromotionMetricsEditor: View {
    let post: PromotionPost
    var onDone: () -> Void

    @State private var views = ""
    @State private var likes = ""
    @State private var comments = ""
    @State private var sourceKind = "manual"
    @State private var windowStart = ""
    @State private var windowEnd = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                field(String(localized: "Views"), text: $views)
                field(String(localized: "Likes"), text: $likes)
                field(String(localized: "Comments"), text: $comments)
                Picker(String(localized: "Source"), selection: $sourceKind) {
                    Text("manual").tag("manual")
                    Text("csv").tag("csv")
                    Text("dpp").tag("dpp")
                    Text("api").tag("api")
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 82)
                .accessibilityIdentifier("promotion.metric.sourcePicker")
                windowField(String(localized: "From"), text: $windowStart)
                windowField(String(localized: "To"), text: $windowEnd)
                Button(String(localized: "Save")) { save() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button(String(localized: "Cancel")) { onDone() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            if let error {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
            }
        }
        .padding(.leading, 10)
        .onAppear {
            views = post.metrics?.views.map(String.init) ?? ""
            likes = post.metrics?.likes.map(String.init) ?? ""
            comments = post.metrics?.comments.map(String.init) ?? ""
            sourceKind = MetricProvenanceCore.canonicalSource(post.latestProvenance?.sourceKind) ?? "manual"
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            windowStart = post.latestProvenance?.windowStart.map { formatter.string(from: $0) } ?? ""
            windowEnd = post.latestProvenance?.windowEnd.map { formatter.string(from: $0) } ?? ""
        }
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField("–", text: text)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 64)
        }
    }

    private func windowField(_ label: String, text: Binding<String>) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField(String(localized: "yyyy-MM-dd"), text: text)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 82)
        }
    }

    private func save() {
        let startText = windowStart.trimmingCharacters(in: .whitespacesAndNewlines)
        let endText = windowEnd.trimmingCharacters(in: .whitespacesAndNewlines)
        if startText.isEmpty != endText.isEmpty {
            error = String(localized: "Provide both window start and end, or leave both empty.")
            return
        }
        var startDate: Date?
        var endDate: Date?
        if !startText.isEmpty {
            guard let start = MetricProvenanceCore.parseDate(startText),
                  let end = MetricProvenanceCore.parseDate(endText),
                  start <= end else {
                error = String(localized: "Use valid yyyy-MM-dd dates with start on or before end.")
                return
            }
            startDate = start
            endDate = end
        }
        let provenance = PromotionPost.MetricProvenance(
            sourceKind: sourceKind, observedAt: Date(),
            windowStart: startDate, windowEnd: endDate)
        guard PromotionStore.shared.recordMetrics(
            idOrURL: post.id.uuidString,
            views: Int(views.trimmingCharacters(in: .whitespaces)),
            likes: Int(likes.trimmingCharacters(in: .whitespaces)),
            comments: Int(comments.trimmingCharacters(in: .whitespaces)),
            provenance: provenance) != nil else {
            error = String(localized: "Could not save metrics.")
            return
        }
        onDone()
    }
}

// MARK: - 账号数据编辑（行内）

/// 账号快照录入：粉丝/近期浏览/近期点赞（留空 = 该平台没这项）。
private struct PromotionAccountMetricsEditor: View {
    let account: PromotionAccount
    var onDone: () -> Void

    @State private var followers = ""
    @State private var views = ""
    @State private var likes = ""

    var body: some View {
        HStack(spacing: 8) {
            field(String(localized: "Followers"), text: $followers)
            field(String(localized: "Views"), text: $views)
            field(String(localized: "Likes"), text: $likes)
            Button(String(localized: "Save")) { save() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button(String(localized: "Cancel")) { onDone() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.leading, 10)
        .onAppear {
            followers = account.latest?.followers.map(String.init) ?? ""
            views = account.latest?.views.map(String.init) ?? ""
            likes = account.latest?.likes.map(String.init) ?? ""
        }
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField("–", text: text)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 64)
        }
    }

    private func save() {
        PromotionStore.shared.recordAccountMetrics(
            idOrHandle: account.id.uuidString,
            followers: Int(followers.trimmingCharacters(in: .whitespaces)),
            views: Int(views.trimmingCharacters(in: .whitespaces)),
            likes: Int(likes.trimmingCharacters(in: .whitespaces)))
        onDone()
    }
}
