import Foundation

/// 挂起标签恢复策略（v0.9.19 ①-1，纯逻辑进 harness）。
///
/// 病根（2026-12-12 结案）：把 `interactionState` 回灌给**同一个活着的**
/// webview（挂起时被 `loadHTMLString("")` 清空），WebKit 的 UI 进程会在恢复
/// 途中把 `WebPageProxy_DidSameDocumentNavigationForFrameViaJS` 判为无效 IPC
/// 并终止内容进程——正式版 7 天 25 份 `ExcUserFault` 报告、调用点就在这里。
/// `interactionState` 本是给**新** webview 的会话恢复接口，在同一个视图上
/// 换过文档之后再回灌属于未定义用法。
///
/// 策略按视图新鲜度分流：
/// - 新视图（懒建首建 / 骨架重建 / 启动恢复）：回灌 interactionState，
///   这是 WebKit 支持的路径，能带回 JS 态、表单与滚动；
/// - 同一个活视图：绝不回灌。优先用它自己的回退项——`loadHTMLString("")`
///   之前那一页还在 backList 里，`go(to:)` 走的是普通的回退导航；拿不到
///   回退项再 URL 重载 + 滚动恢复。
nonisolated enum TabRestorePolicy {

    enum Mode: Equatable {
        /// 新视图：回灌归档的 interactionState。
        case interactionState
        /// 活视图：回到 backList 里那一项（真正的前进/后退导航，不碰
        /// interactionState）。
        case backItem(URL)
        /// 重载指定 URL（滚动由调用方的 pendingScrollRestore 另行恢复）。
        case reload(URL)
        /// 没有可恢复的地址（新标签页/空白页）。
        case none
    }

    struct Input: Equatable {
        /// 恢复发生时 webview 是否已经存在。true = 同一个被清空的视图；
        /// false = 懒建首建或骨架重建出来的新视图。
        var hasLiveWebView: Bool
        /// 挂起时是否归档到了 interactionState。
        var hasInteractionState: Bool
        /// 挂起前页面的地址（capture 时的 `webView.url`）。
        var suspendedURL: URL?
        /// 活视图 backList 的最后一项（清空前的那一页）。
        var backItemURL: URL?
    }

    static func decide(_ input: Input) -> Mode {
        if !input.hasLiveWebView {
            if input.hasInteractionState { return .interactionState }
            if let url = input.suspendedURL, !isBlank(url) { return .reload(url) }
            return .none
        }
        // 活视图：绝不回灌 interactionState（见类型注释）。
        // **只认完全相等的回退项**（v0.9.20 ①-1 实测）：挂起时 `loadHTMLString("")`
        // 不新增历史项（挂起前后 history.length 不变），backList.last 是**上一页**。
        // 若上一页与挂起页只是 query/片段不同（old equivalent 放行），`go(to:)`
        // 会把用户送回上一页——spike 里停在 ?n=B、恢复落到 ?n=A。等价判定保留给
        // `goToBackItem` 的搜索（重定向后回退项地址被改写的场景）。
        if let back = input.backItemURL,
           let target = input.suspendedURL,
           back.absoluteString == target.absoluteString {
            return .backItem(back)
        }
        if let url = input.suspendedURL, !isBlank(url) { return .reload(url) }
        return .none
    }

    /// 同一页面判定：完全相等；或 scheme / host（大小写不敏感）/ path 相同。
    /// 查询与片段差异放行——重定向或 SPA 路由可能改写它们，但回退项与
    /// 挂起地址仍指向同一份文档。
    static func equivalent(_ a: URL, _ b: URL) -> Bool {
        if a.absoluteString == b.absoluteString { return true }
        return a.scheme?.lowercased() == b.scheme?.lowercased()
            && a.host?.lowercased() == b.host?.lowercased()
            && a.path == b.path
    }

    static func isBlank(_ url: URL) -> Bool {
        let s = url.absoluteString
        return s.isEmpty || s == "about:blank"
    }
}
