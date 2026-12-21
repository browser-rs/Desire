import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import os

// MARK: - SelectedTabContent

/// Renders everything that must live-update with the selected tab's per-page
/// state (estimatedProgress, isLoading, reader mode, error overlay, responsive
/// config, hovered link, ...).
///
/// Split out of `ContentView.body` so that `Tab.browser.objectWillChange` —
/// which fires on every progress tick, hover, and load-state flip — only
/// re-evaluates *this* view, not the whole `ContentView` (which owns the tab
/// strip, sheets, toasts, and keyboard-shortcut overlays). `Tab` is observed
/// directly here via `@ObservedObject`.
///
/// 0.3.10：尾侧面板（分屏右栏 / Agent / DevTools / 媒体查询检查器）全部
/// 改为 **HSplitView 子视图**——SwiftUI 原生分隔条，拖拽/宽度全部由系统
/// 管理，本视图零拖拽代码、零冻结/快照机制（历轮方案均因 webview 实时
/// resize 的跨进程过场闪烁与自研机制的额外开销被否，见 git 历史）。
/// 宽度协商只经子视图的 minWidth/idealWidth/maxWidth 接口（容器所有），
/// 面板内部不得再设固定 `.frame(width:)`。
struct SelectedTabContent: View {

    /// 文件拖入悬停（dropDestination isTargeted）——高亮描边 + 顶部提示。
    @State private var isFileHovered = false
    /// 本容器（工具栏 + 内容）的全局原点：把地址栏的全局 frame 折算成相对偏移用。
    @State private var containerGlobalX: CGFloat = 0
    @State private var containerGlobalY: CGFloat = 0

    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var tab: Tab
    let content: ContentView
    /// Direct reference to the browsing-actions coordinator so closures
    /// inside this view call the real object (not a stale struct copy of
    /// ContentView whose @StateObject may not be managed by SwiftUI here).
    let actions: BrowsingActions
    /// Panel-visibility flags passed explicitly (not read through `content`)
    /// so SwiftUI correctly re-renders this view when they change.
    let showSidebar: Bool
    @Binding var showAgentPanel: Bool
    let showDevToolsPanel: Bool
    let isFindBarVisible: Bool
    /// 站点自己发起的整屏（视频/元素全屏，WebKit 自建的整屏窗口）——此时
    /// 收起进度条/工具栏/书签栏，让画面占满。**原生窗口全屏（⌃⌘F）不算**：
    /// 那种情况要保持 chrome，否则全屏浏览没法切标签（用户现场指令
    /// 2026-09-21）。
    let isFullScreen: Bool
    /// Sends an AI prompt (and opens the panel) from the selection bar.
    let onAskAI: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if tab.browser.contentProcessCrashed {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.system(size: 10))
                    Text(tab.browser.crashAutoReloadSuppressed
                         ? "渲染进程连续崩溃——已停止自动刷新，请手动刷新或稍后重试"
                         : "渲染进程崩溃——页面已自动恢复；崩溃前的表单输入不保")
                        .font(.system(size: 11))
                    Spacer()
                    Button("刷新") { tab.browser.webView.reload() }
                        .font(.system(size: 11, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(appAccent)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.12))
            }
            Group {
                // 站点整屏或本地视频播放模式（IINA 式）都收起进度条/工具栏/书签栏。
                if !(isFullScreen || tab.browser.mediaPlayerImmersive) {
                    GeometryReader { geo in
                        Capsule()
                            .fill(appAccent.opacity(0.15))
                            .frame(height: 2)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(appAccent)
                                    .frame(width: geo.size.width * CGFloat(tab.browser.estimatedProgress))
                            }
                    }
                    .frame(height: 2)
                    .opacity(tab.isLoading ? 1 : 0)
                    .animation(.smooth(duration: 0.15), value: tab.browser.estimatedProgress)
                    .animation(.easeInOut(duration: 0.2), value: tab.isLoading)

                    // Toolbar spans full width above the content area (matches
                    // original ContentView.body layout before SelectedTabContent
                    // extraction).
                    content.toolbarSection(for: tab)
                    content.bookmarksBarSection(for: tab)
                }
                content.noticeBars(for: tab)
            }

            HStack(spacing: 0) {
                if showSidebar {
                    SidebarView(
                        bookmarkStore: content.bookmarkStore,
                        historyStore: content.historyStore,
                        readingListStore: content.readingListStore,
                        onNavigate: { url in actions.navigateToURL(url, for: tab) }
                    )
                    .frame(minWidth: 180, idealWidth: 220, maxWidth: 800)
                }

                VStack(spacing: 0) {
                    if tab.responsiveConfig.isEnabled {
                        ResponsiveDesignBar(
                            config: Binding(get: { tab.responsiveConfig }, set: { tab.responsiveConfig = $0 }),
                            responsiveStore: content.responsiveDesignStore,
                            onScreenshot: { actions.captureResponsiveScreenshot(for: tab) },
                            mediaQueries: content.mediaQueries
                        )

                        ResponsiveMQBar(viewportWidth: tab.responsiveConfig.effectiveSize.width) { newWidth in
                            tab.responsiveConfig.selectedPresetID = nil
                            tab.responsiveConfig.customWidth = Int(newWidth)
                        }
                    }

                    if isFindBarVisible {
                        FindBar(
                            findString: content.$findString,
                            findMatchCount: content.findMatchCount,
                            findCurrentIndex: content.findCurrentIndex,
                            caseSensitive: content.$findCaseSensitive,
                            wholeWord: content.$findWholeWord,
                            snippet: content.findSnippet,
                            isFindFocused: content.$isFindFocused,
                            onFindNext: { content.performFindNext() },
                            onFindPrevious: { content.performFindPrevious() },
                            onHide: { content.hideFindBar() },
                            onFindAll: { content.performFindAll() },
                            onScanOtherTabs: {
                                CrossTabFindStore.shared.scan(
                                    query: content.findString,
                                    excluding: tab.id)
                            },
                            otherTabMatches: CrossTabFindStore.shared.matches,
                            onOpenOtherTab: { tabID, query in
                                CrossTabFindStore.shared.openAndFind(tabID: tabID, query: query)
                            }
                        )
                    }

                    HSplitView {
                        mainPane
                            .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                            // **文件拖入直接打开**（对齐 Safari/Chrome）：pdf/mp4/
                            // html 等拖进页面即在本标签打开。只接管 file URL 的
                            // SwiftUI drop session——网页内部的拖放（拖图上传、
                            // 拖拽排序）走 webview 自己的 session，互不干扰。
                            .dropDestination(for: URL.self) { urls, _ in
                                isFileHovered = false
                                // 拖入文件一律**开新标签**（v0.8.22，对齐 Safari/
                                // Chrome）：当前页保持不动，首个前台、其余后台；
                                // 查看器路由走 openLocalFileInTab（PDF/表格/图片/
                                // 压缩包/文档），不再把文件塞进当前标签。
                                let dropped = urls.filter { $0.isFileURL && !Self.isDirectory($0) }
                                guard !dropped.isEmpty else { return false }
                                for (index, fileURL) in dropped.enumerated() {
                                    content.b.openLocalFileInNewTab(
                                        fileURL,
                                        incognito: tab.isIncognito,
                                        containerID: tab.containerID,
                                        makeActive: index == 0)
                                }
                                return true
                            } isTargeted: { targeted in
                                isFileHovered = targeted
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(appAccent.opacity(0.55), lineWidth: 2)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .opacity(isFileHovered ? 1 : 0)
                            )
                            .overlay(alignment: .top) {
                                if isFileHovered {
                                    Text("松开在新标签页打开")
                                        .font(.system(size: 11, weight: .medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(appAccent))
                                        .foregroundStyle(.white)
                                        .padding(.top, 10)
                                        .transition(.opacity)
                                }
                            }

                        if let partner = content.tabManager.splitPartner, partner.id != tab.id {
                            SplitPartnerPane(partner: partner, content: content)
                                .frame(minWidth: 220, idealWidth: 420, maxWidth: 1400, maxHeight: .infinity)
                        }

                        if tab.responsiveConfig.isEnabled && tab.responsiveConfig.showMediaQueryInspector {
                            MediaQueryInspector(queries: content.mediaQueries)
                                .frame(minWidth: 180, idealWidth: 220, maxWidth: 560)
                        }

                        if showAgentPanel {
                            AgentPanel(store: content.aiSession, conversationStore: content.conversationStore, onToggleWhiteboard: { WhiteboardPanel.shared.toggle() }, onToggleBall: { content.ballPanel.toggle() }, promptCenter: content.aiSession.promptCenter)
                                // Opening the assistant resumes the most recent
                                // conversation instead of a blank panel. Deferred
                                // off the view-update pass: loading publishes
                                // `messages`, and mutating an observed store
                                // synchronously inside onAppear trips
                                // "Publishing changes from within view updates".
                                .onAppear {
                                    Task { @MainActor in
                                        content.aiSession.resumeLatestConversation()
                                    }
                                }
                                .frame(minWidth: 260, idealWidth: 320, maxWidth: 1200, maxHeight: .infinity)
                        }

                        if showDevToolsPanel {
                            DevToolsPanel(
                                store: content.devToolsStore,
                                tab: tab,
                                aiSession: content.aiSession,
                                onStartElementPicker: {
                                    tab.browser.elementPickIntent = .devTools
                                    tab.browser.isPickingElement = true
                                    tab.browser.webView.evaluateJavaScript(WebView.pickerJS, completionHandler: nil)
                                },
                                onOpenURLInNewTab: { url in
                                    content.tabManager.addTab(
                                        url: url,
                                        incognito: tab.isIncognito,
                                        javaScriptEnabled: content.settings.isJavaScriptEnabled,
                                        contentBlocker: content.contentBlocker,
                                        videoAdBlocker: content.videoAdBlocker,
                                        autoPlayPolicy: content.settings.autoPlayPolicy,
                                        newTabPosition: content.settings.newTabPosition,
                                        containerID: tab.containerID
                                    )
                                },
                                onClose: { content.toggleDevTools() }
                            )
                            // 调试面板的 Network 是四列表格：低于 ~380 会把 URL 挤成
                            // 一条缝，所以下限比侧栏面板高（宽度仍归 HSplitView 协商）。
                            .frame(minWidth: 380, idealWidth: 460, maxWidth: 1400, maxHeight: .infinity)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // R2-11：链接预览条抽成自带观察的子视图——hoveredLinkURL 高频
            // 变化只重算这一条缝，不再连坐整个 SelectedTabContent。
            if content.settings.showLinkPreview, !tab.isOnNewTabPage {
                LinkPreviewBar(browser: tab.browser)
            }
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            // 本容器（含工具栏/书签栏）的全局 frame：下拉的相对偏移 =
            // 地址栏全局 frame - 本容器全局原点。必须量外层容器，不能量
            // mainPane（其原点在书签栏下方，会把下拉推到内容区顶部）。
            proxy.frame(in: .global)
        } action: { frame in
            if frame.minX != containerGlobalX || frame.minY != containerGlobalY {
                containerGlobalX = frame.minX
                containerGlobalY = frame.minY
            }
        }
        .overlay(alignment: .topLeading) {
            if content.isUrlFocused, content.urlFieldFrame.width > 1 {
                AddressSuggestionsView(
                    maxWidth: nil,
                    model: content.suggestionModel,
                    engineName: content.settings.effectiveEngineName,
                    searchHistoryStore: content.searchHistoryStore,
                    onSelect: { sug in
                        content.suggestionModel.reset()
                        content.isUrlFocused = false
                        actions.navigateToURL(sug.url, for: tab)
                    },
                    onSearchHistorySelect: { query in
                        content.suggestionModel.reset()
                        content.isUrlFocused = false
                        let url = content.settings.searchURLTemplate
                            + (query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&="))) ?? query)
                        actions.navigateToURL(url, for: tab)
                    }
                )
                // 与地址栏同宽同起点、紧贴其下沿（覆盖书签栏/内容区）。
                .frame(width: content.urlFieldFrame.width, alignment: .leading)
                .padding(.top, max(0, content.urlFieldFrame.maxY - containerGlobalY))
                .padding(.leading, max(0, content.urlFieldFrame.minX - containerGlobalX))
                .transition(.opacity)
            }
        }
    }

    // MARK: - 文件拖入打开

    /// 可直接在标签页内打开的文件类型（pdf→内建查看器；音视频/图片/HTML→
    /// WKWebView 原生渲染）。其它扩展名不接管（zip 等交系统/网页语义）。
    /// 音视频扩展名 → 本地媒体查看器（AVPlayer，不走 WKWebView 媒体管线）。
    static let mediaExtensions: Set<String> = ["mp4", "m4v", "mov", "webm", "mp3", "m4a", "wav", "aac"]

    /// 文件夹不当作"文件拖入"处理（拖文件夹进浏览器是未定义行为）。
    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            && isDir.boolValue
    }

    static func isOpenableFile(_ url: URL) -> Bool {
        switch url.pathExtension.lowercased() {
        case "pdf", "html", "htm", "xhtml", "epub", "cbz", "mobi", "azw3",
             "md", "markdown", "fb2",
             "mp4", "m4v", "mov", "webm", "mp3", "m4a", "wav", "aac",
             "flac", "aiff", "aif", "caf",
             "png", "jpg", "jpeg", "gif", "webp", "svg", "txt":
            return true
        default:
            // v0.8.12 查看器族（表格/图片编辑/zip/文档）与既有路由同源判定。
            return BrowsingActions.tableExtensions.contains(url.pathExtension.lowercased())
                || BrowsingActions.imageExtensions.contains(url.pathExtension.lowercased())
                || BrowsingActions.jsonExtensions.contains(url.pathExtension.lowercased())
                || BrowsingActions.presentationExtensions.contains(url.pathExtension.lowercased())
                || url.pathExtension.lowercased() == "zip"
                || ["docx", "doc", "rtf", "rtfd", "odt"].contains(url.pathExtension.lowercased())
        }
    }

    /// 划词就地卡（v0.7.25 旗舰）：状态 + 锚点（selection 的 viewport 坐标）。
    @State private var assistModel = SelectionAssistCardModel()
    @State private var assistAnchor: CGPoint?
    /// 划词就地卡拖动偏移（v0.9.43 反馈）：在选区锚点基础上累加，边界夹紧。
    @State private var assistDragOffset: CGSize = .zero
    @State private var assistDragBaseOffset: CGSize = .zero
    /// 就地改写（v0.9.4 件 3-1）：选区落在可编辑元素里时的 DOM 锚点。
    @State private var assistEditAnchor: SelectionEditAnchor?

    private func assistBasePosition(anchor: CGPoint, in size: CGSize) -> CGPoint {
        let zoom = tab.browser.pageZoom
        return CGPoint(
            x: min(max(anchor.x * zoom, 8), max(size.width - 356, 8)),
            y: min(max(anchor.y * zoom + 10, 8), max(size.height - 336, 8)))
    }

    private func clampedAssistOrigin(anchor: CGPoint, drag: CGSize, in size: CGSize) -> CGPoint {
        let base = assistBasePosition(anchor: anchor, in: size)
        return CGPoint(
            x: min(max(base.x + drag.width, 8), max(size.width - 356, 8)),
            y: min(max(base.y + drag.height, 8), max(size.height - 336, 8)))
    }

    private func resetAssistDrag() {
        assistDragOffset = .zero
        assistDragBaseOffset = .zero
    }

    /// 划词工具条构造（0.6.5 拆出——闭包加到 6 个后 body 内 type-check 超时）。
    /// 划词就地结果卡（v0.7.25）：闭包束单拆方法——内联在 body 里会让
    /// 编译器 type-check 超时（0.6.5 同款先例；v0.8.25 加"相关内容"后复现）。
    @ViewBuilder
    private func selectionInPlaceCard(anchor: CGPoint, in size: CGSize) -> some View {
        SelectionInPlaceCard(
            model: assistModel,
            onClose: {
                assistAnchor = nil
                assistEditAnchor = nil
                assistModel.reset()
                resetAssistDrag()
            },
            onCopy: { text in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            },
            onSpeak: { text in
                ReaderSpeechService.shared.speak(text)
            },
            onToWhiteboard: { text in
                let note = WhiteboardBlock(
                    type: WhiteboardBlock.Kind.note,
                    title: assistModel.mode.title,
                    content: text)
                WhiteboardStore.shared.append(
                    [note], title: String(localized: "Selection assist"),
                    conversationID: AgentScheduler.shared.deliveryTarget?.conversationId?.uuidString)
            },
            onFindRelated: { text in
                // 划词 → 语义检索（v0.8.25）：复用集中搜索面板的语义档
                //（历史/书签/阅读列表/摘录/会话跨源）。
                RelatedSearchCenter.shared.request(text)
                AppState.live?.showSearchEverywhere = true
            },
            onAsk: { result in
                content.aiSession.addSelectedTextContext(assistModel.sourceText)
                if !result.isEmpty {
                    content.aiSession.addSelectedTextContext(result)
                }
                showAgentPanel = true
                AgentPanelVisibilityStore.shared.record(key: content.tabManager.sessionKey, shown: true)
                assistAnchor = nil
                resetAssistDrag()
            },
            onApplyRewrite: { replacement in
                applySelectionRewrite(replacement)
            },
            onUndoRewrite: {
                undoSelectionRewrite()
            },
            onDragChanged: { translation in
                let proposed = CGSize(
                    width: assistDragBaseOffset.width + translation.width,
                    height: assistDragBaseOffset.height + translation.height)
                let base = assistBasePosition(anchor: anchor, in: size)
                let origin = clampedAssistOrigin(anchor: anchor, drag: proposed, in: size)
                assistDragOffset = CGSize(width: origin.x - base.x, height: origin.y - base.y)
            },
            onDragEnded: { _ in
                assistDragBaseOffset = assistDragOffset
            }
        )
    }

    /// 划词自定义动作 / 改过提示词的内置动作（v0.9.23 ③-1）：{selection} 替换后
    /// 作为用户消息发给 Agent（不拼系统提示词）。
    private func runSelectionAction(_ action: SelectionActionCore.Action,
                                    selection: SelectionAIInfo) {
        let prompt = SelectionActionCore.render(prompt: action.prompt, selection: selection.text)
        content.aiSession.addSelectedTextContext(selection.text)
        content.aiSession.sendMessage(prompt, recordHistory: true)
        showAgentPanel = true
        AgentPanelVisibilityStore.shared.record(key: content.tabManager.sessionKey, shown: true)
        tab.browser.selectionAI = nil
    }

    private func selectionAIBar(_ selection: SelectionAIInfo) -> some View {
        SelectionAIBar(
            onExplain: {
                // 改过提示词（v0.9.23 ③-1）→ 走模板消息；否则就地卡旁路流式。
                if let action = SelectionActionStore.shared.action(id: "explain"),
                   action.prompt != SelectionActionCore.defaults.first(where: { $0.id == "explain" })?.prompt {
                    runSelectionAction(action, selection: selection)
                    return
                }
                // 就地卡（v0.7.25）：解释/翻译不再烧回合——旁路流式贴划词处；
                // 需要多轮/工具时才走「追问」进面板。
                assistModel.run(selection.text)
                assistAnchor = CGPoint(x: selection.viewportX, y: selection.viewportY)
                resetAssistDrag()
                tab.browser.selectionAI = nil
            },
            onTranslate: {
                if let action = SelectionActionStore.shared.action(id: "translate"),
                   action.prompt != SelectionActionCore.defaults.first(where: { $0.id == "translate" })?.prompt {
                    runSelectionAction(action, selection: selection)
                    return
                }
                assistModel.run(selection.text, mode: .translate)
                assistAnchor = CGPoint(x: selection.viewportX, y: selection.viewportY)
                resetAssistDrag()
                tab.browser.selectionAI = nil
            },
            onAsk: {
                content.aiSession.addSelectedTextContext(selection.text)
                showAgentPanel = true
                AgentPanelVisibilityStore.shared.record(key: content.tabManager.sessionKey, shown: true)
                tab.browser.selectionAI = nil
            },
            onExcerpt: {
                // 存为摘录（v0.8.17）：本地收录（标题=页面标题，来源=当前 URL）。
                ExcerptStore.shared.add(
                    kind: .webSelection,
                    title: tab.displayTitle,
                    source: tab.browser.webView.url?.absoluteString ?? "",
                    content: selection.text)
                tab.browser.selectionAI = nil
            },
            onCopy: {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(selection.text, forType: .string)
                tab.browser.selectionAI = nil
            },
            onSearch: { searchSelection(selection.text) },
            onHighlight: { colorIndex in
                let id = UUID()
                if let url = tab.browser.webView.url?.absoluteString {
                    AnnotationStore.shared.add(
                        url: url, text: selection.text,
                        colorIndex: colorIndex, id: id)
                }
                tab.browser.webView.evaluateJavaScript(
                    "__desireApplyHighlight(\(colorIndex), \"\(id.uuidString)\")",
                    in: nil, in: WebView.agentToolWorld,
                    completionHandler: nil)
                tab.browser.selectionAI = nil
            },
            onRewrite: selection.edit.map { anchor in
                {
                    // 就地改写（v0.9.4 件 3-1）：锚点留在本视图，卡片内预览，
                    // 用户点"应用"才写回页面。
                    assistEditAnchor = anchor
                    assistModel.runRewrite(selection.text)
                    assistAnchor = CGPoint(x: selection.viewportX, y: selection.viewportY)
                    resetAssistDrag()
                    tab.browser.selectionAI = nil
                }
            },
            actions: SelectionActionStore.shared.visibleActions,
            onCustomAction: { action in
                runSelectionAction(action, selection: selection)
            }
        )
    }

    /// 把改写结果写回选区（纯文本）。校验全部在页面侧做：元素还在、仍是
    /// 可编辑、选中文本与前后指纹没变；失败原因映射成本地化文案。
    private func applySelectionRewrite(_ replacement: String) {
        guard let anchor = assistEditAnchor else {
            assistModel.markRewriteRejected(SelectionEditCore.rejectionMessage("element-gone"))
            return
        }
        let webView = tab.browser.webView
        Task { @MainActor in
            do {
                let value = try await webView.callAsyncJavaScript("""
                    return window.__desireEditApply({
                        id: editID, kind: kind, nodeIndex: nodeIndex,
                        start: start, end: end, text: expectedText,
                        before: fpBefore, after: fpAfter, replacement: replacement
                    });
                    """, arguments: [
                        "editID": anchor.elementID,
                        "kind": anchor.kind.rawValue,
                        "nodeIndex": anchor.nodeIndex ?? -1,
                        "start": anchor.start,
                        "end": anchor.end,
                        "expectedText": anchor.selectedText,
                        "fpBefore": anchor.fingerprintBefore,
                        "fpAfter": anchor.fingerprintAfter,
                        "replacement": replacement,
                    ], in: nil, contentWorld: .page)
                let result = value as? [String: Any] ?? [:]
                guard (result["status"] as? String) == "applied" else {
                    let reason = result["reason"] as? String ?? "unknown"
                    assistModel.markRewriteRejected(SelectionEditCore.rejectionMessage(reason))
                    return
                }
                assistModel.markRewriteApplied()
                // 受控输入（React/Vue）可能把值还原：稍等一拍再读回确认。
                try? await Task.sleep(for: .milliseconds(150))
                let current = try? await webView.callAsyncJavaScript(
                    "return window.__desireEditValue(editID);",
                    arguments: ["editID": anchor.elementID],
                    in: nil, contentWorld: .page)
                if let current = current as? String,
                   let expected = result["value"] as? String,
                   current != expected {
                    assistModel.markRewriteRejected(
                        SelectionEditCore.rejectionMessage("reverted"))
                }
            } catch {
                assistModel.markRewriteRejected(
                    (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                    ?? SelectionEditCore.rejectionMessage("unknown"))
            }
        }
    }

    private func undoSelectionRewrite() {
        let webView = tab.browser.webView
        Task { @MainActor in
            do {
                let value = try await webView.callAsyncJavaScript(
                    "return window.__desireEditUndo();",
                    arguments: [:], in: nil, contentWorld: .page)
                let result = value as? [String: Any] ?? [:]
                if (result["status"] as? String) == "undone" {
                    assistModel.markRewriteUndone()
                } else {
                    let reason = result["reason"] as? String ?? "unknown"
                    assistModel.markRewriteRejected(SelectionEditCore.rejectionMessage(reason))
                }
            } catch {
                assistModel.markRewriteRejected(
                    (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                    ?? SelectionEditCore.rejectionMessage("unknown"))
            }
        }
    }

    /// 划词"搜索"（0.6.5）：与右键"搜索…"同管线——URL 形文本直达，其余走默认引擎；
    /// 后台打开偏好生效（makeActive 取反）。
    private func searchSelection(_ text: String) {
        let settings = content.settings
        guard let destination = URLResolution.resolve(text, settings: settings) else { return }
        let target: String
        switch destination {
        case .url(let urlString):
            target = urlString
        case .search(let query, let engine):
            target = URLResolution.searchURL(query: query, target: engine)?.absoluteString ?? text
        }
        content.tabManager.addTab(
            url: target,
            incognito: tab.isIncognito,
            javaScriptEnabled: settings.isJavaScriptEnabled,
            contentBlocker: content.contentBlocker,
            videoAdBlocker: content.videoAdBlocker,
            autoPlayPolicy: settings.autoPlayPolicy,
            newTabPosition: settings.newTabPosition,
            containerID: tab.containerID,
            makeActive: !settings.openLinksInBackground
        )
    }

    // MARK: - 主内容区（HSplitView 首个子视图）

    @ViewBuilder
    private var mainPane: some View {
        Group {
            if tab.isOnToolsPage {
                ToolsPageView(initialTool: tab.toolsPageSelection,
                              onOpenInternal: { destination in
                                  InternalPages.open(destination, in: tab)
                              })
            } else if let bookID = tab.browser.ebookViewerBookID {
                if let book = EbookLibraryStore.shared.book(id: bookID) {
                    Group {
                        if book.format == .cbz {
                            EbookComicReaderView(book: book, onBack: {
                                tab.browser.ebookViewerBookID = nil
                                tab.browser.internalPage = .books
                            })
                        } else if book.format == .pdf {
                            EbookPDFReaderView(book: book,
                                               initialPage: tab.browser.ebookViewerInitialChapter,
                                               onBack: {
                                tab.browser.ebookViewerBookID = nil
                                tab.browser.internalPage = .books
                            })
                        } else {
                            EbookReaderView(book: book,
                                            initialChapter: tab.browser.ebookViewerInitialChapter,
                                            initialQuery: tab.browser.ebookViewerInitialQuery,
                                            onBack: {
                                tab.browser.ebookViewerBookID = nil
                                tab.browser.internalPage = .books
                            })
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        Text(String(localized: "This book is no longer in your library."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Button(String(localized: "Back to Library")) {
                            tab.browser.ebookViewerBookID = nil
                            tab.browser.internalPage = .books
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if let ebookURL = tab.browser.ebookViewerFileURL {
                EbookFileReaderView(fileURL: ebookURL, onBack: {
                    tab.browser.ebookViewerFileURL = nil
                    tab.browser.internalPage = .books
                })
            } else if tab.browser.internalPage == .books {
                EbookLibraryView(onOpen: { book in
                    tab.browser.internalPage = nil
                    tab.browser.ebookViewerInitialChapter = nil
                    tab.browser.ebookViewerInitialQuery = nil
                    tab.browser.ebookViewerBookID = book.id
                }, onOpenAt: { book, chapter, query in
                    tab.browser.internalPage = nil
                    tab.browser.ebookViewerBookID = book.id
                    tab.browser.ebookViewerInitialChapter = chapter
                    tab.browser.ebookViewerInitialQuery = query
                })
            } else if tab.browser.internalPage == .capabilities {
                AgentCapabilitiesView(onBack: {
                    tab.browser.closeAllViewers()
                    tab.browser.internalPage = nil
                    tab.isOnToolsPage = false
                    tab.isOnNewTabPage = true
                    tab.urlString = "desire://newtab"
                })
            } else if tab.browser.internalPage == .performance {
                PerformancePage()
            } else if tab.browser.internalPage == .research {
                ResearchBriefsPage()
            } else if tab.browser.internalPage == .apiDebug {
                APIDebugView()
            } else if tab.browser.internalPage == .videoPro {
                if let store = tab.browser.videoProStore {
                    VideoEditorToolView(videoProStore: store)
                } else {
                    Text(String(localized: "Reopen the video editor from the toolbox."))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if tab.browser.internalPage == .about {
                AboutPageView(onOpen: { destination in
                    InternalPages.open(destination, in: tab)
                })
            } else if tab.browser.internalPage == .fallback {
                InternalPagesIndexView(onOpen: { destination in
                    InternalPages.open(destination, in: tab)
                })
            } else if let pdfURL = tab.browser.pdfViewerURL {
                PDFViewerView(
                    fileURL: pdfURL,
                    fileName: tab.browser.pdfViewerFileName,
                    positionKey: tab.browser.pdfViewerSourceKey,
                    onBack: { tab.browser.dismissPDFViewer() }
                )
            } else if let mediaURL = tab.browser.mediaViewerURL {
                MediaViewerView(
                    fileURL: mediaURL,
                    fileName: tab.browser.mediaViewerFileName,
                    onBack: { tab.browser.mediaViewerURL = nil },
                    onEdit: {
                        // 剪辑入口（v0.8.27 媒体批）：文件先存进 ToolboxHandoff 再
                        // 深链过去——openTools 会清掉本标签的查看器状态，深链只带
                        // 工具 id，文件走进程内交接。
                        ToolboxHandoff.shared.setPendingFile(
                            mediaURL,
                            for: MediaEditCore.isAudioFile(mediaURL) ? .audioEditor : .videoEditor)
                        InternalPages.open(.tools(
                            param: MediaEditCore.isAudioFile(mediaURL) ? "audioEditor" : "videoEditor"),
                            in: tab)
                    },
                    // 播放模式 ↔ chrome 收放（IINA 式）：状态在 BrowserState，
                    // ContentView 的 PlayerImmersiveGate 据此收起标签栏/工具栏。
                    onImmersiveChange: { immersive in
                        tab.browser.mediaPlayerImmersive = immersive
                    },
                    // 播放队列自动切下一首：换查看器文件（播放器随 .id 重建）。
                    onSwitchFile: { next in
                        tab.browser.mediaViewerURL = next
                        tab.browser.mediaViewerFileName = next.lastPathComponent
                    }
                )
            } else if let sheetURL = tab.browser.spreadsheetViewerURL {
                SpreadsheetViewerView(
                    fileURL: sheetURL,
                    fileName: tab.browser.spreadsheetViewerFileName,
                    onBack: { tab.browser.spreadsheetViewerURL = nil })
                    // 换表格文件必须重建实例（v0.9.30 ⑦-1）：旧文件异步读取不能
                    // 回灌新查看器，布局/编辑状态也不跨文件复用。
                    .id(sheetURL)

            } else if let imageURL = tab.browser.imageEditorURL,
                      let editorSession = tab.browser.imageEditorSession {
                ImageEditorView(
                    session: editorSession,
                    onBack: {
                        tab.browser.imageEditorURL = nil
                        tab.browser.imageEditorSession = nil
                    })
                    // 换文件必须重建实例；会话由路由层在 URL 变化时重建
                    // （openImageEditor），与 .id 的重建约定同步。
                    .id(imageURL)

            } else if let archiveURL = tab.browser.archiveViewerURL {
                ArchiveViewerView(
                    fileURL: archiveURL,
                    fileName: tab.browser.archiveViewerFileName,
                    onBack: { tab.browser.archiveViewerURL = nil })

            } else if let jsonURL = tab.browser.jsonViewerURL {
                JSONViewerView(
                    fileURL: jsonURL,
                    fileName: tab.browser.jsonViewerFileName,
                    onBack: { tab.browser.jsonViewerURL = nil })

            } else if let markdownURL = tab.browser.markdownViewerURL {
                MarkdownDocumentView(
                    fileURL: markdownURL,
                    fileName: tab.browser.markdownViewerFileName,
                    onBack: { tab.browser.markdownViewerURL = nil })

            } else if let presentationURL = tab.browser.presentationViewerURL {
                PresentationViewerView(
                    fileURL: presentationURL,
                    fileName: tab.browser.presentationViewerFileName,
                    onBack: { tab.browser.presentationViewerURL = nil })

            } else if let docURL = tab.browser.documentViewerURL {
                DocumentViewerView(
                    fileURL: docURL,
                    fileName: tab.browser.documentViewerFileName,
                    onBack: { tab.browser.documentViewerURL = nil })
            } else if tab.browser.isPDFLoading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Loading PDF…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if tab.browser.isReadingMode {
                ReaderView(
                    title: tab.browser.readerTitle,
                    contentHTML: tab.browser.readerContent,
                    baseURL: URL(string: tab.browser.readerBaseURLString),
                    isLoading: tab.browser.isReaderLoading,
                    onClose: {
                        tab.browser.isReadingMode = false
                        tab.browser.isReaderLoading = false
                    },
                    onOpenURL: { url in
                        tab.browser.isReadingMode = false
                        tab.browser.isReaderLoading = false
                        actions.navigateToURL(url.absoluteString, for: tab)
                    },
                    controller: tab.browser.readerController,
                    onFind: { content.showFindBar() }
                )
            } else if tab.isSuspended {
                SuspendedTabView(tab: tab)
            } else if tab.isOnNewTabPage {
                NewTabPage(store: content.quickDialStore, urlString: Binding(
                    get: { tab.urlString },
                    set: { tab.urlString = $0 }
                ), onNavigate: { input in
                    actions.navigateToURL(input, for: tab)
                }, suggestionModel: content.newTabSuggestionModel, isUrlBarEditing: content.isUrlFocused, bookmarkStore: content.bookmarkStore, historyStore: content.historyStore, settings: content.settings)
            } else if content.showTabOverview {
                // 标签概览正挂载本标签的 webview——同一 NSView
                // 不能双宿主，主区让位（概览关闭后自动还原）。
                Color.clear
            } else {
                GeometryReader { geo in
                    let effectiveSize = tab.responsiveConfig.effectiveSize
                    let responsiveW: CGFloat? = tab.responsiveConfig.isEnabled ? min(effectiveSize.width, geo.size.width - 40) : nil
                    let responsiveH: CGFloat? = tab.responsiveConfig.isEnabled ? min(effectiveSize.height, geo.size.height - 40) : nil
                    content.makeWebView(for: tab)
                        .overlay {
                            // 挂起恢复垫图（v0.7.4）：interactionState 回灌后
                            // WebKit 重建页面树需 ~300ms（实测），期间 webview
                            // 白屏——垫挂起前的视觉快照，450ms 后淡出。切走
                            // （视图卸载）时 .task 取消，defer 一样清掉快照。
                            if let data = tab.suspendedSnapshotData,
                               let snap = NSImage(data: data) {
                                Image(nsImage: snap)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .clipped()
                                    .contentShape(Rectangle())
                                    .transition(.opacity)
                                    .task {
                                        defer { tab.suspendedSnapshotData = nil }
                                        try? await Task.sleep(for: .milliseconds(450))
                                    }
                            }
                        }
                        .overlay(alignment: .topLeading) {
                            // AI bar next to the user's text selection.
                            // 构造拆方法（0.6.5）：闭包束加到 6 个后 body 内
                            // 表达式 type-check 超时（onLearnReason 同款先例）。
                            if let selection = tab.browser.selectionAI {
                                selectionAIBar(selection)
                                    .offset(
                                        x: min(max(selection.viewportX * tab.browser.pageZoom, 8), max(geo.size.width - 220, 8)),
                                        y: min(max(selection.viewportY * tab.browser.pageZoom + 10, 8), max(geo.size.height - 40, 8))
                                    )
                            }
                            if let anchor = assistAnchor {
                                let origin = clampedAssistOrigin(
                                    anchor: anchor, drag: assistDragOffset, in: geo.size)
                                selectionInPlaceCard(anchor: anchor, in: geo.size)
                                    .offset(x: origin.x, y: origin.y)
                            }
                        }
                        .frame(width: responsiveW, height: responsiveH)
                        // Overlays attach to the DEVICE-SIZED
                        // frame — attaching after the infinity
                        // frame left handles/rulers floating in
                        // the empty space while the viewport sat
                        // centered.
                        .overlay {
                            if tab.responsiveConfig.isEnabled {
                                DeviceFrameOverlay(config: tab.responsiveConfig, viewportSize: effectiveSize)
                            }
                        }
                        .overlay {
                            if tab.responsiveConfig.isEnabled,
                               let error = tab.browser.lastError {
                                ErrorPageView(error: error, tab: tab)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                        .overlay {
                            if tab.responsiveConfig.isEnabled {
                                DragHandleOverlay(
                                    config: Binding(get: { tab.responsiveConfig }, set: { tab.responsiveConfig = $0 }),
                                    viewportSize: effectiveSize
                                )
                            }
                        }
                        .overlay {
                            if tab.responsiveConfig.isEnabled && tab.responsiveConfig.showRulers {
                                RulerOverlay(viewportSize: effectiveSize)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if tab.responsiveConfig.isEnabled {
                                WorkbenchGrid()
                            }
                        }
                        .onChange(of: tab.responsiveConfig.touchSimulationEnabled) { _, enabled in
                            if enabled {
                                TouchSimulation.apply(to: tab.browser.webView)
                            } else {
                                TouchSimulation.remove(from: tab.browser.webView)
                            }
                        }
                        .onChange(of: tab.responsiveConfig.pixelRatio) { _, value in
                            // 响应式启用中实时调整 DPR 覆写（0.6.6 收尾）。
                            if tab.responsiveConfig.isEnabled {
                                PixelRatioOverride.apply(value, to: tab.browser.webView)
                            }
                        }
                        .onChange(of: tab.responsiveConfig.isEnabled) { _, enabled in
                            // UA swap + reload: the single funnel so
                            // every enable/disable entry point behaves
                            // identically (menu, toolbar, agent tool).
                            ResponsiveModeApplier.apply(enabled, to: tab)
                        }
                        .onChange(of: tab.responsiveConfig.effectiveSize) { _, size in
                            // Rotate / resize: keep the UA class in
                            // step without reloading (affects future
                            // requests only).
                            if tab.responsiveConfig.isEnabled {
                                tab.browser.webView.customUserAgent =
                                    ResponsiveModeApplier.userAgent(forViewport: size)
                            }
                        }
                        .onChange(of: tab.responsiveConfig.showMediaQueryInspector) { _, show in
                            if show {
                                actions.refreshMediaQueries(for: tab) { content.mediaQueries = $0 }
                            }
                        }
                        .onChange(of: tab.responsiveConfig.effectiveSize) { _, _ in
                            if tab.responsiveConfig.showMediaQueryInspector {
                                actions.refreshMediaQueries(for: tab) { content.mediaQueries = $0 }
                            }
                        }
                }
            }
        }
        .id(tab.id)
        .overlay {
            if let error = tab.browser.lastError, !tab.isOnNewTabPage {
                ErrorPageView(error: error, tab: tab)
            }
        }
    }
}

/// 分屏右栏（0.2.15）：并排显示的第二个标签的活动 webview。顶部一条
/// 迷你标题（标签标题 + 退出分屏）让右栏看起来是个成型的面板而不是
/// 裸贴的第二个网页。工具栏/查找条/阅读模式/响应式模式是选中标签专属
/// 机制，不复制到右栏；新标签页对象仍用 NewTabPage（webview 此时是
/// 空白的）。
private struct SplitPartnerPane: View {
    @ObservedObject var partner: Tab
    let content: ContentView

    // P1-5：挂起的伙伴标签显示前先恢复——此前右栏永久白屏（挂起分支免疫
    // sweep，用户唯一的"出路"是把它选为主栏，而那会解除分屏）。
    private func unsuspendIfNeeded() {
        if partner.isSuspended {
            content.tabManager.unsuspend(partner)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if partner.isIncognito {
                    Image(systemName: "mask")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Text(partner.displayTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button {
                    content.tabManager.setSplitPartner(at: nil)
                } label: {
                    Image(systemName: "rectangle.split.1x2")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Leave Split View"))
            }
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(.bar)

            Divider()

            Group {
                if partner.isOnNewTabPage {
                    NewTabPage(
                        store: content.quickDialStore,
                        urlString: Binding(
                            get: { partner.urlString },
                            set: { partner.urlString = $0 }
                        ),
                        onNavigate: { input in
                            content.b.navigateToURL(input, for: partner)
                        },
                        suggestionModel: content.newTabSuggestionModel,
                        bookmarkStore: content.bookmarkStore,
                        historyStore: content.historyStore,
                        settings: content.settings
                    )
                } else {
                    content.makeWebView(for: partner)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(partner.id)
        }
        .onAppear { unsuspendIfNeeded() }
    }
}

/// 点阵工作台背景 — 响应式模式下设备框周围的"操作台"质感。
private struct WorkbenchGrid: View {
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 26
            var x: CGFloat = 0
            var y: CGFloat = 0
            while x < size.width {
                y = 0
                while y < size.height {
                    context.fill(
                        Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)),
                        with: .color(Color.white.opacity(0.06))
                    )
                    y += spacing
                }
                x += spacing
            }
        }
    }
}

/// 底部链接预览条（R2-11）：唯一消费 `hoveredLinkURL` 的视图。自带
/// BrowserState 观察——悬停高频变化只触发本视图重算，不再连坐
/// SelectedTabContent（工具栏/书签栏/HSplitView 整层）。
private struct LinkPreviewBar: View {
    @ObservedObject var browser: BrowserState

    var body: some View {
        Group {
            if let hoverURL = browser.hoveredLinkURL {
                HStack(spacing: 4) {
                    Text(hoverURL)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .background(.bar)
            }
        }
    }
}
