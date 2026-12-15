import SwiftUI
import WebKit

/// 专注模式的工作台（v0.8.23 第一批）：对话为主 + **可折叠的内嵌浏览面板**。
///
/// 折叠 = 面板视图移出层级（webview 仍存活，可导航/取文/执行 JS——spike
/// S1/S2 已验证）；展开 = Peek 的就地形式（不搬窗口、不抢焦点）。
struct AgentWorkspaceView: View {
    @Environment(\.appAccent) private var appAccent
    @ObservedObject var modeStore = AppModeStore.shared
    @ObservedObject var paneStore = AgentPaneManager.shared
    @ObservedObject var peek = PeekCenter.shared
    @ObservedObject var store: AgentSessionStore
    @ObservedObject var conversationStore: ConversationStore
    let content: ContentView
    var onExit: () -> Void

    /// 工作台两栏布局的侧栏显隐（v0.9.25：复用独立 Agent 窗口现成的
    /// `AgentWindowRoot` / `AgentWindowSidebar`；默认展开、独立持久化）。
    @State private var sidebarExpanded: Bool =
        AppPrefs.defaults.object(forKey: "agent.workspace.sidebarExpanded") == nil
        ? true
        : AppPrefs.defaults.bool(forKey: "agent.workspace.sidebarExpanded")
    @State private var paneExpanded = false
    /// 面板是因为 Peek 自动展开的（结束时自动收回；用户手动展开的不动）。
    @State private var peekAutoExpanded = false

    private var pane: TabManager? { paneStore.manager }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let request = peek.active {
                peekBanner(request)
            }
            Divider()
            HStack(spacing: 0) {
                // 两栏布局（v0.9.25）：与浏览器 toolbar 打开的独立 Agent 窗口同一套
                // AgentWindowRoot（左侧 AgentWindowSidebar：目的地导航 + 会话列表，
                // 右侧聊天/子页）；工作台此前直接渲染裸 AgentPanel，把现成的侧栏丢了。
                AgentWindowRoot(
                    store: store,
                    conversationStore: conversationStore,
                    onToggleWhiteboard: { WhiteboardPanel.shared.toggle() },
                    onToggleBall: { AgentBallPanel.shared.toggle() },
                    sidebarExpanded: $sidebarExpanded)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if paneExpanded, let pane {
                    Divider()
                    paneColumn(pane)
                        .frame(minWidth: 380, idealWidth: 520, maxWidth: .infinity)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { AgentPaneManager.shared.ensure() }
        .onChange(of: sidebarExpanded) { _, expanded in
            AppPrefs.defaults.set(expanded, forKey: "agent.workspace.sidebarExpanded")
        }
        .onChange(of: peek.active?.id) { _, newID in
            if newID != nil {
                if !paneExpanded { peekAutoExpanded = true }
                withAnimation(.easeInOut(duration: 0.18)) { paneExpanded = true }
            } else if peekAutoExpanded {
                withAnimation(.easeInOut(duration: 0.18)) { paneExpanded = false }
                peekAutoExpanded = false
            }
        }
    }

    private func peekBanner(_ request: PeekRequest) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(appAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Agent needs your help"))
                    .font(.system(size: 11.5, weight: .semibold))
                Text(request.reason)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button(String(localized: "Done")) {
                PeekCenter.shared.resolve(completed: true)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Button(String(localized: "Dismiss")) {
                PeekCenter.shared.resolve(completed: false)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(appAccent.opacity(0.08))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(appAccent)
            Text(String(localized: "Agent Workspace"))
                .font(.system(size: 13, weight: .semibold))
            if let pane {
                let current = pane.selectedTab?.displayTitle ?? String(localized: "New Tab")
                let count = String(localized: "\(pane.tabs.count) tab(s) in the background")
                Text("\(current) · \(count)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    sidebarExpanded.toggle()
                }
            } label: {
                Label(String(localized: "Sidebar"), systemImage: "sidebar.left")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(sidebarExpanded ? appAccent : Color.secondary)
            .help(String(localized: "Sidebar"))
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    paneExpanded.toggle()
                }
                if paneExpanded { AgentPaneManager.shared.ensure() }
            } label: {
                Label(paneExpanded
                      ? String(localized: "Hide Browser")
                      : String(localized: "Show Browser"),
                      systemImage: paneExpanded
                      ? "rectangle.compress.vertical"
                      : "rectangle.expand.vertical")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(pane == nil && false)
            Button(String(localized: "Back to Browsing")) {
                onExit()
            }
            .font(.system(size: 11, weight: .medium))
            .buttonStyle(.plain)
            .foregroundStyle(appAccent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func paneColumn(_ pane: TabManager) -> some View {
        VStack(spacing: 0) {
            if let tab = pane.selectedTab {
                PaneBrowserControls(tab: tab, settings: content.settings) {
                    if pane.tabs.count > 1 {
                        pane.closeTab(at: pane.selectedIndex)
                    }
                }
                Divider()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(pane.tabs.enumerated()), id: \.element.id) { index, tab in
                        Button {
                            pane.selectTab(at: index)
                        } label: {
                            Text(tab.displayTitle.isEmpty ? String(localized: "New Tab") : tab.displayTitle)
                                .font(.system(size: 10.5))
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(
                                    index == pane.selectedIndex
                                    ? appAccent.opacity(0.16)
                                    : Color.secondary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        pane.addTab(javaScriptEnabled: content.settings.isJavaScriptEnabled,
                                    contentBlocker: content.contentBlocker,
                                    videoAdBlocker: content.videoAdBlocker,
                                    makeActive: true)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            Divider()
            if let tab = pane.selectedTab {
                content.makeWebView(for: tab, manager: pane)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text(String(localized: "No agent tabs"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}


/// 专注模式面板的浏览器控件（v0.8.24）：前进/后退/刷新/停止/地址栏/关闭。
/// Peek 把页面交给用户时，得能真的办事（登录/验证码/重新导航）。
private struct PaneBrowserControls: View {
    @ObservedObject var tab: Tab
    let settings: Settings
    var onClose: () -> Void

    @State private var address = ""

    var body: some View {
        HStack(spacing: 8) {
            Button {
                tab.browser.webView.goBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!tab.canGoBack)

            Button {
                tab.browser.webView.goForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!tab.canGoForward)

            Button {
                if tab.isLoading {
                    tab.browser.webView.stopLoading()
                } else {
                    tab.browser.webView.reload()
                }
            } label: {
                Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
            }

            TextField(String(localized: "Address"), text: $address)
                .textFieldStyle(.plain)
                .font(.system(size: 11, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .onSubmit { navigate() }

            Button(action: onClose) {
                Image(systemName: "xmark.circle")
            }
        }
        .font(.system(size: 11))
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .onAppear { address = tab.urlString }
        .onChange(of: tab.urlString) { _, newValue in
            address = newValue
        }
    }

    private func navigate() {
        guard let destination = URLResolution.resolve(address, settings: settings) else { return }
        let target: URL?
        switch destination {
        case .url(let raw):
            target = URL(string: raw)
        case .search(let query, let engine):
            target = URLResolution.searchURL(query: query, target: engine)
        }
        if let target {
            tab.browser.webView.load(URLRequest(url: target))
        }
    }
}
