import SwiftUI
import WebKit

/// 全窗口标签概览（0.2.19）：Safari ⇧⌘\ 式。瓦片不是截图——直接挂载
/// 每个标签**存活的 WKWebView 本体**（固定基准尺寸 + scaleEffect 缩小，
/// 页面不重排，即迷你窗口效果），点击瓦片切换、悬停可关、末尾 "+"
/// 新建。概览打开期间主内容区给选中标签让位（同一 NSView 不能双宿主，
/// 见 SelectedTabContent 的占位分支）。
struct TabOverviewView: View {
    @ObservedObject var tabManager: TabManager
    /// 分组过滤/整组挂起（v0.8.82）：组状态由 AppState 的共享 store 提供。
    @ObservedObject var tabGroupStore: TabGroupStore
    /// 占位瓦片的渐变要用颜色值（`LinearGradient` 只吃 `Color`，没有
    /// ShapeStyle 版本），所以由调用方把设置里的强调色传进来——不用
    /// `Color.accentColor`，那是系统强调色，不跟随应用设置。
    let accentColor: Color
    /// 与 SelectedTabContent 同款：引用 ContentView 以复用 makeWebView。
    let content: ContentView
    let onSelectTab: (Int) -> Void
    let onCloseTab: (Int) -> Void
    let onAddTab: () -> Void
    let onClose: () -> Void
    var onShowLifecycle: () -> Void = {}
    /// 挂起管理（v0.8.19）：默认直连 tabManager（概览已持有）。
    var onSuspendTab: ((Int) -> Void)? = nil
    var onResumeTab: ((Int) -> Void)? = nil
    @State private var searchText = ""
    @State private var selectedGroupID: UUID?
    /// 键盘导航（v0.8.83）：焦点落在瓦片上，方向键移动、回车切换、空格关闭。
    @FocusState private var focusedTabID: UUID?

    /// 瓦片内 webview 的基准布局尺寸（页面按此宽度渲染，再整体缩小）。
    private static let baseSize = CGSize(width: 1280, height: 800)
    private static let columns = 3

    private var filteredTabs: [(index: Int, tab: Tab)] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var selectedIDs: Set<UUID>?
        if let selectedGroupID,
           let group = tabGroupStore.groups.first(where: { $0.id == selectedGroupID }) {
            selectedIDs = group.tabIds
        }
        return tabManager.tabs.enumerated().compactMap { index, tab in
            if let selectedIDs, !selectedIDs.contains(tab.id) { return nil }
            if !query.isEmpty {
                let haystack = (tab.displayTitle + " " + tab.urlString).lowercased()
                guard haystack.contains(query) else { return nil }
            }
            return (index, tab)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let cellW = max(280, (geo.size.width - 2 * 56 - CGFloat(Self.columns - 1) * 40) / CGFloat(Self.columns))
            let scale = cellW / Self.baseSize.width
            let cellH = Self.baseSize.height * scale

            VStack(spacing: 0) {
                filterBar
                if filteredTabs.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "rectangle.stack")
                            .font(.system(size: 24))
                            .foregroundStyle(.secondary)
                        Text(searchText.isEmpty
                             ? String(localized: "No tabs in this group")
                             : String(localized: "No matching tabs"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        // 分级渲染（0.3.4）：LazyVGrid 只挂载可见行的活 webview；
                        // 滚出屏幕的瓦片自动摘除（WKWebView 对象由 Tab 持有，
                        // 摘除不销毁页面，滚回时重新挂载）。50 标签概览的常驻
                        // 活视图从 50 → 一屏 ≤9。
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(cellW), spacing: 40), count: Self.columns),
                                  spacing: 44) {
                            ForEach(Array(filteredTabs.enumerated()), id: \.offset) { _, entry in
                                overviewCard(index: entry.index, tab: entry.tab,
                                             width: cellW, height: cellH, scale: scale)
                            }
                            newTabTile(width: cellW, height: cellH)
                        }
                        .padding(.horizontal, 56)
                        .padding(.vertical, 36)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .background(Color(red: 0.13, green: 0.16, blue: 0.21).onTapGesture { onClose() })
        .onExitCommand { onClose() } // Esc
        .onAppear { focusPreferredTab() }
        .onChange(of: searchText) { _, _ in focusPreferredTab() }
        .onChange(of: selectedGroupID) { _, _ in focusPreferredTab() }
    }

    private func focusPreferredTab() {
        if let selected = tabManager.selectedTab?.id,
           filteredTabs.contains(where: { $0.tab.id == selected }) {
            focusedTabID = selected
        } else {
            focusedTabID = filteredTabs.first?.tab.id
        }
    }

    private func moveFocus(_ delta: Int) {
        let tabs = filteredTabs
        guard !tabs.isEmpty else { focusedTabID = nil; return }
        let current = tabs.firstIndex(where: { $0.tab.id == focusedTabID }) ?? 0
        focusedTabID = tabs[min(max(current + delta, 0), tabs.count - 1)].tab.id
    }

    /// 顶部过滤条：搜索 + 分组胶囊。分组菜单可整组挂起（跳过当前选中标签）。
    private var filterBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Search tabs"), text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .accessibilityLabel(String(localized: "Search tabs"))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.white.opacity(0.08))
            )
            .frame(maxWidth: 260)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    groupChip(title: String(localized: "All"), id: nil)
                    ForEach(tabGroupStore.groups) { group in
                        groupChip(title: group.name, id: group.id, group: group)
                    }
                }
            }
            Spacer(minLength: 0)
            lifecycleButton
        }
        .padding(.horizontal, 56)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private func groupChip(title: String, id: UUID?, group: TabGroup? = nil) -> some View {
        let selected = selectedGroupID == id
        return Button {
            selectedGroupID = selected ? nil : id
        } label: {
            HStack(spacing: 4) {
                if let group {
                    Circle()
                        .fill(groupColor(group.colorIndex))
                        .frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                if let group {
                    Text(verbatim: "\(group.tabIds.count)")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(selected ? Color.white.opacity(0.22) : Color.white.opacity(0.08)))
            .foregroundStyle(selected ? Color.white : Color.secondary)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let group {
                Button {
                    let selectedID = tabManager.selectedTab?.id
                    tabGroupStore.suspendGroup(group.id) { tabID in
                        guard tabID != selectedID,
                              let tab = tabManager.tabs.first(where: { $0.id == tabID }) else { return }
                        tabManager.suspend(tab)
                    }
                } label: {
                    Label(String(localized: "Suspend Group"), systemImage: "moon.zzz")
                }
                Button {
                    tabGroupStore.toggleCollapsed(group.id)
                } label: {
                    Label(group.isCollapsed
                          ? String(localized: "Expand Group")
                          : String(localized: "Collapse Group"),
                          systemImage: group.isCollapsed ? "chevron.down" : "chevron.right")
                }
            }
        }
    }

    private func groupColor(_ index: Int) -> Color {
        let colors: [Color] = [.blue, .purple, .orange, .green, .pink, .teal, .indigo, .red]
        return colors[abs(index) % colors.count]
    }

    private var lifecycleButton: some View {
        let report = tabManager.lifecycleReport()
        return Button {
            onShowLifecycle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "rectangle.stack.badge.person.crop")
                    .font(.system(size: 10))
                Text(String(format: String(localized: "%lld open · %lld waiting"),
                            report.summary.loaded, report.summary.waiting))
                    .font(.system(size: 10, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tabs.lifecycle.open")
        .help(String(localized: "Tab Lifecycle…"))
    }

    private func resolve(_ action: ((Int) -> Void)?, fallback: (TabManager, Int) -> Void, index: Int) {
        if let action {
            action(index)
        } else {
            fallback(tabManager, index)
        }
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    // MARK: - Card

    @State private var hoverStates: [UUID: Bool] = [:]

    @ViewBuilder
    private func overviewCard(index: Int, tab: Tab, width: CGFloat, height: CGFloat, scale: CGFloat) -> some View {
        let isSelected = index == tabManager.selectedIndex
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                // 活的 webview 本体：基准尺寸渲染 + 缩小（不重排）。
                // 禁点击——瓦片点击语义是"切换标签"，不是操作页面。
                tileContent(tab)
                    .frame(width: Self.baseSize.width, height: Self.baseSize.height)
                    .scaleEffect(scale, anchor: .topLeading)
                    .allowsHitTesting(false)
                    .frame(width: width, height: height, alignment: .topLeading)
                    .clipped()

                // 顶部条：✕ 居左，favicon + 标题居中（Safari 布局）。
                HStack(spacing: 8) {
                    Button {
                        onCloseTab(index)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                    }
                    .buttonStyle(.plain)
                    .opacity(hoverStates[tab.id] == true ? 1 : 0)
                    .help("Close Tab")

                    Spacer(minLength: 0)

                    HStack(spacing: 5) {
                        FaviconView(urlString: tab.browser.webView.url?.absoluteString ?? tab.urlString, size: 12)
                        Text(tab.displayTitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    Color.clear.frame(width: 18, height: 18) // 平衡左侧，标题居中
                }
                .padding(.horizontal, 8)
                .padding(.top, 6)
            }
            .frame(height: height, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.14)),
                            lineWidth: isSelected ? 3 : 1)
            )
            .contentShape(Rectangle())
            .contextMenu { tileMenu(tab, index: index) }
            .onTapGesture {
                onSelectTab(index)
                onClose()
            }
            .onHover { hovering in hoverStates[tab.id] = hovering }
        }
        .focusable()
        .focused($focusedTabID, equals: tab.id)
        .onKeyPress(.leftArrow) { moveFocus(-1); return .handled }
        .onKeyPress(.rightArrow) { moveFocus(1); return .handled }
        .onKeyPress(.upArrow) { moveFocus(-Self.columns); return .handled }
        .onKeyPress(.downArrow) { moveFocus(Self.columns); return .handled }
        .onKeyPress(.return) {
            onSelectTab(index)
            onClose()
            return .handled
        }
        .onKeyPress(.space) {
            onCloseTab(index)
            return .handled
        }
        .onKeyPress(.escape) {
            onClose()
            return .handled
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(AnyShapeStyle(.tint), lineWidth: focusedTabID == tab.id ? 2 : 0)
        )
    }

    /// 挂起管理（v0.8.19 基础件 6）：瓦片右键挂起/唤醒/关闭；
    /// 挂起瓦片显示时长（moon.zzz 占位上叠加）。
    @ViewBuilder
    private func tileMenu(_ tab: Tab, index: Int) -> some View {
        if tab.isOnNewTabPage {
            Button(String(localized: "Close Tab"), role: .destructive) {
                onCloseTab(index)
            }
        } else if tab.isSuspended {
            if let since = tab.suspendedAt {
                Text(String(localized: "Suspended \(Self.relativeFormatter.localizedString(for: since, relativeTo: Date()) )"))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
            }
            Button(String(localized: "Wake Up")) {
                resolve(onResumeTab, fallback: { tm, i in
                    if tm.tabs.indices.contains(i) { tm.unsuspend(tm.tabs[i]) }
                }, index: index)
            }
            Divider()
            Button(String(localized: "Close Tab"), role: .destructive) {
                onCloseTab(index)
            }
        } else {
            Button(String(localized: "Suspend")) {
                resolve(onSuspendTab, fallback: { tm, i in
                    if tm.tabs.indices.contains(i), i != tm.selectedIndex { tm.suspend(tm.tabs[i]) }
                }, index: index)
            }
            Divider()
            Button(String(localized: "Close Tab"), role: .destructive) {
                onCloseTab(index)
            }
        }
    }

    /// 瓦片内容：非新标签页挂活 webview；新标签/挂起页给占位（它们的
    /// webview 是空白的，展示无意义）。
    @ViewBuilder
    private func tileContent(_ tab: Tab) -> some View {
        if tab.isOnNewTabPage || tab.isSuspended {
            ZStack {
                LinearGradient(
                    colors: [accentColor.opacity(0.20), Color.secondary.opacity(0.15)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                VStack(spacing: 10) {
                    Image(systemName: tab.isOnNewTabPage ? "plus.square.dashed" : "moon.zzz")
                        .font(.system(size: 34))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(tab.displayTitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        } else {
            content.makeWebView(for: tab)
        }
    }

    private func newTabTile(width: CGFloat, height: CGFloat) -> some View {
        Button {
            onAddTab()
            onClose()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.09))
                Image(systemName: "plus")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(width: width, height: height)
        }
        .buttonStyle(.plain)
        .help("New Tab")
    }
}
