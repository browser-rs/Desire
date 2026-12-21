import Combine
import Foundation
import WebKit

/// 跨标签查找（0.7.14 查找增强）：Find bar 扫描其他标签页的匹配计数，
/// 结果列出（标签名 + 计数），点击跳到该标签并执行查找。
/// 计数用 WebView.findCountJS 同款 TreeWalker（纯读，无高亮副作用）。
@MainActor
final class CrossTabFindStore: ObservableObject {
    static let shared = CrossTabFindStore()

    struct Match: Identifiable, Equatable {
        let tabID: UUID
        let title: String
        let url: String
        let count: Int
        /// 首个命中的上下文片段（v0.9.1 件 1）：不必逐个标签打开就能认出
        /// "是不是这句话"。
        var snippet: String? = nil

        var id: String { tabID.uuidString }
    }

    /// 其他标签页中的匹配（按计数降序）。当前标签不在列表（Find bar 本身服务它）。
    @Published private(set) var matches: [Match] = []
    @Published private(set) var isScanning = false
    /// 本次扫描的查询词（面板据其判断是否过期）。
    private(set) var query: String = ""

    func scan(query: String, excluding tabID: UUID?) {
        self.query = query
        matches = []
        guard !query.isEmpty else { return }
        isScanning = true
        Task { [weak self] in
            let found = await Self.scanMatches(query: query, excluding: tabID)
            await MainActor.run { [weak self] in
                guard let self, self.query == query else { return }   // 查询已变 → 丢弃
                self.matches = found
                self.isScanning = false
            }
        }
    }

    /// 扫描并等待结果（桥端点 / E2E 用；UI 走上面的 `scan` 异步发布）。
    static func scanMatches(query: String, excluding tabID: UUID?) async -> [Match] {
        guard !query.isEmpty else { return [] }
        let js = Self.scanJS(query: query)
        var found: [Match] = []
        let managers = TabSessionCoordinator.shared.liveManagers()
        for manager in managers {
            for tab in manager.tabs where tab.id != tabID {
                let source = ReaderTargetCore.findTarget(
                    isReadingMode: tab.browser.isReadingMode,
                    readerReady: tab.browser.readerController.isReady,
                    hasPage: !tab.isOnNewTabPage)
                let raw: Any?
                let title: String
                let url: String
                switch source {
                case .reader:
                    guard let readerWebView = tab.browser.readerController.webView else {
                        continue
                    }
                    raw = try? await readerWebView.evaluateJavaScript(js)
                    title = tab.browser.readerTitle.isEmpty
                        ? tab.displayTitle : tab.browser.readerTitle
                    url = tab.browser.readerBaseURLString.isEmpty
                        ? tab.urlString : tab.browser.readerBaseURLString
                case .page:
                    raw = try? await tab.browser.webView.evaluateJavaScript(js)
                    title = tab.displayTitle
                    url = tab.browser.webView.url?.absoluteString ?? tab.urlString
                case .none:
                    continue
                }
                guard let parsed = Self.parseScan(raw), parsed.count > 0 else { continue }
                found.append(Match(
                    tabID: tab.id, title: title, url: url,
                    count: parsed.count, snippet: parsed.snippet))
            }
        }
        found.sort { $0.count > $1.count }
        return found
    }

    /// WKWebView 对返回的 JSON 字符串/字典都可能原样给出，两种都认。
    private static func parseScan(_ raw: Any?) -> (count: Int, snippet: String?)? {
        let object: [String: Any]?
        if let dict = raw as? [String: Any] {
            object = dict
        } else if let text = raw as? String,
                  let data = text.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            object = parsed
        } else {
            object = nil
        }
        guard let object, let count = object["count"] as? Int else { return nil }
        let snippet = (object["snippet"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return (count, snippet)
    }

    /// 跳到匹配标签并执行查找（面板点击行为）。
    func openAndFind(tabID: UUID, query: String) {
        for manager in TabSessionCoordinator.shared.liveManagers() {
            guard let idx = manager.tabs.firstIndex(where: { $0.id == tabID }) else { continue }
            manager.selectTab(at: idx)
            // selectTab 后 webview 需要一帧成为 first responder 再 find。
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                guard let tab = manager.tabs.first(where: { $0.id == tabID }) else { return }
                let source = ReaderTargetCore.findTarget(
                    isReadingMode: tab.browser.isReadingMode,
                    readerReady: tab.browser.readerController.isReady,
                    hasPage: !tab.isOnNewTabPage)
                switch source {
                case .reader:
                    _ = try? await tab.browser.readerController.webView?
                        .evaluateJavaScript(CrossTabFindStore.countJS(query: query))
                case .page:
                    _ = try? await tab.browser.webView.evaluateJavaScript(
                        CrossTabFindStore.countJS(query: query))
                case .none:
                    break
                }
            }
            return
        }
    }

    /// TreeWalker 文本计数（与 WebView.findCountJS 同一实现——跨标签用无状态版本）。
    static func countJS(query: String) -> String {
        """
        (function() {
            var t = \(JSString.literal(query));
            if (!t) return 0;
            var r = new RegExp(t.replace(/[.*+?^${}()|[\\]\\\\]/g, '\\\\$&'), 'gi');
            var c = 0, walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null, false);
            while (walk.nextNode()) { c += (walk.currentNode.nodeValue.match(r) || []).length; }
            return c;
        })()
        """
    }

    /// 计数 + 首个命中上下文（v0.9.1 件 1）。返回 JSON 字符串，Swift 侧统一解析。
    static func scanJS(query: String) -> String {
        """
        (function() {
            var t = \(JSString.literal(query));
            if (!t) return JSON.stringify({count: 0, snippet: ""});
            var r = new RegExp(t.replace(/[.*+?^${}()|[\\]\\\\]/g, '\\\\$&'), 'gi');
            var c = 0, sn = "";
            var walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null, false);
            var node;
            while ((node = walk.nextNode())) {
                var v = node.nodeValue || "";
                var m = v.match(r);
                if (!m) continue;
                c += m.length;
                if (!sn) {
                    var i = v.toLowerCase().indexOf(t.toLowerCase());
                    if (i >= 0) {
                        var s = Math.max(0, i - 40);
                        var e = Math.min(v.length, i + t.length + 60);
                        sn = (s > 0 ? "…" : "") + v.slice(s, e).replace(/\\s+/g, " ")
                            + (e < v.length ? "…" : "");
                    }
                }
            }
            return JSON.stringify({count: c, snippet: sn});
        })()
        """
    }
}
