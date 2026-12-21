import AppKit
import Foundation
import SwiftUI
import WebKit

/// 悬浮球宿主回调接线（从 ContentView.mainStack 拆出，避免巨型 view body
/// 的表达式 type-check 超时；与 ContentView+Palette / ContentView+Toolbar 同惯例）。
extension ContentView {
    func configureBallPanel() {
        let ball = ballPanel
        ball.onOpenAgentPanel = {
            showAgentPanel = true
            AgentPanelVisibilityStore.shared.record(key: tabManager.sessionKey, shown: true)
        }
        ball.onAskAboutPage = { askAgentAboutPage() }
        let sendPrompt: (String) -> Void = { text in
            aiSession.sendMessage(text)
            showAgentPanel = true
        }
        // v4：翻译/自定义提示词/拖拽投递的通用发话口 + 截图槽位。
        ball.onSendPrompt = sendPrompt
        ball.onScreenshot = { startScreenshot() }
        ball.onPageFullscreen = { [tabManager] in
            tabManager.selectedTab?.browser.webView.fullscreenState == .inFullscreen
        }
        // v5：触盘菜单头的页面上下文（favicon + 标题）。
        ball.pageContextProvider = { [tabManager] in
            guard let tab = tabManager.selectedTab else { return nil }
            let title = tab.displayTitle.trimmingCharacters(in: .whitespaces)
            return .init(title: title.isEmpty ? "新标签页" : title,
                         urlString: tab.urlString)
        }
        // v7：特色快捷动作的操作对象（AI 去广告/视频下载以选中标签为目标）。
        ball.pageTabProvider = { [tabManager] in
            tabManager.selectedTab
        }
        // 打开形式面板（Web Apps / 内置页面 / 快捷标签页 / 快捷搜索 / 快捷命令）：
        // 各自绑定本窗 TabManager / AI 会话 / openWindow / 命令分发。
        let openWindowAction = openWindow
        ball.onOpenWebApp = { id in
            if let window = WebAppWindowRegistry.shared.webView(for: id)?.window {
                window.makeKeyAndOrderFront(nil)
            } else {
                openWindowAction(id: "webapp", value: id)
            }
        }
        ball.onOpenInternalPage = { [tabManager] page in
            InternalPages.openAnywhere(InternalPages.destination(for: page),
                                       preferredManager: tabManager)
        }
        ball.tabsProvider = { [tabManager] in
            let activeID = tabManager.selectedTab?.id
            return tabManager.tabs.map { tab in
                let raw = tab.browser.webView.url?.absoluteString ?? tab.urlString
                let host = URL(string: raw)?.host ?? (tab.isOnNewTabPage ? "" : raw)
                let trimmed = tab.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                return BallOpenModeCore.TabItem(
                    id: tab.id,
                    title: trimmed.isEmpty ? String(localized: "New Tab") : trimmed,
                    host: host,
                    urlString: raw,
                    isActive: tab.id == activeID,
                    isIncognito: tab.isIncognito,
                    isNewTab: tab.isOnNewTabPage)
            }
        }
        ball.onSelectBallTab = { [tabManager] id in
            guard let index = tabManager.tabs.firstIndex(where: { $0.id == id }) else { return }
            tabManager.selectTab(at: index)
        }
        ball.onNewBallTab = { [b] in b.openFreshTab() }
        ball.onQuickSearchNavigate = { [b] text, newTab in
            b.submitQuickSearch(text, newTab: newTab)
        }
        ball.onQuickSearchAskAgent = sendPrompt
        let dispatcher = commandDispatcher
        ball.onRunCommand = { command in
            dispatcher.handle(command)
        }
    }
}
