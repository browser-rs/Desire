import Combine
import Foundation
import WebKit

/// 阅读视图的命令桥（v0.7.29）：ReaderView 的 SwiftUI 工具栏通过它读取选区
/// 并让阅读 webview 重绘高亮。webview 由 ReaderWebView 在创建时 attach。
@MainActor
final class ReaderController: ObservableObject {
    weak var webView: WKWebView?
    /// 阅读文档是否已加载完毕（attach 复位、didFinish 置位；查找/打印就绪判据）。
    private(set) var isReady = false
    /// 最近一次查找结果（FindBar/桥诊断共用）。
    private(set) var lastFind: ReaderFindOutcome?
    private var findRevision: UInt64 = 0
    private var lastQuery: String = ""
    private var lastCaseSensitive = false
    private var lastWholeWord = false

    func attach(_ webView: WKWebView) {
        self.webView = webView
        isReady = false
        lastFind = nil
        lastQuery = ""
        findRevision &+= 1
    }

    func detach(_ webView: WKWebView) {
        guard self.webView === webView else { return }
        self.webView = nil
        isReady = false
        lastFind = nil
        findRevision &+= 1
    }

    func markReady() {
        guard webView != nil else { return }
        isReady = true
    }

    // MARK: 查找（v0.9.46 B-17）

    /// 在 Reader 文档内查找（标准 WebKit find + 现有计数/片段 JS；整词走
    /// WebView.wholeWordFindJS，不支持 CSS Highlight 时回退标准查找并标记
    /// `unsupportedWholeWord`）。返回 nil 表示文档未就绪或结果已被更新的
    /// 查找请求取代（调用方忽略即可）。
    func find(query: String, caseSensitive: Bool, wholeWord: Bool,
              backwards: Bool = false, wraps: Bool = false,
              startFresh: Bool = true) async -> ReaderFindOutcome? {
        guard let webView, isReady else { return nil }
        findRevision &+= 1
        let revision = findRevision
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastQuery = ""
            lastFind = .empty
            return .empty
        }
        let sameQuery = lastQuery == query && lastCaseSensitive == caseSensitive
        if wholeWord {
            var index = 0
            if !startFresh, sameQuery, lastWholeWord, let previous = lastFind,
               previous.hasMatch {
                index = ReaderTargetCore.steppedIndex(
                    current: previous.currentIndex, count: previous.count,
                    backwards: backwards)
            }
            let js = WebView.wholeWordFindJS(query: query,
                                             caseSensitive: caseSensitive,
                                             index: index)
            let raw = try? await webView.evaluateJavaScript(js)
            guard revision == findRevision else { return nil }
            if let dict = raw as? [String: Any],
               (dict["unsupported"] as? Bool) == true {
                _ = try? await webView.evaluateJavaScript(WebView.wholeWordClearJS())
                let fallback = await standardFind(webView: webView, query: query,
                                                  caseSensitive: caseSensitive,
                                                  backwards: backwards, wraps: wraps,
                                                  startFresh: startFresh)
                guard revision == findRevision else { return nil }
                var outcome = fallback
                outcome.unsupportedWholeWord = true
                lastQuery = query
                lastCaseSensitive = caseSensitive
                lastWholeWord = false
                lastFind = outcome
                return outcome
            }
            guard let dict = raw as? [String: Any] else {
                let empty = ReaderFindOutcome.empty
                lastFind = empty
                return empty
            }
            let count = (dict["count"] as? NSNumber)?.intValue
                ?? (dict["count"] as? Int) ?? 0
            let resolvedIndex = (dict["index"] as? NSNumber)?.intValue
                ?? (dict["index"] as? Int) ?? index
            let snippet = (dict["snippet"] as? String) ?? ""
            let outcome = ReaderFindOutcome(
                count: count,
                currentIndex: count > 0 ? resolvedIndex : -1,
                hasMatch: count > 0, snippet: count > 0 ? snippet : "",
                usedWholeWord: true, unsupportedWholeWord: false)
            lastQuery = query
            lastCaseSensitive = caseSensitive
            lastWholeWord = true
            lastFind = outcome
            return outcome
        }
        let outcome = await standardFind(webView: webView, query: query,
                                         caseSensitive: caseSensitive,
                                         backwards: backwards, wraps: wraps,
                                         startFresh: startFresh)
        guard revision == findRevision else { return nil }
        lastQuery = query
        lastCaseSensitive = caseSensitive
        lastWholeWord = false
        lastFind = outcome
        return outcome
    }

    private func standardFind(webView: WKWebView, query: String, caseSensitive: Bool,
                              backwards: Bool, wraps: Bool,
                              startFresh: Bool) async -> ReaderFindOutcome {
        let config = WKFindConfiguration()
        config.caseSensitive = caseSensitive
        config.backwards = backwards
        config.wraps = wraps
        let found: Bool = await withCheckedContinuation { continuation in
            webView.find(query, configuration: config) { result in
                continuation.resume(returning: result.matchFound)
            }
        }
        let rawCount = try? await webView.evaluateJavaScript(
            WebView.findCountJS(query: query, caseSensitive: caseSensitive))
        let count = (rawCount as? NSNumber)?.intValue ?? (rawCount as? Int) ?? 0
        let rawSnippet = try? await webView.evaluateJavaScript(
            WebView.findSnippetJS(query: query, caseSensitive: caseSensitive))
        let snippet = (rawSnippet as? String) ?? ""
        var index = -1
        if count > 0 {
            let canAdvance = !startFresh && lastQuery == query
                && lastCaseSensitive == caseSensitive && !lastWholeWord
                && lastFind?.hasMatch == true
            if canAdvance, let previous = lastFind {
                index = ReaderTargetCore.steppedIndex(
                    current: previous.currentIndex, count: count,
                    backwards: backwards)
            } else {
                index = 0
            }
        }
        return ReaderFindOutcome(
            count: count, currentIndex: index,
            hasMatch: count > 0 && found, snippet: count > 0 ? snippet : "",
            usedWholeWord: false, unsupportedWholeWord: false)
    }

    func clearFind() {
        findRevision &+= 1
        lastFind = nil
        lastQuery = ""
        lastCaseSensitive = false
        lastWholeWord = false
        webView?.evaluateJavaScript(WebView.wholeWordClearJS(), completionHandler: nil)
    }

    /// 为 Reader 文档构造打印任务（不自动 run；未就绪/无 webview 返回 nil）。
    func printOperation(with printInfo: NSPrintInfo) -> NSPrintOperation? {
        guard isReady, let webView else { return nil }
        return webView.printOperation(with: printInfo)
    }

    func selectedAnchor() async -> (quote: String, prefix: String, suffix: String)? {
        guard let webView else { return nil }
        guard let raw = (try? await webView.evaluateJavaScript(ReaderHighlightJS.selectedAnchor)) as? String,
              !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let quote = (object["quote"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !quote.isEmpty else { return nil }
        return (quote,
                object["prefix"] as? String ?? "",
                object["suffix"] as? String ?? "")
    }

    func apply(_ highlights: [ReaderHighlight]) async {
        guard let webView else { return }
        let payload: [[String: String]] = highlights.map { item in
            ["id": item.id.uuidString,
             "quote": item.quote,
             "prefix": item.prefix,
             "suffix": item.suffix,
             "color": Self.css(item.color)]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        _ = try? await webView.evaluateJavaScript(
            ReaderHighlightJS.applyScript(highlightsJSON: json))
    }

    func scrollTo(_ id: UUID) async {
        guard let webView else { return }
        let encoded = (try? JSONEncoder().encode(id.uuidString))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        _ = try? await webView.evaluateJavaScript(
            ReaderHighlightJS.scrollScript(idJSON: encoded))
    }

    // MARK: 逐段朗读（v0.8.43）：段落采集 + 朗读跟随

    /// 给正文块元素按 DOM 顺序打段落标记，返回段落文本（索引与页面元素对应）。
    /// 失败（webview 不在/解析异常）返回空数组，调用方退回整篇朗读。
    func tagParagraphs() async -> [String] {
        guard let webView else { return [] }
        guard let raw = (try? await webView.evaluateJavaScript(ReaderParagraphJS.tagScript)) as? String,
              !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [String] else {
            return []
        }
        return list
    }

    /// 高亮并滚动到指定段落（朗读跟随；元素缺失时静默无操作）。
    func scrollToParagraph(_ index: Int) async {
        guard let webView else { return }
        _ = try? await webView.evaluateJavaScript(
            ReaderParagraphJS.scrollScript(index: index))
    }

    // MARK: 整页翻译（v0.8.43）：段落译文注入/隐藏/清除

    /// 回填段落译文（增量安全；依赖 `data-desire-para` 标记，调用前先 tagParagraphs）。
    func applyTranslations(_ translations: [Int: String]) async {
        guard let webView else { return }
        _ = try? await webView.evaluateJavaScript(
            ReaderTranslationJS.applyScript(payload: ReaderTranslationJS.payload(translations)))
    }

    func setTranslationsHidden(_ hidden: Bool) async {
        guard let webView else { return }
        _ = try? await webView.evaluateJavaScript(
            ReaderTranslationJS.hiddenScript(hidden))
    }

    func clearTranslations() async {
        guard let webView else { return }
        _ = try? await webView.evaluateJavaScript(ReaderTranslationJS.removeScript)
    }

    static func css(_ color: ReaderHighlight.Color) -> String {
        switch color {
        case .yellow: return "#ffe58f"
        case .green: return "#b7eb8f"
        case .blue: return "#91d5ff"
        case .pink: return "#ffadd2"
        }
    }
}
