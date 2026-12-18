import Foundation

/// 弹窗策略（v0.9.21 ①-1）的纯逻辑：没有用户手势的 `window.open` 放不放行。
///
/// 两道闸，各管一段：
/// - **站点规则 deny**：宿主在开窗决策树里拦（既有路径）——有回调，能精确计数。
///   这时引擎偏好保持放行：每一次尝试都走到决策树，计数才准。
/// - **「拦截无用户手势的弹窗」**：引擎偏好 `javaScriptCanOpenWindowsAutomatically = false`。
///   WebKit 在页面侧就拦掉，**不回调宿主**，页面只看得到 `window.open` 返回 null
///   （所以计数靠 page world 探针）。视图创建之后改这个偏好仍然生效（spike (b)）。
///
/// 站点显式 allow 压过全局设置：被误拦的站点在站点面板里一键放行。
/// 设置默认关——spike (c) 不成立（点击之后的异步回调里再开窗：fetch 之后能开，
/// XHR 之后与 1 秒以上的定时器之后被拦），结论与数据见 `docs/ROADMAP-0.9.21-PLAN.md` ①-1。
/// 进 tests/run.sh。
nonisolated enum PopupPolicyCore {

    /// 决策树里的那一格：站点 deny → 拦，与设置无关。
    static func siteBlocks(_ rule: PermissionDecision?) -> Bool {
        rule == .deny
    }

    /// 只有显式窗口特性（width/height/x/y）才按独立弹窗窗口打开（OAuth/SSO）；
    /// 普通 `target=_blank` 与无尺寸 `window.open` 走标签页，贴近 Safari/Chrome
    /// 的默认行为（v0.9.40 用户实测：Google 结果/广告等站点脚本开窗被误当弹窗）。
    static func hasExplicitWindowFeatures(width: Bool, height: Bool,
                                          x: Bool, y: Bool) -> Bool {
        width || height || x || y
    }

    /// 引擎偏好该给什么值：无手势的 `window.open` 放不放行。
    /// - setting：「拦截无用户手势的弹窗」。
    /// - autoplayNever：自动播放「从不」档——创建期一直顺带关掉这个偏好，保持不变。
    ///
    /// 站点规则（allow / deny）都压过全局：deny 交给决策树拦，引擎这边不放也拦不着；
    /// allow 是误拦之后的出口。
    static func allowsGestureless(setting: Bool, autoplayNever: Bool,
                                  rule: PermissionDecision?) -> Bool {
    guard rule == nil else { return true }
        return !(setting || autoplayNever)
    }

    /// 探针上报的 null 要不要计：只有引擎在拦、而决策树没在拦时才算数（站点 deny 的
    /// 那部分由决策树精确计数，探针不重复计）。
    static func countsProbe(setting: Bool, autoplayNever: Bool,
                            rule: PermissionDecision?) -> Bool {
        !allowsGestureless(setting: setting, autoplayNever: autoplayNever, rule: rule)
    }

    /// 探针一条文档里最多报多少次（页面在循环里反复 open 时不刷 IPC）。
    static let probeReportCap = 50
}

/// 弹窗策略的输入变了（设置开关 / 站点弹窗规则）：开着的标签据此重新同步引擎偏好
/// （`WebView.Coordinator` 与网页应用窗口观察）。
extension Notification.Name {
    static let popupPolicyChanged = Notification.Name("desire.popupPolicyChanged")
}
