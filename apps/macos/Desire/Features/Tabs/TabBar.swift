import Combine
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct TabBar: View {
    let tabs: [Tab]
    let selectedIndex: Int
    let isFullScreen: Bool
    @Binding var showSwitcher: Bool
    let onSelectTab: (Int) -> Void
    let onCloseTab: (Int) -> Void
    /// Closes by tab identity, resolving the index live at call time. Used
    /// by middle-click close, whose registered closure would otherwise hold
    /// a stale index/tab-count snapshot (pill frames don't change when other
    /// tabs are added/removed, so no re-registration fires).
    let onCloseTabID: (UUID) -> Void
    let onAddTab: () -> Void
    /// Registered containers — shown in the "+" button's right-click menu.
    var containers: [TabContainer] = []
    /// Opens a new tab inside `container` (right-click on "+").
    var onAddTabInContainer: ((TabContainer) -> Void)? = nil
    let onMoveTab: (Int, Int) -> Void
    let onReloadTab: (Tab) -> Void
    let onCopyTabURL: (Tab) -> Void
    let onCopyPerfSnapshot: (Tab) -> Void
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    let onCloseOtherTabs: (Int) -> Void
    let onCloseTabsToRight: (Int) -> Void
    let onCloseTabsToLeft: (Int) -> Void
    /// 复制整排标签的链接（v0.8.51 浏览器基础）：参数 = Markdown 还是纯文本。
    let onCopyAllTabLinks: (Bool) -> Void
    /// 标签移动（v0.8.52 批 2）。
    let onMoveTabToNewWindow: (Int) -> Void
    let onMoveTabToWindow: (Int, UUID) -> Void
    /// 其他窗口（移动目标；本窗口已被排除）。
    var otherWindows: [OtherWindowTarget] = []
    /// 跨窗口标签搜索（v0.8.52 批 2）：其他窗口的标签 + 点击跳转。
    var externalTabs: [ExternalTabEntry] = []
    var onSelectExternalTab: (UUID, UUID) -> Void = { _, _ in }
    /// 休眠其他标签（v0.8.33 浏览器基础）：保留快照、释放 live page。
    let onSuspendOtherTabs: () -> Void
    let onToggleAudioMute: (Int) -> Void
    let onTogglePin: (Int) -> Void
    /// Derived from TabGroupStore: group color for a tab (nil if ungrouped).
    let tabGroupColor: (UUID) -> Color?
    /// Resolves a tab's container (nil for default-store tabs) for badge display.
    let containerFor: (UUID?) -> TabContainer?
    /// Expands/collapses a tab group (collapsed groups render as one pill).
    let onToggleGroupCollapse: (UUID) -> Void
    /// Deletes a group (its tabs survive, ungrouped).
    let onDeleteGroup: (UUID) -> Void
    /// 重命名组（v0.7.18 UI 收口）：名字由 TabGroupRenamePrompt 收集后回传。
    let onRenameGroup: (UUID, String) -> Void
    /// 改组色（v0.8.80）；默认空实现，次要入口（独立窗口标签栏）不必接线。
    var onSetGroupColor: (UUID, Int) -> Void = { _, _ in }
    /// 组存为工作区（v0.8.81 批 2）；默认空实现。
    var onSaveGroupAsWorkspace: ((TabGroup) -> Void)? = nil
    /// 标签组 store（v0.7.18 观察修复）：此前收 `tabGroups: [TabGroup]` 值
    /// 参数、数据又经 `appState.tabGroupStore` 计算属性取——store 变化不会
    /// 触发 ContentView 重绘，值参数永远还是旧快照：**折叠一个组，胶囊不出现**
    /// （AX 驱动实测照出；"隔着另一个 store 读嵌套 ObservableObject 不重绘"
    /// 的老坑）。改为直接观察 store、组数据都从 `groupStore.groups` 现读。
    @ObservedObject var groupStore: TabGroupStore
    let onRemoveFromGroup: (UUID) -> Void
    let onAddToGroup: (UUID, UUID) -> Void
    /// 本窗口会话 ID（拖拽 provider 的来源标识）。
    let windowSessionID: String
    /// Derived from TabThumbnailStore: thumbnail image for a tab.
    let tabThumbnail: (UUID) -> NSImage?
    let onCaptureThumbnail: (Tab, ((NSImage?) -> Void)?) -> Void
    let onCreateGroup: (Int) -> Void
    let onDuplicateTab: (Int) -> Void
    /// 分屏浏览（0.2.15）：右栏标签的下标（nil = 未分屏）+ 切换动作。
    var splitPartnerIndex: Int? = nil
    var onToggleSplit: ((Int) -> Void)? = nil
    /// 全窗口标签概览（0.2.19，Safari ⇧⌘\ 式网格）：开/关 toggle。
    var isTabOverviewActive: Bool = false
    var onToggleTabOverview: (() -> Void)? = nil
    /// 最近关闭标签面板（v0.8.11）：概览按钮右键菜单 + 长按入口。
    var onShowRecentlyClosed: (() -> Void)? = nil
    /// 拖动开始（用于拖出监视：拖出窗口边界 → 撕出为新窗口）。
    let onDragStarted: (Tab) -> Void
    /// 跨窗口拖入：把别的窗口拖来的标签并入本条。（条级落点/条上落点）
    let onTransferIn: (UUID, UUID, Int?) -> Void
    
    // Preview state - preview shown via separate NSPanel
    @State private var previewTabId: UUID?
    @State private var tabPillFrames: [UUID: CGRect] = [:]
    @State private var tabScrollWidth: CGFloat = 0

    private var selectedTabID: UUID? {
        guard tabs.indices.contains(selectedIndex) else { return nil }
        let tab = tabs[selectedIndex]
        let collapsed = Set(groupStore.groups.filter(\.isCollapsed).flatMap(\.tabIds))
        guard !collapsed.contains(tab.id) else { return nil }
        return tab.id
    }

    private func revealSelectedTab(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = selectedTabID else { return }
        if tabScrollWidth > 0, let frame = tabPillFrames[id] {
            let margin: CGFloat = 6
            if frame.minX >= margin && frame.maxX <= tabScrollWidth - margin { return }
        }
        if animated {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(id, anchor: .center)
            }
        } else {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let pinned = tabs.filter(\.isPinned)
                    // Collapsed groups hide their tabs and render as one pill.
                    let collapsedGroups = groupStore.groups
                        .filter { $0.isCollapsed }
                        .compactMap { group -> TabGroup? in
                            tabs.contains(where: { group.tabIds.contains($0.id) }) ? group : nil
                        }
                    let collapsedTabIDs = Set(collapsedGroups.flatMap { $0.tabIds })
                    let regular = tabs.filter { !$0.isPinned && !collapsedTabIDs.contains($0.id) }

                    ForEach(collapsedGroups) { group in
                        Button {
                            onToggleGroupCollapse(group.id)
                        } label: {
                            HStack(spacing: 5) {
                                if let color = tabGroupColor(group.tabIds.first ?? UUID()) {
                                    Circle().fill(color).frame(width: 7, height: 7)
                                }
                                Text(group.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                Text("\(group.tabIds.count)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(Color(nsColor: .controlBackgroundColor))
                            )
                            .overlay(
                                Capsule().stroke(
                                    tabGroupColor(group.tabIds.first ?? UUID()) ?? Color.secondary.opacity(0.3),
                                    lineWidth: 1
                                )
                            )
                            .contentShape(Capsule())
                            .onDrop(of: [.text], isTargeted: nil) { providers in
                                // 拖标签到折叠组上 = 加入该组（v0.8.80）。载荷格式与
                                // TabDropDelegate 一致：session|tabID|index。
                                guard let provider = providers.first else { return false }
                                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                                    guard let text = object as? String else { return }
                                    let parts = text.split(separator: "|")
                                    guard parts.count >= 2, let tabID = UUID(uuidString: String(parts[1])) else { return }
                                    Task { @MainActor in onAddToGroup(tabID, group.id) }
                                }
                                return true
                            }
                        }
                        .buttonStyle(.plain)
                        .help("Open Group")
                        .contextMenu {
                            Button("Open Group") { onToggleGroupCollapse(group.id) }
                            Button("Rename Group…") {
                                TabGroupPrompts.presentRename(group: group) { newName in
                                    onRenameGroup(group.id, newName)
                                }
                            }
                            Menu("Color") {
                                ForEach(Array(TabGroupPalette.colors.enumerated()), id: \.offset) { index, color in
                                    Button {
                                        onSetGroupColor(group.id, index)
                                    } label: {
                                        Label {
                                            Text(TabGroupPalette.names[index])
                                        } icon: {
                                            Image(systemName: group.colorIndex == index ? "checkmark.circle.fill" : "circle.fill")
                                                .foregroundStyle(color)
                                        }
                                    }
                                }
                            }
                            if let onSaveGroupAsWorkspace {
                                Button("Save Group as Workspace") {
                                    onSaveGroupAsWorkspace(group)
                                }
                            }
                            Button("Delete Group") { onDeleteGroup(group.id) }
                        }
                    }
                    ForEach(Array(pinned.enumerated()), id: \.element.id) { index, tab in
                        if let realIndex = tabs.firstIndex(where: { $0.id == tab.id }) {
                            TabPillView(
                                tab: tab,
                                index: realIndex,
                                selectedIndex: selectedIndex,
                                splitPartnerIndex: splitPartnerIndex,
                                windowSessionID: windowSessionID,
                                onDragStarted: onDragStarted,
                                onTransferIn: onTransferIn,
                                actions: TabBar.TabPillActions(
                                    selectTab: onSelectTab,
                                    closeTab: onCloseTab,
                                    reloadTab: onReloadTab,
                                    copyTabURL: onCopyTabURL,
                                    copyPerfSnapshot: onCopyPerfSnapshot,
                                    toggleAudioMute: onToggleAudioMute,
                                    togglePin: onTogglePin,
                                    closeOtherTabs: onCloseOtherTabs,
                                    closeTabsToLeft: onCloseTabsToLeft,
                                    closeTabsToRight: onCloseTabsToRight,
                                    copyAllTabLinks: onCopyAllTabLinks,
                                    moveTabToNewWindow: onMoveTabToNewWindow,
                                    moveTabToWindow: onMoveTabToWindow,
                                    otherWindows: otherWindows,
                                    suspendOtherTabs: onSuspendOtherTabs,
                                    addTab: onAddTab,
                                    createGroup: onCreateGroup,
                                    duplicateTab: onDuplicateTab,
                                    toggleSplit: onToggleSplit ?? { _ in }
                                ),
                                onCloseTabID: onCloseTabID,
                                tabs: tabs,
                                groupColor: tabGroupColor(tab.id),
                                containerColor: containerFor(tab.containerID)?.color,
                                onToggleGroupCollapse: onToggleGroupCollapse,
                                onDeleteGroup: onDeleteGroup,
                                onRenameGroup: onRenameGroup,
                                onSetGroupColor: onSetGroupColor,
                                tabGroups: groupStore.groups,
                                onRemoveFromGroup: onRemoveFromGroup,
                                onAddToGroup: onAddToGroup,
                                onCaptureThumbnail: onCaptureThumbnail,
                                onMoveTab: onMoveTab,
                                onShowPreview: { tab, frame in
                                    previewTabId = tab.id
                                    let nsWindow = NSApp.keyWindow ?? NSApp.mainWindow
                                    TabPreviewPanel.shared.show(
                                        tab: tab,
                                        thumbnail: tabThumbnail(tab.id),
                                        anchor: frame,
                                        in: nsWindow
                                    )
                                },
                                onUpdatePreview: { tab in
                                    TabPreviewPanel.shared.updateThumbnail(
                                        tabThumbnail(tab.id),
                                        for: tab
                                    )
                                },
                                onHidePreview: {
                                    previewTabId = nil
                                    TabPreviewPanel.shared.hide()
                                }
                            )
                                // **minWidth 而不是 width**（v0.7.18 用户实测修复）：
                                // 硬钳 50pt 时，胶囊里一多出元素（分组色条/容器点/
                                // 音频钮/图钉），内容超宽就被 SwiftUI 在 50pt 槽位里
                                // 居中 → 胶囊背景往左溢出 7~15pt，正好钻到红绿灯
                                // 底下（"不 Pin 正常、一 Pin 第一个胶囊就被遮住"）。
                                // 下限保持 50 = 常规固定标签仍是等宽小胶囊。
                                .frame(minWidth: 50)
                                .id(tab.id)
                                .background(
                                    GeometryReader { geo in
                                        Color.clear.preference(
                                            key: TabPillFramesPreferenceKey.self,
                                            value: [tab.id: geo.frame(in: .named("tabBarScroll"))])
                                    }
                                )
                        }
                    }
                    if !pinned.isEmpty && !regular.isEmpty {
                        Divider().frame(height: 18)
                    }
                    ForEach(Array(regular.enumerated()), id: \.element.id) { index, tab in
                        if let realIndex = tabs.firstIndex(where: { $0.id == tab.id }) {
                            TabPillView(
                                tab: tab,
                                index: realIndex,
                                selectedIndex: selectedIndex,
                                splitPartnerIndex: splitPartnerIndex,
                                windowSessionID: windowSessionID,
                                onDragStarted: onDragStarted,
                                onTransferIn: onTransferIn,
                                actions: TabBar.TabPillActions(
                                    selectTab: onSelectTab,
                                    closeTab: onCloseTab,
                                    reloadTab: onReloadTab,
                                    copyTabURL: onCopyTabURL,
                                    copyPerfSnapshot: onCopyPerfSnapshot,
                                    toggleAudioMute: onToggleAudioMute,
                                    togglePin: onTogglePin,
                                    closeOtherTabs: onCloseOtherTabs,
                                    closeTabsToLeft: onCloseTabsToLeft,
                                    closeTabsToRight: onCloseTabsToRight,
                                    copyAllTabLinks: onCopyAllTabLinks,
                                    moveTabToNewWindow: onMoveTabToNewWindow,
                                    moveTabToWindow: onMoveTabToWindow,
                                    otherWindows: otherWindows,
                                    suspendOtherTabs: onSuspendOtherTabs,
                                    addTab: onAddTab,
                                    createGroup: onCreateGroup,
                                    duplicateTab: onDuplicateTab,
                                    toggleSplit: onToggleSplit ?? { _ in }
                                ),
                                onCloseTabID: onCloseTabID,
                                tabs: tabs,
                                groupColor: tabGroupColor(tab.id),
                                containerColor: containerFor(tab.containerID)?.color,
                                onToggleGroupCollapse: onToggleGroupCollapse,
                                onDeleteGroup: onDeleteGroup,
                                onRenameGroup: onRenameGroup,
                                onSetGroupColor: onSetGroupColor,
                                tabGroups: groupStore.groups,
                                onRemoveFromGroup: onRemoveFromGroup,
                                onAddToGroup: onAddToGroup,
                                onCaptureThumbnail: onCaptureThumbnail,
                                onMoveTab: onMoveTab,
                                onShowPreview: { tab, frame in
                                    previewTabId = tab.id
                                    let nsWindow = NSApp.keyWindow ?? NSApp.mainWindow
                                    TabPreviewPanel.shared.show(
                                        tab: tab,
                                        thumbnail: tabThumbnail(tab.id),
                                        anchor: frame,
                                        in: nsWindow
                                    )
                                },
                                onUpdatePreview: { tab in
                                    TabPreviewPanel.shared.updateThumbnail(
                                        tabThumbnail(tab.id),
                                        for: tab
                                    )
                                },
                                onHidePreview: {
                                    previewTabId = nil
                                    TabPreviewPanel.shared.hide()
                                }
                            )
                            .id(tab.id)
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: TabPillFramesPreferenceKey.self,
                                        value: [tab.id: geo.frame(in: .named("tabBarScroll"))])
                                }
                            )
                        }
                    }
                }
            }
            .coordinateSpace(name: "tabBarScroll")
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: TabScrollViewportWidthKey.self, value: geo.size.width)
                }
            )
            .onPreferenceChange(TabScrollViewportWidthKey.self) { tabScrollWidth = $0 }
            .onPreferenceChange(TabPillFramesPreferenceKey.self) { tabPillFrames = $0 }
            .onAppear {
                DispatchQueue.main.async { revealSelectedTab(proxy, animated: false) }
            }
            .onChange(of: selectedTabID) { _, _ in
                // 新标签插入后等一轮布局再滚，确保 ScrollViewReader 能找到新 pill。
                DispatchQueue.main.async { revealSelectedTab(proxy, animated: true) }
            }
            }

            Button {
                onAddTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("New Tab")
            .contextMenu {
                if containers.isEmpty {
                    Text("No containers — create one in Settings > Tabs")
                } else {
                    Section("New Container Tab") {
                        ForEach(containers) { container in
                            Button {
                                onAddTabInContainer?(container)
                            } label: {
                                HStack(spacing: 6) {
                                    Circle().fill(container.color).frame(width: 8, height: 8)
                                    Text(container.name)
                                }
                            }
                        }
                    }
                }
            }

            Button {
                onToggleTabOverview?()
            } label: {
                Image(systemName: "square.on.square")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isTabOverviewActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isTabOverviewActive ? "Close Tab Overview (⇧⌘\\)" : "Tab Overview (⇧⌘\\)")
            .contextMenu {
                Button {
                    onShowRecentlyClosed?()
                } label: {
                    Label("Recently Closed Tabs…", systemImage: "clock.arrow.circlepath")
                }
            }
        }
        .padding(.leading, isFullScreen ? 12 : 76)
        .padding(.trailing, 8)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .background(Color.clear)
        .popover(isPresented: $showSwitcher, arrowEdge: .bottom) {
            TabPopoverView(
                tabs: tabs,
                selectedIndex: selectedIndex,
                onSelectTab: onSelectTab,
                onAddTab: onAddTab,
                searchText: $searchText,
                isSearchFocused: $isSearchFocused,
                onClose: { showSwitcher = false },
                externalTabs: externalTabs,
                onSelectExternalTab: onSelectExternalTab
            )
        }
        .onChange(of: showSwitcher) { _, shown in
            if shown {
                searchText = ""
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isSearchFocused = true
                }
            }
        }
        .onDisappear {
            TabPreviewPanel.shared.hide()
        }
    }

    // MARK: - Tab pill actions

    struct TabPillActions {
        let selectTab: (Int) -> Void
        let closeTab: (Int) -> Void
        let reloadTab: (Tab) -> Void
        let copyTabURL: (Tab) -> Void
        /// 复制性能快照（0.6.4：DOM 节点/long task/挂起态）。
        let copyPerfSnapshot: (Tab) -> Void
        let toggleAudioMute: (Int) -> Void
        let togglePin: (Int) -> Void
        let closeOtherTabs: (Int) -> Void
        let closeTabsToLeft: (Int) -> Void
        let closeTabsToRight: (Int) -> Void
        let copyAllTabLinks: (Bool) -> Void
        /// 标签移动（v0.8.52 批 2）：移到新窗口 / 指定窗口（与拖拽同一路径）。
        let moveTabToNewWindow: (Int) -> Void
        let moveTabToWindow: (Int, UUID) -> Void
        let otherWindows: [OtherWindowTarget]
        let suspendOtherTabs: () -> Void
        let addTab: () -> Void
        let createGroup: (Int) -> Void
        let duplicateTab: (Int) -> Void
        /// 分屏浏览（0.2.15）：把该标签设为/移出分屏右栏。
        let toggleSplit: (Int) -> Void
    }
}

private struct TabPillView: View {
    /// 选中 / 分屏伙伴 / 普通 三种胶囊描边。
    ///
    /// 必须用 `.tint`（环境色，由 ContentView 的 `.tint(settings.accentColor)`
    /// 注入）而不是 `Color.accentColor`：后者是**系统**强调色，无视应用设置里的
    /// “强调色”——实测 tint=purple 时 `Color.accentColor` 仍返回系统蓝 #009DFF，
    /// 于是标签栏永远不跟随主题色。
    private func pillStrokeStyle(index: Int) -> AnyShapeStyle {
        if index == selectedIndex { return AnyShapeStyle(.tint) }
        if index == splitPartnerIndex { return AnyShapeStyle(.tint.opacity(0.45)) }
        return AnyShapeStyle(Color.secondary.opacity(0.25))
    }

    @ObservedObject var tab: Tab
    let index: Int
    let selectedIndex: Int
    /// 分屏右栏的下标（nil = 未分屏）——右栏胶囊用弱高亮区分。
    let splitPartnerIndex: Int?
    let windowSessionID: String
    let onDragStarted: (Tab) -> Void
    /// 跨窗口拖入的落点回调（透传给条级落点代理）。
    let onTransferIn: ((UUID, UUID, Int?) -> Void)?
    let actions: TabBar.TabPillActions
    /// Live close-by-identity channel for the middle-click monitor.
    let onCloseTabID: (UUID) -> Void
    let tabs: [Tab]
    /// Derived from TabGroupStore: the color for this tab's group, if any.
    let groupColor: Color?
    /// Container badge color, if this tab belongs to a container.
    let containerColor: Color?
    let onToggleGroupCollapse: (UUID) -> Void
    let onDeleteGroup: (UUID) -> Void
    /// 重命名组（v0.7.18 UI 收口；名字由 TabGroupRenamePrompt 收集）。
    let onRenameGroup: (UUID, String) -> Void
    /// 改组色（v0.8.80）。
    let onSetGroupColor: (UUID, Int) -> Void
    /// Available tab groups for the context menu.
    let tabGroups: [TabGroup]
    let onRemoveFromGroup: (UUID) -> Void
    let onAddToGroup: (UUID, UUID) -> Void
    /// Derived from TabThumbnailStore: captures a thumbnail for `tab`.
    let onCaptureThumbnail: (Tab, ((NSImage?) -> Void)?) -> Void
    let onMoveTab: (Int, Int) -> Void
    let onShowPreview: (Tab, CGRect) -> Void
    let onUpdatePreview: (Tab) -> Void
    let onHidePreview: () -> Void
    
    @State private var isHovering = false
    @State private var isCloseHovering = false
    @State private var hoverTimer: Timer?
    @State private var pillFrame: CGRect = .zero

    /// Publishes this pill's frame + close action to the middle-click
    /// monitor. The closure captures ONLY the tab id — the index and tab
    /// list are resolved live by the receiver, so a frame registered before
    /// other tabs were added/removed still closes the right tab.
    private func registerMiddleClickFrame() {
        let tabID = tab.id
        TabMiddleClickMonitor.shared.register(
            frame: pillFrame,
            for: tabID,
            close: { onCloseTabID(tabID) }
        )
    }

    var body: some View {
        let showClose = !tab.isPinned && isHovering
        HStack(spacing: 6) {
            if let gc = groupColor {
                Capsule()
                    .fill(gc)
                    .frame(width: 3, height: 14)
            }
            if let cc = containerColor {
                Circle()
                    .fill(cc)
                    .frame(width: 7, height: 7)
                    .help("Container tab")
            }
            if tab.isIncognito {
                Image(systemName: "mask").font(.caption)
            } else if tab.isOnNewTabPage {
                Image(systemName: "asterisk").font(.caption)
            } else {
                // 固定标签的图钉**并排**画在图标左侧（v0.7.18 用户实拍修复）：
                // 曾用 6pt 角标叠在 14pt 图标右下角（offset +4/+4）——渲染出来
                // 挤在圆形图标底边、半截越出胶囊底下，看着就是坏的。
                if tab.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .help(String(localized: "Pinned tab"))
                }
                FaviconView(urlString: tab.displayURLString, size: 14)
            }
            if tab.autoRefreshInterval != nil {
                // 自动刷新角标（v0.8.20）：箭头循环——与声音开关同排同规格。
                Image(systemName: "arrow.clockwise")
                    .font(.caption2)
                    .foregroundStyle(.tint)
                    .help(String(localized: "Auto-refresh on"))
            }
            if tab.isPlayingAudio {
                Button {
                    tab.audioMuted.toggle()
                } label: {
                    Image(systemName: tab.audioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.caption2)
                        .foregroundStyle(tab.audioMuted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                }
                .buttonStyle(.plain)
                .help(tab.audioMuted ? "Unmute tab" : "Mute tab")
            }
            if !tab.isPinned {
                Text(tab.displayTitle)
                    .lineLimit(1)
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: 120)
            }
            Button(action: { actions.closeTab(index) }) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isCloseHovering ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .frame(width: 16, height: 16)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(isCloseHovering ? 0.16 : 0.08))
                    )
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in isCloseHovering = hovering }
            .opacity(showClose ? 1 : 0)
            .scaleEffect(showClose ? 1 : 0.6)
            .allowsHitTesting(showClose)
            .animation(.controlSpring, value: showClose)
            .onChange(of: showClose) { _, shown in
                if !shown { isCloseHovering = false }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(
            Capsule()
                .fill(index == selectedIndex
                      ? Color(nsColor: .controlBackgroundColor)
                      : Color(nsColor: .controlBackgroundColor).opacity(0.4))
        )
        .overlay(
            Capsule().stroke(
                pillStrokeStyle(index: index),
                lineWidth: index == selectedIndex ? 1.5 : 1
            )
        )
        .clipShape(Capsule())
        .contentShape(Capsule())
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        pillFrame = geo.frame(in: .global)
                        registerMiddleClickFrame()
                    }
                    .onChange(of: geo.frame(in: .global)) { _, new in
                        pillFrame = new
                        registerMiddleClickFrame()
                    }
            }
        )
        .onDisappear {
            TabMiddleClickMonitor.shared.unregister(id: tab.id)
        }
        .onHover { hovering in
            isHovering = hovering
            if hovering && !tab.isOnNewTabPage {
                // Delay showing preview: 1s → 250ms（用户实测"生成速度好慢"）——
                // 缩略图已有后台定时缓存，hover 到达时多数直接命中。
                hoverTimer?.invalidate()
                hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { _ in
                    Task { @MainActor in
                        onShowPreview(tab, pillFrame)
                        // 缓存 miss → 现场抓帧：完成回调**主动推给预览面板**——
                        // 此前 fire-and-forget，快照到达后没人再调 onUpdatePreview，
                        // 预览停在"加载中"直到下次 hover（用户实测截图）。
                        onCaptureThumbnail(tab) { image in
                            guard image != nil else { return }
                            onUpdatePreview(tab)
                        }
                        onUpdatePreview(tab)
                    }
                }
            } else {
                hoverTimer?.invalidate()
                onHidePreview()
            }
        }
        .onTapGesture {
            hoverTimer?.invalidate()
            onHidePreview()
            actions.selectTab(index)
        }
        .onDrag {
            hoverTimer?.invalidate()
            onHidePreview()
            onDragStarted(tab)
            return NSItemProvider(object: NSString(string: "\(windowSessionID)|\(tab.id.uuidString)|\(index)"))
        }
        .onDrop(of: [.text], delegate: TabDropDelegate(
            targetIndex: index,
            ownSessionID: windowSessionID,
            onMoveTab: onMoveTab,
            onTransferIn: onTransferIn
        ))
        .contextMenu { tabContextMenu }
    }

    /// 手动卸载（v0.7.28）：释放 webview 内存但保留快照，点标签即可恢复。
    private func unloadTab(_ tab: Tab) {
        // 懒建挂起标签（批 1B）没有 webview——已是卸载态，跳过。
        guard tab.browser.hasLiveWebView else { return }
        tab.captureSuspendedState()
        tab.isSuspended = true
        tab.browser.webView.stopLoading()
        tab.browser.webView.loadHTMLString("", baseURL: nil)
    }

    @ViewBuilder
    private var tabContextMenu: some View {
        Button("New Tab") { actions.addTab() }
        Button("Duplicate Tab") { actions.duplicateTab(index) }
        Button("Reload") { actions.reloadTab(tab) }
            .disabled(tab.isOnNewTabPage)
        // 自动刷新（v0.8.20 基础件 1）：档位右键直选；挂起标签不刷。
        Menu(tab.autoRefreshInterval == nil
             ? String(localized: "Auto Refresh: Off")
             : String(localized: "Auto Refresh: \(Int(tab.autoRefreshInterval!))s")) {
            Button(String(localized: "Off")) { tab.setAutoRefresh(nil) }
            Button(String(localized: "Every 10s")) { tab.setAutoRefresh(10) }
            Button(String(localized: "Every 30s")) { tab.setAutoRefresh(30) }
            Button(String(localized: "Every 1 min")) { tab.setAutoRefresh(60) }
            Button(String(localized: "Every 5 min")) { tab.setAutoRefresh(300) }
        }
        .disabled(tab.isSuspended || tab.isOnNewTabPage)
        Button("Unload Tab") { unloadTab(tab) }
            .disabled(tab.isSuspended || index == selectedIndex || tab.isOnNewTabPage)
        Button(String(localized: "Unload Other Tabs")) { actions.suspendOtherTabs() }
            .disabled(tabs.count <= 1)
        Button("Copy URL") { actions.copyTabURL(tab) }
        Menu("Copy All Tab Links") {
            Button("Markdown List") { actions.copyAllTabLinks(true) }
            Button("Plain URLs") { actions.copyAllTabLinks(false) }
        }
        Button("Copy Performance Snapshot") { actions.copyPerfSnapshot(tab) }
            .disabled(tab.isOnNewTabPage)
        Button(index == splitPartnerIndex ? "Remove from Split" : "Show Alongside (Split)") {
            actions.toggleSplit(index)
        }
        .disabled(index == selectedIndex)

        Menu("Move Tab to Window") {
            Button(String(localized: "New Window")) { actions.moveTabToNewWindow(index) }
            if !actions.otherWindows.isEmpty {
                Divider()
                ForEach(actions.otherWindows) { target in
                    Button(target.title) { actions.moveTabToWindow(index, target.id) }
                }
            }
        }

        Divider()

        if let group = tabGroups.first(where: { $0.tabIds.contains(tab.id) }) {
            Menu("Group: \(group.name)") {
                if group.isCollapsed {
                    Button("Open Group") { onToggleGroupCollapse(group.id) }
                } else {
                    Button("Collapse Group") { onToggleGroupCollapse(group.id) }
                }
                Button("Rename Group…") {
                    TabGroupPrompts.presentRename(group: group) { newName in
                        onRenameGroup(group.id, newName)
                    }
                }
                Menu("Color") {
                    ForEach(Array(TabGroupPalette.colors.enumerated()), id: \.offset) { index, color in
                        Button {
                            onSetGroupColor(group.id, index)
                        } label: {
                            Label {
                                Text(TabGroupPalette.names[index])
                            } icon: {
                                Image(systemName: group.colorIndex == index ? "checkmark.circle.fill" : "circle.fill")
                                    .foregroundStyle(color)
                            }
                        }
                    }
                }
                Button("Delete Group") { onDeleteGroup(group.id) }
                Divider()
                Button("Remove from Group") { onRemoveFromGroup(tab.id) }
            }
        } else {
            Menu("Add to Group") {
                ForEach(tabGroups) { group in
                    Button(group.name) { onAddToGroup(tab.id, group.id) }
                }
                if !tabGroups.isEmpty { Divider() }
                Button("New Group…") { actions.createGroup(index) }
            }
        }

        Button(tab.isPinned ? "Unpin" : "Pin Tab") { actions.togglePin(index) }
        if tab.isPinned {
            Button("Close Pinned Tab", role: .destructive) {
                actions.closeTab(index)
            }
        }
        Divider()

        Button("Close Tab") { actions.closeTab(index) }
            .disabled(tabs.count <= 1)
        Button("Close Other Tabs") { actions.closeOtherTabs(index) }
            .disabled(tabs.count <= 1)
        Button("Close Tabs to Left") { actions.closeTabsToLeft(index) }
            .disabled(index <= 0)
        Button("Close Tabs to Right") { actions.closeTabsToRight(index) }
            .disabled(index >= tabs.count - 1)
    }
}

private struct TabPopoverView: View {
    let tabs: [Tab]
    let selectedIndex: Int
    let onSelectTab: (Int) -> Void
    let onAddTab: () -> Void
    @Binding var searchText: String
    var isSearchFocused: FocusState<Bool>.Binding
    let onClose: () -> Void
    /// 其他窗口的标签（跨窗搜索，v0.8.52 批 2）。
    var externalTabs: [ExternalTabEntry] = []
    var onSelectExternalTab: (UUID, UUID) -> Void = { _, _ in }

    private struct Row: Identifiable {
        let id: String
        let tab: Tab
        /// 本窗标签的下标（跨窗行为 nil）。
        let offset: Int?
        let sessionID: UUID?
        let windowTitle: String?
        var isExternal: Bool { offset == nil }
    }

    /// 键盘导航（↑/↓ 移动、Enter 选中、Esc 关闭）：本地事件监视器，
    /// 优先于搜索框的 field editor 消费方向键。
    @State private var keyboardRow: Int?
    @State private var keyMonitor: Any?

    private var rows: [Row] {
        let q = searchText.lowercased()
        func matches(_ tab: Tab) -> Bool {
            q.isEmpty
                || tab.displayTitle.lowercased().contains(q)
                || tab.urlString.lowercased().contains(q)
                || (tab.browser.hasLiveWebView
                    && (tab.browser.webView.url?.absoluteString.lowercased().contains(q) ?? false))
        }
        var out: [Row] = tabs.enumerated().compactMap { offset, tab in
            guard matches(tab) else { return nil }
            return Row(id: tab.id.uuidString, tab: tab, offset: offset,
                       sessionID: nil, windowTitle: nil)
        }
        // 无搜索词时不列其他窗口（全量太吵）；有搜索词才跨窗。
        if !q.isEmpty {
            for entry in externalTabs where matches(entry.tab) {
                out.append(Row(id: entry.id, tab: entry.tab, offset: nil,
                               sessionID: entry.sessionID, windowTitle: entry.windowTitle))
            }
        }
        return out
    }

    private var activeRow: Int? {
        keyboardRow ?? rows.firstIndex(where: { $0.offset == selectedIndex })
    }

    private func select(_ row: Row) {
        if let offset = row.offset {
            onSelectTab(offset)
        } else if let sessionID = row.sessionID {
            onSelectExternalTab(sessionID, row.tab.id)
        }
        onClose()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                TextField("Search Tabs…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused(isSearchFocused)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { rowIndex, row in
                        let tab = row.tab
                        HStack(spacing: 8) {
                            Circle()
                                .fill(statusDotStyle(tab))
                                .frame(width: 6, height: 6)

                            if tab.isIncognito {
                                Image(systemName: "mask").font(.caption).foregroundStyle(.purple)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tab.displayTitle)
                                    .lineLimit(1)
                                    .font(.system(size: 13))
                                if !tab.isOnNewTabPage {
                                    Text(tab.displayURLString)
                                        .lineLimit(1)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            Spacer()
                            if row.isExternal, let windowTitle = row.windowTitle {
                                Text(windowTitle)
                                    .font(.system(size: 9, weight: .medium))
                                    .lineLimit(1)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                            }
                            if !row.isExternal, row.offset == selectedIndex {
                                Image(systemName: "checkmark")
                                    .font(.caption2)
                                    .foregroundStyle(.tint)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(hotRowBackground(rowIndex))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            select(row)
                        }
                    }
                }
            }
            .frame(maxHeight: 300)

            Divider()

            HStack(spacing: 12) {
                Button {
                    onAddTab()
                } label: {
                    Label("New Tab", systemImage: "plus")
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))

                Spacer()

                Text("\(rows.count) / \(tabs.count)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(8)
        }
        .frame(width: 320)
        .background(
            RoundedRectangle(cornerRadius: .radiusPopover)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadowProminent()
        )
        .overlay(
            RoundedRectangle(cornerRadius: .radiusPopover)
                .stroke(Color.secondary.opacity(0.15), lineWidth: 0.5)
        )
        .onAppear(perform: installKeyMonitor)
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
            keyboardRow = nil
        }
    }

    private func hotRowBackground(_ index: Int) -> AnyShapeStyle {
        let active = activeRow ?? rows.firstIndex(where: { $0.offset == selectedIndex })
        return index == active ? AnyShapeStyle(.tint.opacity(0.1)) : AnyShapeStyle(Color.clear)
    }

    private func statusDotStyle(_ tab: Tab) -> AnyShapeStyle {
        if tab.isLoading { return AnyShapeStyle(.tint) }
        if tab.isOnNewTabPage { return AnyShapeStyle(Color.secondary.opacity(0.3)) }
        return AnyShapeStyle(Color.clear)
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let rows = self.rows
            guard !rows.isEmpty else { return event }
            switch event.keyCode {
            case 125: // down
                keyboardRow = min((activeRow ?? -1) + 1, rows.count - 1)
                return nil
            case 126: // up
                keyboardRow = max((activeRow ?? 1) - 1, 0)
                return nil
            case 36: // return
                if let row = activeRow, rows.indices.contains(row) {
                    select(rows[row])
                }
                return nil
            case 53: // esc
                onClose()
                return nil
            default:
                return event
            }
        }
    }
}

private struct TabPillFramesPreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct TabScrollViewportWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct TabDropDelegate: DropDelegate {
    let targetIndex: Int
    let ownSessionID: String
    let onMoveTab: (Int, Int) -> Void
    /// 跨窗口拖入：(来源窗口会话, 标签 UUID, 落点 index)。
    let onTransferIn: ((UUID, UUID, Int?) -> Void)?

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { reading, _ in
            guard let str = reading as? String else { return }
            Task { @MainActor in
                // 新格式 "originSession|tabID|index"；旧格式纯数字 = 本窗排序。
                let parts = str.split(separator: "|").map(String.init)
                if parts.count == 3,
                   let origin = UUID(uuidString: parts[0]),
                   let tabID = UUID(uuidString: parts[1]),
                   let sourceIndex = Int(parts[2]) {
                    if parts[0].lowercased() == ownSessionID.lowercased() {
                        onMoveTab(sourceIndex, targetIndex)
                    } else {
                        onTransferIn?(origin, tabID, targetIndex)
                    }
                    return
                }
                if let source = Int(str) {
                    onMoveTab(source, targetIndex)
                }
            }
        }
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        // 提供视觉反馈，显示拖拽目标位置
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        // 拖拽退出时的处理（可用于视觉反馈）
    }
}

/// 拖拽到新窗口的检测和处理器
private class TabDragToNewWindowHandler: ObservableObject {
    @Published var isDraggingToNewWindow = false
    private var dragStartLocation: CGPoint = .zero
    private let thresholdDistance: CGFloat = 100 // 拖拽距离阈值

    func startDrag(at location: CGPoint) {
        dragStartLocation = location
        isDraggingToNewWindow = false
    }

    func updateDrag(at location: CGPoint, windowBounds: CGRect) {
        // 检测是否拖拽到窗口外
        let distance = hypot(location.x - dragStartLocation.x, location.y - dragStartLocation.y)
        let isOutsideWindow = !windowBounds.contains(location)

        if distance > thresholdDistance && isOutsideWindow {
            isDraggingToNewWindow = true
        }
    }

    func endDrag() {
        dragStartLocation = .zero
        isDraggingToNewWindow = false
    }
}

