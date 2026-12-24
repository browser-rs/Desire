import AppKit
import os
import SwiftUI

/// Memory manager: inspect and edit the agent's layered memory — the L0
/// profile, L1 learned facts (pin / edit / delete), and L2 conversation
/// summaries. Memory must be a glass box, not a black box.
struct AgentMemoryView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.hidesAgentPageHeader) private var hidesPageHeader
    var onBack: () -> Void
    /// 当前浏览器档案（v0.9.7 件 ②-1）：nil = Default；面板按档案过滤。
    var profileID: UUID? = nil
    /// 打开来源会话（v0.9.33 A-02）：可选，由 AgentPanel 注入。
    var onOpenConversation: ((UUID) -> Void)? = nil

    @ObservedObject private var memory = AgentMemoryStore.shared
    @State private var newFact = ""
    /// 冲突复核向导（v0.7.22）：手动添加的即时复核 / 自动抽取的队列复核。
    struct ConflictSheetPayload: Identifiable {
        let id = UUID()
        let mode: AgentMemoryConflictSheet.Mode
    }
    @State private var conflictSheet: ConflictSheetPayload?
    @State private var editingFactID: UUID?
    @State private var editingText = ""
    @State private var showClearConfirmation = false
    /// 体检报告弹窗（v0.8.73 批 2）。
    @State private var checkupReport: String?
    @State private var isRunningCheckup = false
    @State private var exportedURL: URL?
    /// 事实搜索与筛选（v0.7.28）。
    @State private var factSearch = ""
    /// 批量清理模式（v0.8.17 记忆时间线）：勾选多条一次删除。
    @State private var isSelectingFacts = false
    @State private var selectedFactIDs: Set<UUID> = []
    @State private var factFilter: MemoryModels.FactFilter = .all
    /// 排序档（v0.8.63 批 1）：最近更新/最常用/最近使用。
    @State private var factSort: MemoryModels.FactSortOrder = .recentlyUpdated
    /// 站点遗忘（v0.9.16 ②-2）：先预览计数，确认后才删。
    @State private var showForgetSite = false
    @State private var forgetHost = ""
    @State private var forgetPlan: MemoryWriteCore.ForgetPlan?
    /// 显式范围纠正（v0.9.33 A-02）。
    @State private var scopeCorrectionFact: MemoryFact?
    /// 记忆导入预览 Sheet（v0.9.45 A-16）：先预览/确认，关闭不写。
    @State private var showImportSheet = false

    private var filteredFacts: [MemoryFact] {
        let pendingIDs = Set(memory.pendingConflicts.map(\.factID))
        return MemoryModels.sortFacts(
            MemoryModels.filterFacts(scopedFacts, query: factSearch,
                                     filter: factFilter, pendingIDs: pendingIDs),
            order: factSort)
    }

    /// 当前档案可见的事实/摘要（v0.9.7 件 ②-1）。
    private var scopedFacts: [MemoryFact] {
        memory.facts(for: profileID)
    }

    private var scopedSummaryCount: Int {
        MemoryProfileCore.visibleSummaries(memory.archive.summaries,
                                          profileID: profileID).count
    }

    var body: some View {
        VStack(spacing: 0) {
            if !hidesPageHeader { header }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    profileSection
                    factsSection
                    summariesSection
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 20)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showForgetSite) {
            forgetSiteSheet
        }
        .sheet(item: $scopeCorrectionFact) { fact in
            MemoryScopeCorrectionSheet(
                factID: fact.id, factContent: fact.content,
                currentScope: fact.scope, profileName: profileOf(fact),
                currentHost: currentHost()) { scope in
                    memory.setFactScope(fact.id, to: scope)
                }
        }
        .sheet(item: $conflictSheet) { payload in
            AgentMemoryConflictSheet(memory: memory, mode: payload.mode) {
                // 处理完一条：队列还有就接着下一条（复核是队列语义）。
                if let next = memory.pendingConflicts.first {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        conflictSheet = ConflictSheetPayload(mode: .review(next))
                    }
                }
            }
        }
        .sheet(isPresented: $showImportSheet) {
            MemoryImportPreviewSheet(profileID: profileID)
        }
        .overlay(alignment: .top) {
            if let exportedURL {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("已导出：\(exportedURL.lastPathComponent)")
                        .font(.system(size: 11))
                        .lineLimit(1)
                    Button("在访达中显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([exportedURL])
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: exportedURL)
        .confirmationDialog(
            "清空已学习的记忆？",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("清空全部事实与摘要", role: .destructive) {
                memory.clearLearnedMemory()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("所有 L1 事实和 L2 会话摘要会被删除。个人资料（L0）保留。此操作不可撤销。")
        }
        .alert("记忆体检", isPresented: Binding(
            get: { checkupReport != nil },
            set: { if !$0 { checkupReport = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(checkupReport ?? "")
        }
        .toolbar {
            if hidesPageHeader {
                SwiftUI.ToolbarItem(placement: .automatic) {
                    HStack(spacing: 6) {
                        Image(systemName: "brain.head.profile")
                            .font(.system(size: 10, weight: .medium))
                        Text(String(format: String(localized: "Profile: %@"), profileOf(nil)))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("memory.profile.current")
                        Text("\(scopedFacts.count) 条 · \(scopedSummaryCount) 份摘要")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .fixedSize()
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        forgetHost = ""
                        forgetPlan = nil
                        showForgetSite = true
                    } label: {
                        Label("Forget This Site…", systemImage: "globe.badge.chevron.backward")
                    }
                    .help(String(localized: "Forget This Site…"))
                    // v0.9.53 A-24：Export Menu（Markdown 知识库 / JSON 备份）。
                    Menu {
                        Button(String(localized: "Export Markdown…")) { exportKnowledgeBase() }
                        Button(String(localized: "Export JSON Backup…")) { exportJSONBackup() }
                    } label: {
                        Label("Export…", systemImage: "square.and.arrow.up")
                    }
                    .help(String(localized: "Export memory as Markdown or a JSON backup (to Downloads)"))
                    .accessibilityIdentifier("memory.export.open")
                    Button {
                        guard !isRunningCheckup else { return }
                        isRunningCheckup = true
                        let report = memory.runCheckup()
                        isRunningCheckup = false
                        checkupReport = String(localized: "Memory checkup: \(report.totalBefore) → \(report.totalAfter) facts — \(report.mergedRemoved) merged in \(report.mergedClusters) clusters, \(report.retired) retired, \(report.pendingConflicts) conflicts pending. Removed originals are archived.")
                    } label: {
                        Label("Memory checkup", systemImage: "stethoscope")
                    }
                    .disabled(isRunningCheckup)
                    .help("记忆体检：合并近重复、退役陈旧事实（原文先归档）")
                    Button {
                        showImportSheet = true
                    } label: {
                        Label("Import…", systemImage: "square.and.arrow.down")
                    }
                    .help(String(localized: "Import memory from Markdown or a JSON backup"))
                    .accessibilityIdentifier("memory.import.open")
                    Button(role: .destructive) {
                        showClearConfirmation = true
                    } label: {
                        Label("Clear…", systemImage: "trash")
                    }
                    .help("清空已学习的记忆（保留个人资料）")
                    .disabled(scopedFacts.isEmpty && scopedSummaryCount == 0)
                }
            }
        }
    }

    // MARK: - 知识库导出（ReMe 式 Markdown）

    /// 记忆导入（v0.9.45 A-16）：打开预览 Sheet（只读分类/容量门禁/确认后
    /// 一次写入 + 一层撤销）；旧的逐条 addFact 静默导入路径已移除。
    private func exportKnowledgeBase() {
        let markdown = memory.markdownKB()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let url = StorageRoot.requiredDownloadsDirectory
            .appendingPathComponent("Desire-记忆知识库-\(formatter.string(from: Date())).md")
        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            withAnimation { exportedURL = url }
        } catch {
            Log.agent.error("memory KB export failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// v0.9.53 A-24：导出 `desire-memory/1` JSON 备份（画像 + 事实白名单 + checksum）。
    private func exportJSONBackup() {
        let json = memory.exportJSON()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let url = StorageRoot.requiredDownloadsDirectory
            .appendingPathComponent("Desire-记忆备份-\(formatter.string(from: Date())).json")
        do {
            try json.write(to: url, atomically: true, encoding: .utf8)
            withAnimation { exportedURL = url }
        } catch {
            Log.agent.error("memory JSON export failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Header

    private var forgetSiteSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(localized: "Forget This Site"))
                    .font(.headline)
                Spacer()
                Button(String(localized: "Close")) { showForgetSite = false }
                    .keyboardShortcut(.cancelAction)
            }
            Text(String(localized: "Only facts scoped to this host (and its subdomains) are deleted. Global facts stay."))
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("example.com", text: $forgetHost)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 8) {
                Button(String(localized: "Preview")) { previewForgetSite() }
                    .disabled(forgetHost.trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
                Button(String(localized: "Forget")) { confirmForgetSite() }
                    .disabled((forgetPlan?.matchedCount ?? 0) == 0)
            }
            if let plan = forgetPlan {
                Text(String(localized: "\(plan.matchedCount) site fact(s) will be deleted; \(plan.globalCount) global fact(s) stay."))
                    .font(.caption)
                ForEach(Array(plan.samples.enumerated()), id: \.offset) { _, sample in
                    Text("• \(sample)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(16)
        .frame(width: 460)
    }

    private func previewForgetSite() {
        let facts = scopedFacts.map {
            MemoryWriteCore.FactRef(id: $0.id, scope: $0.scope,
                                    content: $0.content)
        }
        forgetPlan = MemoryWriteCore.forgetPlan(facts: facts, host: forgetHost)
    }

    private func confirmForgetSite() {
        guard let plan = forgetPlan else { return }
        for id in plan.matchedIDs {
            memory.removeFact(id)
        }
        forgetPlan = nil
        showForgetSite = false
    }

    private var header: some View {
        HStack(spacing: 6) {
            HoverIcon(systemName: "chevron.left", action: onBack, help: "Back")
            Image(systemName: "brain.head.profile")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text("记忆")
                .font(.system(size: 13, weight: .semibold))
            Text(String(format: String(localized: "Profile: %@"), profileOf(nil)))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.06)))
                .accessibilityIdentifier("memory.profile.current")
            Spacer()
            Text("\(scopedFacts.count) 条 · \(scopedSummaryCount) 份摘要")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            Button {
                forgetHost = ""
                forgetPlan = nil
                showForgetSite = true
            } label: {
                Image(systemName: "globe.badge.chevron.backward")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Forget This Site…"))
            Button {
                exportKnowledgeBase()
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("导出记忆知识库 Markdown（到“下载”文件夹）")
            Button {
                guard !isRunningCheckup else { return }
                isRunningCheckup = true
                let report = memory.runCheckup()
                isRunningCheckup = false
                checkupReport = String(localized: "Memory checkup: \(report.totalBefore) → \(report.totalAfter) facts — \(report.mergedRemoved) merged in \(report.mergedClusters) clusters, \(report.retired) retired, \(report.pendingConflicts) conflicts pending. Removed originals are archived.")
            } label: {
                Image(systemName: "stethoscope")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(isRunningCheckup)
            .help("记忆体检：合并近重复、退役陈旧事实（原文先归档）")
            Button {
                showImportSheet = true
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("从 Markdown 导入记忆（知识库导出格式）")
            .accessibilityIdentifier("memory.import.open")
            // 导入不看当前库是否为空——空库导入备份正是最需要它的场景
            // （v0.9.1 件 9；清空按钮仍保留 isEmpty 守卫）。
            Button {
                showClearConfirmation = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(.red.opacity(0.7))
            }
            .buttonStyle(.plain)
            .help("清空已学习的记忆（保留个人资料）")
            .disabled(scopedFacts.isEmpty && scopedSummaryCount == 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.6)
        }
    }

    // MARK: - Profile (L0)

    private var profileSection: some View {
        sectionCard(title: "用户画像", icon: "person.crop.circle") {
            VStack(spacing: 8) {
                MemoryProfileField(label: "称呼", initial: memory.archive.profile.name) { newValue in
                    memory.updateProfile { $0.name = newValue }
                }
                MemoryProfileField(label: "回复语言", initial: memory.archive.profile.language) { newValue in
                    memory.updateProfile { $0.language = newValue }
                }
                MemoryProfileField(label: "回复风格", initial: memory.archive.profile.style) { newValue in
                    memory.updateProfile { $0.style = newValue }
                }
                MemoryProfileField(label: "自定义指令", initial: memory.archive.profile.customInstructions) { newValue in
                    memory.updateProfile { $0.customInstructions = newValue }
                }
            }
        }
    }

    // 资料输入行已提取为文件尾部的 `MemoryProfileField`（回车/离开视图
    // 时才提交——此前每个按键都触发一次整个 MemoryArchive 的重编码写盘）。

    // MARK: - Facts (L1)

    private var factsSection: some View {
        sectionCard(title: "长期记忆 · \(scopedFacts.count)", icon: "brain") {
            if !memory.pendingConflicts.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.system(size: 11))
                        .foregroundStyle(appAccent)
                    Text(String(localized: "\(memory.pendingConflicts.count) newly learned memories look related to existing ones — review when convenient."))
                        .font(.system(size: 11.5))
                    Spacer()
                    Button(String(localized: "Review")) {
                        if let first = memory.pendingConflicts.first {
                            conflictSheet = ConflictSheetPayload(mode: .review(first))
                        }
                    }
                    .font(.system(size: 11.5))
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
                    Button(String(localized: "Keep all new")) {
                        memory.resolveAllPending(keepingNew: true)
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
                    Button(String(localized: "Keep all old")) {
                        memory.resolveAllPending(keepingNew: false)
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6).fill(appAccent.opacity(0.08)))
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    TextField("手动添加一条记忆…", text: $newFact)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .onSubmit(addFact)
                    Button {
                        addFact()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(appAccent)
                    }
                    .buttonStyle(.plain)
                    .disabled(newFact.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor).opacity(0.7))
                )
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 6)

                if !scopedFacts.isEmpty {
                    // 窄面板下"搜索框 + 三段式筛选"会横向溢出（用户实测截图：
                    // 右侧 "Pending review" 被窗口裁掉）。三段控件的最小宽度
                    // 由系统决定，ViewThatFits 也压不下去——改成紧凑筛选菜单：
                    // 搜索框吃掉剩余宽度，菜单只占自身内容宽，任何面板宽度都不会溢出。
                    HStack(spacing: 8) {
                        memorySearchField
                        memoryFilterMenu
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                    HStack(spacing: 8) {
                        Button {
                            isSelectingFacts.toggle()
                            if !isSelectingFacts { selectedFactIDs.removeAll() }
                        } label: {
                            Label(isSelectingFacts ? String(localized: "Done") : String(localized: "Select"),
                                  systemImage: isSelectingFacts ? "checkmark.circle.fill" : "checkmark.circle")
                                .font(.system(size: 10.5))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(isSelectingFacts ? appAccent : Color.secondary)
                        if isSelectingFacts, !selectedFactIDs.isEmpty {
                            Button(String(localized: "Delete \(selectedFactIDs.count)")) {
                                for id in selectedFactIDs { memory.removeFact(id) }
                                selectedFactIDs.removeAll()
                                isSelectingFacts = false
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.red)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                }

                if scopedFacts.isEmpty {
                    Text("还没有学到任何长期记忆。正常使用几轮后，Agent 会自动记录你的偏好和习惯。")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if filteredFacts.isEmpty {
                    Text("No matching memories.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                ForEach(factSections, id: \.label) { section in
                    HStack(spacing: 6) {
                        Text(section.label)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.tertiary)
                        Spacer()
                        if isSelectingFacts, !section.items.isEmpty {
                            Button(String(localized: "Select all")) {
                                for fact in section.items { selectedFactIDs.insert(fact.id) }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5))
                            .foregroundStyle(appAccent)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 3)
                    ForEach(section.items) { fact in
                        factRow(fact)
                        SettingsRowDivider()
                    }
                }
            }
        }
    }

    /// 时间线分节（v0.8.17）：按月聚合（当月单列"This Month"）。
    private var factSections: [(label: String, items: [MemoryFact])] {
        let calendar = Calendar.current
        var sections: [(label: String, items: [MemoryFact])] = []
        for fact in filteredFacts {
            let isCurrentMonth = calendar.component(.month, from: fact.createdAt) == calendar.component(.month, from: Date())
                && calendar.component(.year, from: fact.createdAt) == calendar.component(.year, from: Date())
            let label = isCurrentMonth
                ? String(localized: "This Month")
                : Self.monthFormatter.string(from: fact.createdAt)
            if sections.last?.label == label {
                sections[sections.count - 1].items.append(fact)
            } else {
                sections.append((label, [fact]))
            }
        }
        return sections
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = String(localized: "yyyy-MM")
        return f
    }()

    @ViewBuilder
    private var memorySearchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search memory…", text: $factSearch)
                .textFieldStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    /// 紧凑筛选菜单（替代三段式 Picker）：宽度只随当前筛选名变化，
    /// 窄侧栏里也不会把右侧内容挤出窗口。当前项在菜单里打勾。
    private var memoryFilterMenu: some View {
        Menu {
            // 排序档（v0.8.63 批 1）：最近更新 / 最常用 / 最近使用。
            Picker(selection: $factSort) {
                ForEach(MemoryModels.FactSortOrder.allCases, id: \.self) { order in
                    Text(order.title).tag(order)
                }
            } label: {
                Text("Sort")
            }
            .pickerStyle(.inline)
            Divider()
            ForEach(MemoryModels.FactFilter.allCases, id: \.self) { filter in
                Button {
                    factFilter = filter
                } label: {
                    if factFilter == filter {
                        Label(filter.title, systemImage: "checkmark")
                    } else {
                        Text(filter.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 10.5, weight: .medium))
                Text(factFilter.title)
                    .font(.system(size: 11))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(String(localized: "Filter"))
    }

    private func factRow(_ fact: MemoryFact) -> some View {
        if isSelectingFacts {
            return AnyView(
                HStack(alignment: .top, spacing: 8) {
                    Button {
                        if selectedFactIDs.contains(fact.id) {
                            selectedFactIDs.remove(fact.id)
                        } else {
                            selectedFactIDs.insert(fact.id)
                        }
                    } label: {
                        Image(systemName: selectedFactIDs.contains(fact.id)
                              ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 13))
                            .foregroundStyle(selectedFactIDs.contains(fact.id) ? appAccent : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 2)
                    factRowInner(fact)
                }
                .padding(.horizontal, 10)
            )
        }
        return AnyView(factRowInner(fact).padding(.horizontal, 10))
    }

    /// 来源友好标签（v0.8.75 批 3）：已知来源 → 人话；会话标题等自动来源
    /// 保持原样。独立函数——ViewBuilder 里 switch 赋值分支会被当成 ()，
    /// "type () cannot conform to View" 编译错误。
    nonisolated static func sourceLabel(_ source: String) -> String {
        switch source {
        case "lesson": return String(localized: "failure lesson")
        case "agent-tool": return String(localized: "saved by the agent itself")
        default: return String(localized: "Learned from: \(source)")
        }
    }

    private func factRowInner(_ fact: MemoryFact) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                memory.togglePin(fact.id)
            } label: {
                Image(systemName: fact.pinned ? "pin.fill" : "pin")
                    .font(.system(size: 10))
                    .foregroundStyle(fact.pinned ? Color.orange : Color.secondary.opacity(0.5))
            }
            .buttonStyle(.plain)
            .help(fact.pinned ? "Unpin" : "Pin (always injected)")

            if editingFactID == fact.id {
                TextField("内容", text: $editingText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onSubmit { memory.updateFactContent(fact.id, content: editingText); editingFactID = nil }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fact.content)
                        .font(.system(size: 12))
                        .textSelection(.enabled)
                    Text("(\(fact.category))")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                    provenanceView(for: fact)
                    // 使用反馈徽标（v0.8.62 批 4）：0.8.60 的使用数据上屏——
                    // 注入后被回合用过 N 次/最近使用时间；点踩过标负反馈。
                    if let usage = fact.usageCount, usage > 0 {
                        Text(String(localized: "Used \(usage)x"))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .help(String(localized: "Times this memory was injected into a successful turn"))
                    }
                    if let negative = fact.negativeCount, negative > 0 {
                        Text(String(localized: "Thumb-down \(negative)x"))
                            .font(.system(size: 9))
                            .foregroundStyle(.orange.opacity(0.8))
                            .help(String(localized: "Times this memory was in a turn you disliked"))
                    }
                }
            }

            Spacer(minLength: 4)

            if editingFactID == fact.id {
                Button("保存") {
                    memory.updateFactContent(fact.id, content: editingText)
                    editingFactID = nil
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
            } else {
                Button {
                    editingFactID = fact.id
                    editingText = fact.content
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Button {
                scopeCorrectionFact = fact
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Change Scope…"))
            .accessibilityIdentifier("memory.scope.change.\(fact.id.uuidString)")

            Button {
                memory.removeFact(fact.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10))
                    .foregroundStyle(.red.opacity(0.7))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private func profileOf(_ fact: MemoryFact?) -> String {
        let id = fact?.profileID ?? profileID
        return ProfileStore.shared.profile(for: id)?.name ?? String(localized: "Default")
    }

    private func currentHost() -> String? {
        guard let raw = TabSessionCoordinator.shared.activeTabManager?.selectedTab?.urlString,
              let url = URL(string: raw), let host = url.host, !host.isEmpty else { return nil }
        return host
    }

    private func provenanceView(for fact: MemoryFact) -> MemoryProvenanceSummaryView {
        let origin = MemoryProvenanceCore.deriveOrigin(explicit: fact.origin, source: fact.source)
        let host = currentHost()
        let pending = memory.pendingConflicts.contains { $0.factID == fact.id }
        let activation = MemoryProvenanceCore.activation(
            scope: fact.scope, recordProfileID: fact.profileID,
            currentProfileID: profileID, currentHost: host,
            siteDisabled: host.map { memory.isSiteMemoryDisabled($0) } ?? false,
            pending: pending)
        let conversation = fact.sourceConversationID.flatMap {
            AppState.live?.conversationStore.conversation(for: $0)
        }
        let open: (() -> Void)? = (conversation != nil && onOpenConversation != nil)
            ? { fact.sourceConversationID.flatMap { onOpenConversation?($0) } }
            : nil
        return MemoryProvenanceSummaryView(
            factID: fact.id, origin: origin, sourceTitle: fact.source,
            sourceConversationID: fact.sourceConversationID,
            conversationAvailable: conversation != nil,
            profileName: profileOf(fact), scope: fact.scope,
            activation: activation, onOpenConversation: open)
    }

    private func addFact() {
        let content = newFact.trimmingCharacters(in: .whitespaces)
        guard !content.isEmpty else { return }
        // 相关既有事实存在时先复核（近似判定口径；无相关内容直接入库）。
        if !memory.conflictCandidates(for: content, category: "fact", scope: "global").isEmpty {
            conflictSheet = ConflictSheetPayload(mode: .manual(newText: content, category: "fact", scope: "global"))
            return
        }
        memory.addFact(content: content, category: "fact", profileID: profileID, origin: "user")
        newFact = ""
    }

    // MARK: - Summaries (L2)

    @ViewBuilder
    private var summariesSection: some View {
        let summaries = MemoryProfileCore.visibleSummaries(memory.archive.summaries,
                                                            profileID: profileID)
            .sorted { $0.createdAt > $1.createdAt }
        sectionCard(title: "会话摘要 · \(summaries.count)", icon: "doc.plaintext") {
            if summaries.isEmpty {
                Text("长对话结束后会自动生成摘要，用于跨会话回忆。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(summaries) { summary in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(summary.summary)
                            .font(.system(size: 11.5))
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(dateText(summary.createdAt))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 4)
                    Button {
                        memory.removeSummary(summary.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundStyle(.red.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            }
        }
    }

    private func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    // MARK: - Shared card

    private func sectionCard<Content: View>(
        title: String, icon: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
            )
        }
    }
}

/// 资料输入行：草稿在本地编辑,回车或离开视图时才提交——此前每个
/// 按键都触发一次整个 MemoryArchive 的重编码与写盘。
private struct MemoryProfileField: View {
    let label: String
    let initial: String
    let commit: (String) -> Void

    @State private var draft: String = ""

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            TextField("未设置", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .onSubmit { submit() }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.7))
        )
        .onAppear { draft = initial }
        .onChange(of: initial) { _, newValue in draft = newValue }
        .onDisappear { submit() }
    }

    private func submit() {
        if draft != initial { commit(draft) }
    }
}
