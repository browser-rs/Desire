import Foundation
import WebKit

/// 阅读列表离线缓存：把整页抓成 `.webarchive`（DOM + 子资源，可再导入
/// WebKit 系浏览器）落到应用支持目录。
///
/// 拿页面的两条路：条目对应的**页面已打开**就复用其 webview 直接抓
/// （零等待、含登录态）；没打开才离屏加载（轮询 isLoading，镜像
/// PageWatch 的手法）。缓存文件是**机器本地**——同步到别的设备后
/// 文件不存在，按"未缓存"处理。
@MainActor
enum ReadingListCache {

    struct Outcome {
        let fileURL: URL
        let bytes: Int
        /// true = 复用了已打开的标签（含其登录态/滚动态）。
        let fromOpenTab: Bool
    }

    /// 抓取 `url` 的离线副本，文件名 `<itemID>.webarchive`（重缓存即覆盖）。
    static func capture(url: String, itemID: UUID) async -> Outcome? {
        guard let target = URL(string: url), ["http", "https"].contains(target.scheme?.lowercased() ?? "") else {
            return nil
        }

        let webview: WKWebView
        let fromOpenTab: Bool
        var offscreen: WKWebView?
        if let openTabView = openTabWebview(matching: url) {
            webview = openTabView
            fromOpenTab = true
        } else {
            let created = WKWebView(frame: .zero)
            offscreen = created
            // 批量缓存可并发 2 个（v0.9.23 ①-1）：离屏 webview 放进集合保活，
            // 不用单例槽——否则两个抓取互相覆盖、先完成的把后一个释放掉。
            offscreenCacheWebviews[ObjectIdentifier(created)] = created
            webview = created
            fromOpenTab = false
            webview.load(URLRequest(url: target))
            var finished = false
            for _ in 0..<200 {   // ≤20s
                if !webview.isLoading { finished = true; break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard finished else {
                offscreenCacheWebviews.removeValue(forKey: ObjectIdentifier(created))
                return nil
            }
            try? await Task.sleep(for: .milliseconds(500))   // 让晚到的 JS 渲染
        }

        let data: Data = await withCheckedContinuation { continuation in
            webview.createWebArchiveData { result in
                switch result {
                case .success(let archive): continuation.resume(returning: archive)
                case .failure: continuation.resume(returning: Data())
                }
            }
        }
        if let offscreen {
            offscreenCacheWebviews.removeValue(forKey: ObjectIdentifier(offscreen))
        }
        guard !data.isEmpty else { return nil }

        let directory = ReadingListStore.cacheDirectory
        let file = directory.appendingPathComponent("\(itemID.uuidString).webarchive")
        do {
            try data.write(to: file)
        } catch {
            return nil
        }
        return Outcome(fileURL: file, bytes: data.count, fromOpenTab: fromOpenTab)
    }

    /// 阅读模式"保存离线"（v0.7.28）：把提取后的干净正文写成 `.html`（内联主题
    /// 样式、链接已绝对化）——比整页 .webarchive 小得多，离线可读。文件名
    /// `<itemID>-reader.html`（重存即覆盖，与 .webarchive 互不冲突）。
    static func saveReaderHTML(_ html: String, itemID: UUID) -> Outcome? {
        let directory = ReadingListStore.cacheDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("\(itemID.uuidString)-reader.html")
        do {
            try html.write(to: file, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }
        return Outcome(fileURL: file, bytes: html.utf8.count, fromOpenTab: true)
    }

    /// 离屏缓存 webview（按对象标识保活；完成即移除，别常驻）。
    /// 批量缓存可同时有 2 个在跑（v0.9.23 ①-1）。
    private static var offscreenCacheWebviews: [ObjectIdentifier: WKWebView] = [:]

    /// 找 URL 匹配的已打开标签的 webview（URLReader 也复用：读链接时优先
    /// 借已开标签，零等待且含登录态）。
    static func openTabWebview(matching url: String) -> WKWebView? {
        for manager in TabSessionCoordinator.shared.liveManagers() {
            for tab in manager.tabs {
                let current = tab.browser.webView.url?.absoluteString
                if current == url || tab.urlString == url {
                    return tab.browser.webView
                }
            }
        }
        return nil
    }
}
