import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Full-height showcase of the AI agent's capabilities: the always-on
/// abilities (voice, vision, page context, routing) plus EVERY registered
/// tool — built-ins and MCP-bridged alike — grouped by category with risk
/// badges. Data comes from the live tool registry, so the page always
/// matches what the agent can actually do. 分组也是自发现的（v0.8.91 件 9）：
/// 类目取 `AgentToolCatalog.classify`——与系统提示词的工具索引同一套分类，
/// 新增工具自动落组；此前是一张手写的 categoryMap，没登记的全掉进「其他」。
struct AgentCapabilitiesView: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.hidesAgentPageHeader) private var hidesPageHeader: Bool
    /// 复用宿主已加载的会话库：旧实现每次进入能力页都 `ConversationStore()`
    /// 同步重读/解码磁盘上全部会话，切页主线程卡数秒（2026-12-23 实测 400 会话 4.6s）。
    let conversationStore: ConversationStore
    var onBack: () -> Void

    private struct CatalogEntry: Identifiable {
        let tool: AgentToolDef
        let group: AgentToolGroup
        let risk: ToolRisk
        var id: String { tool.function.name }
    }

    /// 工具目录在 init 一次算完（分组/风险），body 重算时不再逐行重分类。
    private let catalog: [CatalogEntry]

    /// 扁平化后的工具列表行：作为 LazyVStack 的直接子视图，滚动到哪才构建哪。
    private enum ToolListRow: Identifiable {
        case header(group: AgentToolGroup, count: Int)
        case tool(entry: CatalogEntry, isFirst: Bool, isLast: Bool)

        var id: String {
            switch self {
            case .header(let group, _): return "header-\(group.rawValue)"
            case .tool(let entry, _, _): return "tool-\(entry.id)"
            }
        }
    }

    @State private var searchText = ""
    /// 审批沉淀规则（v0.8.18）。
    @ObservedObject private var approvalStore = ApprovalPolicyStore.shared
    @State private var showApprovalClearConfirm = false
    @State private var historyDeniedOnly = false
    @State private var showHistoryClearConfirm = false
    @State private var showApprovalAudit = false
    /// 工具开关（v0.9.21 ②-1）：「已禁用」筛选片；待确认的关闭（askUser / useTools）。
    @State private var showDisabledOnly = false
    @State private var pendingDisable: String?
    @State private var showDisableConfirm = false
    /// 站点 × 工具三态弹层（v0.9.29 ②-1）。
    @State private var showSitePolicy = false
    @State private var sitePolicyToolName = ""
    /// 站点工具策略迁移预览（v0.9.30 ②-1）。
    @State private var policyTransferPreview: ApprovalPolicyTransferCore.Preview?
    @State private var policyTransferNote: String?
    @State private var policyTransferError: String?

    /// 工具名 → 30 天统计（O(1) 查表）。由 `.task` 在后台线程算完回填；
    /// 首帧不再同步扫全部会话消息。
    @State private var usageByName: [String: ToolUsageStats.ToolStat] = [:]

    init(conversationStore: ConversationStore, onBack: @escaping () -> Void) {
        self.conversationStore = conversationStore
        self.onBack = onBack
        let tools = BrowserToolProvider.toolDefs + MCPStore.shared.toolDefs
        let mcpNames = Set(MCPStore.shared.toolDefs.map { $0.function.name })
        catalog = tools.map { tool in
            CatalogEntry(
                tool: tool,
                group: AgentToolCatalog.classify(name: tool.function.name,
                                                 isMCP: mcpNames.contains(tool.function.name)),
                risk: ToolRisk.classify(tool.function.name))
        }
    }

    var body: some View {
        let rules = approvalStore.rules
        let disabled = ToolGateCore.disabledNames(rules: rules)
        let modes = globalToolModes(rules)
        let siteCounts = siteOverrideCounts(rules)
        let groups = filteredGroups(disabled: disabled)
        let rows = toolListRows(groups)
        VStack(spacing: 0) {
            if !hidesPageHeader { header(disabledCount: disabled.count) }
            searchField
            ScrollViewReader { proxy in
                ScrollView {
                    // LazyVStack：350 个工具只构建视口附近的行，切页/改三态时
                    // 不再同步布局整页 Picker（2026-12-23 卡顿修复）。
                    LazyVStack(alignment: .leading, spacing: 0) {
                        // 「已禁用」筛选下只留工具表：常驻能力与规则区都不是工具，留着只是把
                        // 要看的那几行挤到视口外。
                        if !showDisabledOnly {
                            abilitiesSection
                                .padding(.bottom, 16)
                        }
                        Text("Browser tools")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 4)
                        if groups.isEmpty {
                            Text("No matching tools")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 24)
                        }
                        // 每行都是 LazyVStack 的直接子视图：350 个工具只构建视口附近的行，
                        // 切页/改三态时不再一次性创建整页 Picker（2026-12-23 卡顿修复）。
                        ForEach(rows) { row in
                            toolListRow(row, disabled: disabled, modes: modes,
                                        siteCounts: siteCounts)
                        }
                        if !showDisabledOnly {
                            VStack(alignment: .leading, spacing: 16) {
                                approvalTransferSection
                                approvalRulesSection
                                approvalHistorySection
                            }
                            .padding(.top, 16)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 20)
                    .id(Self.topAnchor)
                }
                .onChange(of: showDisabledOnly) { _, _ in
                    proxy.scrollTo(Self.topAnchor, anchor: .top)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            if hidesPageHeader {
                ToolbarItemGroup(placement: .primaryAction) {
                    if disabled.count > 0 {
                        Button {
                            showDisabledOnly.toggle()
                        } label: {
                            Label(String(localized: "Disabled \(disabled.count)"),
                                  systemImage: "line.3.horizontal.decrease.circle")
                        }
                        .help(String(localized: "Show only disabled tools"))
                        .accessibilityIdentifier("agent.tools.disabledChip")
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "wrench.and.screwdriver")
                            .font(.system(size: 9.5, weight: .medium))
                        Text(String(localized: "\(catalog.count) tools"))
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .fixedSize()
                }
            }
        }
        .task { await loadUsage() }
        .sheet(isPresented: $showSitePolicy) {
            ToolSitePolicySheet(toolName: sitePolicyToolName)
        }
        .sheet(isPresented: $showApprovalAudit) {
            ApprovalHistoryAuditSheet()
        }
        // 关掉 askUser / useTools 会断沟通或断工具加载——先问一句（v0.9.21 ②-1）。
        .confirmationDialog(
            String(localized: "Turn off \(pendingDisable ?? "")?"),
            isPresented: $showDisableConfirm, titleVisibility: .visible
        ) {
            Button(String(localized: "Turn Off"), role: .destructive) {
                if let name = pendingDisable { approvalStore.setToolMode(name, .deny) }
                pendingDisable = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingDisable = nil }
        } message: {
            Text(disableWarning(pendingDisable ?? ""))
        }
    }

    /// 会话数组按值快照后送后台算统计（Conversation 全是值类型；COW 保证
    /// 主线程后续修改不会踩到后台只读快照）。
    private struct ConversationSnapshot: @unchecked Sendable {
        let conversations: [Conversation]
    }

    private func loadUsage() async {
        let snapshot = ConversationSnapshot(conversations: conversationStore.conversations)
        let cutoff = Date().addingTimeInterval(-30 * 86_400)
        let stats = await Task.detached(priority: .userInitiated) {
            ToolUsageStats.derive(from: ToolUsageStats.samples(from: snapshot.conversations),
                                  since: cutoff)
        }.value
        guard !Task.isCancelled else { return }
        usageByName = Dictionary(uniqueKeysWithValues: stats.map { ($0.name, $0) })
    }

    /// 全局三态一次扫表（同名最后一条生效）——避免每个工具行重复扫全部规则。
    private func globalToolModes(_ rules: [ApprovalPolicy]) -> [String: ToolGateCore.Mode] {
        var modes: [String: ToolGateCore.Mode] = [:]
        for rule in rules where rule.host == nil {
            modes[rule.toolName] = rule.decision == .allow ? .allow : .deny
        }
        return modes
    }

    /// 每个工具的站点覆盖数量一次算完（旧实现每个工具行都重新遍历规则）。
    private func siteOverrideCounts(_ rules: [ApprovalPolicy]) -> [String: Int] {
        var hosts: [String: Set<String>] = [:]
        for rule in rules {
            guard let raw = rule.host, let site = ToolGateCore.normalizedSiteHost(raw) else { continue }
            hosts[rule.toolName, default: []].insert(site)
        }
        return hosts.mapValues(\.count)
    }

    private static let topAnchor = "agent.capabilities.top"

    // MARK: - Header

    private func header(disabledCount: Int) -> some View {
        HStack(spacing: 6) {
            HoverIcon(systemName: "chevron.left", action: onBack, help: "Back")
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Agent Capabilities")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            if disabledCount > 0 {
                Button {
                    showDisabledOnly.toggle()
                } label: {
                    Text(String(localized: "Disabled \(disabledCount)"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(showDisabledOnly ? Color.red : Color.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(showDisabledOnly
                            ? Color.red.opacity(0.16) : Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help(String(localized: "Show only disabled tools"))
                .accessibilityIdentifier("agent.tools.disabledChip")
            }
            Text("\(catalog.count) tools")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.6)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField("Search tools", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityIdentifier("agent.tools.search")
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

    // MARK: - Built-in abilities (not tools)

    private var abilitiesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Always-on abilities")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(Array(Self.abilities.enumerated()), id: \.offset) { index, ability in
                    HStack(spacing: 10) {
                        Image(systemName: ability.icon)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(appAccent)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(appAccent.opacity(0.10))
                            )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(ability.title)
                                .font(.system(size: 12, weight: .medium))
                            Text(ability.subtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    if index < Self.abilities.count - 1 {
                        SettingsRowDivider()
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
            )
        }
    }

    // MARK: - Tool registry

    /// 分组 → 扁平行（组标题 + 工具行）。行是 LazyVStack 的直接子视图，才真正懒加载。
    private func toolListRows(_ groups: [ToolGroup]) -> [ToolListRow] {
        var rows: [ToolListRow] = []
        rows.reserveCapacity(groups.reduce(0) { $0 + $1.tools.count + 1 })
        for group in groups {
            rows.append(.header(group: group.group, count: group.tools.count))
            for (index, entry) in group.tools.enumerated() {
                rows.append(.tool(entry: entry,
                                  isFirst: index == 0,
                                  isLast: index == group.tools.count - 1))
            }
        }
        return rows
    }

    @ViewBuilder
    private func toolListRow(_ row: ToolListRow,
                             disabled: Set<String>,
                             modes: [String: ToolGateCore.Mode],
                             siteCounts: [String: Int]) -> some View {
        switch row {
        case .header(let group, let count):
            HStack(spacing: 5) {
                Image(systemName: group.symbol)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text("\(group.localizedName) · \(count)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 4)
            .padding(.top, 8)
            .padding(.bottom, 4)
        case .tool(let entry, let isFirst, let isLast):
            let name = entry.tool.function.name
            toolRow(entry,
                    disabled: disabled,
                    mode: modes[name] ?? .ask,
                    usage: usageByName[name],
                    siteCount: siteCounts[name] ?? 0)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: isFirst ? 10 : 0,
                        bottomLeadingRadius: isLast ? 10 : 0,
                        bottomTrailingRadius: isLast ? 10 : 0,
                        topTrailingRadius: isFirst ? 10 : 0,
                        style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
                )
                .overlay(alignment: .bottom) {
                    if !isLast {
                        SettingsRowDivider()
                    }
                }
        }
    }

    private func toolRow(_ entry: CatalogEntry,
                         disabled: Set<String>,
                         mode: ToolGateCore.Mode,
                         usage: ToolUsageStats.ToolStat?,
                         siteCount: Int) -> some View {
        let tool = entry.tool
        let risk = entry.risk
        let turnedOff = disabled.contains(tool.function.name)
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                // 置灰只淡名称与说明；后果那一行要读得清，不能再叠一层透明度。
                Text(tool.function.name)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .textSelection(.enabled)
                    .opacity(turnedOff ? 0.55 : 1)
                Text(tool.function.description)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .opacity(turnedOff ? 0.55 : 1)
                if turnedOff {
                    Text("Turned off — the agent cannot call this tool (this Mac only).")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            // 工具说明的提示只挂在文字上：挂整行的话，外层 .help 会盖掉开关与用量各自的提示
            // （无障碍树的 AXHelp 也是整行那份）。
            .help(tool.function.description)
            Spacer(minLength: 4)
            if let stat = usage, stat.calls > 0 {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("×\(stat.calls)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if stat.failures > 0 {
                        Text(String(format: "%.0f%% fail", stat.failureRate * 100))
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                    }
                }
                .help(String(format: String(localized: "%d calls in 30 days, %d failed"), stat.calls, stat.failures))
                .padding(.top, 1)
            }
            StatusPill(text: risk.label, kind: risk.pillKind)
                .padding(.top, 1)
            // 工具权限三态（v0.9.22 ②-1）：总是允许 / 询问 / 禁用。
            // 只动全局规则；站点级规则在站点弹层里单独管。
            toolModePicker(tool.function.name, mode: mode)
                .padding(.top, 2)
            // 站点 × 工具三态（v0.9.29 ②-1）：按 host 覆盖全局模式。
            Button {
                sitePolicyToolName = tool.function.name
                showSitePolicy = true
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "globe")
                        .font(.system(size: 10.5, weight: .medium))
                    if siteCount > 0 {
                        Text(verbatim: "\(siteCount)")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                    }
                }
                .foregroundStyle(siteCount > 0 ? Color.orange : Color.secondary)
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Site rules"))
            .accessibilityLabel(String(localized: "Site rules"))
            .accessibilityIdentifier("agent.tool.sites.\(tool.function.name)")
            .padding(.top, 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// 三态选择器（v0.9.22 ②-1）：选中值由外层一次解析传入（同名多条取最后一条）。
    @ViewBuilder
    private func toolModePicker(_ name: String, mode: ToolGateCore.Mode) -> some View {
        let help = modeHelp(mode)
        Picker("", selection: Binding(
            get: { mode },
            set: { setToolMode(name, $0) })) {
            Text(String(localized: "Always Allow")).tag(ToolGateCore.Mode.allow)
            Text(String(localized: "Ask")).tag(ToolGateCore.Mode.ask)
            Text(String(localized: "Disabled")).tag(ToolGateCore.Mode.deny)
        }
        .pickerStyle(.menu)
        .controlSize(.mini)
        .labelsHidden()
        .frame(width: 108, alignment: .trailing)
        .accessibilityLabel(name)
        .accessibilityValue(help)
        .accessibilityHint(help)
        .accessibilityIdentifier("agent.tool.mode.\(name)")
        .help(help)
    }

    private func modeHelp(_ mode: ToolGateCore.Mode) -> String {
        switch mode {
        case .allow: String(localized: "The agent can call this tool without asking")
        case .ask: String(localized: "The agent asks before calling this tool")
        case .deny: String(localized: "The agent cannot call this tool")
        }
    }

    /// 三态落到全局规则上（站点级规则不动）；会断沟通 / 断工具加载的先确认。
    private func setToolMode(_ name: String, _ mode: ToolGateCore.Mode) {
        if mode == .deny, ToolGateCore.needsConfirmation(name),
           ToolGateCore.mode(of: name, rules: approvalStore.rules) != .deny {
            pendingDisable = name
            showDisableConfirm = true
            return
        }
        approvalStore.setToolMode(name, mode)
    }

    private func disableWarning(_ name: String) -> String {
        switch name {
        case "askUser":
            String(localized: "askUser is how the agent asks you questions. With it off, the agent cannot ask — it will guess or stop.")
        case "useTools":
            String(localized: "useTools loads more tools on demand. With it off, the agent works with the tools each turn starts with.")
        default:
            String(localized: "The agent will not be able to call \(name)")
        }
    }

    // MARK: - Grouping / filtering

    private struct ToolGroup {
        let group: AgentToolGroup
        let tools: [CatalogEntry]
    }

    private func filteredGroups(disabled: Set<String>) -> [ToolGroup] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        var byGroup: [AgentToolGroup: [CatalogEntry]] = [:]
        for entry in catalog {
            let name = entry.tool.function.name
            if showDisabledOnly, !disabled.contains(name) { continue }
            if !query.isEmpty {
                let haystack = (name + " " + entry.tool.function.description).lowercased()
                guard haystack.contains(query) else { continue }
            }
            byGroup[entry.group, default: []].append(entry)
        }
        // 空组不出现；组序固定，搜索时组不会跳来跳去。
        return AgentToolGroup.allCases.compactMap { group in
            guard let tools = byGroup[group], !tools.isEmpty else { return nil }
            return ToolGroup(group: group, tools: tools)
        }
    }

    private static let abilities: [(icon: String, title: String, subtitle: String)] = [
        ("mic.fill", "Voice input", "Live speech-to-text; send the instruction as soon as you stop."),
        ("eye", "Vision", "Look at the screen with screenshots, or drag images in for vision models."),
        ("doc.text.magnifyingglass", "Automatic page context", "Every turn carries a summary of the current page (can be turned off in Settings)."),
        ("arrow.triangle.branch", "Smart model routing", "Cloud / on-device / local models picked by task complexity."),
        ("brain.head.profile", "Long-term memory", "Learns preferences and habits across sessions; review or delete them in the memory page."),
        ("clock.arrow.circlepath", "Conversation memory", "Conversations are saved; long ones get summaries for cross-session recall."),
        ("puzzlepiece.extension", "MCP tools", "Connect external tool servers; they appear in the tool table above."),
        ("terminal", "System commands", "Run local CLIs such as ffmpeg / brew / python3 (allowlist + approval each time)."),
        ("books.vertical", "Skills", "SKILL.md skill library loads the full playbook on demand."),
    ]
    // MARK: - 站点工具策略迁移（v0.9.30 ②-1）

    /// JSON 导出/导入/恢复最近一次迁移备份；预览只落在独立 Sheet，不在
    /// 能力页直接改规则。导出与导入都不触碰全局模式/访问档/历史。
    private var approvalTransferSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(String(localized: "Site Rule Migration"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(String(localized: "Export…")) { exportPolicyRules() }
                    .controlSize(.small)
                    .accessibilityIdentifier("agent.policyTransfer.export")
                Button(String(localized: "Import…")) { importPolicyRules() }
                    .controlSize(.small)
                    .accessibilityIdentifier("agent.policyTransfer.import")
                Button(String(localized: "Restore…")) { restorePolicyRules() }
                    .controlSize(.small)
                    .accessibilityIdentifier("agent.policyTransfer.restore")
            }
            Text(String(localized: "Export, preview and restore host site allow/deny rules as versioned JSON. Global modes, access levels, history and approval receipts are never included."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let policyTransferNote {
                Text(policyTransferNote)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.green)
                    .accessibilityIdentifier("agent.policyTransfer.note")
            }
            if let policyTransferError {
                Text(policyTransferError)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("agent.policyTransfer.error")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
        .sheet(item: $policyTransferPreview) { preview in
            ApprovalPolicyTransferPreviewSheet(preview: preview) { selected, allows in
                await approvalStore.applyPolicyTransfer(
                    planID: preview.planID, digest: preview.digest,
                    selectedEntryIDs: Array(selected).sorted(),
                    selectedAllowEntryIDs: Array(allows).sorted())
            }
        }
    }

    private func exportPolicyRules() {
        let manifest = approvalStore.exportPolicyManifest()
        guard let data = ApprovalPolicyTransferCore.encode(manifest) else {
            policyTransferError = String(localized: "Could not encode site rules.")
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "desire-site-tool-rules.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                let backup = url.appendingPathExtension("bak")
                try? FileManager.default.removeItem(at: backup)
                try FileManager.default.copyItem(at: url, to: backup)
            }
            try data.write(to: url, options: .atomic)
            policyTransferError = nil
            policyTransferNote = String(format: String(localized: "Exported %lld site rules."),
                                        manifest.rules.count)
        } catch {
            policyTransferError = String(localized: "Could not save site rules.")
        }
    }

    private func importPolicyRules() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json, .plainText]
        guard panel.runModal() == .OK, let url = panel.urls.first else { return }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber,
           size.intValue > ApprovalPolicyTransferCore.maxBytes {
            policyTransferError = policyFileError(url.lastPathComponent,
                                                  ApprovalPolicyTransferCore.Failure.tooManyBytes)
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            policyTransferError = String(format: String(localized: "%@: Could not read rules file."),
                                         url.lastPathComponent)
            return
        }
        switch approvalStore.previewPolicyTransfer(data: data) {
        case .success(let preview):
            policyTransferError = nil
            policyTransferNote = nil
            policyTransferPreview = preview
        case .failure(let failure):
            policyTransferError = policyFileError(url.lastPathComponent, failure)
        }
    }

    private func restorePolicyRules() {
        switch approvalStore.previewPolicyRestore() {
        case .success(let preview):
            policyTransferError = nil
            policyTransferNote = nil
            policyTransferPreview = preview
        case .failure(let failure):
            policyTransferError = policyFailureText(failure)
        }
    }

    private func policyFileError(_ fileName: String,
                                 _ failure: ApprovalPolicyTransferCore.Failure) -> String {
        String(format: String(localized: "%@: %@"), fileName, policyFailureText(failure))
    }

    private func policyFailureText(_ failure: ApprovalPolicyTransferCore.Failure) -> String {
        switch failure.code {
        case "too-large": return String(localized: "Rules file is too large (max 512 KB).")
        case "invalid-json": return String(localized: "Rules file is not valid JSON.")
        case "unsupported-version": return String(localized: "Unsupported rules file version.")
        case "invalid-structure": return String(localized: "Rules file must contain schemaVersion and a rules array.")
        case "too-many-rules": return String(localized: "Too many rules (max 500).")
        case "no-backup": return String(localized: "No saved transfer backup to restore.")
        case "backup-invalid": return String(localized: "The saved transfer backup is unreadable.")
        default: return failure.message
        }
    }

    // MARK: - 审批沉淀规则（v0.8.18 基础件 7）

    /// `.alwaysAllow`/`.deny` 沉淀的 host 规则清单：查/删/全清——
    /// 沉淀久了用户不知道放行过什么的治理面。
    @ViewBuilder
    private var approvalRulesSection: some View {
        if !approvalStore.rules.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Approval Rules")
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(approvalStore.rules.count)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button(String(localized: "Clear All")) { showApprovalClearConfirm = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .confirmationDialog(
                            String(localized: "Remove all approval rules? Denied sites will ask again."),
                            isPresented: $showApprovalClearConfirm, titleVisibility: .visible) {
                            Button(String(localized: "Remove All"), role: .destructive) {
                                for rule in approvalStore.rules { approvalStore.removeRule(id: rule.id) }
                            }
                        }
                }
                VStack(spacing: 0) {
                    ForEach(approvalStore.rules) { rule in
                        HStack(spacing: 8) {
                            Image(systemName: rule.decision == .allow
                                  ? "hand.thumbsup.fill" : "hand.raised.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(rule.decision == .allow ? Color.green : Color.red)
                            Text(rule.toolName)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                            Text(rule.host ?? String(localized: "All sites"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(rule.createdAt.formatted(.relative(presentation: .named)))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.tertiary)
                            Button {
                                approvalStore.removeRule(id: rule.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        if rule.id != approvalStore.rules.last?.id {
                            Divider().padding(.leading, 10)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            }
        }
    }

    /// 最近审批决定（v0.9.2 件 3）：历史本来只在桥/盘上，应用内可查、可过滤
    /// 拒绝、可清空（清空不动规则）。
    @ViewBuilder
    private var approvalHistorySection: some View {
        if !approvalStore.history.isEmpty {
            let rows = approvalStore.history.filter {
                !historyDeniedOnly || $0.decision.lowercased().contains("deny")
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Recent decisions")
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(approvalStore.history.count)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                    Toggle(String(localized: "Denied only"), isOn: $historyDeniedOnly)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10.5))
                    Spacer()
                    Button(String(localized: "Export Audit Pack…")) {
                        showApprovalAudit = true
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.tint)
                    .accessibilityIdentifier("agent.approval.audit.open")
                    Button(String(localized: "Clear")) { showHistoryClearConfirm = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .confirmationDialog(
                            String(localized: "Clear approval history? Rules are kept."),
                            isPresented: $showHistoryClearConfirm, titleVisibility: .visible) {
                            Button(String(localized: "Clear"), role: .destructive) {
                                approvalStore.clearHistory()
                            }
                        }
                }
                VStack(spacing: 0) {
                    ForEach(rows.prefix(20)) { entry in
                        let denied = entry.decision.lowercased().contains("deny")
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Image(systemName: denied ? "hand.raised.fill" : "hand.thumbsup.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(denied ? Color.red : Color.green)
                                Text(entry.toolName)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                Text(entry.host ?? String(localized: "All sites"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(verbatim: entry.decision)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                Spacer()
                                Text(entry.source)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                                Text(entry.createdAt.formatted(.relative(presentation: .named)))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                            }
                            if let explanation = entry.explanation {
                                ApprovalDecisionReasonsView(explanation: explanation, compact: true)
                                    .padding(.leading, 18)
                            } else {
                                Text(String(localized: "No decision reasons saved for this history entry."))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                                    .padding(.leading, 18)
                                    .accessibilityIdentifier("agent.approval.history.reason.missing")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        if entry.id != rows.prefix(20).last?.id {
                            Divider().padding(.leading, 10)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            }
        }
    }
}

private extension ToolRisk {
    var label: String {
        switch self {
        case .readonly: String(localized: "Safe")
        case .sideEffect: String(localized: "Needs approval")
        case .dangerous: String(localized: "Confirm every time")
        }
    }

    var pillKind: StatusPill.Kind {
        switch self {
        case .readonly: .success
        case .sideEffect: .warning
        case .dangerous: .error
        }
    }
}

/// 能力页的分组名与图标（v0.8.91 件 9）：分组来自 `AgentToolCatalog.classify`，
/// 这里只补展示用的本地化名字——提示词里的英文组名是小写短句，不适合当标题。
private extension AgentToolGroup {
    var localizedName: String {
        switch self {
        case .browse: String(localized: "Tabs & Windows")
        case .page: String(localized: "Page Interaction")
        case .read: String(localized: "Reading & Extraction")
        case .media: String(localized: "Media")
        case .documents: String(localized: "Documents")
        case .files: String(localized: "Files")
        case .data: String(localized: "Library & Data")
        case .agent: String(localized: "Agent memory")
        case .jobs: String(localized: "Background Jobs")
        case .research: String(localized: "Research")
        case .site: String(localized: "Site Settings & Privacy")
        case .system: String(localized: "System & Clipboard")
        case .sync: String(localized: "Sync")
        case .toolbox: String(localized: "Toolbox")
        case .growth: String(localized: "Operations & Growth")
        case .mcp: String(localized: "MCP Servers")
        case .other: String(localized: "Other")
        }
    }

    var symbol: String {
        switch self {
        case .browse: "square.on.square"
        case .page: "cursorarrow.click.2"
        case .read: "doc.text.magnifyingglass"
        case .media: "play.rectangle"
        case .documents: "doc.richtext"
        case .files: "folder"
        case .data: "books.vertical"
        case .agent: "brain.head.profile"
        case .jobs: "clock.arrow.circlepath"
        case .research: "magnifyingglass"
        case .site: "gearshape"
        case .system: "terminal"
        case .sync: "arrow.triangle.2.circlepath"
        case .toolbox: "toolbox"
        case .growth: "chart.line.uptrend.xyaxis"
        case .mcp: "puzzlepiece.extension"
        case .other: "wrench.and.screwdriver"
        }
    }
}
