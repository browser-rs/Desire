import SwiftUI
import WebKit

/// 站点控制中心（v0.7.21）：锁图标弹层里的"本站所有覆盖"一站式管理——
/// 缩放 / 暗色 / 自动播放 / 页面字体 / 元素拦截，外加"清除本站覆盖"。
/// 数据直接观察 `SiteSettingsStore`（弹层属 Panel 例外：可以持有 store），
/// 一切动作走 props 回调（Props in, Callbacks out）。
struct SiteControlsView: View {
    struct Actions {
        let zoomIn: () -> Void
        let zoomOut: () -> Void
        let zoomReset: () -> Void
        let toggleDarkMode: () -> Void
        let toggleAutoPlay: () -> Void
        /// 站点级 JavaScript（v0.8.95 件 6）：显式开/关；清覆盖回到跟随全局。
        let setSiteJavaScript: (Bool) -> Void
        let editFont: () -> Void
        let manageBlocked: () -> Void
        let clearOverrides: () -> Void
        /// 站点动作栏（v0.8.1）：读文章 / 盯这一页 / 录制工作流。
        let toggleReader: () -> Void
        /// 地址自动填充（v0.8.80 多档案）：传入选中的档案 id。
        let fillAddress: (UUID) -> Void
        /// 支付卡填充（v0.8.82）：传入选中的卡 id；宿主只读卡号，不碰 CVV。
        let fillCard: (UUID) -> Void
        /// 站点级静音（v0.8.80）：进入本站自动静音。
        let setSiteMuted: (Bool) -> Void
        /// 站点广告拦截豁免（v0.9.19 ①-3）：true = 本站暂停广告/追踪拦截。
        let setSiteAdBlockExempt: (Bool) -> Void
        /// 站点自动双语（v0.8.80 批 5）：进入本站自动开启 AI 对照翻译。
        let setSiteAutoBilingual: (Bool) -> Void
        let watchPage: () -> Void
        let recordWorkflow: () -> Void
    }

    let host: String
    /// 当前标签的 data store（v0.9.4 件 1-1）：档案/容器/网页应用标签上清除
    /// 本站数据必须命中自己的库；nil = 默认库。
    var dataStore: WKWebsiteDataStore? = nil
    @ObservedObject var store: SiteSettingsStore
    /// 站点权限（v0.8.80）：位置 / 摄像头 / 麦克风 / 弹窗 / 剪贴板读取——与隐私
    /// 面板矩阵同源。面板例外：直接观察 store。
    @ObservedObject var permissionStore: PermissionStore
    /// 地址自动填充档案（v0.8.80）：站点动作栏的"填充地址"菜单。
    @ObservedObject var autofillStore: FormAutofillStore
    @ObservedObject private var cardStore = PaymentCardStore.shared
    /// "清除本站数据"的两步确认（删除 cookies/站点存储不可撤销）。
    @State private var confirmingClearData = false
    /// 站点动作栏的状态观察：已盯页面 + 是否正在录制。
    @ObservedObject private var pageWatches = PageWatchStore.shared
    @ObservedObject private var workflows = WorkflowStore.shared
    /// 本站广告拦截计数（视频广告规则 + 首击防护，锁弹层只读展示）。
    @ObservedObject private var adStats = AdBlockStatsStore.shared
    /// 站点级 Agent 偏好（v0.8.25）：允许自动操作 / 需要确认 / 始终隔离。
    /// 面板例外：直接观察 store（与 SiteSettingsStore 同规）。
    @ObservedObject private var agentPrefs = SiteAgentPreferenceStore.shared
    /// 站点级「Agent 不记忆此站」（v0.9.7 件 ②-1）。
    @ObservedObject private var agentMemory = AgentMemoryStore.shared
    /// 页面操作账本（v0.9.22 ③-1）：面板例外，直接观察 store。
    @ObservedObject private var pageEdits = PageEditLedgerStore.shared
    /// 点击账本（v0.9.24 ③-1）：面板例外，直接观察 store。
    @ObservedObject private var pageClicks = PageClickLedgerStore.shared
    /// 全局自动播放档（视频平台默认豁免的解析基准）。
    let globalAutoPlay: AutoPlayPolicy
    /// 当前页缩放（Tab.applyPageZoom 的真实值，1.0 = 100%）。
    let pageZoom: Double
    /// 本站元素拦截规则数（父视图按 host 派生）。
    let blockedCount: Int
    /// 本页被拦掉的弹窗次数（v0.9.21 ①-1）：大于 0 时「弹窗」那一行下面多一行
    /// 「已拦截 N 个弹窗 · 本站始终允许」。
    var popupBlocks: Int = 0
    /// 页面操作账本（v0.9.22 ③-1）：按标签页观察；快照用 demoEditCount 显式给数。
    var tabID: UUID? = nil
    var demoEditCount: Int? = nil
    var undoPageEdit: () -> Void = {}
    var redoPageEdit: () -> Void = {}
    /// 当前页 URL / 阅读模式状态（站点动作栏用）。
    let currentURL: String?
    let isReaderActive: Bool
    let actions: Actions

    @Environment(\.appAccent) private var appAccent: Color

    private var font: SiteFont { store.effectiveFont(for: host) }

    /// 本页编辑批次数（demo 优先，快照用）。
    private var editCount: Int {
        demoEditCount ?? tabID.map { pageEdits.batches(for: $0).count } ?? 0
    }

    private var clickCount: Int {
        tabID.map { pageClicks.count(for: $0) } ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Site Settings")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            // 缩放
            HStack(spacing: 8) {
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text("Zoom")
                    .font(.system(size: 12.5))
                Spacer()
                Button("Zoom Out", systemImage: "minus") { actions.zoomOut() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                Text("\(Int((pageZoom * 100).rounded()))%")
                    .font(.system(size: 12, design: .monospaced))
                    .frame(minWidth: 44)
                    .onTapGesture { actions.zoomReset() }
                    .help("Reset to 100%")
                Button("Zoom In", systemImage: "plus") { actions.zoomIn() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
            }

            // 暗色 / 自动播放
            HStack(spacing: 8) {
                Image(systemName: "moon.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text("Dark Mode")
                    .font(.system(size: 12.5))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.darkModeEnabled(for: host) },
                    set: { _ in actions.toggleDarkMode() }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }

            HStack(spacing: 8) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text("JavaScript")
                    .font(.system(size: 12.5))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.javaScript(for: host) ?? true },
                    set: { actions.setSiteJavaScript($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }

            HStack(spacing: 8) {
                Image(systemName: "play.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text("Auto-Play")
                    .font(.system(size: 12.5))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.isAutoPlayAllowed(for: host, global: globalAutoPlay) },
                    set: { _ in actions.toggleAutoPlay() }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }

            // 站点权限（v0.8.80）：三态（询问/允许/拦截）用菜单，两类只能拦截的
            // （弹窗/剪贴板读取）用开关。通知走宿主的页面通知桥（v0.9.8 件
            // ①-1）：运行期可投递，但不支持 Web Push / 后台推送。
            Divider()
            Text("Permissions")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            permissionMenu(.geolocation)
            permissionMenu(.camera)
            permissionMenu(.microphone)
            permissionBlockToggle(.popups,
                                  help: "Block windows this site opens with window.open or target=_blank")
            if popupBlocks > 0 {
                popupBlockedRow
            }
            if editCount > 0 {
                pageEditRow
            }
            if clickCount > 0 {
                clickLedgerRow
            }
            permissionBlockToggle(.clipboardRead,
                                  help: "Stop this site from reading your clipboard (WebKit already requires a user gesture)")
            permissionMenu(.notifications)
                .help("Allow this site to show notifications while Desire is running. Background push is not supported.")

            // 站点级静音（v0.8.80）：进入本站的页面自动静音（TabAudioControl 劫持式）。
            HStack(spacing: 8) {
                Image(systemName: "speaker.slash")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text("Mute This Site")
                    .font(.system(size: 12.5))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.isMuted(for: host) },
                    set: { actions.setSiteMuted($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .help("Automatically mute pages on this site when they load")

            HStack(spacing: 8) {
                Image(systemName: "character.book.closed")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text("Auto Translate This Site")
                    .font(.system(size: 12.5))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.autoBilingual(for: host) },
                    set: { actions.setSiteAutoBilingual($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .help("Open AI bilingual translation automatically when this site loads")

            // 地址自动填充（v0.8.80）：多档案时选择用哪一份；单档案时就是"填一下"。
            if !autofillStore.fillableProfiles.isEmpty {
                Menu {
                    ForEach(autofillStore.fillableProfiles) { profile in
                        Button(profile.displayName) { actions.fillAddress(profile.id) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.text.rectangle")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text("Fill Address")
                            .font(.system(size: 12.5))
                        Spacer()
                        Text("\(autofillStore.fillableProfiles.count)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            if !cardStore.cards.isEmpty {
                Menu {
                    ForEach(cardStore.cards) { card in
                        Button(card.summary) { actions.fillCard(card.id) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "creditcard")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text("Fill Card")
                            .font(.system(size: 12.5))
                        Spacer()
                        Text("\(cardStore.cards.count)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // 站点动作栏（v0.8.1）：阅读 / 盯页 / 录制——把“针对本站做一件事”
            // 的入口集中到同一个弹层，而不是散落在菜单里。
            Divider()
            Text("Site Actions")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            siteActionRow(
                icon: "doc.richtext",
                title: "Reader Mode",
                value: isReaderActive ? "On" : "Off",
                action: actions.toggleReader)
            siteActionRow(
                icon: "eye",
                title: "Watch This Page",
                value: currentURL == nil ? "—" : (isWatched ? "Watching" : "every 30 min"),
                enabled: currentURL != nil && !isWatched,
                action: actions.watchPage)
            siteActionRow(
                icon: "record.circle",
                title: "Record Workflow",
                value: workflows.isRecording && workflows.recordingHost == host ? "Recording…" : "",
                enabled: currentURL != nil && !workflows.isRecording,
                action: actions.recordWorkflow)

            // Agent on this site（v0.8.25）：与审批策略（工具 × 站点）互补的
            // 整体姿态。开关写 SiteAgentPreferenceStore，执行侧在审批闸里读取。
            Divider()
            Text("Agent on This Site")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            agentToggle("bolt.circle", "Auto-Operate",
                        help: "Let the agent run state-changing actions here without asking (dangerous actions still ask)",
                        isOn: Binding(
                            get: { agentPrefs.preference(for: host)?.autoOperate ?? false },
                            set: { agentPrefs.update(host: host, autoOperate: $0) }))
            agentToggle("hand.raised.circle", "Require Confirmation",
                        help: "Always ask before the agent acts on this site (overrides auto-operate and other auto-allow rules)",
                        isOn: Binding(
                            get: { agentPrefs.preference(for: host)?.requireConfirmation ?? false },
                            set: { agentPrefs.update(host: host, requireConfirmation: $0) }))
            agentToggle("shippingbox", "Always Isolate",
                        help: "New tabs the agent opens for this site use an isolated container",
                        isOn: Binding(
                            get: { agentPrefs.preference(for: host)?.alwaysIsolate ?? false },
                            set: { agentPrefs.update(host: host, alwaysIsolate: $0) }))
            agentToggle("brain", "Remember This Site",
                        help: "Off: the agent will not inject or learn site-scoped memory for this host",
                        isOn: Binding(
                            get: { !agentMemory.isSiteMemoryDisabled(host) },
                            set: { agentMemory.setSiteMemoryDisabled(!$0, host: host) }))

            // 字体（摘要行 → 打开既有站点字体弹层）
            Button {
                actions.editFont()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "textformat.size")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text("Page Font")
                        .font(.system(size: 12.5))
                    Spacer()
                    Text(fontSummary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // 本站广告拦截（计数 = 该站视频广告 + 首击防护的累计值）
            HStack(spacing: 8) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text("Ads Blocked Here")
                    .font(.system(size: 12.5))
                Spacer()
                Text("\(adStats.count(forHost: host))")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Toggle("", isOn: Binding(
                    get: { !store.adBlockExempt(for: host) },
                    set: { actions.setSiteAdBlockExempt(!$0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help(String(localized: "Pause ad and tracker blocking on this site"))
            }
            .help(String(format: String(localized: "All-time video-ad blocks recorded for this site: %lld"), adStats.count(forHost: host)))

            // 元素拦截
            Button {
                actions.manageBlocked()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text("Blocked Elements")
                        .font(.system(size: 12.5))
                    Spacer()
                    Text("\(blockedCount)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()

            Button("Clear Site Overrides") { actions.clearOverrides() }
                .font(.system(size: 12))
                .buttonStyle(.plain)
                .foregroundStyle(appAccent)

            // 清除本站数据（v0.8.80）：cookies / localStorage / IndexedDB / 缓存——
            // 会退出登录，两步确认。只动本站（含子域）的记录。
            if confirmingClearData {
                HStack(spacing: 8) {
                    Text("Delete cookies and site data for this site?")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { confirmingClearData = false }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                    Button("Delete") {
                        confirmingClearData = false
                        Task { _ = await SiteDataManager.removeAll(forHost: host, in: dataStore) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.red)
                }
            } else {
                Button("Clear Site Data") { confirmingClearData = true }
                    .font(.system(size: 12))
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
            }
        }
    }

    /// 三态权限菜单：询问（未设置）/ 允许 / 拦截。摄像头、麦克风两行会同步联合权限
    /// （WebKit 对同时申请音视频的页面问的是 cameraAndMicrophone）。
    private func permissionMenu(_ type: PermissionType) -> some View {
        HStack(spacing: 8) {
            Image(systemName: type.systemImage)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(type.displayName)
                .font(.system(size: 12.5))
            Spacer()
            Picker("", selection: Binding(
                get: { permissionStore.decision(for: host, type: type)?.rawValue ?? "ask" },
                set: { raw in
                    let decision = PermissionDecision(rawValue: raw)
                    switch type {
                    case .camera: permissionStore.setCamera(decision, host: host)
                    case .microphone: permissionStore.setMicrophone(decision, host: host)
                    default: permissionStore.set(decision, host: host, type: type)
                    }
                })) {
                Text("Ask").tag("ask")
                Text("Allow").tag("allow")
                Text("Block").tag("deny")
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 96)
        }
    }

    /// 「本页编辑 N 步 · 撤销 · 重做」（v0.9.22 ③-1）：账本按标签页跨导航保留，
    /// 值不显示（只显示字段数）；撤销/重做走同一套 journal。
    private var pageEditRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "pencil.and.list.clipboard")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text("\(editCount) page edit(s)")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Undo") { undoPageEdit() }
                .controlSize(.small)
                .accessibilityIdentifier("site.pageedits.undo")
            Button("Redo") { redoPageEdit() }
                .controlSize(.small)
                .accessibilityIdentifier("site.pageedits.redo")
        }
        .help("Edits the agent made to this page — kept across navigation within this tab")
    }

    /// 「N click(s) · Save as Workflow · Clear」（v0.9.24 ③-1）：点击账本只放内存，
    /// 按用户确认保存为可回放工作流。
    private var clickLedgerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "cursorarrow.click")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text("\(clickCount) click(s)")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button(String(localized: "Save as Workflow")) {
                guard let tabID, let draft = PageClickLedgerCore.draft(
                    from: pageClicks.entries(for: tabID), name: "") else { return }
                WorkflowStore.shared.addDraft(name: draft.name, host: draft.host,
                                              startURL: draft.startURL, steps: draft.steps)
            }
            .controlSize(.small)
            .accessibilityIdentifier("site.clicks.saveworkflow")
            Button(String(localized: "Clear")) {
                if let tabID { pageClicks.clear(tabID: tabID) }
            }
            .controlSize(.small)
            .accessibilityIdentifier("site.clicks.clear")
        }
        .help("Recent clicks in this tab — kept across navigation within this tab, memory only")
    }

    /// 「已拦截 N 个弹窗 · 本站始终允许」（v0.9.21 ①-1）：站点规则 deny 时改成 allow；
    /// 全局拦截开着时写一条站点 allow 压过它。当前页不用刷新（引擎偏好可运行时改）。
    private var popupBlockedRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.bubble")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text("\(popupBlocks) pop-up(s) blocked")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Always Allow on This Site") {
                permissionStore.set(.allow, host: host, type: .popups)
            }
            .controlSize(.small)
            .accessibilityIdentifier("site.popups.allow")
        }
        .help("Pop-ups were blocked on this page. Allow them for this site — the page keeps working, no reload needed.")
    }

    /// 只能"拦截"的权限（弹窗 / 剪贴板读取）：开 = deny，关 = 删除规则。
    private func permissionBlockToggle(_ type: PermissionType, help: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: type.systemImage)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text("Block \(type.displayName)")
                .font(.system(size: 12.5))
            Spacer()
            Toggle("", isOn: Binding(
                get: { permissionStore.decision(for: host, type: type) == .deny },
                set: { permissionStore.set($0 ? .deny : nil, host: host, type: type) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .help(help)
    }

    private func agentToggle(_ icon: String, _ title: String, help: String,
                             isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(title)
                .font(.system(size: 12.5))
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .help(help)
    }

    private var fontSummary: String {
        var parts: [String] = []
        parts.append(font.minFontSize > 0 ? "\(font.minFontSize) px" : String(localized: "Off"))
        if font.textScale != 100 { parts.append("\(font.textScale)%") }
        if !font.fontFamily.isEmpty { parts.append(font.fontFamily) }
        return parts.joined(separator: " · ")
    }

    private var isWatched: Bool {
        guard let currentURL else { return false }
        return pageWatches.watches.contains { $0.url == currentURL }
    }

    private func siteActionRow(icon: String, title: String, value: String,
                               enabled: Bool = true,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5))
                Spacer()
                if !value.isEmpty {
                    Text(value)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }
}
