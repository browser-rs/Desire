import Foundation
import WebKit

/// 适配器体检（v0.9.0 件 9）：对**打开的匹配标签**跑一次真实抽取，报告各视图
/// 的元素命中数（设计评审 #8 的服务端逻辑；桥 `/dpp/adapters/verify` 与设置页
/// "验证"按钮共用这一份实现）。
@MainActor
enum DPPAdapterVerifier {
    struct ViewReport: Equatable {
        var view: String
        var item: String
        /// -1 = 选择器抛错/跨边界不可达。
        var elements: Int
    }

    struct Report: Equatable {
        var adapterName: String
        /// alive | rotten | no matching tab open
        var status: String
        var tabURL: String
        var views: [ViewReport]

        var hitViews: Int { views.filter { $0.elements > 0 }.count }
    }

    static func matchingTab(for adapter: DPPAdapter) -> Tab? {
        for manager in TabSessionCoordinator.shared.liveManagers() {
            if let tab = manager.tabs.first(where: {
                adapter.matches(url: $0.browser.webView.url ?? URL(fileURLWithPath: "/"))
            }) {
                return tab
            }
        }
        return nil
    }

    static func verify(_ adapter: DPPAdapter) async -> Report {
        guard let tab = matchingTab(for: adapter) else {
            return Report(adapterName: adapter.name, status: "no matching tab open",
                          tabURL: "", views: [])
        }
        var views: [ViewReport] = []
        for kv in adapter.protocolBody.views.sorted(by: { $0.key < $1.key }) {
            let js = "(function(){ try { return document.querySelectorAll(\(JSString.literal(kv.value.item))).length; } catch(e) { return -1; } })()"
            let count = (try? await tab.browser.webView.evaluateJavaScript(js)) as? Int ?? -1
            views.append(ViewReport(view: kv.key, item: kv.value.item, elements: count))
        }
        let hit = views.filter { $0.elements > 0 }.count
        return Report(adapterName: adapter.name,
                      status: hit > 0 ? "alive" : "rotten",
                      tabURL: tab.browser.webView.url?.absoluteString ?? "",
                      views: views)
    }
}
