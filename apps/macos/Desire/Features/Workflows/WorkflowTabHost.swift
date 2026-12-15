import Foundation
import WebKit

/// 工作流跨标签宿主抽象（v0.9.27 ③-1）：手动/桥/工具运行传入；定时/离屏不传。
@MainActor
protocol WorkflowTabHost: AnyObject {
    /// 在当前窗口打开新标签并切过去；返回新标签的 webView（失败 nil）。
    func openWorkflowTab(url: URL) async -> WKWebView?
    /// 切到拥有该 webView 的标签；标签不存在/已被关返回 false。
    func activateWorkflowTab(_ webView: WKWebView) -> Bool
    /// 关闭拥有该 webView 的标签（不关最后一个标签）；失败 false。
    func closeWorkflowTab(_ webView: WKWebView) -> Bool
}

/// 同一个窗口的 TabManager 适配（按 webView 对象定位标签，不缓存下标）。
@MainActor
final class TabManagerWorkflowHost: WorkflowTabHost {
    private weak var manager: TabManager?

    init(manager: TabManager) {
        self.manager = manager
    }

    func openWorkflowTab(url: URL) async -> WKWebView? {
        guard let manager else { return nil }
        let known = Set(manager.tabs.map(\.id))
        let source = manager.selectedTab
        manager.addTab(url: url.absoluteString,
                       incognito: source?.isIncognito ?? false,
                       containerID: source?.containerID,
                       makeActive: true)
        guard let tab = manager.tabs.first(where: { !known.contains($0.id) }) else {
            return nil
        }
        return tab.browser.webView
    }

    func activateWorkflowTab(_ webView: WKWebView) -> Bool {
        guard let manager,
              let index = manager.tabs.firstIndex(where: { $0.browser.webView === webView }) else {
            return false
        }
        manager.selectTab(at: index)
        return true
    }

    func closeWorkflowTab(_ webView: WKWebView) -> Bool {
        guard let manager,
              let index = manager.tabs.firstIndex(where: { $0.browser.webView === webView }),
              manager.tabs.count > 1 else {
            return false
        }
        manager.closeTab(at: index)
        return true
    }
}
